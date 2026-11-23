import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../config.dart';
import '../core/geo.dart';

enum FuelType {
  gazole('Gazole', 'gazole', 'Gazole'),
  e10('SP95-E10', 'e10', 'E10'),
  sp95('SP95', 'sp95', 'SP95'),
  sp98('SP98', 'sp98', 'SP98'),
  e85('E85', 'e85', 'E85'),
  gplc('GPL', 'gplc', 'GPLc');

  const FuelType(this.label, this.field, this.dataName);
  final String label;

  /// Field prefix in the open data (`gazole_prix`, `gazole_maj`...).
  final String field;

  /// Name in the open data availability lists.
  final String dataName;
}

/// Where a displayed price comes from. Many stations publish late or not
/// at all, so Plume shows an honest estimate instead of nothing.
enum PriceSource {
  /// Published by the station in the last [FuelService.freshDays] days.
  official,

  /// No recent price: median of nearby stations of the same kind
  /// (motorway or not), or the department average.
  estimated,

  /// Paid price reported by Plume drivers (median, last 3 days), used when
  /// more recent than the official one.
  community,
}

/// Drivers' price for one station and fuel (from the Plume server).
class CommunityPrice {
  const CommunityPrice(this.price, this.reports, this.at);
  final double price;
  final int reports;
  final DateTime at;
}

class PriceInfo {
  const PriceInfo(this.value, this.source, {this.lastKnown, this.lastKnownAt, this.reports = 0, this.at});

  /// Price used for sorting and shown in large.
  final double value;
  final PriceSource source;

  /// Old official price, shown as a hint next to an estimate.
  final double? lastKnown;
  final DateTime? lastKnownAt;

  /// Community price: number of drivers and time of the latest report.
  final int reports;
  final DateTime? at;

  bool get isEstimate => source == PriceSource.estimated;
  bool get isCommunity => source == PriceSource.community;
}

/// Reference prices to estimate missing ones: medians of fresh prices of
/// the fetched stations, by fuel and kind (motorway or road), with
/// department averages as a fallback.
class FuelReference {
  FuelReference(List<FuelStation> stations, {required DateTime now, this.departmentAverages = const {}}) {
    final samples = <(FuelType, bool), List<double>>{};
    for (final s in stations) {
      for (final f in FuelType.values) {
        final p = s.freshPrice(f, now);
        if (p != null) samples.putIfAbsent((f, s.motorway), () => []).add(p);
      }
    }
    for (final e in samples.entries) {
      if (e.value.length >= minSamples) _local[e.key] = _median(e.value);
    }
  }

  static const minSamples = 3;

  /// Typical motorway premium, used only when nothing better is known.
  static const motorwayPremium = 0.10;

  final Map<(FuelType, bool), double> _local = {};

  /// Average fresh price of the current fuel by (department, motorway).
  final Map<(String, bool), double> departmentAverages;

  static double _median(List<double> v) {
    final s = [...v]..sort();
    final m = s.length ~/ 2;
    return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
  }

  /// Best estimate for [fuel] at a station of this kind.
  double? estimate(FuelType fuel, {required bool motorway, required String department}) {
    final local = _local[(fuel, motorway)];
    if (local != null) return local;
    final dep = departmentAverages[(department, motorway)];
    if (dep != null) return dep;
    // Other kind, corrected by the usual motorway premium.
    final other = _local[(fuel, !motorway)] ?? departmentAverages[(department, !motorway)];
    if (other != null) return other + (motorway ? motorwayPremium : -motorwayPremium);
    return null;
  }
}

class FuelStation {
  const FuelStation({
    required this.id,
    required this.address,
    required this.city,
    required this.location,
    required this.prices,
    required this.updated,
    this.open24h = false,
    this.motorway = false,
    this.department = '',
    this.available = const {},
    this.unavailable = const {},
  });

  final String id;
  final String address;
  final String city;
  final GeoPoint location;
  final Map<FuelType, double> prices;
  final Map<FuelType, DateTime> updated;
  final bool open24h;

