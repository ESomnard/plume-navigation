import 'dart:math' as math;

import '../core/format.dart';
import '../core/geo.dart';
import '../models/nav_route.dart';
import '../models/preferences.dart';

/// Snapshot of progress along the active route.
class NavProgress {
  const NavProgress({
    required this.snapped,
    required this.distanceAlongM,
    required this.remainingM,
    required this.remainingS,
    required this.nextManeuverIndex,
    required this.distanceToManeuverM,
    required this.segmentIndex,
    required this.offRouteM,
    required this.bearingDeg,
    required this.arrived,
  });

  final GeoPoint snapped;
  final double distanceAlongM;
  final double remainingM;
  final double remainingS;
  final int nextManeuverIndex;
  final double distanceToManeuverM;

  /// Index of the route segment the vehicle is on (shape[i] -> shape[i+1]).
  final int segmentIndex;

  /// Distance between the raw fix and the route.
  final double offRouteM;
  final double bearingDeg;
  final bool arrived;
}

sealed class NavEvent {}

class SpeakEvent extends NavEvent {
  SpeakEvent(this.text);
  final String text;
}

class OffRouteEvent extends NavEvent {}

class ArrivedEvent extends NavEvent {}

class NavUpdate {
  NavUpdate(this.progress, this.events);
  final NavProgress progress;
  final List<NavEvent> events;
}

enum _Stage { alert, pre }

/// Pure-Dart turn-by-turn logic: map matching to the route, progress,
/// voice prompt scheduling and off-route detection. No I/O, fully testable.
class NavigationEngine {
  NavigationEngine(this.route, {this.verbosity = VoiceVerbosity.normal}) : _cum = cumulativeDistances(route.shape) {
    _maneuverDist = [for (final m in route.maneuvers) _cum[math.min(m.beginShapeIndex, _cum.length - 1)]];
  }

  final NavRoute route;
  VoiceVerbosity verbosity;
  final List<double> _cum;
  late final List<double> _maneuverDist;

  int _segIndex = 0;
  double _along = 0;
  int _offCount = 0;
  bool _arrived = false;
  bool _started = false;
  final Set<(int, _Stage)> _spoken = {};

  /// Position estimated without GPS (tunnel, app in the background): the
  /// next real fix may be behind it and must be allowed to pull it back.
  bool _estimated = false;
  int _trustedSeg = 0;
  double _trustedAlong = 0;

  /// Consecutive bad fixes before declaring off-route (avoids reroute on a
  /// single GPS glitch).
  static const offRouteFixes = 3;

  /// While still off route, re-emit [OffRouteEvent] every this many fixes.
  static const offRouteRepeatFixes = 10;

  /// True while the vehicle is away from the route.
  bool get isOffRoute => _offCount >= offRouteFixes;
  static const arrivalRadiusM = 30.0;

  double get totalM => _cum.isEmpty ? 0 : _cum.last;
  bool get arrived => _arrived;
  double get distanceAlongM => _along;

  NavUpdate update(GeoPoint p, {double accuracyM = 10, double speedMps = 0}) => _update(p, accuracyM, speedMps, false);

  NavUpdate _update(GeoPoint p, double accuracyM, double speedMps, bool estimated) {
    final events = <NavEvent>[];
    if (route.shape.length < 2) {
      return NavUpdate(_progress(p, p, 0), events);
    }

    // Search a window around the current segment: backwards a little (GPS
    // jitter), forwards generously (fast driving, signal gaps).
    // After an estimated stretch, look back to the last real position.
    final from = math.max(0, (_estimated && !estimated ? math.min(_segIndex, _trustedSeg) : _segIndex) - 3);
    final to = math.min(route.shape.length - 2, _segIndex + 400);
    var best = projectOnSegment(p, route.shape[from], route.shape[from + 1]);
    var bestIdx = from;
    for (var i = from + 1; i <= to; i++) {
      final pr = projectOnSegment(p, route.shape[i], route.shape[i + 1]);
      if (pr.distanceM < best.distanceM - 0.5) {
        best = pr;
        bestIdx = i;
      }
    }

    final threshold = math.max(40.0, math.min(accuracyM, 100.0) * 1.5);
    if (best.distanceM > threshold) {
      _offCount++;
      // First event after a few bad fixes, then again periodically while
      // still off route, so a failed reroute (no network) is retried.
      if (_offCount == offRouteFixes ||
          (_offCount > offRouteFixes && (_offCount - offRouteFixes) % offRouteRepeatFixes == 0)) {
        events.add(OffRouteEvent());
      }
    } else {
      _offCount = 0;
      final along = _cum[bestIdx] + best.t * (_cum[bestIdx + 1] - _cum[bestIdx]);
      // Never jump backwards more than jitter allows, except to correct an
      // estimate that went too far (car stopped while GPS was silent).
      final floor = _estimated && !estimated ? math.min(_along, _trustedAlong) : _along;
      if (along >= floor - 30) {
        // Pulled back behind the estimate: maneuvers announced while the
        // estimate ran ahead are ahead again and must be said again.
        if (along < _along - 30) {
          _spoken.removeWhere((e) => e.$1 > 0 && _maneuverDist[e.$1] > along + 1);
        }
        _segIndex = bestIdx;
        _along = along;
      }
      if (!estimated) {
        _estimated = false;
        _trustedSeg = _segIndex;
        _trustedAlong = _along;
      }
    }

    final prog = _progress(p, _offCount > 0 ? p : best.point, best.distanceM);
    _scheduleVoice(prog, speedMps, events);
    // Arrival is only declared on a real fix, never on an estimate.
    if (!estimated &&
        !_arrived &&
        (prog.remainingM < arrivalRadiusM || distanceM(p, route.shape.last) < arrivalRadiusM)) {
      _arrived = true;
      events.add(ArrivedEvent());
      final last = route.maneuvers.isNotEmpty ? route.maneuvers.last : null;
      if (verbosity != VoiceVerbosity.off) {
        events.add(SpeakEvent(last?.verbalPre ?? 'Vous êtes arrivé à destination.'));
      }
    }
    return NavUpdate(_arrived ? _progress(p, route.shape.last, 0, arrived: true) : prog, events);
  }

