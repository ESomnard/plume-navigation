import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart' show AppLifecycleState, Brightness, WidgetsBinding, WidgetsBindingObserver;
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/geo.dart';
import '../models/nav_route.dart';
import '../models/place.dart';
import '../models/preferences.dart';
import '../models/lanes.dart';
import '../models/speed_limits.dart';
import '../navigation/break_advisor.dart';
import '../navigation/danger_zones.dart';
import '../navigation/eta_estimator.dart';
import '../navigation/favorite_paths.dart';
import '../navigation/habits.dart';
import '../navigation/live_alternatives.dart';
import '../navigation/navigation_engine.dart';
import '../navigation/speed_alert.dart';
import '../navigation/route_simulator.dart';
import '../navigation/traffic.dart';
import '../models/traffic.dart';
import '../services/charge_service.dart';
import '../services/danger_zone_service.dart';
import '../services/error_log.dart';
import '../services/fuel_service.dart';
import '../services/geocoding_service.dart';
import '../services/offline_map_service.dart';
import '../config.dart';
import '../services/location_service.dart';
import '../services/routing_service.dart';
import '../services/settings_store.dart';
import '../services/traffic_speed_service.dart';
import '../services/trip_log.dart';
import '../core/format.dart';
import '../services/voice_service.dart';

enum AppMode { browse, preview, navigating }

/// One-tap shortcuts shown on the home screen.
enum Shortcut {
  home('home', 'Maison'),
  work('work', 'Travail');

  const Shortcut(this.key, this.label);
  final String key;
  final String label;
}

/// Single source of truth for the UI. Deliberately simple (ChangeNotifier)
/// while the app is small; can move to Riverpod/Bloc if it grows.
class AppController extends ChangeNotifier with WidgetsBindingObserver {
  AppController({
    RoutingService? routing,
    GeocodingService? geocoding,
    LocationService? location,
    SettingsStore? store,
    VoiceService? voice,
    TripLog? log,
    FuelService? fuel,
    ChargeService? charge,
    TrafficSpeedService? trafficSpeeds,
  }) : log = log ?? TripLog(),
       trafficSpeeds = trafficSpeeds ?? TrafficSpeedService(),
       charge = charge ?? ChargeService(),
       fuel = fuel ?? FuelService(),
       routing = routing ?? RoutingService(),
       geocoding = geocoding ?? GeocodingService(),
       location = location ?? LocationService(),
       store = store ?? SettingsStore(),
       voice = voice ?? VoiceService();

  final RoutingService routing;
  final GeocodingService geocoding;
  final LocationService location;
  final SettingsStore store;
  final VoiceService voice;
  final TripLog log;
  final FuelService fuel;
  final ChargeService charge;

  /// Live sensor speeds (Bison Futé), refreshed at most every
  /// [trafficEvery]; kept a while when the network drops.
  final TrafficSpeedService trafficSpeeds;
  static const trafficEvery = Duration(minutes: 5);
  List<TrafficSensor> _sensors = const [];
  DateTime? _sensorsAt;
  Future<List<TrafficSensor>>? _sensorsLoading;

  /// My usual slowdowns, learnt on this phone from guided trips.
  TrafficMemory trafficMemory = TrafficMemory();
  TrafficRecorder? _trafficRecorder;

  /// Changes when the active route's traffic does (map redraw).
  int trafficVersion = 0;

  /// Slowdowns already announced on the active route (by start).
  final Set<int> _announcedSlowdowns = {};

  Future<List<TrafficSensor>> _liveSensors() async {
    if (!prefs.vehicle.motorized) return const [];
    final at = _sensorsAt;
    if (at != null && DateTime.now().difference(at) < trafficEvery) return _sensors;
    final pending = _sensorsLoading ??= trafficSpeeds.fetch();
    try {
      _sensors = await pending.timeout(const Duration(seconds: 8));
      _sensorsAt = DateTime.now();
    } catch (e) {
      // Old readings are still better than nothing for a short while.
      if (at == null || DateTime.now().difference(at) > const Duration(minutes: 30)) _sensors = const [];
    } finally {
      _sensorsLoading = null;
    }
    return _sensors;
  }

  /// Sets the expected traffic on [rs], from the current position on the
  /// route when [fromAlongM] is given.
  void _annotateTraffic(Iterable<NavRoute> rs, {double fromAlongM = 0}) {
    final now = DateTime.now();
    for (final r in rs) {
      r.traffic = TrafficModel.forRoute(
        r,
        sensors: _sensors,
        memory: prefs.learnHabits ? trafficMemory : null,
        departure: now,
        fromAlongM: fromAlongM,
      );
    }
  }

