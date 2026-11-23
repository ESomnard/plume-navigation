import 'dart:async';

import 'package:flutter/foundation.dart';

import '../config.dart';
import '../core/geo.dart';
import '../models/convoy.dart';
import '../models/place.dart';
import '../navigation/meeting_point.dart';
import '../navigation/convoy_tracker.dart';
import '../services/convoy_service.dart';
import 'app_controller.dart';

enum ConvoyStatus { idle, connecting, connected, reconnecting }

/// Convoy mode: creating / joining a room, sharing my position every 2 s,
/// gaps to the other vehicles and separation alerts.
///
/// Privacy: sharing is explicit, visible and time-limited; it pauses on
/// arrival, and (by default) during the last kilometer so a home address
/// is not revealed. Leaving is one tap and drops my position on the server.
class ConvoyController extends ChangeNotifier {
  ConvoyController(this.app, {ConvoyService? service}) : service = service ?? ConvoyService();

  final AppController app;
  final ConvoyService service;
  final _tracker = ConvoyTracker();

  ConvoyStatus status = ConvoyStatus.idle;
  String? code;
  String? _hostToken;
  String? myId;
  bool isHost = false;
  ConvoyState state = const ConvoyState();
  List<ConvoyGap> gaps = const [];
  SeparationAlert? lastAlert;
  String? error;

  /// User wants to share (switch in the convoy screen).
  bool sharingWanted = true;

  /// Hide the end of my trip (last kilometer and arrival).
  bool hideLastKm = true;

  /// Sharing paused automatically near the destination.
  bool autoPaused = false;

  String myName = '';
  String serverUrl = AppConfig.convoyUrl;

  ConvoyConnection? _conn;
  StreamSubscription<ConvoyMessage>? _sub;
  Timer? _ticker;
  Timer? _reconnectTimer;
  int _reconnectAttempt = 0;
  bool _serverSharing = true;
  Place? _announcedDest;

  static const hideLastM = 1000.0;
  static const _maxReconnectAttempts = 12;

  bool get active => status != ConvoyStatus.idle;
  bool get sharing => sharingWanted && !autoPaused;
  int get vehicleCount => state.members.length;
  String get displayCode => code == null ? '' : ConvoyService.displayCode(code!);

  /// Destination set by the convoy organiser that I have not opened yet.
  Place? get pendingDestination {
    final d = state.destination;
    if (d == null || isHost) return null;
    final mine = app.destination;
    if (mine != null && mine.location == d.location) return null;
    return d;
  }

  Place? _sharedDest;

  /// Organiser: a destination chosen in the app is shared with the convoy.
  void _onAppChanged() {
    final d = app.destination;
    if (!isHost || status != ConvoyStatus.connected || d == null || d == _sharedDest) return;
    _sharedDest = d;
    shareDestination(d);
  }

  Future<void> init() async {
    app.addListener(_onAppChanged);
    myName = await app.store.loadString('convoy_name') ?? '';
    final saved = await app.store.loadString('convoy_server');
    if (saved != null && saved.isNotEmpty) serverUrl = saved;
    app.plumeServer = serverUrl;
    notifyListeners();
  }

  /// After "Tout effacer": back to defaults (storage already cleared).
  void forgetSettings() {
    myName = '';
    serverUrl = AppConfig.convoyUrl;
    app.plumeServer = serverUrl;
    notifyListeners();
  }

  Future<void> setServerUrl(String url) async {
    serverUrl = url.trim();
    app.plumeServer = serverUrl;
    notifyListeners();
    await app.store.saveString('convoy_server', serverUrl);
  }

  Future<void> _saveName(String name) async {
    myName = name.trim();
    await app.store.saveString('convoy_name', myName);
  }

  Future<bool> create(String name) async {
    await _saveName(name);
    _setConnecting();
    try {
      final room = await service.createRoom(serverUrl);
      return await _open(room.code, hostToken: room.hostToken);
    } on ConvoyException catch (e) {
      return _fail(e.message);
    }
  }

  Future<bool> join(String roomCode, String name) async {
    await _saveName(name);
    final c = ConvoyService.normalizeCode(roomCode);
    if (c.length != 6) return _fail('Le code fait 6 caractères (ex. ABC-234).');
    pendingJoinCode = null;
    _setConnecting();
    return _open(c);
  }

  void _setConnecting() {
    error = null;
    status = ConvoyStatus.connecting;
    notifyListeners();
  }

  bool _fail(String message) {
    error = message;
    status = ConvoyStatus.idle;
    notifyListeners();
    return false;
  }

