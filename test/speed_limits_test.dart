import 'package:flutter_test/flutter_test.dart';
import 'package:plume_gps/core/geo.dart';
import 'package:plume_gps/models/speed_limits.dart';
import 'package:plume_gps/services/routing_service.dart';

void main() {
  test('parses trace_attributes edges (km -> m, unknown/unlimited -> null)', () {
    final edges = RoutingService.parseSpeedLimitEdges({
      'edges': [
        {'length': 0.2, 'speed_limit': 50},
        {'length': 0.1},
        {'length': 0.3, 'speed_limit': 0},
        {'length': 1.0, 'speed_limit': 255},
        {'length': 0.5, 'speed_limit': 130},
      ],
    });
    expect(edges.map((e) => e.$1.round()), [200, 100, 300, 1000, 500]);
    expect(edges.map((e) => e.$2), [50, null, null, null, 130]);
  });

  test('looks up limits by distance, merges equal neighbours, appends chunks', () {
    final l = SpeedLimits()
      ..addEdges(0, [(100, 50), (100, 50), (300, 70)])
      ..addEdges(500, [(200, null), (100, 90)]);
    expect(l.at(0), 50);
    expect(l.at(199), 50);
    expect(l.at(250), 70);
    expect(l.at(600), isNull);
    expect(l.at(750), 90);
    expect(l.at(900), isNull); // beyond what is known
    expect(l.coveredUntilM, 800);
  });

  test('remainingShape starts at the car and drops driven vertices', () {
    const shape = [GeoPoint(0, 0), GeoPoint(0, 1), GeoPoint(0, 2), GeoPoint(0, 3)];
    const car = GeoPoint(0, 1.5);
    expect(remainingShape(shape, 1, car), [car, const GeoPoint(0, 2), const GeoPoint(0, 3)]);
    expect(remainingShape(shape, 3, car), [car, const GeoPoint(0, 3)]);
  });

  test('shapeBetween cuts a route by distance', () {
    const shape = [GeoPoint(48.85, 2.30), GeoPoint(48.85, 2.31), GeoPoint(48.85, 2.32)];
    final cum = cumulativeDistances(shape);
    final part = shapeBetween(shape, cum, cum[1] / 2, cum[2] - 10);
    expect(part.length, 3);
    expect(part.first.lon, closeTo(2.305, 1e-6));
    expect(part[1], shape[1]);
    expect(distanceM(part.last, shape[2]), closeTo(10, 0.5));
  });
}
