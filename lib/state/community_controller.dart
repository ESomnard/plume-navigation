import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../core/geo.dart';
import '../models/road_report.dart';
import '../navigation/report_tracker.dart';
import '../services/report_service.dart';
import '../services/traffic_events_service.dart';
import 'app_controller.dart';
import 'convoy_controller.dart';

/// Community reports: fetch the ones around me / along my route, announce
/// those ahead, ask "still there?" after passing one, and send new ones.
/// Uses the same Plume server as the convoy.
class CommunityController extends ChangeNotifier {
  CommunityController(this.app, this.convoy, {ReportService? service, TrafficEventsService? events})
    : service = service ?? ReportService(),
      events = events ?? TrafficEventsService();

  final AppController app;
  final ConvoyController convoy;
  final ReportService service;
  final TrafficEventsService events;

  /// Drivers' reports (Plume server) around me / my route.
  List<RoadReport> _community = const [];

  /// Official events (Bison Futé), whole country, filtered locally.
  List<RoadReport> _official = const [];
  DateTime _lastEvents = DateTime.fromMillisecondsSinceEpoch(0);
  bool _fetchingEvents = false;

  bool get officialEvents => app.prefs.officialEvents;

  /// Everything shown and announced: drivers' reports + official events
  /// in the current area.
  List<RoadReport> reports = const [];

  void _merge() {
    // Official events are filtered on the phone: the whole route can be
    // used (not just the next 30 km sent to the Plume server).
    final route = app.mode == AppMode.navigating ? app.activeRoute : null;
    final b = route != null && route.shape.length >= 2 ? boundsOf(route.shape) : null;
    final box = b != null ? [b[0] - 0.02, b[1] - 0.02, b[2] + 0.02, b[3] + 0.02] : _box();
    final official = officialEvents && box != null ? TrafficEventsService.within(_official, box) : const <RoadReport>[];
    reports = [..._community, ...official];
    _matchedFor = null; // re-match with the new list
  }

  ReportTracker _tracker = ReportTracker();

  /// Report just passed: the UI asks "still there?".
  RoadReport? askStillThere;
  DateTime? _askedAt;

  Timer? _timer;
  DateTime _lastFetch = DateTime.fromMillisecondsSinceEpoch(0);
  NavRouteRef? _matchedFor;
  bool _fetching = false;
  final Set<String> _avoided = {};

  String get _server => convoy.serverUrl;
  bool get available => _server.isNotEmpty;

  void start() {
    _timer ??= Timer.periodic(const Duration(seconds: 2), (_) => _tick());
  }

  /// Next report ahead on my route (for the navigation banner).
  ReportAhead? get nextAhead {
    final p = app.progress;
    if (app.mode != AppMode.navigating || p == null) return null;
    final n = _tracker.next(p.distanceAlongM);
    return n != null && n.distanceM < 3000 ? n : null;
  }

  void _tick() {
    final navigating = app.mode == AppMode.navigating;
    final every = navigating ? const Duration(seconds: 90) : const Duration(minutes: 3);
    if (available && DateTime.now().difference(_lastFetch) > every) unawaited(_fetch());
    // Official events: every 10 min while driving, 30 min otherwise.
    final eventsEvery = navigating ? const Duration(minutes: 10) : const Duration(minutes: 30);
    if (officialEvents && DateTime.now().difference(_lastEvents) > eventsEvery) unawaited(_fetchEvents());

    if (!navigating) {
      if (askStillThere != null) {
        askStillThere = null;
        notifyListeners();
      }
      return;
    }
    final route = app.activeRoute, p = app.progress;
    if (route == null || p == null) return;
    final ref = NavRouteRef(route.shape.length, route.lengthM);
    if (ref != _matchedFor) {
      _merge();
      _matchedFor = ref;
      _tracker = ReportTracker();
      _tracker.match(reports, route.shape, app.routeCum);
    }

    // A closed road ahead: reroute around it (once per report).
    final next = _tracker.next(p.distanceAlongM);
    if (next != null &&
        next.report.kind == ReportKind.closure &&
        next.distanceM < 15000 &&
        _avoided.add(next.report.id)) {
      unawaited(app.avoidAndReroute(next.report.location, 'Route fermée signalée devant'));
      return;
    }

    final say = _tracker.announcement(p.distanceAlongM, app.lastFix?.speedMps ?? 0);
    if (say != null) {
      app.log.add('Signalement annoncé : $say');
      unawaited(app.voice.say(say));
    }
    final passed = _tracker.justPassed(p.distanceAlongM);
    if (passed != null) {
      askStillThere = passed;
      _askedAt = DateTime.now();
    } else if (askStillThere != null && DateTime.now().difference(_askedAt!) > const Duration(seconds: 15)) {
      askStillThere = null; // no answer: nothing is sent
    }
    notifyListeners();
  }

