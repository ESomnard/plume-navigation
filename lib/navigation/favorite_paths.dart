import '../core/geo.dart';

/// A path I actually drove (not the one proposed), kept on the phone only.
class DrivenPath {
  DrivenPath({required this.trace, required this.uses, required this.lastUsed});

  /// Driven positions, thinned to about one point every [FavoritePaths.spacingM].
  final List<GeoPoint> trace;
  int uses;
  DateTime lastUsed;

  GeoPoint get from => trace.first;
  GeoPoint get to => trace.last;

  Map<String, dynamic> toJson() => {
    'p': encodePolyline(trace, precision: 5),
    'n': uses,
    't': lastUsed.millisecondsSinceEpoch ~/ 1000,
  };

  static DrivenPath? fromJson(Object? j) {
    if (j is! Map || j['p'] is! String || j['n'] is! num || j['t'] is! num) return null;
    final trace = decodePolyline(j['p'] as String, precision: 5);
    if (trace.length < 2) return null;
    return DrivenPath(
      trace: trace,
      uses: (j['n'] as num).toInt(),
      lastUsed: DateTime.fromMillisecondsSinceEpoch((j['t'] as num).toInt() * 1000),
    );
  }
}

/// Learns the paths I drive often between the same places, so the route
/// preview can offer "my usual way" even when the router would never
/// propose it (a shortcut I like, a road I find easier…).
class FavoritePaths {
  FavoritePaths({List<DrivenPath>? paths}) : paths = paths ?? [];

  final List<DrivenPath> paths;

  /// Times a path must be driven before it is offered.
  static const minUses = 3;
  static const spacingM = 150.0;
  static const minLengthM = 1000.0;
  static const maxPaths = 40;
  static const keep = Duration(days: 180);

  /// Same trip: start within [startM], end within [endM].
  static const startM = 600.0, endM = 400.0;

  /// Same path: this share of points within [corridorM] of the other one.
  static const corridorM = 120.0, sameShare = 0.85;

  /// Through points sent to the router to follow a learnt path.
  static const viaCount = 6;

  /// Thins raw GPS positions to one point every [spacingM] (end kept).
  static List<GeoPoint> thin(List<GeoPoint> raw) {
    if (raw.isEmpty) return const [];
    final out = [raw.first];
    for (final p in raw.skip(1)) {
      if (distanceM(out.last, p) >= spacingM) out.add(p);
    }
    if (out.length > 1 && distanceM(out.last, raw.last) > 1) out.add(raw.last);
    if (out.length == 1 && raw.length > 1) out.add(raw.last);
    return out;
  }

  /// Share of [a]'s points lying within [corridorM] of polyline [b].
  static double overlap(List<GeoPoint> a, List<GeoPoint> b) {
    if (a.isEmpty || b.length < 2) return 0;
    final cum = cumulativeDistances(b);
    var near = 0;
    for (final p in a) {
      if (locateOnRoute(p, b, cum).offM <= corridorM) near++;
    }
    return near / a.length;
  }

  static bool samePath(List<GeoPoint> a, List<GeoPoint> b) =>
      distanceM(a.first, b.first) <= startM &&
      distanceM(a.last, b.last) <= endM &&
      overlap(a, b) >= sameShare &&
      overlap(b, a) >= sameShare;

  /// Records a finished trip from the positions actually driven.
  /// Returns false when the trace is too short to learn from.
  bool record(List<GeoPoint> raw, {DateTime? now}) {
    final t = now ?? DateTime.now();
    paths.removeWhere((p) => t.difference(p.lastUsed) > keep);
    final trace = thin(raw);
    if (trace.length < 3 || cumulativeDistances(trace).last < minLengthM) return false;
    final known = paths.where((p) => samePath(p.trace, trace)).firstOrNull;
    if (known != null) {
      known
        ..uses += 1
        ..lastUsed = t;
    } else {
      paths.add(DrivenPath(trace: trace, uses: 1, lastUsed: t));
      if (paths.length > maxPaths) {
        // Forget the least useful: fewest uses, then oldest.
        paths.sort((a, b) => a.uses != b.uses ? b.uses.compareTo(a.uses) : b.lastUsed.compareTo(a.lastUsed));
        paths.removeRange(maxPaths, paths.length);
      }
    }
    return true;
  }

  /// My usual path for this trip (driven at least [minUses] times).
  DrivenPath? preferredFor(GeoPoint from, GeoPoint to) {
    DrivenPath? best;
    for (final p in paths) {
      if (p.uses < minUses) continue;
      if (distanceM(p.from, from) > startM || distanceM(p.to, to) > endM) continue;
      if (best == null || p.uses > best.uses || (p.uses == best.uses && p.lastUsed.isAfter(best.lastUsed))) best = p;
    }
    return best;
  }

  /// Evenly spaced points along [trace] (ends excluded), for the router to
  /// pass through.
  static List<GeoPoint> viasOf(List<GeoPoint> trace, {int count = viaCount}) {
    if (trace.length < 2) return const [];
    final cum = cumulativeDistances(trace);
    final total = cum.last;
    if (total <= 0) return const [];
    final out = <GeoPoint>[];
    var i = 0;
    for (var k = 1; k <= count; k++) {
      final d = total * k / (count + 1);
      while (i < cum.length - 2 && cum[i + 1] < d) {
        i++;
      }
      final seg = cum[i + 1] - cum[i];
      out.add(lerp(trace[i], trace[i + 1], seg <= 0 ? 0 : ((d - cum[i]) / seg).clamp(0.0, 1.0)));
    }
    return out;
  }

  Map<String, dynamic> toJson() => {
    'paths': [for (final p in paths) p.toJson()],
  };

  factory FavoritePaths.fromJson(Map<String, dynamic> j) =>
      FavoritePaths(paths: [for (final p in (j['paths'] as List? ?? const [])) ?DrivenPath.fromJson(p)]);
}
