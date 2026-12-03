import 'package:flutter_test/flutter_test.dart';
import 'package:plume_gps/core/geo.dart';
import 'package:plume_gps/navigation/route_labels.dart';

void main() {
  test('label sits where routes differ, one per route', () {
    // Two routes sharing start and end, apart in the middle.
    final a = [for (var i = 0; i <= 20; i++) GeoPoint(48.85, 2.30 + i * 0.001)];
    final b = [for (var i = 0; i <= 20; i++) GeoPoint(48.85 + (i > 3 && i < 17 ? 0.01 : 0), 2.30 + i * 0.001)];
    final pts = routeLabelPoints([a, b]);
    expect(pts, hasLength(2));
    expect(pts[1].lat, closeTo(48.86, 1e-9));
    expect(distanceM(pts[0], pts[1]), greaterThan(1000));
  });

  test('single route: label in the middle', () {
    final a = [for (var i = 0; i <= 10; i++) GeoPoint(48.85, 2.30 + i * 0.001)];
    expect(routeLabelPoints([a]).single, a[5]);
  });

  test('identical routes: labels not stacked', () {
    final a = [for (var i = 0; i <= 40; i++) GeoPoint(48.85, 2.30 + i * 0.001)];
    final pts = routeLabelPoints([a, List.of(a)]);
    expect(distanceM(pts[0], pts[1]), greaterThan(300));
  });
}
