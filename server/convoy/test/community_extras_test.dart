import 'dart:convert';
import 'dart:io';

import 'package:plume_convoy/convoy_server.dart';
import 'package:test/test.dart';

void main() {
  final t0 = DateTime(2026, 11, 19, 8);
  const box = [2.3, 48.8, 2.4, 48.9];

  group('contributor reliability', () {
    test('reports of someone often proven wrong stay hidden until confirmed', () {
      final s = ReportStore();
      // "x" posts 2 false reports, each removed by two drivers.
      for (var i = 0; i < 2; i++) {
        final r = s.add(who: 'x', type: 'hazard', lat: 48.81 + i * 0.01, lon: 2.31, now: t0).report!;
        s.vote(who: 'a$i', id: r.id, stillThere: false, now: t0);
        s.vote(who: 'b$i', id: r.id, stillThere: false, now: t0);
      }
      expect(s.trustOf('x'), -4);
      final r = s.add(who: 'x', type: 'accident', lat: 48.85, lon: 2.35, now: t0).report!;
      expect(s.inBox(box, t0).$1, isEmpty, reason: 'untrusted: hidden');
      s.vote(who: 'c', id: r.id, stillThere: true, now: t0);
      expect(s.inBox(box, t0).$1, hasLength(1), reason: 'confirmed by another driver');
      expect(s.trustOf('x'), -3);
    });

    test('a normal contributor is shown right away', () {
      final s = ReportStore();
      s.add(who: 'y', type: 'accident', lat: 48.85, lon: 2.35, now: t0);
      expect(s.inBox(box, t0).$1, hasLength(1));
    });
  });

  group('FuelPriceStore', () {
    test('median of drivers, one report per driver, 3-day life', () {
      final f = FuelPriceStore();
      expect(f.add(who: 'a', station: '75001001', fuel: 'gazole', price: 1.80, now: t0), isNull);
      expect(f.add(who: 'b', station: '75001001', fuel: 'gazole', price: 1.90, now: t0), isNull);
      expect(f.add(who: 'c', station: '75001001', fuel: 'gazole', price: 1.85, now: t0), isNull);
      // "a" corrects their price: replaces, does not add.
      f.add(who: 'a', station: '75001001', fuel: 'gazole', price: 1.84, now: t0);
      final p = f.forStations(['75001001'], t0).single;
      expect(p['price'], 1.85);
      expect(p['n'], 3);
      expect(f.forStations(['75001001'], t0.add(const Duration(days: 4))), isEmpty);
    });

    test('rejects absurd input', () {
      final f = FuelPriceStore();
      expect(f.add(who: 'a', station: '75001001', fuel: 'gazole', price: 0.1, now: t0), isNotNull);
      expect(f.add(who: 'a', station: '75001001', fuel: 'kerosene', price: 1.8, now: t0), isNotNull);
      expect(f.add(who: 'a', station: '<script>', fuel: 'gazole', price: 1.8, now: t0), isNotNull);
    });

    test('rate limited per driver', () {
      final f = FuelPriceStore(maxPerIpPerHour: 2);
      expect(f.add(who: 'a', station: '75001001', fuel: 'gazole', price: 1.8, now: t0), isNull);
      expect(f.add(who: 'a', station: '75001002', fuel: 'gazole', price: 1.8, now: t0), isNull);
      expect(f.add(who: 'a', station: '75001003', fuel: 'gazole', price: 1.8, now: t0), contains('Trop'));
    });
  });

  group('HTTP', () {
    late ConvoyServer server;
    setUp(() async => server = await ConvoyServer.start(port: 0));
    tearDown(() => server.close());

    Future<(int, String)> call(String method, String path, [Map<String, dynamic>? body]) async {
      final c = HttpClient();
      final req = await c.open(method, '127.0.0.1', server.port, path);
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }
      final res = await req.close();
      final text = await utf8.decodeStream(res);
      c.close();
      return (res.statusCode, text);
    }

    test('fuel prices round trip', () async {
      final (st, _) = await call('POST', '/v1/fuel', {'station': '91000123', 'fuel': 'e10', 'price': 1.739});
      expect(st, 201);
      final (st2, body) = await call('GET', '/v1/fuel?stations=91000123,91000124');
      expect(st2, 200);
      final prices = (jsonDecode(body) as Map)['prices'] as List;
      expect(prices.single['price'], 1.739);
      expect(prices.single['fuel'], 'e10');
    });

    test('invite page links to the app, and refuses bad codes', () async {
      final (st, html) = await call('GET', '/j/ABC234');
      expect(st, 200);
      expect(html, contains('plumegps://join?code=ABC234&amp;server='));
      expect(html, contains('ABC-234'));
      final (bad, _) = await call('GET', '/j/%3Cb%3E');
      expect(bad, 404);
    });
  });
}
