import 'package:flutter_test/flutter_test.dart';
import 'package:plume_gps/core/geo.dart';
import 'package:plume_gps/models/preferences.dart';
import 'package:plume_gps/navigation/navigation_engine.dart';
import 'package:plume_gps/services/routing_service.dart';

/// Two legs: east ~730 m to a stop, then north ~1 km to the destination.
Map<String, dynamic> twoLegTrip() => {
      'summary': {'time': 200, 'length': 1.8},
      'legs': [
        {
          'shape': encodePolyline([for (var i = 0; i <= 10; i++) GeoPoint(48.85, 2.30 + i * 0.001)]),
          'maneuvers': [
            {'type': 1, 'instruction': 'Départ', 'begin_shape_index': 0, 'end_shape_index': 10, 'length': 0.73, 'time': 80},
            {'type': 4, 'instruction': 'Arrivée étape', 'begin_shape_index': 10, 'end_shape_index': 10, 'length': 0, 'time': 0},
          ],
        },
        {
          'shape': encodePolyline([for (var i = 0; i <= 10; i++) GeoPoint(48.85 + i * 0.0009, 2.31)]),
          'maneuvers': [
            {'type': 1, 'instruction': 'Repartez', 'begin_shape_index': 0, 'end_shape_index': 10, 'length': 1.0, 'time': 120},
            {'type': 4, 'instruction': 'Arrivée', 'verbal_pre_transition_instruction': 'Vous êtes arrivé.',
              'begin_shape_index': 10, 'end_shape_index': 10, 'length': 0, 'time': 0},
          ],
        },
      ],
    };

List<String> spoken(NavUpdate u) => [for (final e in u.events) if (e is SpeakEvent) e.text];

void main() {
  test('multi-leg trip: shapes joined, stop position known', () {
    final r = RoutingService.parseTrip(twoLegTrip(), RouteStyle.fastest);
    expect(r.shape.length, 22);
    expect(r.legEndShapeIndices, [10, 21]);
    expect(r.stopShapeIndices, [10]);
    expect(r.maneuvers[2].beginShapeIndex, 11); // second leg shifted
  });

  test('stop is announced ahead and on arrival, then the trip goes on', () {
    final r = RoutingService.parseTrip(twoLegTrip(), RouteStyle.fastest);
    final e = NavigationEngine(r);
    e.update(const GeoPoint(48.85, 2.30), speedMps: 10);
    final all = <String>[];
    for (var lon = 2.3005; lon <= 2.3100; lon += 0.0005) {
      final u = e.update(GeoPoint(48.85, lon), speedMps: 10);
      all.addAll(spoken(u));
      expect(u.events.whereType<ArrivedEvent>(), isEmpty, reason: 'a stop is not the destination');
    }
    expect(all.where((s) => s.contains('vous arriverez à votre étape')), hasLength(1));
    expect(all.where((s) => s == 'Vous arrivez à votre étape.'), hasLength(1));
    expect(e.arrived, isFalse);
  });

  test('stops are sent as break locations, no alternates', () {
    final req = RoutingService.buildRequest(
      const [GeoPoint(48.85, 2.30), GeoPoint(48.86, 2.31), GeoPoint(48.87, 2.32)],
      const RoutePreferences(),
      alternates: 2,
    );
    expect((req['locations'] as List).length, 3);
    expect((req['locations'] as List).every((l) => l['type'] == 'break'), isTrue);
    expect(req.containsKey('alternates'), isFalse);
  });

  test('custom motorhome size is used for routing and saved', () {
    const size = VehicleSize(height: 3.6, width: 2.3, length: 8.2, weight: 4.25);
    const p = RoutePreferences(vehicle: VehicleProfile.motorhome, customSize: size);
    final o = RoutingService.costingOptions(p, RouteStyle.fastest);
    expect(o['height'], 3.6);
    expect(o['length'], 8.2);
    expect(o['weight'], 4.25);
    expect(RoutePreferences.fromJson(p.toJson()).customSize, size);
    // A car ignores any saved size.
    expect(RoutingService.costingOptions(p.copyWith(vehicle: VehicleProfile.car), RouteStyle.fastest)
        .containsKey('height'), isFalse);
    expect(p.copyWith(clearCustomSize: true).size, VehicleSize.defaultsFor(VehicleProfile.motorhome));
  });
}
