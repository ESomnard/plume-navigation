import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:plume_gps/core/geo.dart';
import 'package:plume_gps/navigation/danger_zones.dart';
import 'package:plume_gps/services/danger_zone_service.dart';

void main() {
  const csv = 'Numéro de radar;Type de radar;Date de mise en service;VMA ;Latitude; Longitude\r\n'
      '12001;ETD;31/10/2011 00:00;70;+45.361;+4.2526\r\n'
      '12002;ETF;31/10/2011 00:00;130;+45.0;+4.0\r\n'
      '12003;ETFR;31/10/2011 00:00;NA;+48.85;+2.35\r\n'
      '12004;ETVM;31/10/2011 00:00;90;+46.0;+5.0\r\n'
      '12005;ETT;31/10/2011 00:00;50;bad;+5.0\r\n';

  test('official list: zone lengths by road, bad rows skipped, type not kept', () {
    final pts = DangerZoneService.parseCsv(csv);
    expect(pts.map((p) => p.lengthM), [2000, 4000, 300, 4000]);
    final back = DangerZoneService.fromJson(DangerZoneService.toJson(pts, date: '2025-12-30'));
    expect(back.date, '2025-12-30');
    expect(back.points, hasLength(4));
  });

  // Straight 20 km route going north along lon 2.0.
  final route = [for (var i = 0; i <= 200; i++) GeoPoint(48.0 + i * 0.0009, 2.0)];
  final cum = cumulativeDistances(route);

  test('a zone contains the control point, never starting or ending exactly at it', () {
    final p = DangerPoint(const GeoPoint(48.09, 2.0001), 2000);
    final t = DangerZoneTracker()..match([p], route, cum);
    expect(t.zones, hasLength(1));
    final z = t.zones.single;
    final at = locateOnRoute(p.location, route, cum).alongM;
    expect(z.lengthM, closeTo(2000, 1));
    expect(at - z.startM, greaterThan(0.19 * 2000));
    expect(z.endM - at, greaterThan(0.14 * 2000));
  });

  test('points off the route are ignored; close zones merge', () {
    final t = DangerZoneTracker()
      ..match([
        DangerPoint(const GeoPoint(48.05, 2.01), 2000), // 700 m away
        DangerPoint(const GeoPoint(48.10, 2.0), 2000),
        DangerPoint(const GeoPoint(48.11, 2.0), 2000), // 1.1 km further: overlaps
      ], route, cum);
    expect(t.zones, hasLength(1));
    expect(t.zones.single.lengthM, greaterThan(2900));
  });

  test('announced once just before entering, with the speed limit; no word about radars', () {
    final t = DangerZoneTracker()..match([DangerPoint(const GeoPoint(48.09, 2.0), 2000)], route, cum);
    final start = t.zones.single.startM;
    expect(t.announcement(start - 1000, 25), isNull);
    final say = t.announcement(start - 100, 25, limitKph: 80)!;
    expect(say, 'Zone de danger sur 2 kilomètres. Limite 80.');
    expect(say.toLowerCase(), isNot(contains('radar')));
    expect(t.announcement(start - 50, 25), isNull);
    expect(t.current(start + 500)!.leftM, closeTo(1500, 1));
    expect(t.current(start - 10), isNull);
    expect(t.next(start - 10)!.inM, closeTo(10, 1));
  });

  test('the bundled list is the official one, recent and complete', () {
    final j = jsonDecode(File('assets/danger_zones.json').readAsStringSync()) as Map<String, dynamic>;
    final data = DangerZoneService.fromJson(j);
    expect(data.date.compareTo('2025-12-01'), greaterThanOrEqualTo(0));
    expect(data.points.length, greaterThan(3000));
    expect('${j['source']}', contains('Ministère de l\'Intérieur'));
  });
}
