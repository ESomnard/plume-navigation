// End-to-end check of the convoy client against a running server:
//   (cd server/convoy && dart run bin/server.dart) &
//   dart run tool/convoy_check.dart [http://127.0.0.1:8090]
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:io';

import 'package:plume_gps/core/geo.dart';
import 'package:plume_gps/models/place.dart';
import 'package:plume_gps/models/road_report.dart';
import 'package:plume_gps/services/convoy_service.dart';
import 'package:plume_gps/services/report_service.dart';

Future<void> main(List<String> args) async {
  final url = args.isNotEmpty ? args.first : 'http://127.0.0.1:8090';
  final svc = ConvoyService();
  final room = await svc.createRoom(url);
  print('room ${ConvoyService.displayCode(room.code)}');

  final alex = await svc.connect(url, room.code, name: 'Alex', hostToken: room.hostToken);
  final cam = await svc.connect(url, room.code.toLowerCase(), name: 'Camille');
  final camStates = <ConvoyStateMessage>[];
  cam.messages.listen((m) {
    if (m is ConvoyStateMessage) camStates.add(m);
  });

  alex.sendPosition(const GeoPoint(48.8566, 2.3522), speedMps: 12, headingDeg: 90);
  alex.setDestination(const Place(name: 'Versailles', location: GeoPoint(48.8049, 2.1204)));
  await Future<void>.delayed(const Duration(milliseconds: 500));

  final last = camStates.last.state;
  final a = last.members.firstWhere((m) => m.name == 'Alex');
  print('Camille sees ${last.members.length} vehicles; Alex at ${a.position}, host=${a.isHost}; dest=${last.destination?.name}');

  try {
    await svc.connect(url, 'ZZZZZZ', name: 'X');
  } on ConvoyException catch (e) {
    print('bad code -> $e');
  }

  alex.end();
  final ended = await cam.messages.firstWhere((m) => m is ConvoyEnded).timeout(const Duration(seconds: 3));
  print('Camille notified: ${ended.runtimeType}');
  final reports = ReportService();
  final added = await reports.add(url, ReportKind.accident, const GeoPoint(48.85, 2.35), headingDeg: 90);
  final listed = await reports.list(url, [48.8, 2.3, 48.9, 2.4]);
  await reports.vote(url, added.report!.id, stillThere: true);
  print('report: added ${added.report?.kind.label}, listed ${listed.map((r) => r.kind.label).toList()}');

  exit(last.members.length == 2 && a.position != null && last.destination != null ? 0 : 1);
}
