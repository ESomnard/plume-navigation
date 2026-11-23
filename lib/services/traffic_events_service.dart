import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';
import '../core/geo.dart';
import '../models/road_report.dart';

/// Official road events on the national road network (Bison Futé open
/// data, DATEX II). No account, no key; the whole national file is
/// downloaded (≈ 140 KB compressed) and filtered on the phone, so nothing
/// about my position is sent.
class TrafficEventsService {
  TrafficEventsService({http.Client? client, this.url = AppConfig.trafficEventsUrl})
    : _client = client ?? http.Client();

  final http.Client _client;
  final String url;

  String? _etag;
  List<RoadReport> _cache = const [];

  Future<List<RoadReport>> fetch({DateTime? now}) async {
    final res = await _client
        .get(Uri.parse(url), headers: {'User-Agent': AppConfig.userAgent, 'If-None-Match': ?_etag})
        .timeout(const Duration(seconds: 25));
    if (res.statusCode == 304) return _cache;
    if (res.statusCode != 200) throw Exception('Événements Bison Futé indisponibles (${res.statusCode})');
    _etag = res.headers['etag'];
    _cache = parse(utf8.decode(res.bodyBytes), now: now ?? DateTime.now());
    return _cache;
  }

  static final _record = RegExp(
    r'<(?:\w+:)?situationRecord\b[^>]*?type="(?:\w+:)?(\w+)"[^>]*?id="([^"]+)"[^>]*>(.*?)</(?:\w+:)?situationRecord>',
    dotAll: true,
  );
  static final _point = RegExp(
    r'<(?:\w+:)?pointCoordinates>\s*<(?:\w+:)?latitude>([-\d.]+)</(?:\w+:)?latitude>\s*<(?:\w+:)?longitude>([-\d.]+)</(?:\w+:)?longitude>',
  );
  static RegExp _tag(String name) => RegExp('<(?:\\w+:)?$name>([^<]*)</(?:\\w+:)?$name>');
  static final _start = _tag('overallStartTime'), _end = _tag('overallEndTime');
  static final _status = _tag('validityStatus');
  static final _mgmt = _tag('roadOrCarriagewayOrLaneManagementType');
  static final _comment = RegExp(
    r'<(?:\w+:)?value lang="fr">([^<]*)</(?:\w+:)?value>\s*</(?:\w+:)?values>\s*</(?:\w+:)?comment>\s*<(?:\w+:)?commentType>(\w+)</',
  );
  static final _road = _tag('roadNumber');
  static final _from = RegExp(r'<(?:\w+:)?from\b[^>]*>.*?</(?:\w+:)?from>', dotAll: true);
  static final _to = RegExp(r'<(?:\w+:)?to\b[^>]*>.*?</(?:\w+:)?to>', dotAll: true);

  /// DATEX II record type → report kind; null = not useful to a driver.
  static ReportKind? kindFor(String type, String body) => switch (type) {
    'Accident' => ReportKind.accident,
    'VehicleObstruction' => ReportKind.stoppedVehicle,
    'AbnormalTraffic' => ReportKind.traffic,
    'AnimalPresenceObstruction' ||
    'GeneralObstruction' ||
    'EnvironmentalObstruction' ||
    'InfrastructureDamageObstruction' ||
    'WeatherRelatedRoadConditions' => ReportKind.hazard,
    'ConstructionWorks' || 'MaintenanceWorks' => ReportKind.roadworks,
    'RoadOrCarriagewayOrLaneManagement' => switch (_mgmt.firstMatch(body)?.group(1)) {
      'roadClosed' || 'carriagewayClosures' => ReportKind.closure,
      'laneClosures' || 'narrowLanes' || 'singleAlternateLineTraffic' => ReportKind.roadworks,
      _ => null,
    },
    _ => null,
  };

  static String _unescape(String s) => s
      .replaceAll('&apos;', "'")
      .replaceAll('&quot;', '"')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&amp;', '&');

  /// Current events only. Long-running works with no end date (often a
  /// permanent order from years ago) are dropped as noise.
  static List<RoadReport> parse(String xml, {required DateTime now}) {
    final out = <RoadReport>[];
    for (final m in _record.allMatches(xml)) {
      final type = m.group(1)!, id = m.group(2)!, body = m.group(3)!;
      final kind = kindFor(type, body);
      if (kind == null) continue;
      if (_status.firstMatch(body)?.group(1) == 'suspended') continue;
      final start = DateTime.tryParse(_start.firstMatch(body)?.group(1) ?? '');
      final end = DateTime.tryParse(_end.firstMatch(body)?.group(1) ?? '');
      if (start != null && start.isAfter(now)) continue;
      if (end != null && end.isBefore(now)) continue;
      final longRunning = kind == ReportKind.roadworks || kind == ReportKind.closure;
      if (longRunning && end == null && (start == null || now.difference(start).inDays > 30)) continue;
      if (!longRunning && start != null && now.difference(start).inDays > 2 && end == null) continue;

      // Linear events: from → to gives the affected direction of travel.
      GeoPoint? p(String? s) {
        final c = s == null ? null : _point.firstMatch(s);
        return c == null ? null : GeoPoint(double.parse(c.group(1)!), double.parse(c.group(2)!));
      }

      final from = p(_from.firstMatch(body)?.group(0)), to = p(_to.firstMatch(body)?.group(0));
      final at = from ?? p(body);
      if (at == null) continue;
      // Only short sections: on a long winding one the overall bearing says
      // little about the local direction of the road.
      final len = from != null && to != null ? distanceM(from, to) : 0.0;
      final heading = len > 30 && len < 2000 ? bearingDeg(from!, to!) : null;

      String? direction, desc;
      for (final c in _comment.allMatches(body)) {
        final text = _unescape(c.group(1)!).replaceAll(RegExp(r'\s+'), ' ').trim();
        if (c.group(2) == 'locationDescriptor' && text.startsWith('De ') && text.contains(' vers ')) {
          direction ??= text;
        } else if (c.group(2) == 'description' && !text.startsWith('Arrêté') && text.length < 120) {
          desc ??= text;
        }
      }
      final road = _road.firstMatch(body)?.group(1)?.replaceFirstMapped(RegExp(r'^([AND])0*'), (m) => m.group(1)!);
      out.add(
        RoadReport(
          id: 'bf-$id',
          kind: kind,
          location: at,
          headingDeg: heading,
          ageS: start == null ? 0 : now.difference(start).inSeconds,
          official: true,
          description: [?road, ?direction, ?desc].join(' · '),
        ),
      );
    }
    return out;
  }

  /// Events inside [box] = [minLat, minLon, maxLat, maxLon].
  static List<RoadReport> within(List<RoadReport> all, List<double> box) => [
    for (final r in all)
      if (r.location.lat >= box[0] && r.location.lat <= box[2] && r.location.lon >= box[1] && r.location.lon <= box[3])
        r,
  ];
}
