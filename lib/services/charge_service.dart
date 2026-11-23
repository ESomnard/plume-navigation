import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../config.dart';
import '../core/geo.dart';

/// Minimum power filter for the charging screen.
enum ChargePower {
  any('Toutes', 0),
  fast('Rapide 50 kW+', 50),
  ultra('Ultra 150 kW+', 150);

  const ChargePower(this.label, this.minKw);
  final String label;
  final double minKw;
}

/// A charging station from the national IRVE registry.
class ChargeStation {
  const ChargeStation({
    required this.id,
    required this.name,
    required this.operator,
    required this.address,
    required this.location,
    required this.maxKw,
    required this.points,
    this.open24h = false,
    this.free = false,
  });

  final String id;
  final String name;
  final String operator;
  final String address;
  final GeoPoint location;

  /// Most powerful charge point of the station.
  final double maxKw;

  /// Number of charge points.
  final int points;
  final bool open24h;
  final bool free;

  static bool _yes(Object? v) => '$v'.toLowerCase() == 'true';

  /// One grouped row of the IRVE aggregate query.
  static ChargeStation? fromJson(Map<String, dynamic> j) {
    final lat = j['consolidated_latitude'], lon = j['consolidated_longitude'];
    if (lat is! num || lon is! num) return null;
    // Sanity: France incl. overseas is fine, but a swapped pair is not.
    if (lat.abs() > 90 || lon.abs() > 180) return null;
    final h = '${j['horaires'] ?? ''}';
    return ChargeStation(
      id: '${j['id_station_itinerance'] ?? '$lat,$lon'}',
      name: '${j['nom_station'] ?? 'Borne'}'.trim(),
      operator: '${j['nom_operateur'] ?? ''}'.trim(),
      address: '${j['adresse_station'] ?? ''}'.trim(),
      location: GeoPoint(lat.toDouble(), lon.toDouble()),
      maxKw: (j['kw'] as num?)?.toDouble() ?? 0,
      // nbre_pdc is often left at 1; the number of rows is then better.
      points: math.max((j['pdc'] as num?)?.toInt() ?? 1, (j['n'] as num?)?.toInt() ?? 1),
      open24h: h.contains('24/7') || h.contains('00:00-23:5') || h.contains('00:00-24:00'),
      free: _yes(j['gratuit']),
    );
  }

  /// Speed label shown in the list.
  String get powerLabel {
    final kw = maxKw >= 10 ? maxKw.round().toString() : maxKw.toStringAsFixed(1).replaceAll('.', ',');
    return '$kw kW';
  }
}

/// A station relative to me or to my route.
class ChargeOption {
  const ChargeOption(this.station, {required this.distanceM, this.detourM});
  final ChargeStation station;
  final double distanceM;
  final double? detourM;
}

/// Charging stations from the consolidated French IRVE open data
/// (ODRE mirror, no API key). Only the search boxes are sent.
class ChargeService {
  ChargeService({http.Client? client, this.baseUrl = AppConfig.chargeUrl}) : _client = client ?? http.Client();

  final http.Client _client;
  final String baseUrl;

  static String _box(GeoPoint c, double km) {
    final dLat = km / 111.0, dLon = km / (111.0 * 0.66);
    String f(double v) => v.toStringAsFixed(4);
    return '(consolidated_latitude>${f(c.lat - dLat)} and consolidated_latitude<${f(c.lat + dLat)} '
        'and consolidated_longitude>${f(c.lon - dLon)} and consolidated_longitude<${f(c.lon + dLon)})';
  }