  /// Motorway station (usually more expensive).
  final bool motorway;
  final String department;

  /// Fuels declared on sale / out of stock by the station.
  final Set<FuelType> available;
  final Set<FuelType> unavailable;

  /// Official price if published recently enough to trust.
  double? freshPrice(FuelType f, DateTime now) {
    final p = prices[f], t = updated[f];
    if (p == null || t == null) return null;
    return now.difference(t).inDays < FuelService.freshDays ? p : null;
  }

  /// Does the station sell [f]? Unknown availability with no price at all
  /// means probably not.
  bool sells(FuelType f) => !unavailable.contains(f) && (available.contains(f) || prices.containsKey(f));

  /// Price to show: official if fresh, otherwise an estimate.
  PriceInfo? priceFor(FuelType f, FuelReference ref, DateTime now, {CommunityPrice? community}) {
    if (!sells(f)) return null;
    final fresh = freshPrice(f, now);
    final c = community != null && now.difference(community.at).inDays < FuelService.freshDays ? community : null;
    final officialAt = updated[f];
    // Drivers' price wins when newer than the station's own.
    if (c != null && (fresh == null || officialAt == null || c.at.isAfter(officialAt))) {
      return PriceInfo(
        c.price,
        PriceSource.community,
        reports: c.reports,
        at: c.at,
        lastKnown: prices[f],
        lastKnownAt: officialAt,
      );
    }
    if (fresh != null) return PriceInfo(fresh, PriceSource.official);
    final est = ref.estimate(f, motorway: motorway, department: department);
    if (est == null) return null;
    return PriceInfo(est, PriceSource.estimated, lastKnown: prices[f], lastKnownAt: updated[f]);
  }

  String get name => address.isEmpty ? city : _title(address);

  static String _title(String s) =>
      s.toLowerCase().split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');

  factory FuelStation.fromJson(Map<String, dynamic> j) {
    final prices = <FuelType, double>{};
    final updated = <FuelType, DateTime>{};
    for (final f in FuelType.values) {
      final p = j['${f.field}_prix'];
      if (p is num && p > 0.3 && p < 5) prices[f] = p.toDouble();
      final t = DateTime.tryParse('${j['${f.field}_maj']}');
      if (t != null) updated[f] = t;
    }
    final geom = j['geom'];
    final lat = (geom is Map ? geom['lat'] : null) ?? j['latitude'];
    final lon = (geom is Map ? geom['lon'] : null) ?? j['longitude'];
    // The raw latitude/longitude fields are in 1e-5 degrees.
    double norm(Object? v) {
      final d = v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
      return d.abs() > 180 ? d / 100000 : d;
    }

    Set<FuelType> fuels(Object? list) => {
      for (final n in (list is List ? list : const []))
        for (final f in FuelType.values)
          if (f.dataName == n) f,
    };
    return FuelStation(
      motorway: j['pop'] == 'A',
      department: '${j['code_departement'] ?? ''}',
      available: fuels(j['carburants_disponibles']),
      unavailable: {
        ...fuels(j['carburants_indisponibles']),
        ...fuels(j['carburants_rupture_definitive']),
        ...fuels(j['carburants_rupture_temporaire']),
      },
      id: '${j['id']}',
      address: '${j['adresse'] ?? ''}'.trim(),
      city: '${j['ville'] ?? ''}'.trim(),
      location: GeoPoint(norm(lat), norm(lon)),
      prices: prices,
      updated: updated,
      open24h: j['horaires_automate_24_24'] == 'Oui',
    );
  }
}

/// A station relative to me (and to my route when navigating).
class FuelOption {
  const FuelOption(this.station, this.info, {required this.distanceM, this.detourM, this.alongM});

  final FuelStation station;
  final PriceInfo info;
  double get price => info.value;

  /// Straight-line distance from me, or along my route when [alongM] is set.
  final double distanceM;

  /// Extra distance to leave the route and come back (round trip).
  final double? detourM;

  /// Distance ahead on my route.
  final double? alongM;
}

