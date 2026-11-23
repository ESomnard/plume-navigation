import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:plume_convoy/convoy_server.dart';
import 'package:test/test.dart';

/// A test client: connects and collects decoded messages.
class Client {
  Client._(this.socket) {
    socket.listen((d) => _messages.add(jsonDecode(d as String) as Map<String, dynamic>), onDone: () => closed = true);
  }

  final WebSocket socket;
  final _messages = StreamController<Map<String, dynamic>>.broadcast();
  final List<Map<String, dynamic>> received = [];
  bool closed = false;

  static Future<Client> join(int port, String code, {String name = 'A', String? host}) async {
    final q = 'name=${Uri.encodeQueryComponent(name)}${host == null ? '' : '&host=$host'}';
    final ws = await WebSocket.connect('ws://127.0.0.1:$port/v1/rooms/$code/ws?$q');
    final c = Client._(ws);
    c._messages.stream.listen(c.received.add);
    return c;
  }

  void send(Map<String, dynamic> m) => socket.add(jsonEncode(m));

  /// Waits for the next message matching [test].
  Future<Map<String, dynamic>> next(bool Function(Map<String, dynamic>) test) =>
      _messages.stream.firstWhere(test).timeout(const Duration(seconds: 3));

  Future<Map<String, dynamic>> nextState(bool Function(List<dynamic> members) test) =>
      next((m) => m['t'] == 'state' && test(m['members'] as List));
}

Future<Map<String, dynamic>> createRoom(int port) async {
  final http = HttpClient();
  final req = await http.post('127.0.0.1', port, '/v1/rooms');
  final res = await req.close();
  final body = jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
  http.close();
  return {...body, 'status': res.statusCode};
}

Future<int> joinStatus(int port, String code) async {
  final http = HttpClient();
  final req = await http.get('127.0.0.1', port, '/v1/rooms/$code/ws');
  final res = await req.close();
  await res.drain<void>();
  http.close();
  return res.statusCode;
}

void main() {
  late ConvoyServer server;
  var now = DateTime(2026, 11, 18, 9);

  setUp(() async {
    now = DateTime(2026, 11, 18, 9);
    server = await ConvoyServer.start(
      port: 0,
      now: () => now,
      limits: const ConvoyLimits(maxMembers: 3, roomsPerIpPerHour: 5, minPositionInterval: Duration.zero),
    );
  });
  tearDown(() => server.close());

  test('create a room, two cars share positions', () async {
    final room = await createRoom(server.port);
    expect(room['status'], 201);
    final code = room['code'] as String;
    expect(code, matches(RegExp(r'^[A-Z2-9]{6}$')));

    final a = await Client.join(server.port, code, name: 'Alex', host: room['hostToken'] as String);
    final welcome = await a.next((m) => m['t'] == 'welcome');
    expect(welcome['host'], isTrue);

    final b = await Client.join(server.port, code.toLowerCase(), name: 'Camille');
    await a.nextState((m) => m.length == 2);

    b.send({'t': 'pos', 'lat': 48.85, 'lon': 2.35, 'spd': 20, 'hdg': 90});
    final s = await a.nextState((m) => m.any((x) => x['name'] == 'Camille' && x['lat'] == 48.85));
    final camille = (s['members'] as List).firstWhere((x) => x['name'] == 'Camille');
    expect(camille['host'], isFalse);
    expect(camille['color'], isNot((s['members'] as List).first['color']));
  });

  test('pausing drops the position immediately; leaving removes the member', () async {
    final code = (await createRoom(server.port))['code'] as String;
    final a = await Client.join(server.port, code, name: 'A');
    final b = await Client.join(server.port, code, name: 'B');
    b.send({'t': 'pos', 'lat': 48.0, 'lon': 2.0});
    await a.nextState((m) => m.any((x) => x['lat'] == 48.0));

    b.send({'t': 'pause'});
    final paused = await a.nextState((m) => m.any((x) => x['name'] == 'B' && x['sharing'] == false));
    final bState = (paused['members'] as List).firstWhere((x) => x['name'] == 'B');
    expect(bState.containsKey('lat'), isFalse);

    // Positions sent while paused are ignored.
    b.send({'t': 'pos', 'lat': 47.0, 'lon': 2.0});
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(a.received.last['members'].toString(), isNot(contains('47.0')));

    await b.socket.close();
    await a.nextState((m) => m.length == 1);
  });

  test('only the host sets the destination or ends the convoy', () async {
    final room = await createRoom(server.port);
    final code = room['code'] as String;
    final host = await Client.join(server.port, code, name: 'H', host: room['hostToken'] as String);
    final guest = await Client.join(server.port, code, name: 'G');
    await host.nextState((m) => m.length == 2);

    guest.send({'t': 'dest', 'name': 'Nope', 'lat': 1, 'lon': 1});
    await guest.next((m) => m['t'] == 'error');

    host.send({'t': 'dest', 'name': 'Plage', 'lat': 43.5, 'lon': 7.0});
    final s = await guest.next((m) => m['t'] == 'state' && m['dest'] != null);
    expect(s['dest']['name'], 'Plage');

    guest.send({'t': 'end'}); // ignored
    host.send({'t': 'end'});
    await guest.next((m) => m['t'] == 'ended');
    expect(server.roomCount, 0);
  });

  test('unknown code, full room, wrong host token', () async {
    expect(await joinStatus(server.port, 'ZZZZZZ'), 404);
    final room = await createRoom(server.port);
    final code = room['code'] as String;
    final fake = await Client.join(server.port, code, name: 'X', host: 'not-the-token');
    expect((await fake.next((m) => m['t'] == 'welcome'))['host'], isFalse);
    await Client.join(server.port, code);
    await Client.join(server.port, code);
    expect(await joinStatus(server.port, code), 409);
  });

  test('rooms expire, and empty rooms are cleaned up', () async {
    final code = (await createRoom(server.port))['code'] as String;
    final a = await Client.join(server.port, code);
    await a.next((m) => m['t'] == 'welcome');
    now = now.add(const Duration(hours: 13));
    server.sweep();
    await a.next((m) => m['t'] == 'ended');
    expect(server.roomCount, 0);

    await createRoom(server.port);
    expect(server.roomCount, 1);
    now = now.add(const Duration(minutes: 16));
    server.sweep();
    expect(server.roomCount, 0);
  });

  test('room creation is rate limited per IP', () async {
    for (var i = 0; i < 5; i++) {
      expect((await createRoom(server.port))['status'], 201);
    }
    expect((await createRoom(server.port))['status'], 429);
  });

  test('garbage input is ignored', () async {
    final code = (await createRoom(server.port))['code'] as String;
    final a = await Client.join(server.port, code);
    await a.next((m) => m['t'] == 'welcome');
    a.socket.add('not json');
    a.socket.add(jsonEncode({'t': 'pos', 'lat': 999, 'lon': 2}));
    a.socket.add('x' * 5000);
    a.send({'t': 'pos', 'lat': 45.0, 'lon': 5.0});
    await a.nextState((m) => m.single['lat'] == 45.0);
  });
}