  /// Stations within the given (center, half-size km) boxes. The registry
  /// lists charge points, grouped here by station.
  Future<List<ChargeStation>> search(List<(GeoPoint, double)> boxes, {double minKw = 0}) async {
    if (boxes.isEmpty) return const [];
    final where =
        '(${boxes.map((b) => _box(b.$1, b.$2)).join(' or ')})'
        '${minKw > 0 ? ' and puissance_nominale>=${minKw.round()}' : ''}';
    final uri = Uri.parse('$baseUrl/records').replace(
      queryParameters: {
        'where': where,
        'group_by':
            'id_station_itinerance,nom_station,nom_operateur,adresse_station,'
            'consolidated_latitude,consolidated_longitude,horaires,gratuit',
        'select': 'max(puissance_nominale) as kw, max(nbre_pdc) as pdc, count(*) as n',
        'order_by': 'kw desc',
        'limit': '100',
      },
    );
    final http.Response res;
    try {
      res = await _client.get(uri, headers: {'User-Agent': AppConfig.userAgent}).timeout(const Duration(seconds: 15));
    } catch (_) {
      throw Exception('Bornes de recharge indisponibles. Vérifiez la connexion.');
    }
    if (res.statusCode != 200) throw Exception('Bornes de recharge indisponibles (${res.statusCode}).');
    return parse(jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>);
  }

  /// Parses and de-duplicates (the registry repeats some stations under
  /// several operators' ids at the same place).
  static List<ChargeStation> parse(Map<String, dynamic> json) {
    final out = <ChargeStation>[];
    for (final r in (json['results'] as List? ?? const []).cast<Map<String, dynamic>>()) {
      final s = ChargeStation.fromJson(r);
      if (s == null) continue;
      // Same id, or same place and power listed twice under other names.
      final dup = out.indexWhere(
        (o) => o.id == s.id || (distanceM(o.location, s.location) < 30 && (o.name == s.name || o.maxKw == s.maxKw)),
      );
      if (dup < 0) {
        out.add(s);
      } else if (s.maxKw > out[dup].maxKw) {
        out[dup] = s;
      }
    }
    return out;
  }

  /// Boxes covering the route between [fromM] and [fromM]+[aheadM].
  static List<(GeoPoint, double)> corridor(
    List<GeoPoint> shape,
    List<double> cum,
    double fromM, {
    double aheadM = 80000,
  }) {
    final out = <(GeoPoint, double)>[];
    if (shape.length < 2) return out;
    final end = cum.last < fromM + aheadM ? cum.last : fromM + aheadM;
    for (var d = fromM + 2000; d <= end && out.length < 10; d += 8000) {
      final pts = shapeBetween(shape, cum, d, d + 1);
      if (pts.isNotEmpty) out.add((pts.first, 4.0));
    }
    if (out.isEmpty) out.add((shape.last, 3.0));
    return out;
  }

  /// Fastest first when on a route (charging time matters most), with a
  /// small detour; closest first otherwise.
  static List<ChargeOption> rank(
    List<ChargeStation> stations, {
    required GeoPoint me,
    double minKw = 0,
    List<GeoPoint>? route,
    List<double>? cum,
    double? myAlongM,
    double maxDetourM = 4000,
  }) {
    final out = <ChargeOption>[];
    for (final s in stations) {
      if (s.maxKw < minKw) continue;
      if (route != null && cum != null && myAlongM != null && route.length >= 2) {
        final l = locateOnRoute(s.location, route, cum);
        final detour = l.offM * 2.6;
        if (l.alongM < myAlongM + 300 || detour > maxDetourM) continue;
        out.add(ChargeOption(s, distanceM: l.alongM - myAlongM, detourM: detour));
      } else {
        out.add(ChargeOption(s, distanceM: distanceM(me, s.location)));
      }
    }
    out.sort((a, b) => a.distanceM.compareTo(b.distanceM));
    return out;
  }

  /// Electric trip planning: where to charge so the battery never drops
  /// below [reserveKm]. Returns the distances along the route (meters) at
  /// which a charge is needed, charging to about 80 % at each stop.
  static List<double> chargeNeeds(
    double routeM, {
    required double rangeKm,
    double startPct = 100,
    double reserveKm = 30,
  }) {
    // Fast chargers are left at ~80 %: charging beyond is slow.
    final usable = (rangeKm * 0.8 - reserveKm) * 1000;
    if (usable <= 10000) return const [];
    final out = <double>[];
    var reach = (rangeKm * startPct / 100 - reserveKm) * 1000;
    while (reach < routeM) {
      out.add(reach.clamp(0, routeM).toDouble());
      reach += usable;
      if (out.length > 20) break;
    }
    return out;
  }
}
