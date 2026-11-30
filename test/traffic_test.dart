import 'package:flutter_test/flutter_test.dart';
import 'package:plume_gps/core/geo.dart';
import 'package:plume_gps/models/nav_route.dart';
import 'package:plume_gps/models/preferences.dart';
import 'package:plume_gps/models/traffic.dart';
import 'package:plume_gps/navigation/traffic.dart';
import 'package:plume_gps/services/traffic_speed_service.dart';

// Straight road going east at lat 45: one point every 100 m, 10 km,
// planned at 100 km/h (360 s).
const lat = 45.0;
const degPerKm = 1000 / (111194.9 * 0.7071068);
GeoPoint at(double km, {double offsetM = 0}) => GeoPoint(lat + offsetM / 111195, 2 + km * degPerKm);

NavRoute road({double km = 10, double kph = 100}) {
  final n = (km * 10).round();
  return NavRoute(
    shape: [for (var i = 0; i <= n; i++) at(i / 10)],
    maneuvers: [
      Maneuver(
        type: 1,
        instruction: '',
        beginShapeIndex: 0,
        endShapeIndex: n,
        lengthM: km * 1000,
        timeS: km / kph * 3600,
      ),
      Maneuver(type: 4, instruction: '', beginShapeIndex: n, endShapeIndex: n, lengthM: 0, timeS: 0),
    ],
    lengthM: km * 1000,
    durationS: km / kph * 3600,
    style: RouteStyle.fastest,
  );
}

TrafficSensor sensor(double fromKm, double toKm, double kph, {String id = 's'}) =>
    TrafficSensor(id: id, from: at(fromKm), to: at(toKm), speedKph: kph);

