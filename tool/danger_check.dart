// dart run tool/danger_check.dart — danger zones on a real route.
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';

import 'package:plume_gps/core/format.dart';
import 'package:plume_gps/core/geo.dart';
import 'package:plume_gps/models/preferences.dart';
import 'package:plume_gps/navigation/danger_zones.dart';
import 'package:plume_gps/services/danger_zone_service.dart';
import 'package:plume_gps/services/routing_service.dart';

Future<void> main() async {
  final data = DangerZoneService.fromJson(jsonDecode(File('assets/danger_zones.json').readAsStringSync()));
  print('Liste intégrée : ${data.points.length} points, ${data.date}');
  final latest = await DangerZoneService().latestRelease();
  print('Dernière liste publiée sur data.gouv.fr : ${latest?.$2}');
  for (final (name, a, b) in [
    ('Paris → Fontainebleau', const GeoPoint(48.8566, 2.3522), const GeoPoint(48.4047, 2.7016)),
    ('Paris → Lyon', const GeoPoint(48.8566, 2.3522), const GeoPoint(45.764, 4.8357)),
  ]) {
    final r = (await RoutingService().route([a, b], const RoutePreferences())).first;
    final cum = cumulativeDistances(r.shape);
    final sw = Stopwatch()..start();
    final t = DangerZoneTracker()..match(data.points, r.shape, cum);
    print('$name (${formatDistance(r.lengthM)}) : ${t.zones.length} zones de danger, calcul ${sw.elapsedMilliseconds} ms');
    for (final z in t.zones.take(4)) {
      print('  - à ${formatDistance(z.startM)} du départ, sur ${formatDistance(z.lengthM)}');
    }
  }
  exit(0);
}
