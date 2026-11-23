import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plume_gps/core/geo.dart';
import 'package:plume_gps/models/preferences.dart';
import 'package:plume_gps/services/geocoding_service.dart';
import 'package:plume_gps/services/routing_service.dart';

Map<String, dynamic> fakeTrip({double time = 600, double length = 8.0}) => {
      'summary': {'time': time, 'length': length, 'has_toll': false, 'has_highway': true},
      'legs': [
        {
          'shape': encodePolyline(const [GeoPoint(48.85, 2.30), GeoPoint(48.85, 2.31), GeoPoint(48.86, 2.31)]),
          'maneuvers': [
            {'type': 1, 'instruction': 'Conduisez vers l\'est.', 'begin_shape_index': 0, 'end_shape_index': 1, 'length': 0.7, 'time': 300},
            {
              'type': 15,
              'instruction': 'Tournez à gauche sur Rue B.',
              'verbal_pre_transition_instruction': 'Tournez à gauche sur Rue B.',
              'begin_shape_index': 1,
              'end_shape_index': 2,
              'length': 1.1,
              'time': 300,
              'street_names': ['Rue B'],
            },
            {'type': 4, 'instruction': 'Vous êtes arrivé.', 'begin_shape_index': 2, 'end_shape_index': 2, 'length': 0, 'time': 0},
          ],
        }
      ],
    };

void main() {
  test('parses a Valhalla trip with alternates', () {
    final routes = RoutingService.parseResponse({
      'trip': fakeTrip(),
      'alternates': [
        {'trip': fakeTrip(time: 700, length: 9)}
      ],
    }, RouteStyle.fastest);
    expect(routes, hasLength(2));
    final r = routes.first;
    expect(r.shape, hasLength(3));
    expect(r.maneuvers[1].type, 15);
    expect(r.maneuvers[1].lengthM, closeTo(1100, 0.01));
    expect(r.maneuvers[1].streetNames, ['Rue B']);
    expect(r.durationS, 600);
    expect(r.lengthM, 8000);
    expect(r.hasHighway, isTrue);
    expect(r.maneuverCount, 3);
  });

  test('builds request: calm style, motorhome dimensions, avoid tolls', () {
    final req = RoutingService.buildRequest(
      const [GeoPoint(48.85, 2.30), GeoPoint(45.76, 4.83)],
      const RoutePreferences(vehicle: VehicleProfile.motorhome, avoidTolls: true),
      style: RouteStyle.calm,
      alternates: 2,
      headingDeg: 87.4,
    );
    expect(req['costing'], 'truck');
    final o = req['costing_options']['truck'] as Map<String, dynamic>;
    expect(o['use_tolls'], 0.0);
    expect(o['height'], 3.3);
    expect(o['maneuver_penalty'], greaterThan(5));
    expect(req['alternates'], 2);
    expect((req['locations'] as List).first['heading'], 87);
    expect(req['directions_options']['language'], 'fr-FR');
  });

  test('compareRoutes labels fast / calm and removes duplicates', () async {
    final client = MockClient((req) async {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      final calm = (body['costing_options']['auto'] as Map).containsKey('maneuver_penalty');
      final json = calm
          ? {'trip': fakeTrip(time: 660, length: 7.5)}
          : {
              'trip': fakeTrip(),
              'alternates': [
                {'trip': fakeTrip(time: 601, length: 8.0)}, // duplicate of main
                {'trip': fakeTrip(time: 720, length: 10)},
              ],
            };
      return http.Response.bytes(utf8.encode(jsonEncode(json)), 200);
    });
    final svc = RoutingService(client: client);
    final routes = await svc.compareRoutes(const GeoPoint(48.85, 2.30), const GeoPoint(48.86, 2.31), const RoutePreferences());
    expect(routes.map((r) => r.label), ['Rapide', 'Calme', 'Alternative']);
  });

  test('routing error surfaces the server message', () async {
    final client = MockClient((_) async => http.Response(jsonEncode({'error': 'No path could be found'}), 400));
    final svc = RoutingService(client: client);
    expect(
      () => svc.route(const [GeoPoint(0, 0), GeoPoint(1, 1)], const RoutePreferences()),
      throwsA(isA<RoutingException>().having((e) => e.message, 'message', contains('No path'))),
    );
  });

  test('parses Photon features', () {
    final places = GeocodingService.parseFeatures({
      'features': [
        {
          'geometry': {'coordinates': [2.2945, 48.8584]},
          'properties': {'name': 'Tour Eiffel', 'street': 'Avenue Gustave Eiffel', 'housenumber': '5', 'postcode': '75007', 'city': 'Paris'},
        },
        {
          'geometry': {'coordinates': [4.83, 45.76]},
          'properties': {'street': 'Rue de la République', 'housenumber': '12', 'city': 'Lyon'},
        },
      ],
    });
    expect(places[0].name, 'Tour Eiffel');
    expect(places[0].subtitle, '5 Avenue Gustave Eiffel 75007 Paris');
    expect(places[0].location.lat, 48.8584);
    expect(places[1].name, '12 Rue de la République');
    expect(places[1].subtitle, 'Lyon');
  });

  test('preferences JSON round-trip with defaults', () {
    const p = RoutePreferences(vehicle: VehicleProfile.motorcycle, avoidHighways: true, voice: VoiceVerbosity.minimal);
    final back = RoutePreferences.fromJson(p.toJson());
    expect(back.vehicle, VehicleProfile.motorcycle);
    expect(back.avoidHighways, isTrue);
    expect(back.voice, VoiceVerbosity.minimal);
    expect(RoutePreferences.fromJson({}).stayOnMainRoads, isTrue);
  });
}
