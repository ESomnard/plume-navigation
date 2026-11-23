import 'dart:convert';
import 'dart:io';

import 'package:plume_convoy/convoy_server.dart';
import 'package:test/test.dart';

void main() {
  final t0 = DateTime(2026, 11, 18, 8);

  group('ReportStore', () {
    test('reports expire after their lifetime', () {
      final s = ReportStore();
      s.add(who: 'a', type: 'accident', lat: 48.85, lon: 2.35, now: t0);
      expect(s.inBox([2.3, 48.8, 2.4, 48.9], t0.add(const Duration(minutes: 44))).$1, hasLength(1));
      expect(s.inBox([2.3, 48.8, 2.4, 48.9], t0.add(const Duration(minutes: 46))).$1, isEmpty);
    });

    test('same thing reported nearby by someone else = confirmation, extends life', () {
      final s = ReportStore();
      final first = s.add(who: 'a', type: 'accident', lat: 48.85, lon: 2.35, now: t0).report!;
      final again = s.add(who: 'b', type: 'accident', lat: 48.8505, lon: 2.3502, now: t0.add(const Duration(minutes: 20)));
      expect(again.merged, isTrue);
      expect(again.report!.id, first.id);
      expect(again.report!.confirmations, 2);
      expect(s.count, 1);
      // 45 min + 22.5 min
      expect(s.inBox([2.3, 48.8, 2.4, 48.9], t0.add(const Duration(minutes: 60))).$1, hasLength(1));
    });

    test('no self-confirmation, no double vote', () {
      final s = ReportStore();
      final r = s.add(who: 'a', type: 'hazard', lat: 48.85, lon: 2.35, now: t0).report!;
      s.add(who: 'a', type: 'hazard', lat: 48.85, lon: 2.35, now: t0);
      s.vote(who: 'a', id: r.id, stillThere: true, now: t0);
      expect(r.confirmations, 1);
      s.vote(who: 'b', id: r.id, stillThere: true, now: t0);
      s.vote(who: 'b', id: r.id, stillThere: true, now: t0);
      expect(r.confirmations, 2);
    });

    test('two "gone" votes remove it', () {
      final s = ReportStore();
      final r = s.add(who: 'a', type: 'traffic', lat: 48.85, lon: 2.35, now: t0).report!;
      s.vote(who: 'b', id: r.id, stillThere: false, now: t0);
      expect(s.count, 1);
      final res = s.vote(who: 'c', id: r.id, stillThere: false, now: t0);
      expect(res.report, isNull);
      expect(s.count, 0);
    });

    test('rejects bad input, police-like types and huge boxes; rate limited', () {
      final s = ReportStore(maxPerIpPerHour: 2);
      expect(s.add(who: 'a', type: 'police', lat: 48.8, lon: 2.3, now: t0).status, 400);
      expect(s.add(who: 'a', type: 'hazard', lat: 999, lon: 2.3, now: t0).status, 400);
      expect(s.inBox([0, 40, 10, 50], t0).$2, isNotNull);
      s.add(who: 'a', type: 'hazard', lat: 48.80, lon: 2.30, now: t0);
      s.add(who: 'a', type: 'hazard', lat: 48.90, lon: 2.30, now: t0);
      expect(s.add(who: 'a', type: 'hazard', lat: 49.00, lon: 2.30, now: t0).status, 429);
    });
  });

  test('HTTP: report, list, vote', () async {
    final server = await ConvoyServer.start(port: 0);
    addTearDown(server.close);
    final http = HttpClient();
    Future<(int, Map<String, dynamic>)> call(String method, String path, [Object? body]) async {
      final req = await http.openUrl(method, Uri.parse('http://127.0.0.1:${server.port}$path'));
      if (body != null) req.write(jsonEncode(body));
      final res = await req.close();
      return (res.statusCode, jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>);
    }

    final (st, created) = await call('POST', '/v1/reports', {'type': 'roadworks', 'lat': 48.85, 'lon': 2.35});
    expect(st, 201);
    final (_, list) = await call('GET', '/v1/reports?bbox=2.3,48.8,2.4,48.9');
    expect((list['reports'] as List).single['type'], 'roadworks');
    final (vs, _) = await call('POST', '/v1/reports/${created['id']}/vote', {'still': true});
    expect(vs, 200);
    expect((await call('GET', '/v1/reports?bbox=1,2,3')).$1, 400);
    http.close();
  });
}
