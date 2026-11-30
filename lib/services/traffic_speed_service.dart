import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../config.dart';
import '../core/geo.dart';
import '../navigation/traffic.dart';

/// Live speeds measured by road sensors on the national road network
/// (Bison Futé open data: ~1 200 sensors, every 6 minutes, no key). The
/// whole national file is downloaded (≈ 25 KB compressed) and matched on
/// the phone: nothing about my position or route is sent.
///
/// Not covered: Île-de-France (DIRIF publishes no open feed), local roads.
class TrafficSpeedService {
  TrafficSpeedService({
    http.Client? client,
    this.speedsUrl = AppConfig.trafficSpeedsUrl,
    this.sitesUrl = AppConfig.trafficSitesUrl,
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final String speedsUrl, sitesUrl;

  /// Older measurements are not "live" any more.
  static const maxAge = Duration(minutes: 20);

  Map<String, SensorSite>? _sites;
  DateTime? _sitesAt;
  String? _etag;
  List<TrafficSensor> _cache = const [];

  Future<List<TrafficSensor>> fetch({DateTime? now}) async {
    final t = now ?? DateTime.now();
    final headers = {'User-Agent': AppConfig.userAgent};
    var sites = _sites;
    if (sites == null || _sitesAt == null || t.difference(_sitesAt!) > const Duration(days: 1)) {
      final res = await _client.get(Uri.parse(sitesUrl), headers: headers).timeout(const Duration(seconds: 25));
      if (res.statusCode != 200) throw Exception('Capteurs Bison Futé indisponibles (${res.statusCode})');
      sites = _sites = parseSites(utf8.decode(res.bodyBytes, allowMalformed: true));
      _sitesAt = t;
    }
    final res = await _client
        .get(Uri.parse(speedsUrl), headers: {...headers, 'If-None-Match': ?_etag})
        .timeout(const Duration(seconds: 25));
    if (res.statusCode == 304) return _cache;
    if (res.statusCode != 200) throw Exception('Vitesses Bison Futé indisponibles (${res.statusCode})');
    _etag = res.headers['etag'];
    _cache = parseSpeeds(utf8.decode(res.bodyBytes), sites, now: t);
    return _cache;
  }

  /// Sensor locations (`refDir.csv`). Rows have one field fewer than the
  /// header, so fields are read from the end (Lambert-93 coordinates) and
  /// by their shape (direction, PR). Start and end are given in PR order:
  /// on the "G" side (decreasing PR) traffic runs from end to start, so
  /// they are swapped to follow the direction of travel.
  static Map<String, SensorSite> parseSites(String csv) {
    final out = <String, SensorSite>{};
    final dir = RegExp(r'^(NORD_SUD|SUD_NORD|EST_OUEST|OUEST_EST)$');
    final pr = RegExp(r'^\d+[AB]?PR\d+([DG])$');
    for (final line in const LineSplitter().convert(csv).skip(1)) {
      final f = line.split(';');
      if (f.length < 8) continue;
      final n = f.length;
      final xs = [for (final v in f.sublist(n - 5, n - 1)) double.tryParse(v)];
      if (xs.any((v) => v == null)) continue;
      var from = lambert93ToWgs84(xs[0]!, xs[1]!), to = lambert93ToWgs84(xs[2]!, xs[3]!);
      // Outside metropolitan France: bad coordinates.
      if (from.lat < 41 || from.lat > 51.5 || from.lon < -5.5 || from.lon > 10) continue;
      final heading = switch (f.firstWhere((v) => dir.hasMatch(v), orElse: () => '')) {
        'SUD_NORD' => 0.0,
        'OUEST_EST' => 90.0,
        'NORD_SUD' => 180.0,
        'EST_OUEST' => 270.0,
        _ => null,
      };
      final side = f.map((v) => pr.firstMatch(v)?.group(1)).firstWhere((v) => v != null, orElse: () => null);
      final bool reversed;
      if (side != null) {
        reversed = side == 'G';
      } else if (heading != null && distanceM(from, to) >= 30) {
        final d = (bearingDeg(from, to) - heading).abs() % 360;
        reversed = math.min(d, 360 - d) > 90;
      } else {
        reversed = false;
      }
      if (reversed) (from, to) = (to, from);
      out[f[0]] = SensorSite(from: from, to: to, headingDeg: heading, lengthM: double.tryParse(f[n - 7]) ?? 0);
    }
    return out;
  }

  static final _site = RegExp(
    r'<siteMeasurements>.*?measurementSiteReference[^>]*\bid="([^"]+)".*?<measurementTimeDefault>([^<]+)<.*?</siteMeasurements>',
    dotAll: true,
  );
  static final _speed = RegExp(r'<speed>([-\d.]+)</speed>');
  static final _flow = RegExp(r'<vehicleFlowRate>([-\d.]+)</vehicleFlowRate>');

  /// Fewer vehicles per hour: a low speed says nothing (empty road at
  /// night, a single slow truck).
  static const minFlow = 60.0;

  /// Current speeds (`qtvDir.xml`) joined with the sensor locations.
  static List<TrafficSensor> parseSpeeds(String xml, Map<String, SensorSite> sites, {required DateTime now}) {
    final out = <TrafficSensor>[];
    for (final m in _site.allMatches(xml)) {
      final site = sites[m.group(1)!];
      if (site == null) continue;
      final at = DateTime.tryParse(m.group(2)!);
      if (at == null || now.difference(at).abs() > maxAge) continue;
      final body = m.group(0)!;
      final v = double.tryParse(_speed.firstMatch(body)?.group(1) ?? '');
      final flow = double.tryParse(_flow.firstMatch(body)?.group(1) ?? '') ?? 0;
      // Speed 0 with no vehicle = no measure; very high = sensor fault.
      if (v == null || v <= 0 || v > 200 || flow <= 0) continue;
      if (v < 50 && flow < minFlow) continue;
      out.add(
        TrafficSensor(
          id: m.group(1)!,
          from: site.from,
          to: site.to,
          speedKph: v,
          headingDeg: site.headingDeg,
          lengthM: site.lengthM > 0 ? site.lengthM : 500,
        ),
      );
    }
    return out;
  }
}

class SensorSite {
  const SensorSite({required this.from, required this.to, this.headingDeg, this.lengthM = 0});
  final GeoPoint from, to;
  final double? headingDeg;
  final double lengthM;
}
