// Rebuilds assets/danger_zones.json from the official list:
//   dart run tool/build_danger_zones.dart
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';

import 'package:plume_gps/services/danger_zone_service.dart';

Future<void> main() async {
  final s = DangerZoneService();
  final release = await s.latestRelease();
  if (release == null) {
    print('Liste introuvable sur data.gouv.fr');
    exit(1);
  }
  final (url, date) = release;
  final pts = await s.download(url);
  final json = DangerZoneService.toJson(pts, date: date);
  File('assets/danger_zones.json').writeAsStringSync(jsonEncode(json));
  final byLen = <int, int>{};
  for (final p in pts) {
    byLen[p.lengthM.round()] = (byLen[p.lengthM.round()] ?? 0) + 1;
  }
  print('${pts.length} zones de danger (liste du $date) : $byLen');
  exit(0);
}
