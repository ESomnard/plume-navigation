import 'package:flutter_test/flutter_test.dart';
import 'package:plume_gps/core/geo.dart';
import 'package:plume_gps/models/nav_route.dart';
import 'package:plume_gps/models/preferences.dart';
import 'package:plume_gps/navigation/live_alternatives.dart';

List<GeoPoint> path(List<GeoPoint> corners) {
  final out = <GeoPoint>[];
  for (var i = 0; i < corners.length - 1; i++) {
    final n = (distanceM(corners[i], corners[i + 1]) / 20).ceil();
    for (var k = 0; k < n; k++) {
      out.add(lerp(corners[i], corners[i + 1], k / n));
    }
  }
  return out..add(corners.last);
}

NavRoute route(List<GeoPoint> shape, double s) =>
    NavRoute(shape: shape, maneuvers: const [], lengthM: 1, durationS: s, style: RouteStyle.fastest);

const a = GeoPoint(48.80, 2.30), fork = GeoPoint(48.80, 2.32), join = GeoPoint(48.80, 2.36), b = GeoPoint(48.80, 2.38);
final mine = route(path([a, fork, join, b]), 1200);
// Leaves at the fork, goes north, rejoins.
final other = route(path([a, fork, const GeoPoint(48.81, 2.34), join, b]), 1500);

void main() {
  test('only the different part is kept, with the time difference', () {
    final alt = LiveAlternative.compare(other, mine, activeRemainingS: 1200)!;
    expect(alt.label, '+5 min');
    // Starts near the fork and ends near the junction, not at a or b.
    expect(distanceM(alt.divergent.first, fork), lessThan(100));
    expect(distanceM(alt.divergent.last, join), lessThan(100));
    expect(alt.forkAlongM, closeTo(distanceM(a, fork), 100));
    expect(alt.labelAt.lat, greaterThan(48.805));
  });

  test('a route identical to mine is not an alternative', () {
    expect(LiveAlternative.compare(route(path([a, fork, join, b]), 1100), mine, activeRemainingS: 1200), isNull);
  });

  test('faster and equal labels', () {
    expect(LiveAlternative.compare(route(other.shape, 1080), mine, activeRemainingS: 1200)!.label, '−2 min');
    expect(LiveAlternative.compare(route(other.shape, 1210), mine, activeRemainingS: 1200)!.label, 'même temps');
  });

  test('a tap near the grey line picks it', () {
    final alt = LiveAlternative.compare(other, mine, activeRemainingS: 1200)!;
    expect(LiveAlternative.near([alt], const GeoPoint(48.8102, 2.34)), same(alt));
    expect(LiveAlternative.near([alt], const GeoPoint(48.79, 2.34)), isNull);
  });
}
