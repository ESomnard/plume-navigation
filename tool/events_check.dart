// dart run tool/events_check.dart — parses the live Bison Futé feed.
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:plume_gps/services/traffic_events_service.dart';

Future<void> main() async {
  final all = await TrafficEventsService().fetch();
  final byKind = <String, int>{};
  for (final r in all) {
    byKind[r.kind.label] = (byKind[r.kind.label] ?? 0) + 1;
  }
  print('${all.length} événements en cours : $byKind');
  for (final r in all.take(8)) {
    print('  ${r.kind.label} ${r.location.lat.toStringAsFixed(4)},${r.location.lon.toStringAsFixed(4)} '
        'cap ${r.headingDeg?.round()} — ${r.description}');
  }
  exit(0);
}