/// French government open data: real-time fuel prices of every station
/// (data.economie.gouv.fr, no API key). Only the search area is sent.
class FuelService {
  FuelService({http.Client? client, this.baseUrl = AppConfig.fuelUrl}) : _client = client ?? http.Client();

  final http.Client _client;
  final String baseUrl;

  /// A price older than this is not trusted (stations update daily).
  static const freshDays = 3;

  /// Average recent price of [fuel] per (department, motorway), for the
  /// [departments] of the stations found. Fallback reference for estimates.
  Future<Map<(String, bool), double>> departmentAverages(FuelType fuel, Set<String> departments) async {
    final deps = departments.where((d) => RegExp(r'^[0-9AB]{2,3}$').hasMatch(d)).take(6).toList();
    if (deps.isEmpty) return const {};
    final where =
        'code_departement in (${deps.map((d) => '"$d"').join(',')}) '
        'and ${fuel.field}_maj >= now(days=-$freshDays)';
    final uri = Uri.parse('$baseUrl/records').replace(
      queryParameters: {
        'select': 'code_departement, pop, avg(${fuel.field}_prix) as price',
        'where': where,
        'group_by': 'code_departement, pop',
        'limit': '50',
      },
    );
    try {
      final res = await _client
          .get(uri, headers: {'User-Agent': AppConfig.userAgent})
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return const {};
      return parseDepartmentAverages(jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>);
    } catch (_) {
      return const {};
    }
  }

  static Map<(String, bool), double> parseDepartmentAverages(Map<String, dynamic> json) => {
    for (final r in (json['results'] as List? ?? const []).cast<Map>())
      if (r['price'] is num) ('${r['code_departement']}', r['pop'] == 'A'): (r['price'] as num).toDouble(),
  };

  static String _circle(GeoPoint p, double km) =>
      "within_distance(geom, geom'POINT(${p.lon.toStringAsFixed(4)} ${p.lat.toStringAsFixed(4)})', ${km.toStringAsFixed(1)}km)";

  /// Stations within one of the [circles] (center, radius km).
  Future<List<FuelStation>> search(List<(GeoPoint, double)> circles) async {
    if (circles.isEmpty) return const [];
    final where = circles.map((c) => _circle(c.$1, c.$2)).join(' OR ');
    final uri = Uri.parse('$baseUrl/records').replace(queryParameters: {'where': where, 'limit': '100'});
    final http.Response res;
    try {
      res = await _client.get(uri, headers: {'User-Agent': AppConfig.userAgent}).timeout(const Duration(seconds: 15));
    } catch (_) {
      throw Exception('Prix des carburants indisponibles. Vérifiez la connexion.');
    }
    if (res.statusCode != 200) throw Exception('Prix des carburants indisponibles (${res.statusCode}).');
    final json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    return [for (final r in (json['results'] as List? ?? const [])) FuelStation.fromJson(r as Map<String, dynamic>)];
  }

  /// Circles covering the next [aheadM] of a route: one every 8 km, 3 km
  /// radius (the API caps one query, so at most 8 circles).
  static List<(GeoPoint, double)> corridor(
    List<GeoPoint> shape,
    List<double> cum,
    double fromM, {
    double aheadM = 60000,
  }) {
    final out = <(GeoPoint, double)>[];
    if (shape.length < 2) return out;
    final end = math.min(cum.last, fromM + aheadM);
    for (var d = fromM + 2000; d <= end && out.length < 8; d += 8000) {
      final pts = shapeBetween(shape, cum, d, d + 1);
      if (pts.isNotEmpty) out.add((pts.first, 4.0));
    }
    if (out.isEmpty) out.add((shape.last, 3.0));
    return out;
  }