  Future<bool> _open(String roomCode, {String? hostToken}) async {
    try {
      final conn = await service.connect(
        serverUrl,
        roomCode,
        name: myName.isEmpty ? 'Moi' : myName,
        hostToken: hostToken ?? _hostToken,
      );
      code = roomCode;
      _hostToken = hostToken ?? _hostToken;
      _attach(conn);
      status = ConvoyStatus.connected;
      _reconnectAttempt = 0;
      _ticker ??= Timer.periodic(const Duration(seconds: 2), (_) => _tick());
      app.log.add('Convoi ${ConvoyService.displayCode(roomCode)} rejoint');
      notifyListeners();
      return true;
    } on ConvoyException catch (e) {
      if (status == ConvoyStatus.reconnecting) {
        _scheduleReconnect();
        return false;
      }
      return _fail(e.message);
    }
  }

  void _attach(ConvoyConnection conn) {
    _sub?.cancel();
    _conn = conn;
    _serverSharing = true;
    _sub = conn.messages.listen((m) {
      switch (m) {
        case ConvoyWelcome(:final memberId, isHost: final host):
          myId = memberId;
          isHost = host;
          // Re-apply my sharing choice after a reconnection.
          _syncSharing();
          _onAppChanged(); // organiser: share an already chosen destination
          _tick();
        case ConvoyStateMessage(state: final s):
          state = s;
          _recomputeGaps();
          _maybeAnnounceDestination();
        case ConvoyEnded():
          app.log.add('Convoi terminé par l\'organisateur');
          unawaited(app.voice.say('Le convoi est terminé.'));
          _reset();
        case ConvoyError(:final message):
          error = message;
        case ConvoyDisconnected():
          status = ConvoyStatus.reconnecting;
          app.log.add('Convoi : connexion perdue, nouvelle tentative');
          _scheduleReconnect();
      }
      notifyListeners();
    });
  }

  /// Backoff 2, 4, 8… up to 30 s; gives up after a few minutes.
  void _scheduleReconnect() {
    _reconnectTimer?.cancel();
    if (_reconnectAttempt >= _maxReconnectAttempts || code == null) {
      error = 'Connexion au convoi perdue.';
      _reset();
      notifyListeners();
      return;
    }
    final delay = Duration(seconds: (2 << _reconnectAttempt.clamp(0, 4)).clamp(2, 30));
    _reconnectAttempt++;
    _reconnectTimer = Timer(delay, () => _open(code!));
  }

  /// Every 2 s: privacy rules, send my position, refresh gaps.
  void _tick() {
    final conn = _conn;
    if (conn == null || status != ConvoyStatus.connected) return;

    // Pause near / at the destination to protect home addresses.
    final p = app.progress;
    final nearEnd =
        app.mode == AppMode.navigating && p != null && (p.arrived || (hideLastKm && p.remainingM < hideLastM));
    if (nearEnd != autoPaused) {
      autoPaused = nearEnd;
      app.log.add(nearEnd ? 'Convoi : partage masqué près de l\'arrivée' : 'Convoi : partage repris');
    }
    _syncSharing();

    final fix = app.lastFix;
    if (sharing && fix != null) {
      conn.sendPosition(fix.point, speedMps: fix.speedMps, headingDeg: fix.headingDeg);
    }
    _recomputeGaps();
    notifyListeners();
  }

  void _syncSharing() {
    if (sharing == _serverSharing) return;
    _serverSharing = sharing;
    sharing ? _conn?.resume() : _conn?.pause();
  }

  void _recomputeGaps() {
    final fix = app.lastFix;
    if (fix == null) {
      gaps = const [];
      return;
    }
    final navigating = app.mode == AppMode.navigating;
    final route = navigating ? app.activeRoute : null;
    gaps = _tracker.gaps(
      me: fix.point,
      mySpeedMps: fix.speedMps,
      members: state.members,
      myId: myId,
      route: route?.shape,
      cum: route == null ? null : app.routeCum,
      myAlongM: navigating ? app.progress?.distanceAlongM : null,
    );
    for (final a in _tracker.alerts(gaps, navigating: navigating)) {
      lastAlert = a;
      app.log.add('Convoi : ${a.reason}');
      unawaited(app.voice.say('${a.reason}.'));
    }
    // Clear the banner once that member is back together.
    final last = lastAlert;
    if (last != null && gaps.any((g) => g.member.id == last.member.id && g.timeS < ConvoyTracker.rejoinBelowS)) {
      lastAlert = null;
    }
  }

