import 'package:flutter_test/flutter_test.dart';
import 'package:plume_gps/navigation/eta_estimator.dart';

/// Drives for [minutes] at [pace] (1 = as planned, 2 = twice slower) on a
/// trip planned at [totalS] seconds, one update per second.
DateTime drive(EtaEstimator e, DateTime start, {required double totalS, required double pace, required int minutes, double doneS = 0}) {
  var planned = totalS - doneS;
  var t = start;
  for (var i = 0; i < minutes * 60; i++) {
    e.update(now: t, plannedRemainingS: planned);
    t = t.add(const Duration(seconds: 1));
    planned = (planned - 1 / pace).clamp(0, totalS);
  }
  return t;
}

void main() {
  final start = DateTime(2026, 11, 18, 21, 0);

  test('first estimate is now + planned time', () {
    final e = EtaEstimator();
    final eta = e.update(now: start, plannedRemainingS: 1800);
    expect(eta, start.add(const Duration(minutes: 30)));
    expect(e.drift, Duration.zero);
  });

  test('driving as planned keeps the arrival time stable', () {
    final e = EtaEstimator();
    drive(e, start, totalS: 1800, pace: 1, minutes: 10);
    expect(e.pace, closeTo(1, 0.02));
    expect(e.arrival!.difference(start.add(const Duration(minutes: 30))).inSeconds.abs(), lessThan(30));
  });

  test('a traffic jam pushes the arrival later, and it shows as drift', () {
    final e = EtaEstimator();
    drive(e, start, totalS: 3600, pace: 2, minutes: 10);
    expect(e.pace, greaterThan(1.8));
    // 10 min driven = 5 min of plan done; 55 min left as planned.
    // Next 10 min of plan at x2 = 20 min, remaining 45 min at x1.3 = 58.5 min.
    final expected = start.add(const Duration(minutes: 10 + 20)).add(const Duration(seconds: 3510));
    expect(e.arrival!.difference(expected).inMinutes.abs(), lessThanOrEqualTo(2));
    expect(e.drift.inMinutes, greaterThanOrEqualTo(15));
  });

  test('a clear road brings the arrival earlier', () {
    final e = EtaEstimator();
    drive(e, start, totalS: 3600, pace: 0.8, minutes: 10);
    expect(e.pace, lessThan(0.85));
    expect(e.drift.isNegative, isTrue);
  });

  test('being stopped is a bounded slowdown, not an infinite one', () {
    final e = EtaEstimator();
    final t = drive(e, start, totalS: 1800, pace: 1, minutes: 5);
    // Stopped for 5 minutes: planned remaining does not change.
    for (var i = 0; i < 300; i++) {
      e.update(now: t.add(Duration(seconds: i)), plannedRemainingS: 1500);
    }
    expect(e.pace, lessThanOrEqualTo(EtaEstimator.maxPace));
    expect(e.drift.inMinutes, greaterThanOrEqualTo(5));
  });

  test('a single red light does not make the time jump', () {
    final e = EtaEstimator();
    final t = drive(e, start, totalS: 1800, pace: 1, minutes: 6);
    final before = e.arrival!;
    for (var i = 0; i < 40; i++) {
      e.update(now: t.add(Duration(seconds: i)), plannedRemainingS: 1440);
    }
    expect(e.arrival!.difference(before).inSeconds, lessThan(90));
  });

  test('after a reroute, the measured pace is kept', () {
    final e = EtaEstimator();
    final t = drive(e, start, totalS: 3600, pace: 1.5, minutes: 8);
    final pace = e.pace;
    e.resetForNewRoute();
    e.update(now: t, plannedRemainingS: 2000);
    e.update(now: t.add(const Duration(seconds: 1)), plannedRemainingS: 1999.3);
    expect(e.pace, closeTo(pace, 0.01));
  });
}