  /// A jam on the fastest route: ask for a way around it, offered as
  /// "Sans bouchon" when it really saves time.
  Future<NavRoute?> _jamDetour(List<GeoPoint> points, NavRoute best, {double? headingDeg}) async {
    final jams = best.traffic.jamPoints(best.shape, cumulativeDistances(best.shape));
    if (jams.isEmpty) return null;
    try {
      final res = await routing.route(
        points,
        prefs,
        style: best.style,
        headingDeg: headingDeg,
        avoid: [...avoidPoints, ...jams],
      );
      if (res.isEmpty) return null;
      final d = res.first;
      _annotateTraffic([d]);
      return d.durationWithTrafficS + 120 < best.durationWithTrafficS ? d : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveTrafficMemory() => store.saveString('traffic_memory', jsonEncode(trafficMemory.toJson()));

  /// Official danger zones (fixed control points), bundled and updated
  /// from data.gouv.fr when the Ministry publishes a new list.
  final dangerService = DangerZoneService();
  List<DangerPoint> dangerPoints = const [];

  /// Date of the official list in use ("2025-12-30").
  String dangerDate = '';
  final _danger = DangerZoneTracker();

  /// The danger zone I am driving in, with what is left of it.
  ({DangerZone zone, double leftM})? get dangerZoneNow {
    final p = progress;
    if (p == null || p.arrived || !prefs.dangerZones || !prefs.vehicle.motorized) return null;
    return _danger.current(p.distanceAlongM);
  }

  Future<void> _loadDangerZones() async {
    try {
      final saved = await store.loadString('danger_zones');
      final raw = saved ?? await rootBundle.loadString('assets/danger_zones.json');
      final d = DangerZoneService.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      dangerPoints = d.points;
      dangerDate = d.date;
    } catch (e) {
      log.add('Zones de danger indisponibles ($e)');
    }
    unawaited(_updateDangerZones());
  }

  /// Once a week: is there a newer official list? Only the public dataset
  /// page is requested (no position, no identifier).
  Future<void> _updateDangerZones({bool force = false}) async {
    final last = DateTime.tryParse(await store.loadString('danger_zones_checked') ?? '');
    if (!force && last != null && DateTime.now().difference(last) < const Duration(days: 7)) return;
    try {
      final release = await dangerService.latestRelease();
      await store.saveString('danger_zones_checked', DateTime.now().toIso8601String());
      if (release == null || release.$2.compareTo(dangerDate) <= 0) return;
      final pts = await dangerService.download(release.$1);
      dangerPoints = pts;
      dangerDate = release.$2;
      await store.saveString('danger_zones', jsonEncode(DangerZoneService.toJson(pts, date: release.$2)));
      log.add('Zones de danger mises à jour (liste du ${release.$2})');
      notifyListeners();
    } catch (_) {
      // Silent: the bundled list keeps working.
    }
  }

  /// "liste de décembre 2025" for the settings.
  String get dangerZoneDateLabel {
    final d = DateTime.tryParse(dangerDate);
    if (d == null) return '';
    const months = [
      'janvier',
      'février',
      'mars',
      'avril',
      'mai',
      'juin',
      'juillet',
      'août',
      'septembre',
      'octobre',
      'novembre',
      'décembre',
    ];
    return 'liste de ${months[d.month - 1]} ${d.year}';
  }

  /// "Vérifier maintenant" in the settings.
  Future<void> checkDangerZones() => _updateDangerZones(force: true);
  final communityFuel = CommunityFuelService();

  /// Plume server (convoy, reports, drivers' fuel prices); set by the
  /// convoy controller from the settings. Empty: not configured.
  String plumeServer = '';

  /// Habits learnt on this phone (usual trips, departure times, choices).
  Habits habits = Habits();
  DateTime? _tripStartedAt;

  /// Paths I actually drive, learnt on this phone: one driven at least
  /// [FavoritePaths.minUses] times is offered as "Préféré".
  FavoritePaths favoritePaths = FavoritePaths();

  /// Other ways to the destination found while driving (thick grey lines
  /// with their time difference). [alternativesVersion] changes when the
  /// list does, so the map redraws them.
  List<LiveAlternative> liveAlternatives = const [];
  int alternativesVersion = 0;

  void _setAlternatives(List<LiveAlternative> a) {
    if (a.isEmpty && liveAlternatives.isEmpty) return;
    liveAlternatives = a;
    alternativesVersion++;
  }

  /// Takes an alternative shown on the map.
  void takeAlternative(LiveAlternative a) {
    if (mode != AppMode.navigating || !liveAlternatives.contains(a)) return;
    final r = a.route..label = activeRoute?.label ?? '';
    log.add('Autre itinéraire choisi sur la carte (${a.label})');
    routes = [r];
    selectedRoute = 0;
    routesVersion++;
    _setAlternatives(const []);
    _engine = NavigationEngine(r, verbosity: prefs.voice);
    _onNewActiveRoute(r);
    _eta?.resetForNewRoute();
    _resetSpeedLimits(r);
    followUser = true;
    // Look for other ways again soon, from the new route.
    _lastRefreshAt = DateTime.now().subtract(refreshEvery - const Duration(seconds: 20));
    notifyListeners();
  }

  /// Times I left a usual-path route during this trip.
  int _offUsualPath = 0;

  /// Positions driven during the current (real) trip.
  final List<GeoPoint> _drivenTrace = [];

  /// Extras asked in plain words ("avec une pause"), offered in the
  /// route preview. style: the route style to pick first.
  ({bool fuel, bool charge, bool pause, RouteStyle? style}) tripWishes = (
    fuel: false,
    charge: false,
    pause: false,
    style: null,
  );

  /// Address received from another app, to search (opened by the UI).
  String? pendingSearch;

  /// My position for searches sent to third-party servers: rounded to
  /// ~100 m unless the user turned that off. Routing keeps the exact one.
  GeoPoint? get approxPosition {
    final p = myPosition;
    if (p == null) return null;
    return prefs.roundPosition ? roundPoint(p) : p;
  }

  /// An address shared by another app: the UI opens the search with it.
  void openSharedAddress(String address) {
    pendingSearch = address;
    notifyListeners();
  }

  /// A position shared by another app (geo: link, map link).
  Future<void> openSharedPlace(Place place) async {
    log.add('Position reçue d\'une autre application');
    if (mode == AppMode.navigating) {
      await addStopNow(place);
    } else {
      await selectDestination(place);
    }
  }

  /// Where I usually go now (shown as a chip on the home screen).
  Place? get usualDestination {
    if (!prefs.learnHabits || mode != AppMode.browse) return null;
    final u = habits.usualDestination(DateTime.now(), me: myPosition);
    if (u == null) return null;
    // Already a shortcut chip: name it like the shortcut.
    for (final s in Shortcut.values) {
      final p = shortcuts[s];
      if (p != null && distanceM(p.location, u.location) < Habits.samePlaceM) {
        return Place(name: s.label, location: p.location, subtitle: p.subtitle);
      }
    }
    return u;
  }

  /// "En partant vers 7 h 40, ce trajet prend 10 min de moins."
  String? get departureAdvice {
    final d = destination;
    if (!prefs.learnHabits || d == null || mode != AppMode.preview) return null;
    return habits.departureAdvice(d.location, DateTime.now());
  }

  /// Setting suggested from my repeated choices (asked once).
  HabitSuggestion? get habitSuggestion => !prefs.learnHabits || mode != AppMode.browse
      ? null
      : habits.suggestion(avoidTolls: prefs.avoidTolls, avoidHighways: prefs.avoidHighways);

  Future<void> answerSuggestion(HabitSuggestion s, bool accept) async {
    habits.dismissed.add(s);
    if (accept) {
      await updatePrefs(switch (s) {
        HabitSuggestion.avoidTolls => prefs.copyWith(avoidTolls: true),
        HabitSuggestion.avoidHighways => prefs.copyWith(avoidHighways: true),
      });
    }
    notifyListeners();
    await _saveHabits();
  }

  Future<void> _saveHabits() => store.saveString('habits', jsonEncode(habits.toJson()));

  Future<void> forgetHabits() async {
    habits = Habits();
    favoritePaths = FavoritePaths();
    trafficMemory = TrafficMemory();
    notifyListeners();
    await _saveHabits();
    await _saveFavoritePaths();
    await _saveTrafficMemory();
  }

  Future<void> _saveFavoritePaths() => store.saveString('favorite_paths', jsonEncode(favoritePaths.toJson()));

  /// Learns the path just driven (arrived, or stopped close to the end).
  void _recordDrivenPath() {
    final trace = List<GeoPoint>.of(_drivenTrace);
    _drivenTrace.clear();
    if (!prefs.learnHabits || simulating || trace.length < 3) return;
    final dest = destination;
    if (dest == null || distanceM(trace.last, dest.location) > FavoritePaths.endM) return;
    if (favoritePaths.record([...trace, dest.location])) unawaited(_saveFavoritePaths());
  }

  /// Usual-path points not yet driven past, to keep following my path
  /// after a reroute or a refresh.
  List<GeoPoint> _viasAhead() {
    final r = activeRoute, p = progress;
    // Left my usual path twice this trip: I am going another way on
    // purpose, stop pulling me back to it.
    if (_offUsualPath >= 2) return const [];
    if (r == null || r.vias.isEmpty || r.shape.length < 2) return const [];
    final done = p?.distanceAlongM ?? 0;
    final here = lastFix?.point;
    return [
      for (final v in r.vias)
        if (locateOnRoute(v, r.shape, _routeCum).alongM > done + 50 && (here == null || distanceM(here, v) > 150)) v,
    ];
  }

  /// Electric vehicle: distances along the active route where a charge is
  /// needed with my range (empty if the battery is enough).
  List<double> get chargeNeeds {
    final r = activeRoute;
    if (r == null || prefs.vehicle != VehicleProfile.electric) return const [];
    final done = progress?.distanceAlongM ?? 0;
    return [for (final d in ChargeService.chargeNeeds(r.lengthM - done, rangeKm: prefs.evRangeKm.toDouble())) d + done];
  }

  final offlineMaps = OfflineMapService();

  /// Fuel shown first in the fuel screen (remembered on device).
  FuelType fuelType = FuelType.gazole;

  Future<void> setFuelType(FuelType f) async {
    fuelType = f;
    notifyListeners();
    await store.saveString('fuel_type', f.name);
  }

  /// Adds a stop while driving (e.g. a fuel station): it becomes the next
  /// stop and the route is recomputed through it right away.
  Future<void> addStopNow(Place place) async {
    if (mode != AppMode.navigating) return addStop(place);
    if (stops.length >= maxStops) return;
    stops = [place, ...stops];
    log.add('Étape ajoutée en route : ${place.name}');
    _lastRerouteAt = DateTime.fromMillisecondsSinceEpoch(0);
    await _reroute();
  }

  /// "à 12,3 km" — where on the route an event happened (no coordinates).
  String get _at => 'à ${formatDistance(progress?.distanceAlongM ?? 0)}';

  RoutePreferences prefs = const RoutePreferences();
  final Map<Shortcut, Place?> shortcuts = {for (final s in Shortcut.values) s: null};
  List<Place> recents = const [];
  LocationAccess? access;
  Fix? lastFix;

  AppMode mode = AppMode.browse;
  Place? destination;

  /// Intermediate stops, in driving order. Stops already reached during
  /// navigation are removed from this list.
  List<Place> stops = const [];

  /// Valhalla accepts 20 points: start + 15 stops + destination leaves room.
  static const maxStops = 15;
  int _stopsReachedOnRoute = 0;
  List<double> _routeCum = const [];

  /// Cumulative distances of the active route (for convoy gaps).
  List<double> get routeCum => _routeCum;
  List<NavRoute> routes = const [];
  int selectedRoute = 0;
  bool loadingRoutes = false;
  String? error;

  /// Waypoints that produced [routes] (origin, stops, destination), so
  /// extra data (lanes) can be requested for the same route.
  List<GeoPoint> _routeWaypoints = const [];

  /// Lane guidance of the active route (loaded in the background).
  RouteLanes? _lanes;

  /// Lanes to show for the next maneuver, when some lanes are wrong.
  LaneSet? get nextLanes {
    final l = _lanes, p = progress;
    if (l == null || p == null || p.arrived || p.distanceToManeuverM > 800) return null;
    return l.forManeuver(p.distanceAlongM + p.distanceToManeuverM, currentAlongM: p.distanceAlongM);
  }

  /// Bumped whenever the drawn routes must be refreshed on the map.
  int routesVersion = 0;

  // Navigation state
  NavigationEngine? _engine;
  NavProgress? progress;
  bool rerouting = false;
  bool simulating = false;
  bool gpsLost = false;

  /// A reroute failed for lack of network: the old route is kept.
  bool offline = false;
  bool followUser = true;
  bool get muted => voice.muted;

  /// Speed limits of the active route, fetched in chunks ahead of the car.
  SpeedLimits? _limits;
  List<double> _limitsCum = const [];
  int _limitsGeneration = 0;
  bool _limitsLoading = false;
  int _limitsFailures = 0;
  static const _limitsChunkM = 50000.0;
  static const _limitsPrefetchM = 10000.0;

  /// Legal speed limit at the current position (km/h), if known.
  int? get speedLimitKph {
    final l = _limits, p = progress;
    if (l == null || p == null || p.arrived) return null;
    return l.at(p.distanceAlongM);
  }

  /// Current speed in km/h (from GPS or the simulator).
  double get speedKph => (lastFix?.speedMps ?? 0) * 3.6;

  StreamSubscription<Fix>? _browseSub;
  StreamSubscription<Fix>? _navSub;
  Timer? _deadReckoningTimer;
  DateTime _lastNavFixAt = DateTime.now();
  DateTime _lastRerouteAt = DateTime.fromMillisecondsSinceEpoch(0);
  double _lastSpeed = 0;
  bool _ignoringFixes = false;

  SpeedAlert _speedAlert = SpeedAlert();
  BreakAdvisor _breaks = BreakAdvisor();

  /// Two hours of driving without a real break.
  bool get breakDue => mode == AppMode.navigating && _breaks.breakDue;
  DateTime _lastSpeedCheck = DateTime.fromMillisecondsSinceEpoch(0);

  /// Live arrival estimate, adapted to how the trip is actually going.
  EtaEstimator? _eta;
  DateTime _lastEtaAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Estimated arrival time (updated every second while navigating).
  DateTime? get eta => _eta?.arrival;

  /// How much later (positive) or earlier than estimated at departure.
  Duration get etaDrift => _eta?.drift ?? Duration.zero;

  NavRoute? get activeRoute => routes.isEmpty ? null : routes[selectedRoute.clamp(0, routes.length - 1)];
  Maneuver? get nextManeuver {
    final r = activeRoute, p = progress;
    if (r == null || p == null || r.maneuvers.isEmpty) return null;
    return r.maneuvers[p.nextManeuverIndex.clamp(0, r.maneuvers.length - 1)];
  }

  GeoPoint? get myPosition => lastFix?.point;

  /// My position while browsing, for the map marker only.
  final ValueNotifier<GeoPoint?> browsePosition = ValueNotifier(null);

  Future<void> init() async {
    WidgetsBinding.instance.addObserver(this);
    prefs = await store.loadPreferences();
    for (final s in Shortcut.values) {
      shortcuts[s] = await store.loadFavorite(s.key);
    }
    recents = await store.loadRecents();
    await log.load();
    try {
      final h = await store.loadString('habits');
      if (h != null) habits = Habits.fromJson(jsonDecode(h) as Map<String, dynamic>);
    } catch (_) {}
    try {
      final t = await store.loadString('traffic_memory');
      if (t != null) trafficMemory = TrafficMemory.fromJson(jsonDecode(t) as Map<String, dynamic>);
    } catch (_) {}
    try {
      final f = await store.loadString('favorite_paths');
      if (f != null) favoritePaths = FavoritePaths.fromJson(jsonDecode(f) as Map<String, dynamic>);
    } catch (_) {}
    unawaited(_loadDangerZones());
    final savedFuel = await store.loadString('fuel_type');
    fuelType = FuelType.values.firstWhere((f) => f.name == savedFuel, orElse: () => FuelType.gazole);
    notifyListeners();
    await requestLocation();
  }

  Future<void> requestLocation() async {
    access = await location.ensurePermission();
    notifyListeners();
    if (access != LocationAccess.granted) return;
    final fix = await location.current();
    if (fix != null) {
      lastFix = fix;
      notifyListeners();
    }
    _startBrowseTracking();
  }

  void _startBrowseTracking() {
    _browseSub?.cancel();
    _browseSub = location.watch().listen((f) {
      lastFix = f;
      // No notifyListeners (no rebuild every second): only the map's
      // position marker listens to this.
      browsePosition.value = f.point;
    }, onError: (_) {});
  }

  // ---------------------------------------------------------------- routes

  Future<void> selectDestination(Place place) async {
    destination = place;
    stops = const [];
    mode = AppMode.preview;
    routes = const [];
    selectedRoute = 0;
    error = null;
    routesVersion++;
    notifyListeners();
    unawaited(
      store.addRecent(place).then((_) async {
        recents = await store.loadRecents();
        notifyListeners();
      }),
    );
    await computeRoutes();
  }

  Future<void> computeRoutes() async {
    final dest = destination;
    final from = lastFix?.point;
    if (dest == null) return;
    if (from == null) {
      error = access == LocationAccess.granted
          ? 'Position GPS pas encore disponible. Réessayez dans un instant.'
          : 'Autorisez la localisation pour calculer un itinéraire.';
      notifyListeners();
      return;
    }
    loadingRoutes = true;
    error = null;
    notifyListeners();
    try {
      final stopPoints = [for (final s in stops) s.location];
      // Already driving: start in my direction of travel (not on the other
      // carriageway, which would add a U-turn).
      final fix = lastFix;
      final heading = fix != null && fix.speedMps > 3 ? fix.headingDeg : null;
      final usual = prefs.learnHabits ? favoritePaths.preferredFor(from, dest.location) : null;
      final found = await Future.wait([
        routing.compareRoutes(
          from,
          dest.location,
          prefs,
          stops: stopPoints,
          headingDeg: heading,
          usualPath: usual?.trace,
        ),
        _liveSensors(),
      ]);
      final rs = found[0] as List<NavRoute>;
      _annotateTraffic(rs);
      TrafficModel.rankFastest(rs);
      final fastest = rs.where((r) => r.label == 'Rapide').firstOrNull;
      final points = [from, ...stopPoints, dest.location];
      final detour = fastest == null ? null : await _jamDetour(points, fastest, headingDeg: heading);
      if (detour != null) rs.insert(rs.indexOf(fastest!) + 1, detour..label = 'Sans bouchon');
      routes = rs;
      _routeWaypoints = points;
      selectedRoute = 0;
      final wished = tripWishes.style;
      if (wished != null) {
        final i = routes.indexWhere((r) => r.style == wished);
        if (i > 0) selectedRoute = i;
      }
      if (routes.isEmpty) error = 'Aucun itinéraire trouvé.';
    } catch (e) {
      error = e.toString();
      routes = const [];
    } finally {
      loadingRoutes = false;
      routesVersion++;
      notifyListeners();
    }
  }

  void selectRoute(int i) {
    if (i == selectedRoute || i >= routes.length) return;
    selectedRoute = i;
    routesVersion++;
    notifyListeners();
  }

  Future<void> addStop(Place place) async {
    if (stops.length >= maxStops) return;
    stops = [...stops, place];
    await computeRoutes();
  }

  Future<void> removeStop(int i) async {
    stops = [...stops]..removeAt(i);
    await computeRoutes();
  }

  bool optimizingStops = false;

  /// Reorders the stops for the shortest trip (start and end fixed).
  Future<String?> optimizeStops() async {
    final from = lastFix?.point, dest = destination;
    if (from == null || dest == null || stops.length < 2) return null;
    optimizingStops = true;
    notifyListeners();
    try {
      final order = await routing.optimizeStops(from, [for (final s in stops) s.location], dest.location, prefs);
      final changed = order.indexed.any((e) => e.$1 != e.$2);
      stops = [for (final i in order) stops[i]];
      if (changed) await computeRoutes();
      return changed ? 'Étapes réordonnées pour un trajet plus court.' : 'L\'ordre actuel est déjà le meilleur.';
    } catch (e) {
      return '$e';
    } finally {
      optimizingStops = false;
      notifyListeners();
    }
  }

  /// Places to keep away from (roads reported closed), for one hour.
  final Map<GeoPoint, DateTime> _avoid = {};
  List<GeoPoint> get avoidPoints {
    _avoid.removeWhere((_, t) => DateTime.now().difference(t) > const Duration(hours: 1));
    return _avoid.keys.toList();
  }

  /// A closed road is reported ahead: find a route around it.
  Future<void> avoidAndReroute(GeoPoint p, String reason) async {
    if (mode != AppMode.navigating || _avoid.containsKey(p)) return;
    _avoid[p] = DateTime.now();
    log.add('$reason : recherche d\'un itinéraire qui l\'évite');
    unawaited(voice.say('$reason. Je cherche un autre itinéraire.'));
    _lastRerouteAt = DateTime.fromMillisecondsSinceEpoch(0);
    await _reroute();
  }

  /// True when the next maneuver is reaching a stop (not the destination).
  bool get nextIsStop {
    final r = activeRoute, p = progress;
    if (r == null || p == null) return false;
    final i = p.nextManeuverIndex;
    return i < r.maneuvers.length - 1 && r.maneuvers[i].isArrival;
  }

  void clearDestination() {
    tripWishes = (fuel: false, charge: false, pause: false, style: null);
    destination = null;
    stops = const [];
    routes = const [];
    error = null;
    mode = AppMode.browse;
    routesVersion++;
    notifyListeners();
  }

  Future<void> setShortcut(Shortcut s, Place? place) async {
    shortcuts[s] = place;
    notifyListeners();
    await store.saveFavorite(s.key, place);
  }

  /// "Tout effacer": settings, addresses, recents, trip log. Only allowed
  /// when not navigating.
  Future<void> eraseAllData() async {
    if (mode == AppMode.navigating) return;
    await store.clearAll();
    await log.clear();
    await ErrorLog.instance.clear();
    try {
      await offlineMaps.clear();
    } catch (_) {}
    prefs = const RoutePreferences();
    habits = Habits();
    favoritePaths = FavoritePaths();
    trafficMemory = TrafficMemory();
    recents = const [];
    for (final s in Shortcut.values) {
      shortcuts[s] = null;
    }
    fuelType = FuelType.gazole;
    clearDestination();
  }

  void _prepareOfflineMap(NavRoute route) {
    final dark = useDarkMap(
      prefs.mapTheme,
      systemDark: WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark,
      now: DateTime.now(),
    );
    offlineMaps
        .prepareRoute(route.shape, dark ? AppConfig.darkStyleUrl : AppConfig.styleUrl)
        .then(
          (tiles) => log.add(
            'Carte hors ligne : $tiles tuiles (environ ${OfflineMapService.estimateMb(tiles)} Mo) '
            'en téléchargement',
          ),
        )
        .catchError((Object e) => log.add('Carte hors ligne indisponible ($e)'));
  }

  Future<void> clearRecents() async {
    recents = const [];
    notifyListeners();
    await store.clearRecents();
  }

  Future<void> updatePrefs(RoutePreferences p) async {
    prefs = p;
    _engine?.verbosity = p.voice;
    notifyListeners();
    await store.savePreferences(p);
  }

  // ------------------------------------------------------------ navigation

  Future<void> startNavigation({bool simulate = false}) async {
    final route = activeRoute;
    if (route == null) return;
    if (!simulate && prefs.learnHabits && routes.length > 1) {
      habits.addChoice(
        Habits.choiceFrom(
          chosenToll: route.hasToll,
          chosenHighway: route.hasHighway,
          anyToll: routes.any((r) => r.hasToll && r.durationS < route.durationS),
          anyHighway: routes.any((r) => r.hasHighway && r.durationS < route.durationS),
        ),
      );
      unawaited(_saveHabits());
    }
    _tripStartedAt = simulate ? null : DateTime.now();
    _minFixLag = null;
    _gpsFailures = 0;
    _drivenTrace.clear();
    _offUsualPath = 0;
    _setAlternatives(const []);
    routes = [route];
    selectedRoute = 0;
    routesVersion++;
    mode = AppMode.navigating;
    simulating = simulate;
    followUser = true;
    gpsLost = false;
    progress = null;
    _engine = NavigationEngine(route, verbosity: prefs.voice);
    _onNewActiveRoute(route);
    _eta = EtaEstimator();
    // First look for other ways shortly after departure, then periodically.
    _lastRefreshAt = DateTime.now().subtract(refreshEvery - const Duration(seconds: 15));
    lastRefreshAt = null;
    _setAlternatives(const []);
    _speedAlert = SpeedAlert();
    _breaks = BreakAdvisor();
    log.start(
      '${simulate ? 'simulation, ' : ''}${route.label.isEmpty ? 'itinéraire' : route.label}, '
      '${formatDistance(route.lengthM)}, ${formatDuration(route.durationS)}, ${prefs.vehicle.label}'
      '${route.traffic.delayS >= 60 ? ', trafic +${formatDuration(route.traffic.delayS)}' : ''}',
    );
    _resetSpeedLimits(route);
    if (prefs.offlineRouteMap && !simulate) _prepareOfflineMap(route);
    notifyListeners();

    unawaited(WakelockPlus.enable().catchError((_) {}));
    await voice.init();
    _browseSub?.pause();

    // Started while driving: the route was computed from where I was a
    // moment ago. Recompute it from here, in my direction, right away.
    final fix = lastFix;
    if (!simulate && fix != null && fix.speedMps > 3 && distanceM(fix.point, route.shape.first) > 150) {
      log.add('Départ en roulant : itinéraire recalculé depuis la position actuelle');
      _lastRerouteAt = DateTime.fromMillisecondsSinceEpoch(0);
      unawaited(_reroute());
    }

    if (simulate) {
      unawaited(_navSub?.cancel());
      _navSub = RouteSimulator(route.shape).run().listen(_onNavFix, onError: (_) {});
    } else {
      _listenGps();
    }
    _lastNavFixAt = DateTime.now();
    _deadReckoningTimer = Timer.periodic(const Duration(seconds: 1), (_) => _deadReckon());
  }

  /// Real GPS while navigating. If the stream fails or ends (app sent to
  /// the background, plugin restarted by the system), it is started again
  /// instead of leaving the guidance frozen.
  void _listenGps() {
    unawaited(_navSub?.cancel());
    _navSub = location
        .watch(navigation: true)
        .listen(
          _onNavFix,
          onError: (Object e) {
            log.add('Flux GPS en erreur $_at ($e) : relance');
            _restartGpsSoon();
          },
          onDone: _restartGpsSoon,
          cancelOnError: true,
        );
  }

  Timer? _gpsRestart;
  int _gpsFailures = 0;

  /// Restarts the GPS after 2 s, then waits longer each time (up to 30 s).
  /// Stops trying if location permission was taken away.
  void _restartGpsSoon() {
    _gpsRestart?.cancel();
    final delay = Duration(seconds: math.min(30, 2 << math.min(_gpsFailures, 4)));
    _gpsFailures++;
    _gpsRestart = Timer(delay, () async {
      if (mode != AppMode.navigating || simulating || _engine == null || _engine!.arrived) return;
      if (_gpsFailures >= 3 && !await location.hasPermission()) {
        log.add('Localisation refusée $_at : GPS non relancé');
        access = LocationAccess.denied;
        notifyListeners();
        return;
      }
      _listenGps();
    });
  }

  /// Visible on screen. While hidden, the map is not animated.
  bool appVisible = true;

  /// Bumped when the app comes back to the screen: the map redraws all.
  int resumeVersion = 0;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Split screen, notification shade, call banner: "inactive" but still
    // on screen, so the map must keep moving.
    final visible = state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
    if (visible == appVisible) return;
    appVisible = visible;
    if (!visible) return;
    resumeVersion++;
    if (mode == AppMode.navigating && !simulating && _engine != null && !_engine!.arrived) {
      final silent = DateTime.now().difference(_lastNavFixAt);
      if (silent > const Duration(seconds: 3)) {
        log.add('Retour dans l\'app $_at, GPS muet depuis ${silent.inSeconds} s : relance');
        _gpsFailures = 0;
        _listenGps();
      }
      followUser = true;
    } else if (mode != AppMode.navigating && access == LocationAccess.granted) {
      _startBrowseTracking();
    }
    notifyListeners();
  }

  void _onNavFix(Fix f) {
    // Positions delivered late, in a batch, after a pause: keep the order.
    final prev = lastFix;
    if (!simulating && prev != null && f.time.isBefore(prev.time)) return;
    final now = DateTime.now();
    // Old positions replayed in a burst when coming back to the app: they
    // move the car but say nothing (those turns are already behind me).
    // Measured against the smallest delay seen, so a phone clock a bit
    // off does not make every fix look old.
    var stale = false;
    if (!simulating) {
      final lag = now.difference(f.time);
      final minLag = _minFixLag;
      if (minLag == null || lag < minLag) _minFixLag = lag;
      stale = minLag != null && lag - minLag > const Duration(seconds: 5);
    }
    _gpsFailures = 0;
    lastFix = f;
    _lastNavFixAt = now;
    _lastSpeed = f.speedMps;
    if (gpsLost) log.add('GPS retrouvé $_at (précision ${f.accuracyM.round()} m)');
    gpsLost = false;
    final engine = _engine;
    if (engine == null) return;
    // Very poor fixes (> 150 m) are ignored rather than trusted.
    if (f.accuracyM > 150) {
      if (!_ignoringFixes) log.add('Positions imprécises ignorées (${f.accuracyM.round()} m)');
      _ignoringFixes = true;
      return;
    }
    _ignoringFixes = false;
    if (!simulating && f.accuracyM <= 50 && (_drivenTrace.isEmpty || distanceM(_drivenTrace.last, f.point) >= 30)) {
      _drivenTrace.add(f.point);
    }
    final u = engine.update(f.point, accuracyM: f.accuracyM, speedMps: f.speedMps);
    _apply(
      stale
          ? NavUpdate(u.progress, [
              for (final e in u.events)
                if (e is! SpeakEvent) e,
            ])
          : u,
    );
  }

  /// Smallest delay between a fix's own time and its arrival, this trip.
  Duration? _minFixLag;

  /// Keeps the arrow moving along the route when GPS drops (tunnels).
  void _deadReckon() {
    final engine = _engine;
    if (engine == null || engine.arrived) return;
    final wasDue = _breaks.breakDue;
    final breakSay = _breaks.update(now: DateTime.now(), speedMps: lastFix?.speedMps ?? 0);
    if (breakSay != null) {
      log.add('Pause conseillée (${_breaks.drivingSinceBreak.inMinutes} min de conduite)');
      if (prefs.voice != VoiceVerbosity.off) unawaited(voice.say(breakSay));
    }
    if (wasDue != _breaks.breakDue) notifyListeners();
    // No position for a while (stopped, red light, GPS off): the clock keeps
    // running, so the arrival time must keep moving too.
    if (DateTime.now().difference(_lastEtaAt) >= const Duration(seconds: 2)) {
      _updateEta();
      notifyListeners();
    }
    if (simulating) return;
    _maybeRefreshRoute();
    final silentFor = DateTime.now().difference(_lastNavFixAt);
    if (silentFor < const Duration(seconds: 4)) return;
    if (silentFor > const Duration(minutes: 3) || _lastSpeed < 3) {
      if (!gpsLost) {
        log.add('GPS perdu $_at, véhicule arrêté ou trop longtemps : position figée');
        gpsLost = true;
        notifyListeners();
      }
      return;
    }
    if (!gpsLost) log.add('GPS perdu $_at : position estimée à ${(_lastSpeed * 3.6).round()} km/h');
    gpsLost = true;
    _apply(engine.advanceBy(_lastSpeed));
  }

  void _apply(NavUpdate u) {
    progress = u.progress;
    _checkSpeed();
    // Not on an estimate: it may be ahead of the car (stopped, GPS silent).
    if (!(_engine?.estimated ?? false)) _checkStopReached();
    _updateEta();
    // Back on the planned route: the network problem no longer matters.
    if (offline && !(_engine?.isOffRoute ?? true)) offline = false;
    _maybeFetchSpeedLimits();
    _trafficRecorder?.feed(
      DateTime.now(),
      u.progress.distanceAlongM,
      valid: !gpsLost && !(_engine?.isOffRoute ?? true) && u.progress.offRouteM <= 40,
    );
    _announceSlowdown(u.progress);
    if (liveAlternatives.isNotEmpty && !(_engine?.estimated ?? false)) {
      // Fork driven past: that way is no longer reachable.
      final along = u.progress.distanceAlongM;
      final still = [
        for (final a in liveAlternatives)
          if (a.forkAlongM > along - 20) a,
      ];
      if (still.length != liveAlternatives.length) _setAlternatives(still);
    }
    if (prefs.dangerZones && prefs.vehicle.motorized && !gpsLost) {
      final say = _danger.announcement(u.progress.distanceAlongM, lastFix?.speedMps ?? 0, limitKph: speedLimitKph);
      if (say != null) {
        log.add('Zone de danger annoncée $_at');
        if (prefs.voice != VoiceVerbosity.off) unawaited(voice.say(say));
      }
    }
    for (final e in u.events) {
      switch (e) {
        case SpeakEvent(:final text):
          unawaited(voice.say(text));
        case OffRouteEvent():
          log.add('Hors itinéraire $_at (écart ${u.progress.offRouteM.round()} m)');
          if (activeRoute?.vias.isNotEmpty ?? false) _offUsualPath++;
          unawaited(_reroute());
        case ArrivedEvent():
          final d = etaDrift.inMinutes;
          log.add('Arrivée $_at${d == 0 ? '' : ' (${d > 0 ? '+' : ''}$d min par rapport au départ)'}');
          _recordTrip();
          _recordDrivenPath();
          _endTrafficRecording();
          _onArrived();
      }
    }
    notifyListeners();
  }

  Future<void> _reroute() async {
    final dest = destination, from = lastFix;
    if (dest == null || from == null || rerouting) return;
    if (DateTime.now().difference(_lastRerouteAt) < const Duration(seconds: 8)) return;
    _lastRerouteAt = DateTime.now();
    rerouting = true;
    notifyListeners();
    try {
      final style = activeRoute?.style ?? RouteStyle.fastest;
      final points = [from.point, for (final s in stops) s.location, dest.location];
      final res = await routing.route(
        points,
        prefs,
        style: style,
        headingDeg: from.headingDeg,
        avoid: avoidPoints,
        vias: _viasAhead(),
      );
      if (res.isNotEmpty) _routeWaypoints = points;
      if (res.isNotEmpty && mode == AppMode.navigating) {
        final r = res.first..label = activeRoute?.label ?? '';
        _annotateTraffic([r]);
        log.add('Nouvel itinéraire : ${formatDistance(r.lengthM)}, ${formatDuration(r.durationS)}');
        routes = [r];
        selectedRoute = 0;
        routesVersion++;
        _setAlternatives(const []);
        _engine = NavigationEngine(r, verbosity: prefs.voice);
        _onNewActiveRoute(r);
        _eta?.resetForNewRoute();
        _resetSpeedLimits(r);
        offline = false;
      }
    } on RoutingException catch (e) {
      // Keep the old route; the engine re-emits off-route events, so this
      // is retried every few seconds until the network is back.
      log.add('Recalcul impossible : ${e.message}');
      if (e.network && !offline) {
        offline = true;
        unawaited(voice.say('Pas de réseau. Je garde l\'itinéraire prévu.'));
      }
    } catch (e) {
      log.add('Recalcul en erreur : $e');
      // Same: keep the old route and retry later.
    } finally {
      rerouting = false;
      notifyListeners();
    }
  }

  void _recordTrip() {
    final start = _tripStartedAt, dest = destination;
    _tripStartedAt = null;
    if (start == null || dest == null || !prefs.learnHabits) return;
    final s = DateTime.now().difference(start).inSeconds;
    if (s < 120 || s > 6 * 3600) return;
    habits.addTrip(TripRecord(dest: dest.location, destName: dest.name, start: start, durationS: s));
    unawaited(_saveHabits());
  }

  /// Live recalculation: every [refreshEvery] while driving on the route,
  /// the route is recomputed from my position. A faster one (by 2 min and
  /// 5 % at least) replaces it; otherwise only the time left is refreshed.
  static const refreshEvery = Duration(minutes: 2);
  DateTime _lastRefreshAt = DateTime.now();
  bool _refreshing = false;
  DateTime? lastRefreshAt;

  void _maybeRefreshRoute() {
    final p = progress, fix = lastFix;
    if (p == null || fix == null || p.arrived || rerouting || _refreshing || offline || gpsLost) return;
    if ((_engine?.isOffRoute ?? true) || p.remainingM < 2000) return;
    if (DateTime.now().difference(_lastRefreshAt) < refreshEvery) return;
    _lastRefreshAt = DateTime.now();
    unawaited(_refreshRoute(fix));
  }

  Future<void> _refreshRoute(Fix fix) async {
    final dest = destination, current = activeRoute, p = progress;
    if (dest == null || current == null || p == null) return;
    _refreshing = true;
    try {
      final points = [fix.point, for (final s in stops) s.location, dest.location];
      final heading = fix.speedMps > 2 ? fix.headingDeg : null;
      final found = await Future.wait([
        routing.route(
          points,
          prefs,
          style: current.style,
          headingDeg: heading,
          avoid: avoidPoints,
          vias: _viasAhead(),
          alternates: stops.isEmpty ? 2 : 0,
        ),
        _liveSensors(),
      ]);
      final res = [...found[0] as List<NavRoute>];
      if (res.isEmpty || mode != AppMode.navigating || !identical(activeRoute, current) || rerouting) return;
      // Fresh traffic on my route, from where I am now.
      final along = progress?.distanceAlongM ?? p.distanceAlongM;
      final before = current.traffic.delayAheadS(along);
      _annotateTraffic([current], fromAlongM: along);
      _annotateTraffic(res);
      if ((current.traffic.delayAheadS(along) - before).abs() >= 30) {
        _eta?.resetForNewRoute();
        trafficVersion++;
      }
      // A jam ahead on my route: also look for a way around it.
      if (current.traffic.delayAheadS(along) >= 180) {
        final cum = cumulativeDistances(current.shape);
        final ahead = RouteTraffic([
          for (final s in current.traffic.slowdowns)
            if (s.startM > along) s,
        ]);
        final jams = ahead.jamPoints(current.shape, cum);
        if (jams.isNotEmpty) {
          final d = await routing
              .route(points, prefs, style: current.style, headingDeg: heading, avoid: [...avoidPoints, ...jams])
              .catchError((_) => <NavRoute>[]);
          _annotateTraffic(d);
          res.addAll(d);
        }
        if (mode != AppMode.navigating || !identical(activeRoute, current) || rerouting) return;
      }
      res.sort((a, b) => a.durationWithTrafficS.compareTo(b.durationWithTrafficS));
      final fresh = res.first;
      // Remaining time of the current route with traffic, measured now
      // (the car moved during the request).
      final now = progress ?? p;
      final left = now.remainingS + current.traffic.delayAheadS(now.distanceAlongM);
      final gain = left - fresh.durationWithTrafficS;
      lastRefreshAt = DateTime.now();
      if (gain >= 120 && gain >= left * 0.05) {
        fresh.label = current.label;
        _routeWaypoints = points;
        routes = [fresh];
        selectedRoute = 0;
        routesVersion++;
        _setAlternatives(const []);
        _engine = NavigationEngine(fresh, verbosity: prefs.voice);
        _onNewActiveRoute(fresh);
        _eta?.resetForNewRoute();
        _resetSpeedLimits(fresh);
        log.add(
          'Itinéraire plus rapide trouvé : ${formatDuration(gain)} gagnées'
          '${fresh.traffic.delayS + 60 < current.traffic.delayAheadS(now.distanceAlongM) ? ' (évite un ralentissement)' : ''}',
        );
        if (prefs.voice != VoiceVerbosity.off) {
          unawaited(
            voice.say(
              'Itinéraire plus rapide trouvé, ${formatDuration(gain).replaceAll(' min', ' minutes')} de gagnées.',
            ),
          );
        }
      } else {
        // Kept my route: every other way found is shown on the map.
        final alts = <LiveAlternative>[];
        for (final r in res) {
          final a = LiveAlternative.compare(r, current, activeRemainingS: left);
          if (a != null && alts.length < 2) alts.add(a);
        }
        _setAlternatives(alts);
      }
      notifyListeners();
    } catch (_) {
      // Silent: the current route stays valid.
    } finally {
      _refreshing = false;
    }
  }

  void _onArrived() {
    _gpsRestart?.cancel();
    _navSub?.cancel();
    _navSub = null;
    _deadReckoningTimer?.cancel();
  }

  Future<void> stopNavigation() async {
    if (_engine != null && !(_engine?.arrived ?? false)) {
      log.add('Guidage arrêté $_at');
      // Stopped by hand at the destination (common): still learn the path.
      _recordDrivenPath();
    }
    _endTrafficRecording();
    _drivenTrace.clear();
    _gpsRestart?.cancel();
    await _navSub?.cancel();
    _navSub = null;
    _deadReckoningTimer?.cancel();
    _engine = null;
    _eta = null;
    _limits = null;
    _limitsGeneration++;
    progress = null;
    _setAlternatives(const []);
    simulating = false;
    gpsLost = false;
    rerouting = false;
    offline = false;
    unawaited(voice.stop());
    unawaited(WakelockPlus.disable().catchError((_) {}));
    _browseSub?.resume();
    clearDestination();
  }

  void _onNewActiveRoute(NavRoute r) {
    _routeCum = cumulativeDistances(r.shape);
    _danger.match(prefs.dangerZones && prefs.vehicle.motorized ? dangerPoints : const [], r.shape, _routeCum);
    _stopsReachedOnRoute = 0;
    _lanes = null;
    _announcedSlowdowns.clear();
    trafficVersion++;
    _trafficRecorder = !simulating && prefs.learnHabits && prefs.vehicle.motorized
        ? TrafficRecorder(r, trafficMemory)
        : null;
    final waypoints = _routeWaypoints;
    if (waypoints.length >= 2 && prefs.vehicle.motorized) {
      routing
          .lanes(waypoints, prefs, r)
          .then((l) {
            if (identical(activeRoute, r)) {
              _lanes = l;
              notifyListeners();
            }
          })
          .catchError((Object e) {
            log.add('Voies indisponibles ($e)');
          });
    }
  }

  /// Drops a stop from [stops] once driven past, so a later reroute does
  /// not send the driver back to it.
  void _checkStopReached() {
    final r = activeRoute, p = progress;
    if (r == null || p == null || stops.isEmpty) return;
    final idx = r.stopShapeIndices;
    if (_stopsReachedOnRoute >= idx.length) return;
    final at = _routeCum[idx[_stopsReachedOnRoute].clamp(0, _routeCum.length - 1)];
    if (p.distanceAlongM + 40 >= at) {
      log.add('Étape atteinte : ${stops.first.name} $_at');
      stops = stops.sublist(1);
      _stopsReachedOnRoute++;
      routesVersion++; // redraw: the reached stop's marker disappears
    }
  }

  void _checkSpeed() {
    final now = DateTime.now();
    if (now.difference(_lastSpeedCheck) < const Duration(milliseconds: 900)) return;
    _lastSpeedCheck = now;
    if (!prefs.speedAlert || gpsLost || prefs.voice == VoiceVerbosity.off) return;
    final say = _speedAlert.update(limitKph: speedLimitKph, speedKph: speedKph);
    if (say != null) {
      log.add('Alerte vitesse : ${speedKph.round()} km/h pour $speedLimitKph');
      unawaited(voice.say(say));
    }
  }

  void _updateEta() {
    final p = progress, e = _eta;
    if (p == null || e == null || p.arrived) return;
    _lastEtaAt = DateTime.now();
    // Off route or rerouting: the remaining time is frozen while the clock
    // runs. Not a traffic jam: do not let it inflate the arrival time.
    if (rerouting || (_engine?.isOffRoute ?? false) || p.offRouteM > 40) {
      e.offRoute(now: _lastEtaAt);
      return;
    }
    final traffic = activeRoute?.traffic.delayAheadS(p.distanceAlongM) ?? 0;
    e.update(now: _lastEtaAt, plannedRemainingS: p.remainingS + traffic);
  }

  /// Next slowdown ahead on my route, with its distance (panel).
  ({Slowdown slowdown, double inM})? get nextSlowdown {
    final r = activeRoute, p = progress;
    if (r == null || p == null || mode != AppMode.navigating) return null;
    final s = r.traffic.nextAhead(p.distanceAlongM);
    return s == null || s.delayS < 60 ? null : (slowdown: s, inM: s.startM - p.distanceAlongM);
  }

  /// "Ralentissement dans 2 kilomètres, environ 6 minutes." once per
  /// slowdown, about 2 km before it.
  void _announceSlowdown(NavProgress p) {
    final next = nextSlowdown;
    if (next == null || gpsLost || prefs.voice == VoiceVerbosity.off) return;
    final s = next.slowdown;
    if (s.delayS < 120 || next.inM > 2500 || next.inM < 300) return;
    if (!_announcedSlowdowns.add(s.startM.round())) return;
    final km = next.inM >= 1500
        ? '${(next.inM / 1000).round()} kilomètres'
        : '${(next.inM / 100).round() * 100} mètres';
    final min = (s.delayS / 60).round();
    final what = s.source == SlowdownSource.usual ? 'Ralentissement habituel' : 'Ralentissement';
    log.add('$what annoncé $_at : +$min min sur ${formatDistance(s.lengthM)}');
    unawaited(voice.say('$what dans $km, environ $min minute${min > 1 ? 's' : ''} de perdue${min > 1 ? 's' : ''}.'));
  }

  void _endTrafficRecording() {
    final rec = _trafficRecorder;
    _trafficRecorder = null;
    if (rec == null || rec.recorded == 0) return;
    trafficMemory.prune(DateTime.now());
    unawaited(_saveTrafficMemory());
  }

  void _resetSpeedLimits(NavRoute route) {
    _limitsGeneration++;
    _limits = prefs.vehicle.motorized ? SpeedLimits() : null;
    _limitsCum = cumulativeDistances(route.shape);
    _limitsLoading = false;
    _limitsFailures = 0;
    _maybeFetchSpeedLimits();
  }

  /// Fetches the next chunk of speed limits when the car gets close to the
  /// end of what is known. Failures are silent: no sign is better than a
  /// wrong one.
  void _maybeFetchSpeedLimits() {
    final limits = _limits, route = activeRoute;
    if (limits == null || route == null || _limitsLoading || _limitsFailures >= 3) return;
    final total = _limitsCum.isEmpty ? 0.0 : _limitsCum.last;
    final from = limits.coveredUntilM;
    if (from >= total - 1) return;
    final along = progress?.distanceAlongM ?? 0;
    if (from - along > _limitsPrefetchM) return;
    final to = (from + _limitsChunkM).clamp(0.0, total);
    final chunk = shapeBetween(route.shape, _limitsCum, from, to);
    if (chunk.length < 2) return;
    final gen = _limitsGeneration;
    _limitsLoading = true;
    routing
        .speedLimitEdges(chunk, prefs.vehicle)
        .then((edges) {
          if (gen != _limitsGeneration) return;
          // Edge lengths can differ slightly from the route geometry (partial
          // edges at chunk ends): rescale so intervals line up with the route.
          final sum = edges.fold<double>(0, (a, e) => a + e.$1);
          final k = sum <= 0 ? 1.0 : (to - from) / sum;
          limits.addEdges(from, [for (final (len, kph) in edges) (len * k, kph)]);
          if (sum <= 0) limits.addEdges(from, [(to - from, null)]);
          _limitsFailures = 0;
          notifyListeners();
        })
        .catchError((Object e) {
          if (gen == _limitsGeneration) {
            _limitsFailures++;
            log.add('Limites de vitesse indisponibles ($e)');
          }
        })
        .whenComplete(() {
          if (gen == _limitsGeneration) _limitsLoading = false;
        });
  }

  void setFollow(bool v) {
    if (followUser == v) return;
    followUser = v;
    notifyListeners();
  }

  void toggleMute() {
    voice.muted = !voice.muted;
    if (voice.muted) unawaited(voice.stop());
    notifyListeners();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _gpsRestart?.cancel();
    _browseSub?.cancel();
    _navSub?.cancel();
    _deadReckoningTimer?.cancel();
    super.dispose();
  }
}