  /// Area to fetch: the next 30 km of my route, or around me.
  List<double>? _box() {
    final me = app.approxPosition;
    if (app.mode == AppMode.navigating && app.activeRoute != null && app.progress != null) {
      final cum = app.routeCum;
      final pts = shapeBetween(
        app.activeRoute!.shape,
        cum,
        app.progress!.distanceAlongM,
        app.progress!.distanceAlongM + 30000,
      );
      if (pts.isNotEmpty) {
        final b = boundsOf(pts);
        // Server refuses boxes larger than 1.5°.
        return [b[0] - 0.01, b[1] - 0.01, math.min(b[2] + 0.01, b[0] + 1.4), math.min(b[3] + 0.01, b[1] + 1.4)];
      }
    }
    if (me == null) return null;
    return [me.lat - 0.12, me.lon - 0.18, me.lat + 0.12, me.lon + 0.18];
  }

  Future<void> _fetch() async {
    final box = _box();
    if (box == null || _fetching) return;
    _fetching = true;
    _lastFetch = DateTime.now();
    try {
      _community = await service.list(_server, box);
      _merge();
      notifyListeners();
    } catch (_) {
      // Silent: reports are a bonus, never block driving.
    } finally {
      _fetching = false;
    }
  }

  Future<void> _fetchEvents() async {
    if (_fetchingEvents || app.myPosition == null) return;
    _fetchingEvents = true;
    _lastEvents = DateTime.now();
    try {
      _official = await events.fetch();
      _merge();
      notifyListeners();
    } catch (_) {
      // Silent, like drivers' reports.
    } finally {
      _fetchingEvents = false;
    }
  }

  /// Sends a report at my current position. Returns a message for the UI.
  Future<String> report(ReportKind kind) async {
    final fix = app.lastFix;
    if (!available) return 'Configurez le serveur Plume dans les réglages.';
    if (fix == null) return 'Position inconnue.';
    try {
      final r = await service.add(_server, kind, fix.point, headingDeg: fix.speedMps > 2 ? fix.headingDeg : null);
      app.log.add('Signalement envoyé : ${kind.label}');
      _lastFetch = DateTime.fromMillisecondsSinceEpoch(0); // refresh soon
      return r.merged ? 'Merci ! Signalement confirmé.' : 'Merci ! ${kind.label} signalé.';
    } catch (e) {
      return '$e'.replaceFirst('Exception: ', '');
    }
  }

  Future<void> answerStillThere(bool still) async {
    final r = askStillThere;
    askStillThere = null;
    notifyListeners();
    if (r == null) return;
    try {
      await service.vote(_server, r.id, stillThere: still);
      app.log.add('Signalement ${r.kind.label} : ${still ? 'toujours là' : 'plus là'}');
      if (!still) {
        _community = _community.where((x) => x.id != r.id).toList();
        _merge();
        notifyListeners();
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

/// Cheap identity of a route, to know when to re-match reports.
@immutable
class NavRouteRef {
  const NavRouteRef(this.points, this.lengthM);
  final int points;
  final double lengthM;

  @override
  bool operator ==(Object other) => other is NavRouteRef && other.points == points && other.lengthM == lengthM;

  @override
  int get hashCode => Object.hash(points, lengthM);
}
