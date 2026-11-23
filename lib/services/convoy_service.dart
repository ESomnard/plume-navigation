import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../config.dart';
import '../core/geo.dart';
import '../models/convoy.dart';
import '../models/place.dart';

class ConvoyException implements Exception {
  ConvoyException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// What the server tells us.
sealed class ConvoyMessage {}

class ConvoyWelcome extends ConvoyMessage {
  ConvoyWelcome(this.memberId, this.isHost, this.expiresAt);
  final String memberId;
  final bool isHost;
  final DateTime? expiresAt;
}

class ConvoyStateMessage extends ConvoyMessage {
  ConvoyStateMessage(this.state);
  final ConvoyState state;
}

class ConvoyEnded extends ConvoyMessage {}

class ConvoyError extends ConvoyMessage {
  ConvoyError(this.message);
  final String message;
}

/// Connection lost (network, tunnel). The caller decides to reconnect.
class ConvoyDisconnected extends ConvoyMessage {}

/// Talks to the Plume convoy server (see `server/convoy`).
class ConvoyService {
  ConvoyService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static Uri _base(String baseUrl) {
    final u = Uri.tryParse(baseUrl.trim());
    if (u == null || !u.hasScheme || u.host.isEmpty) {
      throw ConvoyException('Adresse du serveur de convoi invalide.');
    }
    return u;
  }

  /// Creates a room; returns its code and the secret host token.
  Future<({String code, String hostToken})> createRoom(String baseUrl) async {
    final http.Response res;
    try {
      res = await _client
          .post(_base(baseUrl).resolve('/v1/rooms'), headers: {'User-Agent': AppConfig.userAgent})
          .timeout(const Duration(seconds: 10));
    } on ConvoyException {
      rethrow;
    } catch (_) {
      throw ConvoyException('Serveur de convoi injoignable.');
    }
    final body = _decode(res.body);
    if (res.statusCode != 201) throw ConvoyException('${body['error'] ?? 'Erreur ${res.statusCode}'}');
    return (code: '${body['code']}', hostToken: '${body['hostToken']}');
  }

  /// Opens the live connection to room [code].
  Future<ConvoyConnection> connect(String baseUrl, String code, {required String name, String? hostToken}) async {
    final base = _base(baseUrl);
    final wsUri = base.replace(
      scheme: base.scheme == 'https' ? 'wss' : 'ws',
      path: '/v1/rooms/${normalizeCode(code)}/ws',
      queryParameters: {'name': name, 'host': ?hostToken},
    );
    try {
      final socket = await WebSocket.connect(wsUri.toString()).timeout(const Duration(seconds: 10));
      socket.pingInterval = const Duration(seconds: 20);
      return ConvoyConnection(socket);
    } on WebSocketException {
      // The server refused before the upgrade (unknown code, full, rate
      // limited): ask again over plain HTTP to get its explanation.
      throw ConvoyException(await _refusalReason(wsUri.replace(scheme: base.scheme)));
    } catch (_) {
      throw ConvoyException('Serveur de convoi injoignable.');
    }
  }

  Future<String> _refusalReason(Uri httpUri) async {
    try {
      final res = await _client.get(httpUri).timeout(const Duration(seconds: 5));
      final err = _decode(res.body)['error'];
      if (err is String && err.isNotEmpty) return err;
    } catch (_) {}
    return 'Connexion au convoi impossible.';
  }

  /// "abc 123" / "ABC-123" -> "ABC123".
  static String normalizeCode(String code) => code.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

  /// "ABC123" -> "ABC-123", easier to read aloud.
  static String displayCode(String code) {
    final c = normalizeCode(code);
    return c.length == 6 ? '${c.substring(0, 3)}-${c.substring(3)}' : c;
  }

  static Map<String, dynamic> _decode(String s) {
    try {
      return jsonDecode(s) as Map<String, dynamic>;
    } catch (_) {
      return const {};
    }
  }
}

class ConvoyConnection {
  ConvoyConnection(this._socket) {
    _socket.listen(
      (data) {
        if (data is! String) return;
        final m = ConvoyService._decode(data);
        switch (m['t']) {
          case 'welcome':
            _out.add(ConvoyWelcome('${m['you']}', m['host'] == true, DateTime.tryParse('${m['expiresAt']}')));
          case 'state':
            _out.add(ConvoyStateMessage(ConvoyState.fromJson(m)));
          case 'ended':
            _ended = true;
            _out.add(ConvoyEnded());
          case 'error':
            _out.add(ConvoyError('${m['msg']}'));
        }
      },
      onDone: () {
        if (!_ended && !_closedByUs) _out.add(ConvoyDisconnected());
        _out.close();
      },
      onError: (_) {},
      cancelOnError: false,
    );
  }

  final WebSocket _socket;
  final _out = StreamController<ConvoyMessage>.broadcast();
  bool _ended = false;
  bool _closedByUs = false;

  Stream<ConvoyMessage> get messages => _out.stream;

  void _send(Map<String, dynamic> m) {
    if (_socket.readyState == WebSocket.open) _socket.add(jsonEncode(m));
  }

  void sendPosition(GeoPoint p, {double? speedMps, double? headingDeg}) => _send({
    't': 'pos',
    // ~1 m precision is plenty and avoids sending more than needed.
    'lat': double.parse(p.lat.toStringAsFixed(5)),
    'lon': double.parse(p.lon.toStringAsFixed(5)),
    'spd': ?speedMps,
    'hdg': ?headingDeg,
  });

  void pause() => _send({'t': 'pause'});
  void resume() => _send({'t': 'resume'});
  void setDestination(Place p) => _send({'t': 'dest', 'name': p.name, 'lat': p.location.lat, 'lon': p.location.lon});
  void end() => _send({'t': 'end'});

  Future<void> close() async {
    _closedByUs = true;
    await _socket.close();
  }
}