  /// Sorts stations selling [fuel] by price. With a route, keeps only those
  /// ahead and within [maxDetourM] round trip of it.
  static List<FuelOption> rank(
    List<FuelStation> stations,
    FuelType fuel, {
    required GeoPoint me,
    FuelReference? reference,
    DateTime? now,
    List<GeoPoint>? route,
    List<double>? cum,
    double? myAlongM,
    double maxDetourM = 3000,
    Map<(String, FuelType), CommunityPrice> community = const {},
  }) {
    final at = now ?? DateTime.now();
    final ref = reference ?? FuelReference(stations, now: at);
    final out = <FuelOption>[];
    for (final s in stations) {
      final price = s.priceFor(fuel, ref, at, community: community[(s.id, fuel)]);
      if (price == null) continue;
      if (route != null && cum != null && myAlongM != null && route.length >= 2) {
        var best = double.infinity, along = 0.0;
        for (var i = 0; i < route.length - 1; i++) {
          final pr = projectOnSegment(s.location, route[i], route[i + 1]);
          if (pr.distanceM < best) {
            best = pr.distanceM;
            along = cum[i] + pr.t * (cum[i + 1] - cum[i]);
          }
        }
        final detour = best * 2.6; // there and back, roads are not straight
        if (along < myAlongM + 300 || detour > maxDetourM) continue;
        out.add(FuelOption(s, price, distanceM: along - myAlongM, detourM: detour, alongM: along));
      } else {
        out.add(FuelOption(s, price, distanceM: distanceM(me, s.location)));
      }
    }
    out.sort((a, b) {
      // Same price: official before estimate, then the closest.
      final c = (a.price * 1000).round().compareTo((b.price * 1000).round());
      if (c != 0) return c;
      if (a.info.isEstimate != b.info.isEstimate) return a.info.isEstimate ? 1 : -1;
      return a.distanceM.compareTo(b.distanceM);
    });
    return out;
  }
}

/// Drivers' fuel prices on the Plume server ("j'ai payé 1,89 €").
class CommunityFuelService {
  CommunityFuelService({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  static const _headers = {'Content-Type': 'application/json', 'User-Agent': AppConfig.userAgent};

  Future<Map<(String, FuelType), CommunityPrice>> list(
    String server,
    Iterable<String> stationIds, {
    DateTime? now,
  }) async {
    final ids = stationIds.where((i) => RegExp(r'^[0-9]{5,12}$').hasMatch(i)).take(100).toList();
    if (server.isEmpty || ids.isEmpty) return const {};
    final uri = Uri.parse(server).resolve('/v1/fuel').replace(queryParameters: {'stations': ids.join(',')});
    try {
      final res = await _client.get(uri, headers: _headers).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return const {};
      return parse(jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>, now ?? DateTime.now());
    } catch (_) {
      return const {};
    }
  }

  static Map<(String, FuelType), CommunityPrice> parse(Map<String, dynamic> json, DateTime now) {
    final out = <(String, FuelType), CommunityPrice>{};
    for (final p in (json['prices'] as List? ?? const []).cast<Map>()) {
      final fuel = FuelType.values.where((f) => f.field == p['fuel']).firstOrNull;
      final price = p['price'];
      if (fuel == null || price is! num) continue;
      out[('${p['station']}', fuel)] = CommunityPrice(
        price.toDouble(),
        (p['n'] as num?)?.toInt() ?? 1,
        now.subtract(Duration(seconds: (p['age'] as num?)?.toInt() ?? 0)),
      );
    }
    return out;
  }

  /// Sends the price I paid. Throws with a readable message on failure.
  Future<void> report(String server, String stationId, FuelType fuel, double price) async {
    final res = await _client
        .post(
          Uri.parse(server).resolve('/v1/fuel'),
          headers: _headers,
          body: jsonEncode({'station': stationId, 'fuel': fuel.field, 'price': double.parse(price.toStringAsFixed(3))}),
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode >= 300) {
      Object? body;
      try {
        body = jsonDecode(utf8.decode(res.bodyBytes));
      } catch (_) {}
      throw Exception(
        body is Map && body['error'] != null
            ? '${body['error']}'
            : 'Ce serveur n\'est pas un serveur Plume (erreur ${res.statusCode}).',
      );
    }
  }
}
