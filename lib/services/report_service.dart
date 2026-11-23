import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';
import '../core/geo.dart';
import '../models/road_report.dart';

/// Community reports on the Plume server (same server as the convoy).
class ReportService {
  ReportService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const _headers = {'Content-Type': 'application/json', 'User-Agent': AppConfig.userAgent};

  /// Reports inside [box] = [minLat, minLon, maxLat, maxLon] (see boundsOf).
  Future<List<RoadReport>> list(String baseUrl, List<double> box) async {
    final bbox = [box[1], box[0], box[3], box[2]].map((v) => v.toStringAsFixed(4)).join(',');
    final uri = Uri.parse(baseUrl).resolve('/v1/reports').replace(queryParameters: {'bbox': bbox});
    final res = await _client.get(uri, headers: _headers).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) throw Exception('Signalements indisponibles (${res.statusCode})');
    final json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    return [for (final r in (json['reports'] as List? ?? const [])) ?RoadReport.fromJson(r as Map<String, dynamic>)];
  }

  /// Sends a report; returns it (or the existing one it confirmed).
  Future<({RoadReport? report, bool merged})> add(
    String baseUrl,
    ReportKind kind,
    GeoPoint at, {
    double? headingDeg,
  }) async {
    final res = await _client
        .post(
          Uri.parse(baseUrl).resolve('/v1/reports'),
          headers: _headers,
          body: jsonEncode({
            'type': kind.wire,
            'lat': double.parse(at.lat.toStringAsFixed(5)),
            'lon': double.parse(at.lon.toStringAsFixed(5)),
            'hdg': ?headingDeg?.round(),
          }),
        )
        .timeout(const Duration(seconds: 10));
    final json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    if (res.statusCode >= 300) throw Exception('${json['error'] ?? 'Erreur ${res.statusCode}'}');
    return (report: RoadReport.fromJson(json), merged: json['merged'] == true);
  }

  Future<void> vote(String baseUrl, String id, {required bool stillThere}) async {
    await _client
        .post(
          Uri.parse(baseUrl).resolve('/v1/reports/$id/vote'),
          headers: _headers,
          body: jsonEncode({'still': stillThere}),
        )
        .timeout(const Duration(seconds: 10));
  }
}