  /// True while the position comes from dead reckoning, not GPS.
  bool get estimated => _estimated;

  /// Dead reckoning: advance along the route without a GPS fix (tunnels).
  NavUpdate advanceBy(double meters) {
    final target = math.min(totalM, _along + meters);
    var i = _segIndex;
    while (i < _cum.length - 2 && _cum[i + 1] < target) {
      i++;
    }
    final segLen = _cum[i + 1] - _cum[i];
    final t = segLen <= 0 ? 0.0 : ((target - _cum[i]) / segLen).clamp(0.0, 1.0);
    final pt = lerp(route.shape[i], route.shape[i + 1], t);
    _estimated = true;
    return _update(pt, 10, 0, true);
  }

  NavProgress _progress(GeoPoint raw, GeoPoint snapped, double offM, {bool arrived = false}) {
    var next = route.maneuvers.length - 1;
    for (var i = 0; i < _maneuverDist.length; i++) {
      if (_maneuverDist[i] > _along + 1) {
        next = i;
        break;
      }
    }
    if (next < 0) next = 0;
    final remaining = math.max(0.0, totalM - _along);
    final distToMan = route.maneuvers.isEmpty ? remaining : math.max(0.0, _maneuverDist[next] - _along);

    // Remaining time: fraction of the current maneuver + all following ones.
    var remainingS = 0.0;
    if (route.maneuvers.isNotEmpty) {
      final cur = math.max(0, next - 1);
      final m = route.maneuvers[cur];
      final curLen = m.lengthM > 0 ? m.lengthM : 1;
      final leftInCur = (next == 0) ? 0.0 : distToMan;
      remainingS += m.timeS * (leftInCur / curLen).clamp(0.0, 1.0);
      for (var i = next; i < route.maneuvers.length; i++) {
        remainingS += route.maneuvers[i].timeS;
      }
    } else {
      remainingS = totalM == 0 ? 0 : route.durationS * remaining / totalM;
    }

    final seg = math.min(_segIndex, route.shape.length - 2);
    final bearing = route.shape.length >= 2 ? bearingDeg(route.shape[seg], route.shape[seg + 1]) : 0.0;
    return NavProgress(
      snapped: snapped,
      distanceAlongM: _along,
      remainingM: arrived ? 0 : remaining,
      remainingS: arrived ? 0 : remainingS,
      nextManeuverIndex: next,
      distanceToManeuverM: arrived ? 0 : distToMan,
      segmentIndex: arrived ? route.shape.length - 1 : seg,
      offRouteM: offM,
      bearingDeg: bearing,
      arrived: arrived,
    );
  }

  void _scheduleVoice(NavProgress prog, double speedMps, List<NavEvent> events) {
    if (verbosity == VoiceVerbosity.off || route.maneuvers.isEmpty || _arrived) return;
    if (!_started) {
      _started = true;
      final first = route.maneuvers.first;
      events.add(SpeakEvent(first.verbalPre ?? first.instruction));
      _spoken.add((0, _Stage.pre));
      _spoken.add((0, _Stage.alert));
    }
    final i = prog.nextManeuverIndex;
    final m = route.maneuvers[i];
    final isStop = m.isArrival && i < route.maneuvers.length - 1;
    if (isStop) {
      final d = prog.distanceToManeuverM;
      if (d <= 60) {
        if (_spoken.add((i, _Stage.pre))) {
          _spoken.add((i, _Stage.alert));
          events.add(SpeakEvent('Vous arrivez à votre étape.'));
        }
      } else if (d <= 400 && _spoken.add((i, _Stage.alert))) {
        events.add(SpeakEvent('Dans ${spokenDistance(d)}, vous arriverez à votre étape.'));
      }
      return;
    }
    if (m.isArrival) {
      // The arrival itself is announced by update(); only warn ahead.
      if (prog.distanceToManeuverM < 300 &&
          !_spoken.contains((i, _Stage.pre)) &&
          prog.distanceToManeuverM > arrivalRadiusM) {
        _spoken.add((i, _Stage.pre));
        events.add(
          SpeakEvent(
            'Dans ${spokenDistance(prog.distanceToManeuverM)}, ${_lowerFirst(m.verbalAlert ?? 'vous arriverez à destination.')}',
          ),
        );
      }
      return;
    }
    final speed = math.max(speedMps, 8.0);
    final alertDist = math.max(500.0, speed * 40);
    final preDist = math.max(70.0, speed * 9);
    final d = prog.distanceToManeuverM;
    if (d <= preDist) {
      if (_spoken.add((i, _Stage.pre))) {
        _spoken.add((i, _Stage.alert));
        events.add(SpeakEvent(m.verbalPre ?? m.instruction));
      }
    } else if (d <= alertDist && verbosity == VoiceVerbosity.normal && d > preDist * 2) {
      if (_spoken.add((i, _Stage.alert))) {
        final base = m.verbalAlert ?? m.verbalPre ?? m.instruction;
        events.add(SpeakEvent('Dans ${spokenDistance(d)}, ${_lowerFirst(base)}'));
      }
    }
  }

  static String _lowerFirst(String s) => s.isEmpty ? s : s[0].toLowerCase() + s.substring(1);
}
