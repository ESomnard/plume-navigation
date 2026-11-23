import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';
import '../core/geo.dart';
import '../models/lanes.dart';
import '../models/nav_route.dart';
import '../models/preferences.dart';
import '../navigation/favorite_paths.dart';

class RoutingException implements Exception {
  RoutingException(this.message, {this.network = false});
  final String message;

  /// True when the server could not be reached (no network, timeout).
  final bool network;
  @override
  String toString() => message;
}

/// Valhalla client. Builds requests from [RoutePreferences] and parses
/// turn-by-turn responses into [NavRoute]s.
class RoutingService {
  RoutingService({http.Client? client, this.baseUrl = AppConfig.valhallaUrl}) : _client = client ?? http.Client();

  final http.Client _client;
  final String baseUrl;

  /// Returns the main route followed by alternates (may be empty on error).
  Future<List<NavRoute>> route(
    List<GeoPoint> waypoints,
    RoutePreferences prefs, {
    RouteStyle style = RouteStyle.fastest,
    int alternates = 0,
    double? headingDeg,
    List<GeoPoint> avoid = const [],
    List<GeoPoint> vias = const [],
  }) async {
    final body = buildRequest(
      waypoints,
      prefs,
      style: style,
      alternates: alternates,
      headingDeg: headingDeg,
      avoid: avoid,
      vias: vias,
    );
    final http.Response res;
    try {
      res = await _client
          .post(
            Uri.parse('$baseUrl/route'),
            headers: {'Content-Type': 'application/json', 'User-Agent': AppConfig.userAgent},
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 20));
    } catch (e) {
      throw RoutingException('Serveur d\'itinéraire injoignable. Vérifiez la connexion.', network: true);
    }
    final json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    if (res.statusCode != 200) {
      throw RoutingException((json['error'] as String?) ?? 'Aucun itinéraire trouvé (${res.statusCode}).');
    }
    final routes = parseResponse(json, style);
    for (final r in routes) {
      r.vias = vias;
    }
    return routes;
  }

  static String costingFor(VehicleProfile v) => switch (v) {
    VehicleProfile.car || VehicleProfile.electric => 'auto',
    VehicleProfile.motorcycle => 'motorcycle',
    VehicleProfile.motorhome || VehicleProfile.van => 'truck',
    VehicleProfile.bicycle => 'bicycle',
    VehicleProfile.pedestrian => 'pedestrian',
  };

  static Map<String, dynamic> costingOptions(RoutePreferences p, RouteStyle style) {
    if (p.vehicle == VehicleProfile.bicycle) {
      return {
        'bicycle_type': 'Hybrid',
        // Calm: prefer cycle lanes and quiet streets, avoid climbs.
        'use_roads': style == RouteStyle.fastest ? 0.4 : 0.1,
        'use_hills': style == RouteStyle.fastest ? 0.5 : 0.2,
        'use_ferry': p.avoidFerries ? 0.0 : 0.5,
        'avoid_bad_surfaces': style == RouteStyle.fastest ? 0.25 : 0.5,
      };
    }
    if (p.vehicle == VehicleProfile.pedestrian) {
      return {
        if (p.wheelchair) ...{'type': 'wheelchair', 'step_penalty': 100000, 'max_grade': 6},
        'use_ferry': p.avoidFerries ? 0.0 : 0.5,
        'walkway_factor': style == RouteStyle.calm ? 0.7 : 1.0,
      };
    }
    final o = <String, dynamic>{
      'use_tolls': p.avoidTolls ? 0.0 : 0.5,
      'use_highways': p.avoidHighways ? 0.0 : 1.0,
      'use_ferry': p.avoidFerries ? 0.0 : 0.5,
    };
    if (p.stayOnMainRoads) {
      // Fewer shortcuts through residential and service streets.
      o['use_living_streets'] = 0.0;
      o['service_penalty'] = 40;
      o['use_tracks'] = 0.0;
    }
    if (style == RouteStyle.scenic) {
      // Leisure: no motorway, no toll, small roads welcome; turns are fine.
      o['use_highways'] = 0.0;
      o['use_tolls'] = 0.0;
      o['use_living_streets'] = 0.0;
      o['maneuver_penalty'] = 2;
      if (p.vehicle == VehicleProfile.motorcycle) o['use_trails'] = 0.2;
    }
    if (style == RouteStyle.calm) {
      // Calm route: each maneuver costs more, so the engine prefers fewer
      // turns, roundabouts and lane changes over a few saved minutes.
      o['maneuver_penalty'] = 45;
      o['gate_penalty'] = 600;
      o['use_living_streets'] = 0.0;
      o['service_penalty'] = 90;
      o['country_crossing_penalty'] = 600;
    }
    if (p.trailer && p.trailerAllowed) {
      // Towing: no faster than 90 km/h for the ETA (safe for any trailer),
      // and avoid tight residential streets and U-turns.
      o['top_speed'] = 90;
      o['use_living_streets'] = 0.0;
      o['maneuver_penalty'] = ((o['maneuver_penalty'] as num?) ?? 5) + 15;
      o['service_penalty'] = 90;
    }
    final size = p.size;
    if (size != null) {
      o.addAll({
        'height': size.height,
        'width': size.width,
        'length': size.length,
        'weight': size.weight,
        // Rough axle load: a two-axle vehicle carries ~60 % on one axle.
        'axle_load': double.parse((size.weight * 0.6).toStringAsFixed(1)),
      });
    }
    return o;
  }

  static Map<String, dynamic> buildRequest(
    List<GeoPoint> waypoints,
    RoutePreferences prefs, {
    RouteStyle style = RouteStyle.fastest,
    int alternates = 0,
    double? headingDeg,
    List<GeoPoint> avoid = const [],
    List<GeoPoint> vias = const [],
  }) {
    final costing = costingFor(prefs.vehicle);
    final locations = <Map<String, dynamic>>[];
    for (var i = 0; i < waypoints.length; i++) {
      final loc = <String, dynamic>{'lat': waypoints[i].lat, 'lon': waypoints[i].lon, 'type': 'break'};
      if (i == 0 && headingDeg != null) {
        // Avoid suggesting a U-turn right after a reroute.
        loc['heading'] = headingDeg.round();
        loc['heading_tolerance'] = 60;
      }
      locations.add(loc);
      // Usual path: "through" points pass by without a stop or a new leg.
      if (i == 0) {
        for (final v in vias) {
          locations.add({'lat': v.lat, 'lon': v.lon, 'type': 'through'});
        }
      }
    }
    return {
      'locations': locations,
      'costing': costing,
      'costing_options': {costing: costingOptions(prefs, style)},
      'directions_options': {'units': 'kilometers', 'language': AppConfig.language},
      if (alternates > 0 && waypoints.length == 2 && vias.isEmpty) 'alternates': alternates,
      // Points to stay away from (e.g. a road reported closed).
      if (avoid.isNotEmpty)
        'exclude_locations': [
          for (final p in avoid) {'lat': p.lat, 'lon': p.lon},
        ],
    };
  }

  static List<NavRoute> parseResponse(Map<String, dynamic> json, RouteStyle style) {
    final routes = <NavRoute>[];
    final main = json['trip'];
    if (main is Map<String, dynamic>) routes.add(parseTrip(main, style));
    final alts = json['alternates'];
    if (alts is List) {
      for (final a in alts) {
        final t = (a as Map<String, dynamic>)['trip'];
        if (t is Map<String, dynamic>) routes.add(parseTrip(t, style));
      }
    }
    return routes;
  }

  static NavRoute parseTrip(Map<String, dynamic> trip, RouteStyle style) {
    final shape = <GeoPoint>[];
    final maneuvers = <Maneuver>[];
    final legEnds = <int>[];
    final legs = (trip['legs'] as List).cast<Map<String, dynamic>>();
    for (var li = 0; li < legs.length; li++) {
      final leg = legs[li];
      final offset = shape.length;
      shape.addAll(decodePolyline(leg['shape'] as String));
      final ms = (leg['maneuvers'] as List).cast<Map<String, dynamic>>();
      for (final m in ms) {
        final man = Maneuver(
          type: (m['type'] as num).toInt(),
          instruction: (m['instruction'] as String?) ?? '',
          verbalAlert: m['verbal_transition_alert_instruction'] as String?,
          verbalPre: m['verbal_pre_transition_instruction'] as String?,
          verbalPost: m['verbal_post_transition_instruction'] as String?,
          beginShapeIndex: (m['begin_shape_index'] as num).toInt(),
          endShapeIndex: (m['end_shape_index'] as num).toInt(),
          lengthM: ((m['length'] as num?) ?? 0).toDouble() * 1000,
          timeS: ((m['time'] as num?) ?? 0).toDouble(),
          streetNames: ((m['street_names'] as List?) ?? const []).cast<String>(),
          roundaboutExit: (m['roundabout_exit_count'] as num?)?.toInt(),
          exitNumber: _signText(m['sign'], const ['exit_number_elements', 'exit_branch_elements'], 1),
          exitToward: _signText(m['sign'], const ['exit_toward_elements', 'exit_name_elements'], 2),
        ).shifted(offset);
        // Intermediate "arrive" maneuvers of a multi-leg trip are kept so the
        // driver hears "you reached stop X".
        maneuvers.add(man);
      }
      legEnds.add(shape.length - 1);
    }
    final summary = (trip['summary'] as Map<String, dynamic>?) ?? const {};
    return NavRoute(
      shape: shape,
      maneuvers: maneuvers,
      lengthM: ((summary['length'] as num?) ?? 0).toDouble() * 1000,
      durationS: ((summary['time'] as num?) ?? 0).toDouble(),
      style: style,
      hasToll: summary['has_toll'] == true,
      hasHighway: summary['has_highway'] == true,
      hasFerry: summary['has_ferry'] == true,
      legEndShapeIndices: legEnds,
    );
  }

  /// First [max] texts of the given sign element lists, joined.
  static String? _signText(Object? sign, List<String> keys, int max) {
    if (sign is! Map) return null;
    final out = <String>[];
    for (final k in keys) {
      for (final e in (sign[k] as List?) ?? const []) {
        final t = (e as Map)['text'];
        if (t is String && t.isNotEmpty && !out.contains(t)) out.add(t);
      }
    }
    return out.isEmpty ? null : out.take(max).join(' · ');
  }

  /// Lane guidance for a route. Valhalla only reports lanes in its OSRM
  /// format, so the same request is sent again in that format and lanes
  /// are matched back onto [route] by position.
  Future<RouteLanes> lanes(List<GeoPoint> waypoints, RoutePreferences prefs, NavRoute route) async {
    // Same request as the one that produced [route] (alternates included,
    // so a chosen alternative can be found again by its length).
    final body = buildRequest(waypoints, prefs, style: route.style, alternates: 2, vias: route.vias)
      ..['format'] = 'osrm';
    final res = await _client
        .post(
          Uri.parse('$baseUrl/route'),
          headers: {'Content-Type': 'application/json', 'User-Agent': AppConfig.userAgent},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) throw RoutingException('Voies indisponibles (${res.statusCode}).');
    final sets = parseOsrmLanes(
      jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>,
      targetLengthM: route.lengthM,
    );
    return matchLanes(sets, route.shape);
  }

  static List<LaneSet> parseOsrmLanes(Map<String, dynamic> json, {double? targetLengthM}) {
    final out = <LaneSet>[];
    final routes = ((json['routes'] as List?) ?? const []).cast<Map>();
    if (routes.isEmpty) return out;
    var chosen = routes.first;
    if (targetLengthM != null) {
      double gap(Map r) => (((r['distance'] as num?) ?? 0).toDouble() - targetLengthM).abs();
      for (final r in routes) {
        if (gap(r) < gap(chosen)) chosen = r;
      }
    }
    for (final leg in (chosen['legs'] as List? ?? const [])) {
      for (final step in ((leg as Map)['steps'] as List? ?? const [])) {
        for (final it in ((step as Map)['intersections'] as List? ?? const [])) {
          final lanes = (it as Map)['lanes'];
          final loc = it['location'];
          if (lanes is! List || lanes.isEmpty || loc is! List || loc.length < 2) continue;
          out.add(
            LaneSet(
              location: GeoPoint((loc[1] as num).toDouble(), (loc[0] as num).toDouble()),
              lanes: [
                for (final l in lanes.cast<Map>())
                  Lane(
                    indications: ((l['indications'] as List?) ?? const []).cast<String>(),
                    valid: l['valid'] == true,
                    preferred: l['active'] == true,
                    validIndication: l['valid_indication'] as String?,
                  ),
              ],
            ),
          );
        }
      }
    }
    return out;
  }

  /// Places lane sets on [shape] (distance along route); drops those more
  /// than 25 m away from it (the OSRM route took another path there).
  static RouteLanes matchLanes(List<LaneSet> sets, List<GeoPoint> shape) {
    if (shape.length < 2) return RouteLanes(const []);
    final cum = cumulativeDistances(shape);
    final out = <LaneSet>[];
    var from = 0;
    for (final s in sets) {
      var best = double.infinity, bestAlong = 0.0, bestIdx = from;
      // Lane sets come in route order: search forward from the last match.
      for (var i = from; i < shape.length - 1; i++) {
        final pr = projectOnSegment(s.location, shape[i], shape[i + 1]);
        if (pr.distanceM < best) {
          best = pr.distanceM;
          bestAlong = cum[i] + pr.t * (cum[i + 1] - cum[i]);
          bestIdx = i;
        }
        if (best < 3 && i > bestIdx + 50) break;
      }
      if (best <= 25) {
        out.add(s.at(bestAlong));
        from = bestIdx;
      }
    }
    return RouteLanes(out);
  }

  /// Driving times (s) from each source to each target, null when no
  /// route exists (Valhalla `sources_to_targets`).
  Future<List<List<double?>>> matrix(List<GeoPoint> sources, List<GeoPoint> targets, RoutePreferences prefs) async {
    final costing = costingFor(prefs.vehicle);
    final body = {
      'sources': [
        for (final p in sources) {'lat': p.lat, 'lon': p.lon},
      ],
      'targets': [
        for (final p in targets) {'lat': p.lat, 'lon': p.lon},
      ],
      'costing': costing,
      'costing_options': {costing: costingOptions(prefs, RouteStyle.fastest)},
    };
    final http.Response res;
    try {
      res = await _client
          .post(
            Uri.parse('$baseUrl/sources_to_targets'),
            headers: {'Content-Type': 'application/json', 'User-Agent': AppConfig.userAgent},
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 25));
    } catch (_) {
      throw RoutingException('Serveur d\'itinéraire injoignable.', network: true);
    }
    if (res.statusCode != 200) throw RoutingException('Calcul des temps impossible (${res.statusCode}).');
    return parseMatrix(jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>);
  }

  static List<List<double?>> parseMatrix(Map<String, dynamic> json) => [
    for (final row in (json['sources_to_targets'] as List? ?? const []).cast<List>())
      [for (final c in row.cast<Map>()) (c['time'] as num?)?.toDouble()],
  ];

  /// Speed limits along [shape] via Valhalla `trace_attributes`.
  /// Returns consecutive edges as `(lengthM, kph)`; kph is null if unknown.
  Future<List<(double, int?)>> speedLimitEdges(List<GeoPoint> shape, VehicleProfile vehicle) async {
    final body = {
      'encoded_polyline': encodePolyline(shape),
      'costing': costingFor(vehicle),
      'shape_match': 'map_snap',
      'filters': {
        'attributes': ['edge.length', 'edge.speed_limit'],
        'action': 'include',
      },
    };
    final res = await _client
        .post(
          Uri.parse('$baseUrl/trace_attributes'),
          headers: {'Content-Type': 'application/json', 'User-Agent': AppConfig.userAgent},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) {
      throw RoutingException('Limites de vitesse indisponibles (${res.statusCode}).');
    }
    return parseSpeedLimitEdges(jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>);
  }

  static List<(double, int?)> parseSpeedLimitEdges(Map<String, dynamic> json) {
    final edges = (json['edges'] as List?) ?? const [];
    return [
      for (final e in edges.cast<Map<String, dynamic>>())
        (
          ((e['length'] as num?) ?? 0).toDouble() * 1000,
          switch (e['speed_limit']) {
            // 0 = unknown; very high values mean "no limit" in Valhalla.
            final num v when v > 0 && v < 200 => v.round(),
            _ => null,
          },
        ),
    ];
  }

  /// Fetches fastest (+ alternates) and calm routes in parallel, removes
  /// near-duplicates and labels them for comparison.
  /// With [stops], routes go through them in order (Valhalla gives no
  /// alternates then, so only fast and calm are compared).
  Future<List<NavRoute>> compareRoutes(
    GeoPoint from,
    GeoPoint to,
    RoutePreferences prefs, {
    List<GeoPoint> stops = const [],
    double? headingDeg,
    List<GeoPoint>? usualPath,
  }) async {
    final points = [from, ...stops, to];
    // My usual way (learnt from trips): only for a direct trip.
    final usual = usualPath != null && stops.isEmpty ? FavoritePaths.viasOf(usualPath) : const <GeoPoint>[];
    final results = await Future.wait([
      route(points, prefs, style: RouteStyle.fastest, alternates: 2, headingDeg: headingDeg),
      route(points, prefs, style: RouteStyle.calm, headingDeg: headingDeg).catchError((_) => <NavRoute>[]),
      prefs.wantsScenic
          ? route(points, prefs, style: RouteStyle.scenic, headingDeg: headingDeg).catchError((_) => <NavRoute>[])
          : Future.value(<NavRoute>[]),
      usual.isEmpty
          ? Future.value(<NavRoute>[])
          : route(points, prefs, headingDeg: headingDeg, vias: usual).catchError((_) => <NavRoute>[]),
    ]);
    final fast = results[0];
    final calm = results[1];
    final scenic = results[2];
    final out = <NavRoute>[];
    if (fast.isNotEmpty) out.add(fast.first..label = 'Rapide');
    if (calm.isNotEmpty && !_isDuplicate(calm.first, out)) {
      out.add(calm.first..label = 'Calme');
    }
    for (final alt in fast.skip(1)) {
      if (out.length >= 3) break;
      if (!_isDuplicate(alt, out)) out.add(alt..label = 'Alternative');
    }
    // A calm route that equals the fastest one is still worth knowing.
    if (out.isNotEmpty && out.length == 1 && calm.isNotEmpty) out.first.label = 'Rapide et calme';
    // The leisure route is an extra choice, not one of the top three.
    if (scenic.isNotEmpty && !_isDuplicate(scenic.first, out)) out.add(scenic.first..label = 'Balade');
    return withPreferred(out, results[3].firstOrNull, usualPath);
  }

  /// Puts my usual path first, labelled "Préféré". When a proposed route
  /// already follows it, that route is the one marked (no duplicate).
  static List<NavRoute> withPreferred(List<NavRoute> routes, NavRoute? usual, List<GeoPoint>? usualPath) {
    if (usualPath == null) return routes;
    bool follows(NavRoute r) =>
        FavoritePaths.overlap(FavoritePaths.thin(r.shape), usualPath) >= FavoritePaths.sameShare;
    final i = routes.indexWhere(follows);
    if (i >= 0) {
      final r = routes[i]..label = 'Préféré';
      return [r, ...routes.where((x) => !identical(x, r))];
    }
    // The router may have cut a corner around a through point: only keep
    // the forced route if it really is my usual way.
    if (usual == null || !follows(usual)) return routes;
    return [usual..label = 'Préféré', ...routes];
  }

  /// Best order for the stops between [from] and [to] (Valhalla
  /// optimized_route, start and end fixed). Returns stop indices in the
  /// order to visit them.
  Future<List<int>> optimizeStops(GeoPoint from, List<GeoPoint> stops, GeoPoint to, RoutePreferences prefs) async {
    if (stops.length < 2) return [for (var i = 0; i < stops.length; i++) i];
    final costing = costingFor(prefs.vehicle);
    final body = {
      'locations': [
        for (final p in [from, ...stops, to]) {'lat': p.lat, 'lon': p.lon},
      ],
      'costing': costing,
      'costing_options': {costing: costingOptions(prefs, RouteStyle.fastest)},
    };
    final http.Response res;
    try {
      res = await _client
          .post(
            Uri.parse('$baseUrl/optimized_route'),
            headers: {'Content-Type': 'application/json', 'User-Agent': AppConfig.userAgent},
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      throw RoutingException('Serveur d\'itinéraire injoignable.', network: true);
    }
    if (res.statusCode != 200) throw RoutingException('Optimisation impossible (${res.statusCode}).');
    return parseOptimizedOrder(jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>, stops.length);
  }

  /// Stop indices (0-based, excluding start/end) from an optimized trip.
  static List<int> parseOptimizedOrder(Map<String, dynamic> json, int stopCount) {
    final locs = ((json['trip'] as Map?)?['locations'] as List?) ?? const [];
    final order = [
      for (final l in locs)
        if ((l as Map)['original_index'] case final num i when i >= 1 && i <= stopCount) i.toInt() - 1,
    ];
    return order.length == stopCount ? order : [for (var i = 0; i < stopCount; i++) i];
  }

  static bool _isDuplicate(NavRoute r, List<NavRoute> existing) => existing.any(
    (e) =>
        (e.lengthM - r.lengthM).abs() < e.lengthM * 0.01 && (e.durationS - r.durationS).abs() < e.durationS * 0.02 + 10,
  );
}
