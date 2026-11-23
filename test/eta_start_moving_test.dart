import 'package:flutter_test/flutter_test.dart';
import 'package:plume_gps/navigation/eta_estimator.dart';

/// Starting the guidance while already driving: the first fixes are off the
/// route (route computed a bit earlier / behind the car), so the planned
/// remaining time does not go down while the clock runs. That must not be
/// read as "stuck in traffic".
void main() {
  test('time spent off route does not inflate the arrival time', () {
    final t0 = DateTime(2026, 11, 19, 18);
    final e = EtaEstimator();
    // 25-minute trip. 60 s off route (remaining time frozen), then reroute.
    for (var s = 0; s <= 60; s += 2) {
      final now = t0.add(Duration(seconds: s));
      if (s == 0) {
        e.update(now: now, plannedRemainingS: 1500);
      } else {
        e.offRoute(now: now);
      }
    }
    e.resetForNewRoute();
    // New route from the current position: 24 min left, then normal driving.
    DateTime? eta;
    for (var s = 62; s <= 120; s += 2) {
      final now = t0.add(Duration(seconds: s));
      eta = e.update(now: now, plannedRemainingS: 1440 - (s - 62).toDouble());
    }
    final left = eta!.difference(t0.add(const Duration(seconds: 120))).inMinutes;
    expect(left, inInclusiveRange(22, 24), reason: "about 23 min left, not 30+");
    expect(e.pace, closeTo(1, 0.05));
  });
}
