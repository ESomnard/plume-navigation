import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:maplibre_gl/maplibre_gl.dart';

import '../config.dart';
import '../core/format.dart';
import '../core/geo.dart';
import '../models/place.dart';
import '../models/preferences.dart';
import '../navigation/habits.dart';
import '../navigation/live_alternatives.dart';
import '../models/nav_route.dart';
import '../navigation/route_labels.dart';
import '../services/location_service.dart';
import '../state/app_controller.dart';
import '../state/community_controller.dart';
import '../state/convoy_controller.dart';
import 'convoy_screen.dart';
import 'charge_screen.dart';
import 'fuel_screen.dart';
import 'report_sheet.dart';
import 'report_style.dart';
import 'rest_areas_screen.dart';
import 'panels.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'map_icons.dart';
import 'theme.dart';

const _srcRoutes = 'plume-routes';
const _srcDest = 'plume-dest';
const _srcPuck = 'plume-puck';
const _srcStops = 'plume-stops';
const _srcConvoy = 'plume-convoy';
const _srcReports = 'plume-reports';
const _srcAlts = 'plume-live-alts';
const _srcAltLabels = 'plume-live-alt-labels';
const _srcRouteLabels = 'plume-route-labels';
const _srcTraffic = 'plume-traffic';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key, required this.app, required this.convoy, required this.community});

  final AppController app;
  final ConvoyController convoy;
  final CommunityController community;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  MapLibreMapController? _map;
  bool _styleReady = false;
  int _drawnRoutesVersion = -1;
  AppMode _lastMode = AppMode.browse;
  bool _centeredOnUser = false;
  int _drawnSegment = -1;
  String? _styleUrl;

  /// Plume's own map styles (JSON), loaded from the assets.
  String? _dayStyle, _nightStyle;
  bool _darkMap = false;

  // Vehicle marker, glided between GPS fixes instead of jumping.
  GeoPoint? _puckShown, _puckFrom, _puckTo;
  double _puckBearing = 0, _bearingFrom = 0, _bearingTo = 0;
  String _puckIcon = MapIcons.myDot;
  DateTime _puckT0 = DateTime.now();
  Timer? _puckTimer;
  static const _glide = Duration(milliseconds: 900);

  AppController get app => widget.app;

  @override
  void initState() {
    super.initState();
    if (AppConfig.useBundledStyles) {
      unawaited(() async {
        final day = await rootBundle.loadString(AppConfig.dayStyleAsset);
        final night = await rootBundle.loadString(AppConfig.nightStyleAsset);
        if (!mounted) return;
        setState(() {
          _dayStyle = day;
          _nightStyle = night;
        });
      }());
    }
    app.addListener(_onAppChanged);
    app.browsePosition.addListener(_onBrowsePosition);
    widget.convoy.addListener(_drawConvoy);
    widget.convoy.addListener(_onIncoming);
    widget.community.addListener(_drawReports);
  }

  @override
  void dispose() {
    _puckTimer?.cancel();
    app.removeListener(_onAppChanged);
    app.browsePosition.removeListener(_onBrowsePosition);
    widget.convoy.removeListener(_drawConvoy);
    widget.community.removeListener(_drawReports);
    widget.convoy.removeListener(_onIncoming);
    super.dispose();
  }

  // ------------------------------------------------------------- map sync

  Future<void> _onStyleLoaded() async {
    final map = _map;
    if (map == null) return;
    const empty = {'type': 'FeatureCollection', 'features': <dynamic>[]};
    try {
      await map.addGeoJsonSource(_srcRoutes, empty);
      await map.addGeoJsonSource(_srcDest, empty);
      await map.addGeoJsonSource(_srcPuck, empty);
      await map.addGeoJsonSource(_srcStops, empty);
      await map.addGeoJsonSource(_srcConvoy, empty);
      await map.addGeoJsonSource(_srcReports, empty);
      await map.addGeoJsonSource(_srcAlts, empty);
      await map.addGeoJsonSource(_srcAltLabels, empty);
      await map.addGeoJsonSource(_srcRouteLabels, empty);
      await map.addGeoJsonSource(_srcTraffic, empty);
      for (final e in (await MapIcons.all()).entries) {
        await map.addImage(e.key, e.value, false, MapIcons.ratio);
      }
      // Widths follow the zoom, like the roads they sit on.
      List<Object> width(double z12, double z15, double z18) => [
        'interpolate',
        ['exponential', 1.5],
        ['zoom'],
        12,
        z12,
        15,
        z15,
        18,
        z18,
      ];
      final dark = _darkMap;
      // Other ways while driving: thick grey, under my blue route.
      await map.addLineLayer(
        _srcAlts,
        'plume-live-alt-casing',
        LineLayerProperties(
          lineColor: dark ? '#0B1018' : '#8593A8',
          lineWidth: width(9, 15, 26),
          lineCap: 'round',
          lineJoin: 'round',
        ),
      );
      await map.addLineLayer(
        _srcAlts,
        'plume-live-alt',
        LineLayerProperties(
          lineColor: dark ? '#56647C' : '#C3CCD9',
          lineWidth: width(6, 10, 19),
          lineCap: 'round',
          lineJoin: 'round',
        ),
      );
      await map.addLineLayer(
        _srcRoutes,
        'plume-route-alt-casing',
        LineLayerProperties(
          lineColor: ['get', 'casing'],
          lineOpacity: 0.6,
          lineWidth: width(9, 15, 26),
          lineCap: 'round',
          lineJoin: 'round',
        ),
        filter: [
          '==',
          ['get', 'selected'],
          false,
        ],
      );
      await map.addLineLayer(
        _srcRoutes,
        'plume-route-alt',
        LineLayerProperties(
          lineColor: ['get', 'color'],
          lineOpacity: 0.6,
          lineWidth: width(6, 10, 19),
          lineCap: 'round',
          lineJoin: 'round',
        ),
        filter: [
          '==',
          ['get', 'selected'],
          false,
        ],
      );
      // My route: soft glow, deep blue edge, bright blue core.
      await map.addLineLayer(
        _srcRoutes,
        'plume-route-glow',
        LineLayerProperties(
          lineColor: ['get', 'color'],
          lineOpacity: dark ? 0.35 : 0.22,
          lineBlur: 6,
          lineWidth: width(16, 26, 42),
          lineCap: 'round',
          lineJoin: 'round',
        ),
        filter: [
          '==',
          ['get', 'selected'],
          true,
        ],
      );
      await map.addLineLayer(
        _srcRoutes,
        'plume-route-casing',
        LineLayerProperties(
          lineColor: ['get', 'casing'],
          lineWidth: width(10, 16, 28),
          lineCap: 'round',
          lineJoin: 'round',
        ),
        filter: [
          '==',
          ['get', 'selected'],
          true,
        ],
      );
      await map.addLineLayer(
        _srcRoutes,
        'plume-route-main',
        LineLayerProperties(
          lineColor: ['get', 'color'],
          lineWidth: width(7, 11, 21),
          lineCap: 'round',
          lineJoin: 'round',
        ),
        filter: [
          '==',
          ['get', 'selected'],
          true,
        ],
      );
      // Slowdowns on my route: orange, red, dark red, over the blue core.
      await map.addLineLayer(
        _srcTraffic,
        'plume-traffic',
        LineLayerProperties(
          lineColor: ['get', 'color'],
          lineWidth: width(5, 8, 15),
          lineCap: 'round',
          lineJoin: 'round',
        ),
      );
      // Community reports and convoy vehicles.
      await map.addCircleLayer(
        _srcReports,
        'plume-reports',
        CircleLayerProperties(
          circleRadius: 9,
          circleColor: ['get', 'color'],
          circleStrokeColor: dark ? '#131A24' : '#FFFFFF',
          circleStrokeWidth: 3,
        ),
      );
      await map.addSymbolLayer(
        _srcStops,
        'plume-stops',
        const SymbolLayerProperties(iconImage: MapIcons.stop, iconAllowOverlap: true, iconIgnorePlacement: true),
      );
      await map.addSymbolLayer(
        _srcDest,
        'plume-dest',
        const SymbolLayerProperties(
          iconImage: MapIcons.destPin,
          iconAnchor: 'bottom',
          iconAllowOverlap: true,
          iconIgnorePlacement: true,
        ),
      );
      // Convoy vehicles, each in its own color (faded when the signal is old).
      await map.addCircleLayer(
        _srcConvoy,
        'plume-convoy',
        CircleLayerProperties(
          circleRadius: 10,
          circleColor: ['get', 'color'],
          circleOpacity: [
            'case',
            ['get', 'stale'],
            0.4,
            1.0,
          ],
          circleStrokeColor: dark ? '#131A24' : '#FFFFFF',
          circleStrokeWidth: 3,
        ),
      );
      // Me: a soft halo lying on the road, then the marker itself.
      await map.addCircleLayer(
        _srcPuck,
        'plume-puck-halo',
        const CircleLayerProperties(
          circleRadius: 30,
          circleColor: '#2F80ED',
          circleOpacity: 0.14,
          circleBlur: 0.6,
          circlePitchAlignment: 'map',
        ),
      );
      await map.addSymbolLayer(
        _srcPuck,
        'plume-puck',
        const SymbolLayerProperties(
          iconImage: ['get', 'icon'],
          iconRotate: ['get', 'bearing'],
          iconRotationAlignment: 'map',
          iconPitchAlignment: 'map',
          iconAllowOverlap: true,
          iconIgnorePlacement: true,
        ),
      );
      // Time bubble of each other way ("+4 min").
      await map.addSymbolLayer(
        _srcAltLabels,
        'plume-live-alt-label',
        SymbolLayerProperties(
          textField: ['get', 'label'],
          textFont: ['Noto Sans Bold'],
          textSize: 15,
          textColor: dark ? '#E2E8F0' : '#1E2A3A',
          textHaloColor: dark ? '#131A24' : '#FFFFFF',
          textHaloWidth: 3,
          textAllowOverlap: true,
          textIgnorePlacement: true,
        ),
      );
      // Duration and distance written on each route of the comparison.
      await map.addSymbolLayer(
        _srcRouteLabels,
        'plume-route-label',
        SymbolLayerProperties(
          textField: ['get', 'label'],
          textFont: ['Noto Sans Bold'],
          textSize: 14,
          textColor: ['get', 'color'],
          textHaloColor: dark ? '#131A24' : '#FFFFFF',
          textHaloWidth: 3,
          textAllowOverlap: true,
          textIgnorePlacement: true,
        ),
      );
      _styleReady = true;
      _drawnRoutesVersion = -1;
      _drawnAltsVersion = -1;
      _drawnTrafficVersion = -1;
      _puckShown = null;
      await _syncMap();
      await _drawConvoy();
      _drawnReportsHash = 0;
      await _drawReports();
    } catch (e) {
      debugPrint('style setup failed: $e');
    }
  }

  bool _handlingLink = false;

  /// Convoy invite or address received from another app: open the
  /// matching screen once.
  void _onIncoming() {
    if (_handlingLink || !mounted) return;
    if (widget.convoy.pendingJoinCode != null && !widget.convoy.active) {
      _handlingLink = true;
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => ConvoyScreen(convoy: widget.convoy)))
          .whenComplete(() => _handlingLink = false);
    } else if (app.pendingSearch case final q? when app.mode == AppMode.browse) {
      app.pendingSearch = null;
      _handlingLink = true;
      Navigator.of(context)
          .push<Place>(
            MaterialPageRoute(
              builder: (_) => SearchScreen(app: app, initialQuery: q),
            ),
          )
          .then((place) async {
            if (place != null) await app.selectDestination(place);
          })
          .whenComplete(() => _handlingLink = false);
    }
  }

  void _onAppChanged() {
    unawaited(_syncMap());
    _onIncoming();
    if (app.mode != _lastMode) {
      _lastMode = app.mode;
      setState(() {});
    }
  }

  Future<void> _syncMap() async {
    final map = _map;
    if (map == null || !_styleReady) return;

    // Back from another app: redraw everything and put the marker where
    // I really am (no glide from where it was a while ago).
    if (_resumeSeen != app.resumeVersion) {
      _resumeSeen = app.resumeVersion;
      _drawnRoutesVersion = -1;
      _drawnAltsVersion = -1;
      _drawnTrafficVersion = -1;
      _puckTimer?.cancel();
      _puckTimer = null;
      _puckShown = null;
    }
    // Hidden: no camera work piling up until I come back.
    if (!app.appVisible) return;

    if (!_centeredOnUser && app.myPosition != null && app.mode == AppMode.browse) {
      _centeredOnUser = true;
      final p = app.myPosition!;
      await map.animateCamera(CameraUpdate.newLatLngZoom(LatLng(p.lat, p.lon), 14));
    }

    if (_drawnRoutesVersion != app.routesVersion) {
      _drawnRoutesVersion = app.routesVersion;
      await _drawRoutes(map);
    }
    if (_drawnAltsVersion != app.alternativesVersion) {
      _drawnAltsVersion = app.alternativesVersion;
      await _drawAlternatives(map);
    }
    final trafficKey = Object.hash(app.routesVersion, app.trafficVersion);
    if (_drawnTrafficVersion != trafficKey) {
      _drawnTrafficVersion = trafficKey;
      await _drawTraffic(map);
    }

    if (app.mode == AppMode.navigating) {
      final p = app.progress;
      if (p != null) {
        _movePuck(p.snapped, p.bearingDeg, _darkMap ? MapIcons.navArrowNight : MapIcons.navArrow);
        await _eraseDriven(map, p.segmentIndex, p.snapped);
        if (app.followUser) {
          final speed = app.lastFix?.speedMps ?? 0;
          final zoom = speed > 25 ? 15.5 : (speed > 14 ? 16.3 : 17.0);
          unawaited(
            map.animateCamera(
              CameraUpdate.newCameraPosition(
                CameraPosition(
                  target: LatLng(p.snapped.lat, p.snapped.lon),
                  zoom: zoom,
                  bearing: p.bearingDeg,
                  tilt: 50,
                ),
              ),
              duration: const Duration(milliseconds: 900),
            ),
          );
        }
      }
    } else if (app.myPosition case final me? when app.access == LocationAccess.granted) {
      _movePuck(me, 0, MapIcons.myDot);
    } else {
      _puckTimer?.cancel();
      _puckShown = null;
      await map.setGeoJsonSource(_srcPuck, _empty);
    }
  }

  void _onBrowsePosition() {
    final p = app.browsePosition.value;
    if (p != null && app.mode != AppMode.navigating && _styleReady) _movePuck(p, 0, MapIcons.myDot);
  }

  /// Glides the marker to [to] over [_glide] (same time as the camera), so
  /// it moves smoothly between GPS fixes. Big jumps are not animated.
  void _movePuck(GeoPoint to, double bearing, String icon) {
    final shown = _puckShown;
    final iconChanged = icon != _puckIcon;
    _puckIcon = icon;
    if (shown == null || iconChanged || distanceM(shown, to) > 400) {
      _puckTimer?.cancel();
      _setPuck(to, bearing);
      return;
    }
    if (to == _puckTo && bearing == _bearingTo) return;
    _puckFrom = shown;
    _puckTo = to;
    _bearingFrom = _puckBearing;
    _bearingTo = bearing;
    _puckT0 = DateTime.now();
    _puckTimer ??= Timer.periodic(const Duration(milliseconds: 40), (_) => _puckTick());
  }

  void _puckTick() {
    final from = _puckFrom, to = _puckTo;
    if (from == null || to == null || !mounted) {
      _puckTimer?.cancel();
      _puckTimer = null;
      return;
    }
    final t = (DateTime.now().difference(_puckT0).inMilliseconds / _glide.inMilliseconds).clamp(0.0, 1.0);
    final e = Curves.easeOutCubic.transform(t);
    // Turn the short way round (350° → 10° is +20°, not -340°).
    final db = ((_bearingTo - _bearingFrom + 540) % 360) - 180;
    _setPuck(lerp(from, to, e), (_bearingFrom + db * e) % 360);
    if (t >= 1) {
      _puckTimer?.cancel();
      _puckTimer = null;
    }
  }

  void _setPuck(GeoPoint at, double bearing) {
    _puckShown = at;
    _puckBearing = bearing;
    final map = _map;
    if (map == null || !_styleReady) return;
    unawaited(
      map
          .setGeoJsonSource(_srcPuck, {
            'type': 'FeatureCollection',
            'features': [
              {
                'type': 'Feature',
                'properties': {'icon': _puckIcon, 'bearing': bearing},
                'geometry': {
                  'type': 'Point',
                  'coordinates': [at.lon, at.lat],
                },
              },
            ],
          })
          .catchError((_) {}),
    );
  }

  int _resumeSeen = 0;
  int _drawnReportsHash = 0;
  int _drawnAltsVersion = -1;
  int _drawnTrafficVersion = -1;

  /// Slowdowns of the selected route, coloured by how slow they are.
  Future<void> _drawTraffic(MapLibreMapController map) async {
    final r = app.activeRoute;
    final from = app.progress?.distanceAlongM ?? 0;
    final features = <Map<String, dynamic>>[];
    if (r != null && r.traffic.slowdowns.isNotEmpty) {
      final cum = cumulativeDistances(r.shape);
      for (final s in r.traffic.slowdowns) {
        if (s.endM <= from) continue;
        final part = shapeBetween(r.shape, cum, s.startM < from ? from : s.startM, s.endM);
        if (part.length < 2) continue;
        features.add({
          'type': 'Feature',
          'properties': {
            'color': const ['#F2994A', '#EB5757', '#9B1C1C'][s.level],
          },
          'geometry': {
            'type': 'LineString',
            'coordinates': [
              for (final p in part) [p.lon, p.lat],
            ],
          },
        });
      }
    }
    await map.setGeoJsonSource(_srcTraffic, {'type': 'FeatureCollection', 'features': features});
  }

  /// Other ways found while driving (only their different part).
  Future<void> _drawAlternatives(MapLibreMapController map) async {
    final alts = app.mode == AppMode.navigating ? app.liveAlternatives : const <LiveAlternative>[];
    await map.setGeoJsonSource(_srcAlts, {
      'type': 'FeatureCollection',
      'features': [
        for (final a in alts)
          {
            'type': 'Feature',
            'properties': <String, dynamic>{},
            'geometry': {
              'type': 'LineString',
              'coordinates': [
                for (final p in a.divergent) [p.lon, p.lat],
              ],
            },
          },
      ],
    });
    await map.setGeoJsonSource(_srcAltLabels, {
      'type': 'FeatureCollection',
      'features': [
        for (final a in alts)
          {
            'type': 'Feature',
            'properties': {'label': a.label},
            'geometry': {
              'type': 'Point',
              'coordinates': [a.labelAt.lon, a.labelAt.lat],
            },
          },
      ],
    });
  }

  /// Tap on a grey line while driving: take that way.
  void _onMapTap(LatLng ll) {
    if (app.mode != AppMode.navigating || app.liveAlternatives.isEmpty) return;
    final a = LiveAlternative.near(app.liveAlternatives, GeoPoint(ll.latitude, ll.longitude));
    if (a == null) return;
    app.takeAlternative(a);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Nouvel itinéraire (${a.label})'), duration: const Duration(seconds: 2)));
  }

  /// Community reports around me / along the route.
  Future<void> _drawReports() async {
    final map = _map;
    if (map == null || !_styleReady) return;
    final list = widget.community.reports;
    final hash = Object.hashAll(list.map((r) => r.id));
    if (hash == _drawnReportsHash) return;
    _drawnReportsHash = hash;
    await map.setGeoJsonSource(_srcReports, {
      'type': 'FeatureCollection',
      'features': [
        for (final r in list)
          {
            'type': 'Feature',
            'properties': {'color': r.kind.hex},
            'geometry': {
              'type': 'Point',
              'coordinates': [r.location.lon, r.location.lat],
            },
          },
      ],
    });
  }

  /// Other convoy vehicles (not me).
  Future<void> _drawConvoy() async {
    final map = _map;
    if (map == null || !_styleReady) return;
    final c = widget.convoy;
    await map.setGeoJsonSource(_srcConvoy, {
      'type': 'FeatureCollection',
      'features': [
        for (final m in c.state.members)
          if (m.id != c.myId && m.position != null)
            {
              'type': 'Feature',
              'properties': {'color': m.color, 'stale': m.isStale},
              'geometry': {
                'type': 'Point',
                'coordinates': [m.position!.lon, m.position!.lat],
              },
            },
      ],
    });
  }

  void _openConvoy() =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => ConvoyScreen(convoy: widget.convoy)));

  /// Redraws the active route from the car onwards, so the part already
  /// driven disappears. Only when the car moves to a new segment, to keep
  /// map updates cheap.
  Future<void> _eraseDriven(MapLibreMapController map, int segment, GeoPoint at) async {
    final route = app.activeRoute;
    if (route == null || segment == _drawnSegment) return;
    _drawnSegment = segment;
    final ahead = remainingShape(route.shape, segment, at);
    await map.setGeoJsonSource(_srcRoutes, {
      'type': 'FeatureCollection',
      'features': [
        {
          'type': 'Feature',
          'properties': {
            'selected': true,
            'color': PlumeColors.hex(PlumeColors.forRouteIndex(app.selectedRoute)),
            'casing': PlumeColors.hex(PlumeColors.casingOf(PlumeColors.forRouteIndex(app.selectedRoute))),
          },
          'geometry': {
            'type': 'LineString',
            'coordinates': [
              for (final p in ahead) [p.lon, p.lat],
            ],
          },
        },
      ],
    });
  }

  Future<void> _drawRoutes(MapLibreMapController map) async {
    _drawnSegment = -1;
    final features = <Map<String, dynamic>>[];
    // Draw unselected first so the selected route is on top.
    final order = [
      for (var i = 0; i < app.routes.length; i++)
        if (i != app.selectedRoute) i,
      if (app.routes.isNotEmpty) app.selectedRoute,
    ];
    for (final i in order) {
      final color = PlumeColors.forRouteIndex(i);
      features.add({
        'type': 'Feature',
        'id': i,
        'properties': {
          'selected': i == app.selectedRoute,
          'color': PlumeColors.hex(color),
          'casing': PlumeColors.hex(PlumeColors.casingOf(color)),
        },
        'geometry': {
          'type': 'LineString',
          'coordinates': [
            for (final p in app.routes[i].shape) [p.lon, p.lat],
          ],
        },
      });
    }
    await map.setGeoJsonSource(_srcRoutes, {'type': 'FeatureCollection', 'features': features});
    final labelled = app.mode == AppMode.preview ? app.routes : const <NavRoute>[];
    final at = routeLabelPoints([for (final r in labelled) r.shape]);
    await map.setGeoJsonSource(_srcRouteLabels, {
      'type': 'FeatureCollection',
      'features': [
        for (var i = 0; i < labelled.length; i++)
          {
            'type': 'Feature',
            'properties': {
              'label': '${formatDuration(labelled[i].durationWithTrafficS)}\n${formatDistance(labelled[i].lengthM)}',
              'color': PlumeColors.hex(PlumeColors.forRouteIndex(i)),
            },
            'geometry': {
              'type': 'Point',
              'coordinates': [at[i].lon, at[i].lat],
            },
          },
      ],
    });
    final dest = app.destination;
    await map.setGeoJsonSource(_srcDest, dest == null ? _empty : _point(dest.location));
    await map.setGeoJsonSource(_srcStops, {
      'type': 'FeatureCollection',
      'features': [for (final s in app.stops) _point(s.location)],
    });

    if (app.mode == AppMode.preview && app.routes.isNotEmpty) {
      final pts = [for (final r in app.routes) ...r.shape];
      _fitBounds(map, pts);
    } else if (app.mode == AppMode.preview && dest != null) {
      await map.animateCamera(CameraUpdate.newLatLngZoom(LatLng(dest.location.lat, dest.location.lon), 14));
    } else if (app.mode == AppMode.browse) {
      await map.animateCamera(CameraUpdate.tiltTo(0));
      await map.animateCamera(CameraUpdate.bearingTo(0));
    }
  }

  void _fitBounds(MapLibreMapController map, List<GeoPoint> pts) {
    if (pts.isEmpty) return;
    final b = boundsOf(pts);
    final size = MediaQuery.of(context).size;
    unawaited(
      map.animateCamera(
        CameraUpdate.newLatLngBounds(
          LatLngBounds(southwest: LatLng(b[0], b[1]), northeast: LatLng(b[2], b[3])),
          left: 40,
          right: 40,
          top: 120,
          bottom: size.height * 0.45,
        ),
      ),
    );
  }

  static const _empty = {'type': 'FeatureCollection', 'features': <dynamic>[]};
  static Map<String, dynamic> _point(GeoPoint p) => {
    'type': 'Feature',
    'properties': <String, dynamic>{},
    'geometry': {
      'type': 'Point',
      'coordinates': [p.lon, p.lat],
    },
  };

  // ------------------------------------------------------------- actions

  Future<void> _openSearch() async {
    final place = await Navigator.of(context).push<Place>(MaterialPageRoute(builder: (_) => SearchScreen(app: app)));
    if (place != null) await app.selectDestination(place);
  }

  /// Tap: go there. Not set yet: choose the address first.
  Future<void> _onShortcut(Shortcut s) async {
    final saved = app.shortcuts[s];
    if (saved != null) {
      await app.selectDestination(saved);
      return;
    }
    await _editShortcut(s);
  }

  Future<void> _editShortcut(Shortcut s) async {
    final place = await Navigator.of(context).push<Place>(
      MaterialPageRoute(
        builder: (_) => SearchScreen(app: app, pickFor: s),
      ),
    );
    if (place == null || !mounted) return;
    await app.setShortcut(s, place);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${s.label} enregistré : ${place.name}'), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _onLongPress(LatLng ll) async {
    if (app.mode == AppMode.navigating) return;
    final pt = GeoPoint(ll.latitude, ll.longitude);
    final place =
        await app.geocoding.reverse(pt) ??
        Place(
          name: 'Point sur la carte',
          subtitle: '${pt.lat.toStringAsFixed(5)}, ${pt.lon.toStringAsFixed(5)}',
          location: pt,
        );
    await app.selectDestination(place);
  }

  Future<void> _recenter() async {
    if (app.mode == AppMode.navigating) {
      app.setFollow(true);
      return;
    }
    final p = app.myPosition;
    if (p == null) {
      await app.requestLocation();
      return;
    }
    await _map?.animateCamera(CameraUpdate.newLatLngZoom(LatLng(p.lat, p.lon), 15));
  }

  // ------------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([app, widget.convoy, widget.community]),
      builder: (context, _) {
        final navigating = app.mode == AppMode.navigating;
        final browsing = app.mode == AppMode.browse;
        final showRecenter = !navigating || !app.followUser;
        final dark = useDarkMap(
          app.prefs.mapTheme,
          systemDark: MediaQuery.platformBrightnessOf(context) == Brightness.dark,
          now: DateTime.now(),
        );
        final bundled = AppConfig.useBundledStyles;
        if (bundled && (_dayStyle == null || _nightStyle == null)) {
          // Styles load from the assets in a few milliseconds.
          return const ColoredBox(color: Color(0xFFF5F3EF));
        }
        final style = bundled
            ? (dark ? _nightStyle! : _dayStyle!)
            : (dark ? AppConfig.darkStyleUrl : AppConfig.styleUrl);
        _darkMap = dark;
        if (style != _styleUrl) {
          // A new style drops our sources and layers: they are added again
          // in _onStyleLoaded.
          _styleUrl = style;
          _styleReady = false;
        }
        return Scaffold(
          body: Stack(
            children: [
              Listener(
                // Any touch during navigation stops camera following.
                onPointerDown: (_) {
                  if (navigating) app.setFollow(false);
                },
                child: MapLibreMap(
                  styleString: style,
                  initialCameraPosition: const CameraPosition(
                    target: LatLng(AppConfig.defaultLat, AppConfig.defaultLon),
                    zoom: AppConfig.defaultZoom,
                  ),
                  onMapCreated: (c) => _map = c,
                  onStyleLoadedCallback: _onStyleLoaded,
                  // My position is drawn by Plume (dot / arrow), not the SDK.
                  myLocationEnabled: false,
                  compassEnabled: false,
                  attributionButtonPosition: AttributionButtonPosition.bottomLeft,
                  onMapLongClick: (_, ll) => _onLongPress(ll),
                  onMapClick: (_, ll) => _onMapTap(ll),
                ),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: navigating
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ManeuverBanner(app: app),
                            if (app.breakDue)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: ActionChip(
                                    avatar: const Icon(Icons.local_cafe_rounded, size: 18),
                                    label: const Text('Pause conseillée · trouver une aire'),
                                    onPressed: () =>
                                        Navigator.of(context)
                                            .push(MaterialPageRoute(builder: (_) => RestAreasScreen(app: app))),
                                  ),
                                ),
                              ),
                            if (app.dangerZoneNow case final d?) DangerZoneChip(leftM: d.leftM),
                            if (widget.community.askStillThere case final r?)
                              StillThereCard(kind: r.kind, onAnswer: widget.community.answerStillThere)
                            else if (widget.community.nextAhead case final n?)
                              ReportAheadChip(
                                kind: n.report.kind,
                                distanceM: n.distanceM,
                                official: n.report.official,
                                detail: n.report.description,
                              ),
                            ..._convoyOverlays(compact: true),
                          ],
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _searchBar(context),
                            if (browsing) ...[const SizedBox(height: 10), _quickChips()],
                            if (browsing && app.habitSuggestion != null) ...[
                              const SizedBox(height: 10),
                              _HabitCard(app: app, suggestion: app.habitSuggestion!),
                            ],
                            ..._convoyOverlays(compact: false),
                            if (app.access != null && app.access != LocationAccess.granted) ...[
                              const SizedBox(height: 10),
                              _locationWarning(),
                            ],
                          ],
                        ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          if (navigating && !(app.progress?.arrived ?? false))
                            SpeedLimitSign(limitKph: app.speedLimitKph, speedKph: app.speedKph),
                          const Spacer(),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (navigating && !(app.progress?.arrived ?? false)) ...[
                                if (widget.community.available) ...[
                                  _roundAction(
                                    Icons.campaign_rounded,
                                    'Signaler',
                                    () => showReportSheet(context, widget.community),
                                    color: PlumeColors.coral,
                                    iconColor: Colors.white,
                                  ),
                                  const SizedBox(height: 12),
                                ],
                                if (app.prefs.vehicle == VehicleProfile.electric)
                                  _roundAction(Icons.ev_station_rounded, 'Recharge sur ma route', _openCharge)
                                else if (app.prefs.vehicle.motorized)
                                  _roundAction(Icons.local_gas_station_rounded, 'Carburant sur ma route', _openFuel),
                                if (app.prefs.vehicle.motorized) const SizedBox(height: 12),
                              ],
                              if (showRecenter) _recenterButton(navigating),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (app.mode == AppMode.preview) RoutePreviewPanel(app: app),
                    if (navigating) NavigationBottomBar(app: app),
                    if (browsing) SizedBox(height: MediaQuery.of(context).padding.bottom + 16),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _openFuel() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => FuelScreen(app: app)));
  void _openCharge() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ChargeScreen(app: app)));

  /// Secondary round button over the map (fuel, report…).
  Widget _roundAction(IconData icon, String tooltip, VoidCallback onTap, {Color? color, Color? iconColor}) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      decoration: const BoxDecoration(shape: BoxShape.circle, boxShadow: plumeShadow),
      child: Material(
        color: color ?? cs.surface,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 52,
            height: 52,
            child: Tooltip(
              message: tooltip,
              child: Icon(icon, color: iconColor ?? cs.primary),
            ),
          ),
        ),
      ),
    );
  }

  Widget _recenterButton(bool navigating) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      decoration: const BoxDecoration(shape: BoxShape.circle, boxShadow: plumeShadow),
      child: Material(
        color: navigating ? PlumeColors.blue : cs.surface,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: _recenter,
          child: SizedBox(
            width: 56,
            height: 56,
            child: Tooltip(
              message: navigating ? 'Reprendre le suivi' : 'Ma position',
              child: Icon(
                navigating ? Icons.navigation_rounded : Icons.my_location_rounded,
                color: navigating ? Colors.white : cs.primary,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _searchBar(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(color: cs.surface, borderRadius: BorderRadius.circular(22), boxShadow: plumeShadow),
      child: Material(
        type: MaterialType.transparency,
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(22),
                onTap: _openSearch,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
                  child: Row(
                    children: [
                      const PlumeMark(size: 38),
                      const SizedBox(width: 12),
                      Text(
                        'Où allez-vous ?',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Réglages',
              icon: Icon(Icons.tune_rounded, color: cs.onSurfaceVariant),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SettingsScreen(app: app, convoy: widget.convoy),
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],
        ),
      ),
    );
  }

  /// Maison / Travail and the last destinations, one tap away.
  Widget _quickChips() {
    final recents = app.recents.where((r) => !app.shortcuts.values.any((s) => s?.label == r.label)).take(3).toList();
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        children: [
          // Learnt on the phone: where I usually go at this time.
          if (app.usualDestination case final u?
              when !app.shortcuts.values.any((s) => s != null && s.location == u.location))
            _QuickChip(
              icon: Icons.auto_awesome_rounded,
              label: u.name,
              highlighted: true,
              onTap: () => app.selectDestination(u),
            ),
          for (final s in Shortcut.values)
            _QuickChip(
              icon: shortcutIcon(s),
              label: app.shortcuts[s] == null ? '${s.label} +' : s.label,
              highlighted: app.shortcuts[s] != null,
              onTap: () => _onShortcut(s),
              onLongPress: () => _editShortcut(s),
            ),
          if (app.prefs.vehicle == VehicleProfile.electric)
            _QuickChip(icon: Icons.ev_station_rounded, label: 'Recharge', onTap: _openCharge)
          else if (app.prefs.vehicle.motorized)
            _QuickChip(icon: Icons.local_gas_station_rounded, label: 'Carburant', onTap: _openFuel),
          _QuickChip(
            icon: Icons.groups_rounded,
            label: widget.convoy.active ? 'Convoi (${widget.convoy.vehicleCount})' : 'Convoi',
            highlighted: widget.convoy.active,
            onTap: _openConvoy,
          ),
          for (final r in recents)
            _QuickChip(icon: Icons.history_rounded, label: r.name, onTap: () => app.selectDestination(r)),
        ],
      ),
    );
  }

  /// Convoy indicators: sharing pill (always visible while in a convoy),
  /// separation alert, and the organiser's destination to accept.
  List<Widget> _convoyOverlays({required bool compact}) {
    final c = widget.convoy;
    if (!c.active) return const [];
    final cs = Theme.of(context).colorScheme;
    final alert = c.lastAlert;
    final pending = app.mode == AppMode.navigating ? null : c.pendingDestination;
    final reconnecting = c.status != ConvoyStatus.connected;
    final pill = c.sharing ? PlumeColors.mint : cs.onSurfaceVariant;
    return [
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: Material(
          color: cs.surface,
          elevation: 0,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: _openConvoy,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), boxShadow: plumeShadow),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    reconnecting
                        ? Icons.sync_rounded
                        : (c.sharing ? Icons.share_location_rounded : Icons.location_disabled_rounded),
                    size: 18,
                    color: reconnecting ? const Color(0xFFB45309) : pill,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    reconnecting
                        ? 'Convoi : reconnexion…'
                        : '${c.displayCode} · ${c.vehicleCount} véhicule${c.vehicleCount > 1 ? 's' : ''} · '
                              '${c.autoPaused
                                  ? 'partage masqué'
                                  : c.sharing
                                  ? 'partage actif'
                                  : 'partage en pause'}',
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      if (alert != null) ...[
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: PlumeColors.coral,
            borderRadius: BorderRadius.circular(18),
            boxShadow: plumeShadow,
          ),
          padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
          child: Row(
            children: [
              const Icon(Icons.warning_rounded, color: Colors.white),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  alert.reason,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                tooltip: 'Fermer',
                onPressed: c.dismissAlert,
                icon: const Icon(Icons.close_rounded, color: Colors.white),
              ),
            ],
          ),
        ),
      ],
      if (pending != null && !compact) ...[
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(color: cs.surface, borderRadius: BorderRadius.circular(18), boxShadow: plumeShadow),
          padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
          child: Row(
            children: [
              const Icon(Icons.flag_rounded, color: PlumeColors.coral),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Destination du convoi : ${pending.name}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                onPressed: () => app.selectDestination(pending),
                child: const Text('Y aller'),
              ),
            ],
          ),
        ),
      ],
    ];
  }

  Widget _locationWarning() {
    final text = switch (app.access) {
      LocationAccess.serviceDisabled => 'La localisation est désactivée sur le téléphone.',
      LocationAccess.deniedForever => 'Localisation refusée. Activez-la dans les réglages Android.',
      _ => 'Plume a besoin de votre position pour vous guider.',
    };
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFFFF4E5),
        borderRadius: BorderRadius.circular(18),
        boxShadow: plumeShadow,
      ),
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      child: Row(
        children: [
          const Icon(Icons.location_off_rounded, color: Color(0xFFB45309)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: const TextStyle(fontSize: 14, color: Color(0xFF7C2D12))),
          ),
          TextButton(onPressed: app.requestLocation, child: const Text('Autoriser')),
        ],
      ),
    );
  }
}

class _QuickChip extends StatelessWidget {
  const _QuickChip({
    required this.icon,
    required this.label,
    required this.onTap,
    this.onLongPress,
    this.highlighted = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Container(
        decoration: BoxDecoration(color: cs.surface, borderRadius: BorderRadius.circular(20), boxShadow: plumeShadow),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onTap,
            onLongPress: onLongPress,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 18, color: highlighted ? cs.primary : cs.onSurfaceVariant),
                  const SizedBox(width: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 140),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Vous évitez souvent les péages. Les éviter par défaut ?" (asked once).
class _HabitCard extends StatelessWidget {
  const _HabitCard({required this.app, required this.suggestion});
  final AppController app;
  final HabitSuggestion suggestion;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.psychology_rounded, color: cs.primary),
                const SizedBox(width: 10),
                Expanded(child: Text(suggestion.question)),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(onPressed: () => app.answerSuggestion(suggestion, false), child: const Text('Non merci')),
                FilledButton(onPressed: () => app.answerSuggestion(suggestion, true), child: const Text('Oui')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
