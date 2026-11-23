import 'package:flutter_test/flutter_test.dart';
import 'package:plume_gps/core/geo.dart';
import 'package:plume_gps/models/preferences.dart';
import 'package:plume_gps/services/offline_map_service.dart';
import 'package:plume_gps/services/routing_service.dart';

void main() {
  test('scenic style: no motorway, no toll; trails only for motorcycles', () {
    const moto = RoutePreferences(vehicle: VehicleProfile.motorcycle);
    final o = RoutingService.costingOptions(moto, RouteStyle.scenic);
    expect(o['use_highways'], 0.0);
    expect(o['use_tolls'], 0.0);
    expect(o['use_trails'], 0.2);
    expect(RoutingService.costingOptions(const RoutePreferences(), RouteStyle.scenic).containsKey('use_trails'), isFalse);
    expect(moto.wantsScenic, isTrue);
    expect(const RoutePreferences().wantsScenic, isFalse);
    expect(const RoutePreferences(offerScenic: true).wantsScenic, isTrue);
  });

  test('closed roads are sent as excluded locations', () {
    final req = RoutingService.buildRequest(
      const [GeoPoint(48.85, 2.30), GeoPoint(48.86, 2.31)],
      const RoutePreferences(),
      avoid: const [GeoPoint(48.855, 2.305)],
    );
    expect(req['exclude_locations'], [
      {'lat': 48.855, 'lon': 2.305},
    ]);
    expect(RoutingService.buildRequest(const [GeoPoint(0, 0), GeoPoint(1, 1)], const RoutePreferences())
        .containsKey('exclude_locations'), isFalse);
  });

  test('optimized order maps back to stop indices', () {
    final json = {
      'trip': {
        'locations': [
          {'original_index': 0},
          {'original_index': 2},
          {'original_index': 1},
          {'original_index': 3},
        ],
      },
    };
    expect(RoutingService.parseOptimizedOrder(json, 2), [1, 0]);
    expect(RoutingService.parseOptimizedOrder(const {}, 2), [0, 1]); // fallback: keep order
  });

  test('offline map covers the route corridor, not the whole rectangle', () {
    // A 60 km diagonal route.
    final shape = [for (var i = 0; i <= 60; i++) GeoPoint(48.5 + i * 0.006, 2.0 + i * 0.008)];
    final boxes = OfflineMapService.corridorBoxes(shape);
    expect(boxes.length, greaterThanOrEqualTo(6));
    final corridor = OfflineMapService.estimateTiles(boxes);
    final whole = OfflineMapService.estimateTiles([boundsOf(shape)]);
    expect(corridor, lessThan(whole));
    expect(corridor, lessThan(6000)); // fits the download cap
  });

  test('new preferences survive a save/load', () {
    const p = RoutePreferences(offerScenic: true, offlineRouteMap: true, speedAlert: false);
    final back = RoutePreferences.fromJson(p.toJson());
    expect([back.offerScenic, back.offlineRouteMap, back.speedAlert], [true, true, false]);
  });
}
