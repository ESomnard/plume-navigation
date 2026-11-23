/// Plume GPS convoy server.
///
/// Privacy rules (README "Convoy mode specifics"):
/// - positions live in memory only, never written to disk or logs;
/// - a room expires on its own (12 h) and disappears 15 min after the last
///   member left;
/// - no account: a 6-character code is enough to join; the creator gets a
///   secret host token to set the destination and end the convoy;
/// - a member can pause sharing or leave at any time; their position is
///   dropped immediately.
///
/// Protocol: JSON text frames over a WebSocket at
/// `/v1/rooms/<CODE>/ws?name=<name>[&host=<token>]`.
///   client -> server: {"t":"pos","lat","lon","spd","hdg"} | {"t":"pause"} |
///                     {"t":"resume"} | {"t":"dest","name","lat","lon"} |
///                     {"t":"end"} (host only)
///   server -> client: {"t":"welcome","you","room","expiresAt","host"} |
///                     {"t":"state","members":[...],"dest"} |
///                     {"t":"ended"} | {"t":"error","msg"}
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'fuel_prices.dart';
import 'reports.dart';

export 'fuel_prices.dart';
export 'reports.dart';

class ConvoyLimits {
  const ConvoyLimits({
    this.maxMembers = 10,
    this.roomTtl = const Duration(hours: 12),
    this.emptyRoomGrace = const Duration(minutes: 15),
    this.minPositionInterval = const Duration(milliseconds: 900),
    this.roomsPerIpPerHour = 20,
    this.badJoinsPerIpPer10Min = 30,
    this.maxNameLength = 24,
  });

  final int maxMembers;
  final Duration roomTtl;
  final Duration emptyRoomGrace;
  final Duration minPositionInterval;
  final int roomsPerIpPerHour;
  final int badJoinsPerIpPer10Min;
  final int maxNameLength;
}

/// Member colors, assigned in order so each car is easy to tell apart.
const memberColors = [
  '#2F80ED',
  '#FF6B57',
  '#16A37F',
  '#9B51E0',
  '#F2994A',
  '#EB5757',
  '#2D9CDB',
  '#6FCF97',
  '#BB6BD9',
  '#F2C94C',
];

class _Member {
  _Member(this.id, this.name, this.color, this.socket, {required this.isHost});

  final String id;
  final String name;
  final String color;
  final WebSocket socket;
  final bool isHost;
  bool sharing = true;
  double? lat, lon, speed, heading;
  DateTime? posAt;
  DateTime lastAccepted = DateTime.fromMillisecondsSinceEpoch(0);

  Map<String, dynamic> toJson(DateTime now) => {
    'id': id,
    'name': name,
    'color': color,
    'host': isHost,
    'sharing': sharing,
    if (sharing && lat != null) ...{
      'lat': lat,
      'lon': lon,
      'spd': speed,
      'hdg': heading,
      'age': now.difference(posAt!).inSeconds,
    },
  };
}

class _Room {
  _Room(this.code, this.hostToken, this.createdAt, this.expiresAt) : emptySince = createdAt;

  final String code;
  final String hostToken;
  final DateTime createdAt;
  final DateTime expiresAt;
  final Map<String, _Member> members = {};
  Map<String, dynamic>? destination;

  /// Server clock (injectable in tests), not the wall clock.
  DateTime emptySince;
  int colorIndex = 0;
}

/// Sliding-window counter per key (IP), for simple rate limiting.
class _RateLimiter {
  _RateLimiter(this.max, this.window);
  final int max;
  final Duration window;
  final Map<String, List<DateTime>> _hits = {};

  bool allow(String key, DateTime now) {
    final list = _hits.putIfAbsent(key, () => []);
    list.removeWhere((t) => now.difference(t) > window);
    if (list.length >= max) return false;
    list.add(now);
    return true;
  }

  void sweep(DateTime now) {
    _hits.removeWhere((_, l) {
      l.removeWhere((t) => now.difference(t) > window);
      return l.isEmpty;
    });
  }
}

class ConvoyServer {
  ConvoyServer._(this._http, this.limits, this._now)
    : _createLimiter = _RateLimiter(limits.roomsPerIpPerHour, const Duration(hours: 1)),
      _badJoinLimiter = _RateLimiter(limits.badJoinsPerIpPer10Min, const Duration(minutes: 10));

  final HttpServer _http;
  final ConvoyLimits limits;
  final DateTime Function() _now;
  final Map<String, _Room> _rooms = {};
  final _RateLimiter _createLimiter;
  final _RateLimiter _badJoinLimiter;
  final _random = Random.secure();
  Timer? _sweeper;

  /// Community road reports (see reports.dart).
  final reports = ReportStore();

  /// Community fuel prices (see fuel_prices.dart).
  final fuelPrices = FuelPriceStore();