void main() {
  group('Lambert-93', () {
    test('projection origin', () {
      final p = lambert93ToWgs84(700000, 6600000);
      expect(p.lat, closeTo(46.5, 1e-6));
      expect(p.lon, closeTo(3.0, 1e-6));
    });

    test('an A28 sensor lands north of Rouen', () {
      final p = lambert93ToWgs84(569981.6, 6938140.0);
      expect(p.lat, closeTo(49.53, 0.02));
      expect(p.lon, closeTo(1.20, 0.02));
    });
  });

  group('Bison Futé feed', () {
    const csv =
        'code_pme;source;source_2;code_insee_commune;axe;pr_debut;abscisse_debut;pr_fin;abscisse_fin;sens_gestionnaire;sens_cardinal;sens_migratoire;sens_giratoire;longueur;nb_voies;x_deb;y_deb;x_fin;y_fin;code_traficolor\n'
        'MUM76.h1;DIRNO;237676517;A28;76PR91D;800;76PR94D;840;1;NORD_SUD;Y;;3035;0;569981.6;6938140.0;568217.6;6935783.5;RO76\n'
        'MUM76.h2;DIRNO;237676517;A28;76PR91G;800;76PR94G;840;1;SUD_NORD;W;;3042;0;569985.7;6938129.5;568226.06;6935779.0;RO76\n'
        'MM313.k2;DIRMED;931313055;A50;13PR5G;252;13PR5G;752;1;EST_OUEST;W;;500;0;899135.8;6246745.0;899135.8;6246745.0;MA13\n'
        'MWO56.J1;DIRO;535656251;N0165;39;0;;;1;;;;0;2;;;;;\n';

    test('sites follow the direction of travel', () {
      final sites = TrafficSpeedService.parseSites(csv);
      expect(sites.keys, ['MUM76.h1', 'MUM76.h2', 'MM313.k2']);
      // D side: start to end goes south (increasing PR).
      expect(sites['MUM76.h1']!.from.lat, greaterThan(sites['MUM76.h1']!.to.lat));
      // G side: same PR order, but traffic goes north: swapped.
      expect(sites['MUM76.h2']!.from.lat, lessThan(sites['MUM76.h2']!.to.lat));
      expect(sites['MM313.k2']!.headingDeg, 270);
      expect(sites['MM313.k2']!.lengthM, 500);
    });

    String measure(
      String id, {
      required double speed,
      required int flow,
      String time = '2026-11-30T08:06:00.000+01:00',
    }) =>
        '''
        <siteMeasurements>
            <measurementSiteReference targetClass="MeasurementSiteRecord" id="$id" version="1.0"/>
            <measurementTimeDefault>$time</measurementTimeDefault>
            <measuredValue index="0"><measuredValue><basicData xsi:type="TrafficFlow">
                <vehicleFlow numberOfInputValuesUsed="15"><vehicleFlowRate>$flow</vehicleFlowRate></vehicleFlow>
            </basicData></measuredValue></measuredValue>
            <measuredValue index="0"><measuredValue><basicData xsi:type="TrafficSpeed">
                <averageVehicleSpeed numberOfInputValuesUsed="15"><speed>$speed</speed></averageVehicleSpeed>
            </basicData></measuredValue></measuredValue>
        </siteMeasurements>''';

    test('empty roads and old readings are not jams', () {
      final sites = TrafficSpeedService.parseSites(csv);
      final now = DateTime.parse('2026-11-30T08:10:00+01:00');
      final xml = [
        measure('MUM76.h1', speed: 32.5, flow: 1500),
        measure('MUM76.h2', speed: 0, flow: 0), // nobody: no measure
        measure('MM313.k2', speed: 20, flow: 20), // one slow truck at night
        measure('MWO56.J1', speed: 90, flow: 400), // no location
      ].join();
      final s = TrafficSpeedService.parseSpeeds(xml, sites, now: now);
      expect(s.map((x) => x.id), ['MUM76.h1']);
      expect(s.single.speedKph, 32.5);

      final stale = TrafficSpeedService.parseSpeeds(
        measure('MUM76.h1', speed: 32.5, flow: 1500, time: '2026-11-30T07:00:00.000+01:00'),
        sites,
        now: now,
      );
      expect(stale, isEmpty);
    });
  });

  group('live slowdowns', () {
    test('a slow sensor on my road costs the extra time', () {
      final r = road();
      final t = TrafficModel.forRoute(r, sensors: [sensor(3, 4, 30)]);
      expect(t.slowdowns, hasLength(1));
      final s = t.slowdowns.single;
      expect(s.startM, closeTo(3000, 5));
      expect(s.endM, closeTo(4000, 5));
      // 1 km at 30 km/h = 120 s instead of 36 s.
      expect(s.delayS, closeTo(84, 2));
      expect(s.source, SlowdownSource.live);
      expect(s.level, 1);
      expect(r.durationS + t.delayS, closeTo(360 + 84, 2));
    });

    test('the other carriageway, a far road or a fluid one count for nothing', () {
      final r = road();
      expect(TrafficModel.forRoute(r, sensors: [sensor(4, 3, 20)]).isEmpty, isTrue);
      final far = TrafficSensor(id: 'f', from: at(3, offsetM: 400), to: at(4, offsetM: 400), speedKph: 20);
      expect(TrafficModel.forRoute(r, sensors: [far]).isEmpty, isTrue);
      final fluid = TrafficModel.forRoute(r, sensors: [sensor(3, 4, 95)]);
      expect(fluid.isEmpty, isTrue);
      expect(fluid.liveCoverage, hasLength(1));
    });

    test('two slowed sensors close together make one jam', () {
      final t = TrafficModel.forRoute(road(), sensors: [sensor(2, 3, 25), sensor(5, 6, 25)]);
      expect(t.slowdowns, hasLength(1));
      expect(t.slowdowns.single.startM, closeTo(2000, 5));
      expect(t.slowdowns.single.endM, closeTo(6000, 5));
      // 4 km at 25 km/h = 576 s instead of 144 s.
      expect(t.delayS, closeTo(432, 5));
    });

    test('a point sensor counts only in its direction', () {
      final r = road();
      TrafficSensor point(double heading) =>
          TrafficSensor(id: 'p', from: at(5), to: at(5), speedKph: 20, headingDeg: heading, lengthM: 1000);
      final east = TrafficModel.forRoute(r, sensors: [point(90)]);
      expect(east.slowdowns.single.startM, closeTo(4500, 5));
      expect(east.slowdowns.single.endM, closeTo(5500, 5));
      expect(TrafficModel.forRoute(r, sensors: [point(270)]).isEmpty, isTrue);
    });

    test('a jam far ahead counts less (it will have moved)', () {
      final long = road(km: 200, kph: 100); // 2 h
      final near = TrafficModel.forRoute(long, sensors: [sensor(10, 11, 20)]).delayS;
      final far = TrafficModel.forRoute(long, sensors: [sensor(180, 181, 20)]).delayS;
      expect(far, lessThan(near * 0.5));
      expect(far, greaterThan(near * 0.2));
    });

    test('delay still ahead while driving through the jam', () {
      final t = TrafficModel.forRoute(road(), sensors: [sensor(3, 4, 30)]);
      expect(t.delayAheadS(0), closeTo(84, 2));
      expect(t.delayAheadS(3500), closeTo(42, 2));
      expect(t.delayAheadS(4500), 0);
      expect(t.nextAhead(0)!.startM, closeTo(3000, 5));
      expect(t.nextAhead(3500), isNull);
      final cum = cumulativeDistances(road().shape);
      final p = RouteTraffic(t.slowdowns).jamPoints(road().shape, cum, minDelayS: 60);
      expect(distanceM(p.single, at(3.5)), lessThan(100));
    });
  });

  group('my usual slowdowns', () {
    // Monday 8:00.
    final monday = DateTime(2026, 11, 30, 8);

    TrafficMemory learnt({int trips = 2, double kph = 25}) {
      final m = TrafficMemory();
      for (var i = 0; i < trips; i++) {
        final r = road();
        final rec = TrafficRecorder(r, m);
        var t = monday.subtract(Duration(days: 7 * (i + 1)));
        // 0-2 km at 100 km/h, 2-4 km at [kph], then 100 km/h again.
        for (var along = 0.0; along <= 10000; along += 50) {
          rec.feed(t, along);
          final v = along >= 2000 && along < 4000 ? kph : 100.0;
          t = t.add(Duration(milliseconds: (50 / (v / 3.6) * 1000).round()));
        }
      }
      return m;
    }

    test('learnt after two trips, at the same time of day', () {
      final r = road();
      expect(TrafficModel.forRoute(r, memory: learnt(trips: 1), departure: monday).isEmpty, isTrue);
      final t = TrafficModel.forRoute(r, memory: learnt(), departure: monday);
      expect(t.slowdowns, hasLength(1));
      final s = t.slowdowns.single;
      expect(s.source, SlowdownSource.usual);
      expect(s.startM, closeTo(2000, 1));
      expect(s.endM, closeTo(4000, 1));
      // 2 km at 25 instead of 100 km/h: 288 s instead of 72 s.
      expect(s.delayS, closeTo(216, 15));
    });

    test('not on a Sunday, nor in the evening', () {
      final m = learnt();
      expect(TrafficModel.forRoute(road(), memory: m, departure: DateTime(2026, 12, 6, 8)).isEmpty, isTrue);
      expect(TrafficModel.forRoute(road(), memory: m, departure: DateTime(2026, 11, 30, 18)).isEmpty, isTrue);
    });

    test('a sensor saying the road is clear wins over the habit', () {
      final t = TrafficModel.forRoute(road(), sensors: [sensor(2, 4, 100)], memory: learnt(), departure: monday);
      expect(t.isEmpty, isTrue);
    });

    test('a long stop is not traffic, and memory survives a restart', () {
      final m = TrafficMemory()..observe(at(1), 90, monday, 30, 600);
      expect(m.entries, isEmpty);
      final again = TrafficMemory.fromJson(learnt().toJson());
      expect(TrafficModel.forRoute(road(), memory: again, departure: monday).slowdowns, hasLength(1));
    });

    test('leaving the route drops the piece being measured', () {
      final m = TrafficMemory();
      final rec = TrafficRecorder(road(), m);
      var t = monday;
      for (var along = 0.0; along <= 3000; along += 50) {
        rec.feed(t, along, valid: along < 1200 || along > 1700);
        t = t.add(const Duration(seconds: 2));
      }
      // 500-1000, 2000-2500 and 2500-3000 kept; 1000-2000 dropped (the
      // piece after a gap starts at the next boundary).
      expect(rec.recorded, 3);
    });
  });

  test('the quickest with traffic becomes "Rapide"', () {
    final a = road()..label = 'Rapide';
    final b = road(kph: 90)..label = 'Alternative';
    final c = road()..label = 'Calme';
    a.traffic = TrafficModel.forRoute(a, sensors: [sensor(2, 6, 20)]);
    final list = [a, c, b];
    TrafficModel.rankFastest(list);
    expect(list.map((r) => r.label), ['Rapide', 'Calme', 'Alternative']);
    expect(identical(list.first, b), isTrue);
  });
}
