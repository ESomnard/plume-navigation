import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';
import '../core/geo.dart';

/// A point the official list says is controlled, with the length of the
/// "zone de danger" announced around it. The type of equipment is not
/// kept: French rules (décret 2012-3) only allow announcing danger zones,
/// not where or what the device is.
class DangerPoint {
  const DangerPoint(this.location, this.lengthM);
  final GeoPoint location;
  final double lengthM;
}

/// Danger zones from the Ministry of the Interior's list of fixed
/// automatic control points (data.gouv.fr, Licence Ouverte). A copy ships
/// with the app (assets/danger_zones.json); a newer list is fetched from
/// data.gouv.fr when published (checked once a week, nothing sent).
class DangerZoneService {
  DangerZoneService({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  /// Zone lengths, as for French navigation devices: 300 m in town,
  /// 2 km outside, 4 km on motorways and average-speed sections.
  static double lengthFor(String type, String vma) {
    final v = int.tryParse(vma.trim());
    if (type == 'ETVM' || (v != null && v >= 110)) return 4000;
    if (type == 'ETPN') return 2000; // level crossings: mostly outside towns
    if (type == 'ETFR' || type == 'ETU' || v == null || v <= 50) return 300;
    return 2000;
  }

  /// Parses the official CSV ("Numéro de radar;Type de radar;Date de mise
  /// en service;VMA ;Latitude; Longitude", Latin-1, `;`).
  static List<DangerPoint> parseCsv(String csv) {
    final out = <DangerPoint>[];
    final lines = const LineSplitter().convert(csv);
    if (lines.isEmpty) return out;
    final head = lines.first.split(';').map((h) => h.trim().toLowerCase()).toList();
    int col(String start) => head.indexWhere((h) => h.startsWith(start));
    final iType = col('type'), iVma = col('vma'), iLat = col('lat'), iLon = col('lon');
    if (iLat < 0 || iLon < 0) throw const FormatException('Colonnes latitude/longitude absentes');
    for (final line in lines.skip(1)) {
      final c = line.split(';');
      if (c.length <= iLon || c.length <= iLat) continue;
      final lat = double.tryParse(c[iLat].trim()), lon = double.tryParse(c[iLon].trim());
      if (lat == null || lon == null || lat.abs() > 90 || lon.abs() > 180) continue;
      out.add(
        DangerPoint(
          GeoPoint(lat, lon),
          lengthFor(iType >= 0 ? c[iType].trim() : '', iVma >= 0 && iVma < c.length ? c[iVma] : ''),
        ),
      );
    }
    return out;
  }

  static Map<String, dynamic> toJson(List<DangerPoint> pts, {required String date}) => {
    'source': 'Ministère de l\'Intérieur — Liste des radars fixes en France (data.gouv.fr, Licence Ouverte 2.0)',
    'date': date,
    'zones': [
      for (final p in pts)
        [
          double.parse(p.location.lat.toStringAsFixed(5)),
          double.parse(p.location.lon.toStringAsFixed(5)),
          p.lengthM.round(),
        ],
    ],
  };

  static ({List<DangerPoint> points, String date}) fromJson(Map<String, dynamic> j) => (
    date: '${j['date'] ?? ''}',
    points: [
      for (final z in (j['zones'] as List? ?? const []).cast<List>())
        if (z.length >= 3 && z[0] is num && z[1] is num && z[2] is num)
          DangerPoint(GeoPoint((z[0] as num).toDouble(), (z[1] as num).toDouble()), (z[2] as num).toDouble()),
    ],
  );

  /// Latest CSV published on data.gouv.fr: (url, date "YYYY-MM-DD").
  Future<(String, String)?> latestRelease() async {
    final res = await _client
        .get(Uri.parse(AppConfig.dangerZonesDatasetUrl), headers: {'User-Agent': AppConfig.userAgent})
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) return null;
    final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    (String, String)? best;
    for (final r in (j['resources'] as List? ?? const []).cast<Map>()) {
      if ('${r['format']}'.toLowerCase() != 'csv') continue;
      final d = '${r['last_modified'] ?? ''}';
      if (d.length < 10) continue;
      if (best == null || d.compareTo(best.$2) > 0) best = ('${r['url']}', d.substring(0, 10));
    }
    return best;
  }

  /// Downloads and parses a release. The file is Latin-1 encoded.
  Future<List<DangerPoint>> download(String url) async {
    final res = await _client
        .get(Uri.parse(url), headers: {'User-Agent': AppConfig.userAgent})
        .timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) throw Exception('Téléchargement impossible (${res.statusCode})');
    String text;
    try {
      text = utf8.decode(res.bodyBytes);
    } on FormatException {
      text = latin1.decode(res.bodyBytes);
    }
    final pts = parseCsv(text);
    // A broken or truncated file must not erase the zones.
    if (pts.length < 1000) throw Exception('Liste incomplète (${pts.length} points)');
    return pts;
  }
}
