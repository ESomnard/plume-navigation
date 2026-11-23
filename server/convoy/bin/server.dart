import 'dart:io';

import 'package:plume_convoy/convoy_server.dart';

/// Usage: dart run bin/server.dart [port]   (default 8090, or $PORT)
Future<void> main(List<String> args) async {
  final port = int.tryParse(args.isNotEmpty ? args.first : Platform.environment['PORT'] ?? '') ?? 8090;
  final server = await ConvoyServer.start(port: port, address: InternetAddress.anyIPv4);
  stdout.writeln('Plume convoy server on :${server.port} (positions in memory only)');
  ProcessSignal.sigint.watch().listen((_) async {
    await server.close();
    exit(0);
  });
}