  /// Random per-process salt: reporters are identified by a hash of their
  /// IP, kept in memory only, never the IP itself.
  late final String _salt = _randomString('abcdefghijklmnopqrstuvwxyz0123456789', 16);
  String _who(HttpRequest req) => (Object.hash(_salt, _ip(req))).toRadixString(36);

  int get port => _http.port;
  int get roomCount => _rooms.length;

  static const _codeAlphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789'; // no 0/O, 1/I/L

  static Future<ConvoyServer> start({
    int port = 8090,
    Object? address,
    ConvoyLimits limits = const ConvoyLimits(),
    DateTime Function()? now,
  }) async {
    final http = await HttpServer.bind(address ?? InternetAddress.loopbackIPv4, port);
    final server = ConvoyServer._(http, limits, now ?? DateTime.now);
    http.listen(server._handle, onError: (_) {});
    server._sweeper = Timer.periodic(const Duration(minutes: 1), (_) => server.sweep());
    return server;
  }

  Future<void> close() async {
    _sweeper?.cancel();
    for (final r in _rooms.values.toList()) {
      await _endRoom(r);
    }
    await _http.close(force: true);
  }

  /// Removes expired and long-empty rooms. Called every minute.
  void sweep() {
    final now = _now();
    for (final r in _rooms.values.toList()) {
      final expired = now.isAfter(r.expiresAt);
      final abandoned = r.members.isEmpty && now.difference(r.emptySince) > limits.emptyRoomGrace;
      if (expired || abandoned) unawaited(_endRoom(r));
    }
    reports.sweep(now);
    fuelPrices.sweep(now);
    _createLimiter.sweep(now);
    _badJoinLimiter.sweep(now);
  }

  String _randomString(String alphabet, int length) =>
      List.generate(length, (_) => alphabet[_random.nextInt(alphabet.length)]).join();