  void _maybeAnnounceDestination() {
    final d = pendingDestination;
    if (d == null || d == _announcedDest) return;
    _announcedDest = d;
    unawaited(app.voice.say('Nouvelle destination du convoi : ${d.name}.'));
  }

  void setSharing(bool v) {
    sharingWanted = v;
    _syncSharing();
    notifyListeners();
  }

  void setHideLastKm(bool v) {
    hideLastKm = v;
    notifyListeners();
  }

  /// Clickable invite: a small page on the Plume server that opens the app
  /// (or explains how to join with the code).
  String? get inviteLink {
    final c = code;
    if (c == null || serverUrl.isEmpty) return null;
    return Uri.parse(serverUrl).resolve('/j/$c').toString();
  }

  /// Invite received through a link (plumegps://join?code=…&server=…),
  /// shown pre-filled in the convoy screen.
  String? pendingJoinCode;

  /// Handles an incoming deep link. Returns true if it was an invite.
  Future<bool> handleLink(Uri uri) async {
    final invite = parseInvite(uri);
    if (invite == null) return false;
    if (invite.server != null && invite.server!.isNotEmpty) await setServerUrl(invite.server!);
    pendingJoinCode = invite.code;
    app.log.add('Invitation de convoi reçue');
    notifyListeners();
    return true;
  }

  /// plumegps://join?code=ABC234&server=http://… or https://server/j/ABC234
  static ({String code, String? server})? parseInvite(Uri uri) {
    String? code, server;
    if (uri.scheme == 'plumegps') {
      code = uri.queryParameters['code'];
      server = uri.queryParameters['server'];
    } else if ((uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.pathSegments.length == 2 &&
        uri.pathSegments.first == 'j') {
      code = uri.pathSegments[1];
      server = uri.replace(path: '', query: '', fragment: '').toString().replaceAll(RegExp(r'[?#]+$'), '');
    }
    if (code == null) return null;
    final c = ConvoyService.normalizeCode(code);
    if (c.length != 6) return null;
    if (server != null && !(server.startsWith('http://') || server.startsWith('https://'))) server = null;
    return (code: c, server: server);
  }

  bool findingMeeting = false;

  /// Smart meeting point: real places around the middle of the group,
  /// ranked so the longest drive is as short as possible.
  Future<List<MeetingOption>> findMeetingPoint() async {
    final me = app.myPosition;
    final pts = <GeoPoint>[
      ?me,
      for (final m in state.members)
        if (m.id != myId && m.sharing && !m.isStale && m.position != null) m.position!,
    ];
    if (pts.length < 2) throw Exception('Il faut au moins 2 véhicules qui partagent leur position.');
    findingMeeting = true;
    notifyListeners();
    try {
      final center = MeetingPoint.centroid(pts);
      final candidates = await app.geocoding.meetingPlaces(center);
      if (candidates.isEmpty) throw Exception('Aucun lieu trouvé entre vous (parking, aire, café).');
      final times = await app.routing.matrix(pts, [for (final c in candidates) c.location], app.prefs);
      final ranked = MeetingPoint.rank(candidates, times);
      if (ranked.isEmpty) throw Exception('Aucun lieu accessible par tous.');
      return ranked.take(5).toList();
    } finally {
      findingMeeting = false;
      notifyListeners();
    }
  }

  /// Organiser only: share the destination with everyone.
  void shareDestination(Place p) {
    if (isHost) _conn?.setDestination(p);
  }

  void dismissAlert() {
    lastAlert = null;
    notifyListeners();
  }

  /// Leave the convoy (one tap). The organiser can also end it for all.
  Future<void> leave({bool endForAll = false}) async {
    if (endForAll && isHost) _conn?.end();
    app.log.add(endForAll ? 'Convoi terminé' : 'Convoi quitté');
    await _conn?.close();
    _reset();
    notifyListeners();
  }

  void _reset() {
    _sub?.cancel();
    _sub = null;
    _conn = null;
    _ticker?.cancel();
    _ticker = null;
    _reconnectTimer?.cancel();
    status = ConvoyStatus.idle;
    code = null;
    _hostToken = null;
    myId = null;
    isHost = false;
    state = const ConvoyState();
    gaps = const [];
    lastAlert = null;
    autoPaused = false;
    _announcedDest = null;
    _sharedDest = null;
  }

  @override
  void dispose() {
    app.removeListener(_onAppChanged);
    _reset();
    super.dispose();
  }
}
