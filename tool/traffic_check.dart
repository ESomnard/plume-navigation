// dart run tool/traffic_check.dart — live sensor speeds (Bison Futé), and
// how they apply to a real route (Lyon → Valence, A7).
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:plume_gps/core/geo.dart';
import 'package:plume_gps/models/preferences.dart';
import 'package:plume_gps/navigation/traffic.dart';
import 'package:plume_gps/services/routing_service.dart';
import 'package:plume_gps/services/traffic_speed_service.dart';

Future<void> main() async {
  final all = await TrafficSpeedService().fetch();
  final slow = all.where((s) => s.speedKph < 50).length;
  print('${all.length} capteurs en direct, $slow sous 50 km/h');

  final routes = await RoutingService().route([
    const GeoPoint(45.7485, 4.8467),
    const GeoPoint(44.9334, 4.8924),
  ], const RoutePreferences());
  final r = routes.first;
  final t = TrafficModel.forRoute(r, sensors: all);
  final covered = t.liveCoverage.fold(0.0, (s, c) => s + c.$2 - c.$1);
  print(
    'Lyon → Valence : ${(r.lengthM / 1000).round()} km, ${(r.durationS / 60).round()} min prévues, '
    '${t.liveCoverage.length} capteurs sur la route (${(covered / 1000).toStringAsFixed(1)} km mesurés), '
    'retard ${(t.delayS / 60).toStringAsFixed(1)} min',
  );
  for (final s in t.slowdowns) {
    print(
      '  km ${(s.startM / 1000).toStringAsFixed(1)}–${(s.endM / 1000).toStringAsFixed(1)} : '
      '+${s.delayS.round()} s (${(s.speedRatio * 100).round()} % de la vitesse prévue)',
    );
  }
  exit(0);
}
