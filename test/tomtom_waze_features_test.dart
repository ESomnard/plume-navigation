import 'package:flutter_test/flutter_test.dart';
import 'package:plume_gps/core/format.dart';
import 'package:plume_gps/core/geo.dart';
import 'package:plume_gps/models/lanes.dart';
import 'package:plume_gps/models/preferences.dart';
import 'package:plume_gps/models/road_report.dart';
import 'package:plume_gps/navigation/report_tracker.dart';
import 'package:plume_gps/services/fuel_service.dart';
import 'package:plume_gps/services/routing_service.dart';

import 'helpers.dart';

void main() {
  final route = lShapedRoute(); // east ~1 km along lat 48.85, then north along lon 2.3136
  final cum = cumulativeDistances(route.shape);

  group('lanes', () {
    Map<String, dynamic> osrm(List<Map<String, dynamic>> intersections, {double distance = 2000}) => {
          'routes': [
            {
              'distance': distance,
              'legs': [
                {
                  'steps': [
                    {'intersections': intersections},
                  ],
                },
              ],
            },
          ],
        };
    Map<String, dynamic> lanes(List<double> lonLat, List<(String, bool)> l) => {
          'location': lonLat,
          'lanes': [
            for (final (ind, valid) in l) {'indications': [ind], 'valid': valid, 'active': valid, 'valid_indication': valid ? ind : null},
          ],
        };

    test('parsed, matched on the route by position, off-route ones dropped', () {
      final sets = RoutingService.parseOsrmLanes(osrm([
        lanes([2.3122, 48.85], [('straight', false), ('left', true)]), // 100 m before the turn
        lanes([2.3122, 48.86], [('straight', true)]), // 1 km away from the route
      ]));
      final matched = RoutingService.matchLanes(sets, route.shape);
      expect(matched.sets, hasLength(1));
      expect(matched.sets.single.alongM, closeTo(cum[10] - 100, 15));
      expect(matched.sets.single.hasChoice, isTrue);
    });

    test('shown only for the next maneuver, within 300 m before it', () {
      final rl = RouteLanes([
        LaneSet(location: const GeoPoint(0, 0), alongM: 600, lanes: const [
          Lane(indications: ['straight'], valid: false, preferred: false),
          Lane(indications: ['left'], valid: true, preferred: true),
        ]),
      ]);
      expect(rl.forManeuver(700, currentAlongM: 100), isNotNull);
      expect(rl.forManeuver(1200, currentAlongM: 100), isNull); // too far before the maneuver
      expect(rl.forManeuver(700, currentAlongM: 650), isNull); // already passed
    });

    test('picks the OSRM route matching the chosen alternative', () {
      final json = {
        'routes': [
          {'distance': 5000.0, 'legs': [{'steps': [{'intersections': [lanes([0, 0], [('left', true), ('straight', false)])]}]}]},
          {'distance': 2000.0, 'legs': [{'steps': [{'intersections': [lanes([1, 1], [('right', true), ('straight', false)])]}]}]},
        ],
      };
      expect(RoutingService.parseOsrmLanes(json, targetLengthM: 2050).single.location, const GeoPoint(1, 1));
    });
  });

  test('exit signs become "number" and "toward" texts', () {
    final trip = {
      'summary': {'time': 60, 'length': 1},
      'legs': [
        {
          'shape': encodePolyline(const [GeoPoint(48.85, 2.30), GeoPoint(48.85, 2.31)]),
          'maneuvers': [
            {
              'type': 20,
              'instruction': 'Sortez',
              'begin_shape_index': 0,
              'end_shape_index': 1,
              'sign': {
                'exit_number_elements': [{'text': '12'}],
                'exit_toward_elements': [{'text': 'Versailles'}, {'text': 'Orly'}, {'text': 'Lyon'}],
              },
            },
          ],
        },
      ],
    };
    final m = RoutingService.parseTrip(trip, RouteStyle.fastest).maneuvers.single;
    expect(m.exitNumber, '12');
    expect(m.exitToward, 'Versailles · Orly');
  });

  group('fuel', () {
    FuelStation station(String id, double lat, double lon, double gazole) => FuelStation.fromJson({
          'id': id,
          'adresse': 'RUE DU TEST',
          'ville': 'Paris',
          'geom': {'lat': lat, 'lon': lon},
          'gazole_prix': gazole,
          'gazole_maj': '2026-11-18T07:31:00+00:00',
          'e10_prix': null,
        });

    test('parses open data (prices, address case, missing fuels)', () {
      final s = station('1', 48.85, 2.35, 1.899);
      expect(s.prices[FuelType.gazole], 1.899);
      expect(s.prices.containsKey(FuelType.e10), isFalse);
      expect(s.name, 'Rue Du Test');
    });

    test('on route: only stations ahead with a small detour, cheapest first', () {
      final ranked = FuelService.rank(
        [
          station('behind', 48.8501, 2.3001, 1.50), // behind me
          station('far', 48.875, 2.29, 1.60), // ~2.5 km off the route
          station('ahead-cheap', 48.8502, 2.3110, 1.80),
          station('ahead-dear', 48.8540, 2.3137, 1.95),
        ],
        FuelType.gazole,
        me: const GeoPoint(48.85, 2.302),
        now: DateTime.utc(2026, 11, 18, 12),
        route: route.shape,
        cum: cum,
        myAlongM: 150,
      );
      expect(ranked.map((o) => o.station.id), ['ahead-cheap', 'ahead-dear']);
      expect(ranked.first.detourM, lessThan(100));
    });

    group('estimates when stations do not publish', () {
      final now = DateTime.utc(2026, 11, 18, 12);
      FuelStation st(String id, {double? price, String? at, bool motorway = false, List<String> sells = const ['Gazole']}) =>
          FuelStation.fromJson({
            'id': id,
            'ville': 'X',
            'geom': {'lat': 48.85, 'lon': 2.35},
            'pop': motorway ? 'A' : 'R',
            'code_departement': '91',
            'carburants_disponibles': sells,
            'gazole_prix': price,
            'gazole_maj': at,
          });
      final fresh = '2026-11-18T07:00:00+00:00', old = '2026-10-01T07:00:00+00:00';

      test('no recent price: median of nearby stations of the same kind', () {
        final stations = [
          st('a', price: 2.10, at: fresh),
          st('b', price: 2.12, at: fresh),
          st('c', price: 2.20, at: fresh),
          st('silent'), // sells gazole, never published
          st('stale', price: 1.79, at: old), // old price not trusted
        ];
        final ref = FuelReference(stations, now: now);
        final silent = stations[3].priceFor(FuelType.gazole, ref, now)!;
        expect(silent.isEstimate, isTrue);
        expect(silent.value, 2.12);
        final stale = stations[4].priceFor(FuelType.gazole, ref, now)!;
        expect(stale.isEstimate, isTrue);
        expect(stale.lastKnown, 1.79);
        expect(stations[0].priceFor(FuelType.gazole, ref, now)!.source, PriceSource.official);
      });

      test('motorway station: motorway reference, else department, else road + premium', () {
        final road = [st('a', price: 2.0, at: fresh), st('b', price: 2.0, at: fresh), st('c', price: 2.0, at: fresh)];
        final mw = st('mw', motorway: true);
        expect(mw.priceFor(FuelType.gazole, FuelReference([...road, mw], now: now), now)!.value, closeTo(2.10, 1e-9));
        final withDept = FuelReference([...road, mw], now: now, departmentAverages: {('91', true): 2.23});
        expect(mw.priceFor(FuelType.gazole, withDept, now)!.value, 2.23);
      });

      test('stations that do not sell the fuel or are out of stock are left out', () {
        final ref = FuelReference([st('a', price: 2.0, at: fresh), st('b', price: 2.0, at: fresh), st('c', price: 2.0, at: fresh)], now: now);
        expect(st('e85only', sells: const ['E85']).priceFor(FuelType.gazole, ref, now), isNull);
        final out = FuelStation.fromJson({
          'id': 'x', 'geom': {'lat': 0, 'lon': 0}, 'carburants_disponibles': ['Gazole'],
          'carburants_rupture_temporaire': ['Gazole'],
        });
        expect(out.priceFor(FuelType.gazole, ref, now), isNull);
      });

      test('nothing known nearby: no made-up price', () {
        expect(st('alone').priceFor(FuelType.gazole, FuelReference([st('alone')], now: now), now), isNull);
      });

      test('department averages are parsed', () {
        final m = FuelService.parseDepartmentAverages({
          'results': [
            {'code_departement': '91', 'pop': 'A', 'price': 2.2298},
            {'code_departement': '91', 'pop': 'R', 'price': 2.1277},
          ],
        });
        expect(m[('91', true)], 2.2298);
        expect(m[('91', false)], 2.1277);
      });
    });

    test('route corridor = a few circles ahead', () {
      final c = FuelService.corridor(route.shape, cum, 0);
      expect(c, isNotEmpty);
      expect(c.length, lessThanOrEqualTo(8));
    });
  });

  group('community reports', () {
    RoadReport rep(String id, GeoPoint p, {double? hdg, ReportKind kind = ReportKind.accident}) =>
        RoadReport(id: id, kind: kind, location: p, headingDeg: hdg);

    test('only reports on my route and in my direction', () {
      final t = ReportTracker()
        ..match([
          rep('on', const GeoPoint(48.8501, 2.308), hdg: 90), // on route, same direction (east)
          rep('opposite', const GeoPoint(48.8501, 2.309), hdg: 270), // other carriageway
          rep('off', const GeoPoint(48.856, 2.305)), // 650 m away
          rep('nohdg', const GeoPoint(48.8540, 2.3136), kind: ReportKind.roadworks),
        ], route.shape, cum);
      expect(t.onRoute.map((r) => r.report.id), ['on', 'nohdg']);
    });

    test('announced once ahead, then "still there?" once after passing', () {
      final t = ReportTracker()..match([rep('a', const GeoPoint(48.85, 2.308))], route.shape, cum);
      final along = t.onRoute.single.alongM;
      expect(t.announcement(along - 2000, 14), isNull); // too far
      expect(t.announcement(along - 600, 14), 'Accident signalé à 600 mètres.');
      expect(t.announcement(along - 500, 14), isNull);
      expect(t.justPassed(along - 10), isNull);
      expect(t.justPassed(along + 50)?.id, 'a');
      expect(t.justPassed(along + 80), isNull);
    });
  });

  test('arrival message has the time, no position', () {
    final msg = arrivalMessage(destination: 'Gare de Lyon', eta: DateTime(2026, 1, 1, 21, 32), remainingM: 18300);
    expect(msg, 'Je suis en route vers Gare de Lyon. Arrivée prévue vers 21:32 (encore 18 km). — Plume GPS');
  });
}
