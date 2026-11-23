import 'dart:math' as math;

/// Live arrival-time estimate that learns from how the trip is actually
/// going (traffic jams, red lights, a clear road), instead of trusting the
/// routing engine's planned times blindly.
///
/// Principle: compare real elapsed time with the planned time for the same
/// stretch over the last few minutes. That "pace" ratio is applied fully to
/// the next ~10 minutes of the route (current conditions are likely to
/// last a bit) and only partly beyond (a jam now says little about the road
/// in 40 minutes). The result is smoothed so the displayed time does not
/// jump around at every red light.
///
/// Pure Dart, no clock of its own: the caller passes `now`, so it is fully
/// testable.
class EtaEstimator {
  EtaEstimator({double initialPace = 1.0}) : _pace = initialPace, _prior = initialPace;

  /// How far back the pace is measured.
  static const window = Duration(minutes: 5);

  /// Planned seconds of the route ahead that get the full pace correction.
  static const nearHorizonS = 600.0;

  /// Share of the pace correction applied beyond [nearHorizonS].
  static const farWeight = 0.3;

  /// Pace bounds: from "much faster than planned" to "stuck in traffic".
  static const minPace = 0.7, maxPace = 2.5;

  /// Smoothing time constant of the displayed arrival time.
  static const smoothing = Duration(seconds: 45);

  final List<(DateTime, double)> _samples = [];
  double _pace;

  /// Pace assumed before enough observations (1, or the pace before a
  /// reroute).
  double _prior;
  DateTime? _eta;
  DateTime? _lastUpdate;
  DateTime? _initialEta;

  /// Current pace ratio (1 = as planned, 1.3 = 30 % slower).
  double get pace => _pace;

  /// Smoothed estimated arrival time, null before the first update.
  DateTime? get arrival => _eta;

  /// Arrival estimated at departure, to show "+4 min" / "-2 min".
  DateTime? get initialArrival => _initialEta;

  /// Difference between the current estimate and the one at departure.
  Duration get drift => (_eta == null || _initialEta == null) ? Duration.zero : _eta!.difference(_initialEta!);

  /// Feeds a new observation. [plannedRemainingS] is the routing engine's
  /// time to destination from the current position.
  DateTime update({required DateTime now, required double plannedRemainingS}) {
    _samples.add((now, plannedRemainingS));
    // Keep one sample older than the window as the reference point.
    while (_samples.length > 2 && now.difference(_samples[1].$1) >= window) {
      _samples.removeAt(0);
    }
    _pace = _measurePace(now, plannedRemainingS);

    final near = math.min(plannedRemainingS, nearHorizonS);
    final far = plannedRemainingS - near;
    final adjustedS = near * _pace + far * (1 + (_pace - 1) * farWeight);
    final raw = now.add(Duration(milliseconds: (adjustedS * 1000).round()));

    final prev = _eta, last = _lastUpdate;
    if (prev == null || last == null) {
      _eta = raw;
      _initialEta ??= raw;
    } else {
      // Exponential smoothing towards the raw estimate.
      final dt = now.difference(last).inMilliseconds / 1000;
      final a = 1 - math.exp(-dt / smoothing.inSeconds);
      final diffMs = raw.difference(prev).inMilliseconds;
      _eta = prev.add(Duration(milliseconds: (diffMs * a).round()));
    }
    _lastUpdate = now;
    return _eta!;
  }

  /// No valid position on the route (off route, rerouting): the planned
  /// remaining time is frozen while the clock runs, which says nothing
  /// about traffic. The measurement restarts once back on a route; the
  /// shown arrival time just follows the clock meanwhile.
  void offRoute({required DateTime now}) {
    _samples.clear();
    _lastUpdate = now;
  }

  /// After a reroute: the new route has new planned times, but the
  /// driving conditions (pace) are kept, and so is the departure estimate.
  void resetForNewRoute() {
    _samples.clear();
    _prior = _pace;
    _eta = null;
    _lastUpdate = null;
  }

  double _measurePace(DateTime now, double plannedRemainingS) {
    if (_samples.length < 2) return _pace;
    final (t0, planned0) = _samples.first;
    final elapsedS = now.difference(t0).inMilliseconds / 1000;
    if (elapsedS < 30) return _pace; // too early to judge
    final plannedDoneS = planned0 - plannedRemainingS;
    // Floor avoids dividing by ~0 when stopped: being stuck still counts
    // as a (bounded) slowdown.
    final measured = (elapsedS / math.max(plannedDoneS, 20)).clamp(minPace, maxPace);
    // Confidence grows with the observed duration: early on, stay close to
    // the prior (the plan, or the pace measured before a reroute).
    final w = (elapsedS / 180).clamp(0.0, 1.0);
    return _prior + (measured - _prior) * w;
  }
}