  String _ip(HttpRequest req) => req.connectionInfo?.remoteAddress.address ?? 'unknown';

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    res.headers.set('Cache-Control', 'no-store');
    try {
      final segments = req.uri.pathSegments;
      if (req.method == 'GET' && req.uri.path == '/health') {
        return await _json(res, 200, {"ok": true});
      }
      if (req.method == 'POST' && req.uri.path == '/v1/rooms') {
        return await _createRoom(req);
      }
      if (req.uri.path == '/v1/fuel' && req.method == 'GET') return await _listFuel(req);
      if (req.uri.path == '/v1/fuel' && req.method == 'POST') return await _addFuel(req);
      if (req.method == 'GET' && segments.length == 2 && segments[0] == 'j') return await _invitePage(req, segments[1]);
      if (req.uri.path == '/v1/reports' && req.method == 'GET') return await _listReports(req);
      if (req.uri.path == '/v1/reports' && req.method == 'POST') return await _addReport(req);
      if (segments.length == 4 &&
          segments[0] == 'v1' &&
          segments[1] == 'reports' &&
          segments[3] == 'vote' &&
          req.method == 'POST') {
        return await _voteReport(req, segments[2]);
      }
      if (segments.length == 4 && segments[0] == 'v1' && segments[1] == 'rooms' && segments[3] == 'ws') {
        return await _join(req, segments[2].toUpperCase());
      }
      return await _json(res, 404, {'error': 'not found'});
    } catch (_) {
      // Never echo internals (or positions) into logs or responses.
      try {
        await _json(res, 500, {'error': 'internal error'});
      } catch (_) {}
    }
  }

  Future<Map<String, dynamic>?> _readJson(HttpRequest req) async {
    final chunks = <int>[];
    await for (final c in req) {
      chunks.addAll(c);
      if (chunks.length > 4096) return null;
    }
    try {
      final v = jsonDecode(utf8.decode(chunks));
      return v is Map<String, dynamic> ? v : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _listFuel(HttpRequest req) async {
    final ids = (req.uri.queryParameters['stations'] ?? '').split(',').where((s) => s.isNotEmpty).toSet();
    if (ids.isEmpty || ids.length > 100) return _json(req.response, 400, {'error': 'stations=id1,id2… (100 max)'});
    return _json(req.response, 200, {'prices': fuelPrices.forStations(ids, _now())});
  }

  Future<void> _addFuel(HttpRequest req) async {
    final body = await _readJson(req);
    if (body == null) return _json(req.response, 400, {'error': 'JSON attendu'});
    final err = fuelPrices.add(
      who: _who(req),
      station: body['station'],
      fuel: body['fuel'],
      price: body['price'],
      now: _now(),
    );
    if (err != null) return _json(req.response, err.startsWith('Trop') ? 429 : 400, {'error': err});
    return _json(req.response, 201, {'ok': true});
  }

  /// Clickable invite (https://server/j/ABC234): opens the app, or tells
  /// how to join with the code. No tracking, no external resources.
  Future<void> _invitePage(HttpRequest req, String rawCode) async {
    final code = rawCode.toUpperCase().replaceAll('-', '');
    final res = req.response;
    if (!RegExp('^[$_codeAlphabet]{6}\$').hasMatch(code)) {
      res.statusCode = 404;
      res.headers.contentType = ContentType.html;
      res.write('<!doctype html><meta charset="utf-8"><p>Invitation invalide.</p>');
      return res.close();
    }
    final proto = req.headers.value('x-forwarded-proto') ?? 'http';
    final host = req.headers.value('host') ?? 'localhost:$port';
    final server = Uri.encodeComponent('$proto://$host');
    final link = 'plumegps://join?code=$code&server=$server';
    final shown = '${code.substring(0, 3)}-${code.substring(3)}';
    final open = _rooms.containsKey(code);
    res.headers.contentType = ContentType.html;
    res.headers.set('Content-Security-Policy', "default-src 'none'; style-src 'unsafe-inline'");
    res.headers.set('Referrer-Policy', 'no-referrer');
    res.write('''<!doctype html>
<html lang="fr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Convoi Plume GPS</title>
<style>
body{margin:0;font-family:system-ui,sans-serif;background:#F4F1FA;color:#1E1B2E;display:flex;min-height:100vh;align-items:center;justify-content:center}
main{background:#fff;border-radius:24px;padding:28px;max-width:360px;margin:16px;text-align:center;box-shadow:0 8px 30px rgba(60,40,120,.12)}
.code{font-size:40px;font-weight:900;letter-spacing:4px;margin:12px 0}
a.btn{display:block;background:#6C4DF5;color:#fff;text-decoration:none;font-weight:700;padding:16px;border-radius:16px;margin-top:16px}
p{color:#5B5670;line-height:1.4}
</style></head><body><main>
<h1>Rejoindre le convoi</h1>
${open ? '' : '<p><b>Ce convoi est terminé ou pas encore ouvert.</b></p>'}
<div class="code">$shown</div>
<a class="btn" href="${link.replaceAll('&', '&amp;')}">Ouvrir dans Plume GPS</a>
<p>Sinon, ouvrez Plume GPS &gt; Convoi &gt; Rejoindre et saisissez ce code.</p>
<p style="font-size:12px">Votre position n'est partagée qu'avec ce convoi, et effacée dès que vous le quittez.</p>
</main></body></html>''');
    return res.close();
  }

  Future<void> _listReports(HttpRequest req) async {
    final box = (req.uri.queryParameters['bbox'] ?? '').split(',').map(double.tryParse).toList();
    if (box.any((v) => v == null)) return _json(req.response, 400, {'error': 'bbox invalide'});
    final now = _now();
    final (list, err) = reports.inBox(box.cast<double>(), now);
    if (err != null) return _json(req.response, 400, {'error': err});
    return _json(req.response, 200, {
      'reports': [for (final r in list) r.toJson(now)],
    });
  }

  Future<void> _addReport(HttpRequest req) async {
    final body = await _readJson(req);
    if (body == null) return _json(req.response, 400, {'error': 'JSON attendu'});
    final now = _now();
    final r = reports.add(
      who: _who(req),
      type: body['type'],
      lat: body['lat'],
      lon: body['lon'],
      heading: body['hdg'],
      now: now,
    );
    if (r.report == null) return _json(req.response, r.status, {'error': r.error});
    return _json(req.response, r.status, {...r.report!.toJson(now), 'merged': r.merged});
  }

  Future<void> _voteReport(HttpRequest req, String id) async {
    final body = await _readJson(req);
    if (body == null || body['still'] is! bool) return _json(req.response, 400, {'error': '{"still": bool} attendu'});
    final now = _now();
    final r = reports.vote(who: _who(req), id: id, stillThere: body['still'] as bool, now: now);
    if (r.error != null) return _json(req.response, r.status, {'error': r.error});
    return _json(req.response, 200, {'removed': r.report == null, if (r.report != null) ...r.report!.toJson(now)});
  }

  Future<void> _createRoom(HttpRequest req) async {
    final now = _now();
    if (!_createLimiter.allow(_ip(req), now)) {
      return _json(req.response, 429, {'error': 'Trop de convois créés. Réessayez plus tard.'});
    }
    String code;
    do {
      code = _randomString(_codeAlphabet, 6);
    } while (_rooms.containsKey(code));
    final token = _randomString('abcdefghijklmnopqrstuvwxyz0123456789', 32);
    final room = _Room(code, token, now, now.add(limits.roomTtl));
    _rooms[code] = room;
    return _json(req.response, 201, {
      'code': code,
      'hostToken': token,
      'expiresAt': room.expiresAt.toUtc().toIso8601String(),
    });
  }

  Future<void> _join(HttpRequest req, String code) async {
    final now = _now();
    final room = _rooms[code];
    if (room == null || now.isAfter(room.expiresAt)) {
      if (!_badJoinLimiter.allow(_ip(req), now)) {
        return _json(req.response, 429, {'error': 'Trop d\'essais. Réessayez plus tard.'});
      }
      return _json(req.response, 404, {'error': 'Convoi introuvable ou terminé.'});
    }
    if (room.members.length >= limits.maxMembers) {
      return _json(req.response, 409, {'error': 'Convoi complet (${limits.maxMembers} véhicules).'});
    }
    if (!WebSocketTransformer.isUpgradeRequest(req)) {
      return _json(req.response, 426, {'error': 'WebSocket attendu'});
    }
    final rawName = (req.uri.queryParameters['name'] ?? '').trim();
    final name = rawName.isEmpty
        ? 'Véhicule ${room.members.length + 1}'
        : rawName.substring(0, min(rawName.length, limits.maxNameLength));
    final isHost = req.uri.queryParameters['host'] == room.hostToken;

    final socket = await WebSocketTransformer.upgrade(req);
    socket.pingInterval = const Duration(seconds: 20);
    final id = _randomString('abcdefghijklmnopqrstuvwxyz0123456789', 10);
    final member = _Member(id, name, memberColors[room.colorIndex++ % memberColors.length], socket, isHost: isHost);
    room.members[id] = member;

    _send(member, {
      't': 'welcome',
      'you': id,
      'room': room.code,
      'host': isHost,
      'expiresAt': room.expiresAt.toUtc().toIso8601String(),
    });
    _broadcast(room);

    socket.listen(
      (data) => _onMessage(room, member, data),
      onDone: () => _leave(room, member),
      onError: (_) => _leave(room, member),
      cancelOnError: true,
    );
  }

  void _onMessage(_Room room, _Member m, Object? data) {
    if (data is! String || data.length > 2048) return;
    final Map<String, dynamic> msg;
    try {
      msg = jsonDecode(data) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    final now = _now();
    switch (msg['t']) {
      case 'pos':
        if (!m.sharing) return;
        if (now.difference(m.lastAccepted) < limits.minPositionInterval) return;
        final lat = _num(msg['lat']), lon = _num(msg['lon']);
        if (lat == null || lon == null || lat.abs() > 90 || lon.abs() > 180) return;
        m
          ..lat = lat
          ..lon = lon
          ..speed = _num(msg['spd'])?.clamp(0, 100).toDouble()
          ..heading = _num(msg['hdg'])?.remainder(360).toDouble()
          ..posAt = now
          ..lastAccepted = now;
        _broadcast(room);
      case 'pause':
        m
          ..sharing = false
          ..lat = null
          ..lon = null
          ..speed = null
          ..heading = null
          ..posAt = null;
        _broadcast(room);
      case 'resume':
        m.sharing = true;
        _broadcast(room);
      case 'dest':
        if (!m.isHost) return _send(m, {'t': 'error', 'msg': 'Seul l\'organisateur choisit la destination.'});
        final lat = _num(msg['lat']), lon = _num(msg['lon']);
        if (lat == null || lon == null) return;
        final name = '${msg['name'] ?? ''}';
        room.destination = {'name': name.substring(0, min(name.length, 80)), 'lat': lat, 'lon': lon};
        _broadcast(room);
      case 'end':
        if (m.isHost) unawaited(_endRoom(room));
    }
  }

  static double? _num(Object? v) => v is num && v.isFinite ? v.toDouble() : null;

  void _leave(_Room room, _Member m) {
    if (room.members.remove(m.id) == null) return;
    if (room.members.isEmpty) room.emptySince = _now();
    _broadcast(room);
  }

  Future<void> _endRoom(_Room room) async {
    _rooms.remove(room.code);
    final members = room.members.values.toList();
    room.members.clear();
    for (final m in members) {
      _send(m, {'t': 'ended'});
      await m.socket.close(WebSocketStatus.normalClosure);
    }
  }

  void _broadcast(_Room room) {
    final now = _now();
    final state = jsonEncode({
      't': 'state',
      'members': [for (final m in room.members.values) m.toJson(now)],
      'dest': room.destination,
    });
    for (final m in room.members.values) {
      if (m.socket.readyState == WebSocket.open) m.socket.add(state);
    }
  }

  void _send(_Member m, Map<String, dynamic> msg) {
    if (m.socket.readyState == WebSocket.open) m.socket.add(jsonEncode(msg));
  }

  Future<void> _json(HttpResponse res, int status, Map<String, dynamic> body) async {
    res
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body));
    await res.close();
  }
}
