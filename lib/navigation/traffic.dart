import 'dart:math' as math;

import '../core/geo.dart';
import '../models/nav_route.dart';
import '../models/traffic.dart';

/// One road sensor measuring the average speed on a stretch of road, in
/// one direction (Bison Futé open data, national roads).
class TrafficSensor {
  const TrafficSensor({
    required this.id,
    required this.from,
    required this.to,
    required this.speedKph,
    this.headingDeg,
    this.lengthM = 500,
  });

  final String id;

  /// Start and end of the measured stretch, in the direction of travel.
  /// Equal for a point sensor: its direction is then [headingDeg].
  final GeoPoint from, to;
  final double speedKph;

  /// General direction of travel of a point sensor (0 = north).
  final double? headingDeg;

  /// Length covered by a point sensor.
  final double lengthM;

  bool get isPoint => distanceM(from, to) < 30;
}

/// Lambert-93 (RGF93, EPSG:2154) to WGS84, IGN formulas.
GeoPoint lambert93ToWgs84(double x, double y) {
  const n = 0.7256077650532670, c = 11754255.426096, xs = 700000.0, ys = 12655612.049876;
  const e = 0.08181919104281579, lon0 = 3 * math.pi / 180;
  final dx = x - xs, dy = ys - y;
  final r = math.sqrt(dx * dx + dy * dy);
  final gamma = math.atan(dx / dy);
  final lon = lon0 + gamma / n;
  final iso = -math.log(r / c) / n;
  var lat = 2 * math.atan(math.exp(iso)) - math.pi / 2;
  for (var i = 0; i < 12; i++) {
    final es = e * math.sin(lat);
    lat = 2 * math.atan(math.pow((1 + es) / (1 - es), e / 2) * math.exp(iso)) - math.pi / 2;
  }
  return GeoPoint(lat * 180 / math.pi, lon * 180 / math.pi);
}

/// Planned (routing engine) time at each vertex of a route, from its
/// maneuver times.
List<double> plannedTimes(NavRoute r, List<double> cum) {
  final t = List<double>.filled(r.shape.length, 0);
  if (r.shape.length < 2) return t;
  final total = cum.last;
  if (r.maneuvers.isEmpty) {
    for (var i = 0; i < t.length; i++) {
      t[i] = total <= 0 ? 0 : r.durationS * cum[i] / total;
    }
    return t;
  }
  var filled = 0;
  for (final m in r.maneuvers) {
    final b = m.beginShapeIndex.clamp(0, t.length - 1), e = m.endShapeIndex.clamp(0, t.length - 1);
    if (e <= b) continue;
    final base = t[b], len = cum[e] - cum[b];
    for (var k = b + 1; k <= e; k++) {
      t[k] = base + (len <= 0 ? 0 : m.timeS * (cum[k] - cum[b]) / len);
    }
    filled = math.max(filled, e);
  }
  for (var k = filled + 1; k < t.length; k++) {
    t[k] = t[filled];
  }
  return t;
}

/// Interpolated planned time at [alongM].
double plannedTimeAt(List<double> cum, List<double> times, double alongM) {
  if (cum.length < 2) return 0;
  if (alongM <= 0) return times.first;
  if (alongM >= cum.last) return times.last;
  var lo = 0, hi = cum.length - 1;
  while (hi - lo > 1) {
    final mid = (lo + hi) >> 1;
    if (cum[mid] <= alongM) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  final seg = cum[hi] - cum[lo];
  return times[lo] + (seg <= 0 ? 0 : (times[hi] - times[lo]) * (alongM - cum[lo]) / seg);
}

/// Expected traffic on routes: live sensor speeds first, then what I
/// usually meet at this time of day (learnt on the phone). Pure Dart.
class TrafficModel {
  TrafficModel._();

  /// A sensor end farther than this from the route is not on it.
  static const maxOffM = 60.0;

  /// Below this share of the planned speed, a stretch counts as slowed.
  static const slowRatio = 0.75;

  /// Smaller losses are noise.
  static const minDelayS = 15.0;

  /// Two slowed sensors closer than this: the jam goes on between them.
  static const bridgeM = 5000.0;

  /// A jam seen now is fully trusted for the next half hour of driving,
  /// then less and less (it will have moved or cleared).
  static const liveFullS = 1800.0, liveFadeS = 3600.0, liveFloor = 0.3;

  /// Traffic expected on [r]. [fromAlongM]: current position on the route
  /// (slowdowns behind are skipped, times count from there).
  static RouteTraffic forRoute(
    NavRoute r, {
    List<TrafficSensor> sensors = const [],
    TrafficMemory? memory,
    DateTime? departure,
    double fromAlongM = 0,
  }) {
    if (r.shape.length < 2) return RouteTraffic.none;
    final cum = cumulativeDistances(r.shape);
    final times = plannedTimes(r, cum);
    final t0 = plannedTimeAt(cum, times, fromAlongM);
    final (live, covered) = matchLive(r, sensors, cum, times);
    final out = <Slowdown>[];
    for (final s in live) {
      if (s.endM <= fromAlongM) continue;
      final reachS = plannedTimeAt(cum, times, s.startM) - t0;
      final w = reachS <= liveFullS ? 1.0 : math.max(liveFloor, 1 - (reachS - liveFullS) / liveFadeS);
      out.add(s.copyWith(delayS: s.delayS * w));
    }
    if (memory != null && departure != null) {
      for (final s in memory.slowdownsFor(r, cum, times, departure, fromAlongM: fromAlongM)) {
        // Live measurements win over habits where they exist.
        if (covered.any((c) => s.startM < c.$2 && s.endM > c.$1)) continue;
        out.add(s);
      }
    }
    out.sort((a, b) => a.startM.compareTo(b.startM));
    return RouteTraffic([
      for (final s in out)
        if (s.delayS >= minDelayS) s,
    ], liveCoverage: covered);
  }

  /// Live slowdowns on [r] and the stretches covered by sensors.
  static (List<Slowdown>, List<(double, double)>) matchLive(
    NavRoute r,
    List<TrafficSensor> sensors,
    List<double> cum,
    List<double> times,
  ) {
    if (sensors.isEmpty) return (const [], const []);
    final b = boundsOf(r.shape);
    const pad = 0.01;
    final near = [
      for (final s in sensors)
        if (s.from.lat >= b[0] - pad &&
            s.from.lat <= b[2] + pad &&
            s.from.lon >= b[1] - pad &&
            s.from.lon <= b[3] + pad)
          s,
    ];
    if (near.isEmpty) return (const [], const []);
    // Coarse shape (one point every ~300 m) to drop far sensors cheaply.
    final coarse = <GeoPoint>[r.shape.first];
    for (final p in r.shape) {
      if (distanceM(coarse.last, p) >= 300) coarse.add(p);
    }
    coarse.add(r.shape.last);

    final hits = <(double, double, double)>[]; // start, end, ratio
    for (final s in near) {
      if (!coarse.any((p) => distanceM(p, s.from) < 800)) continue;
      final span = _span(s, r.shape, cum);
      if (span == null) continue;
      final (a, z) = span;
      final plannedS = plannedTimeAt(cum, times, z) - plannedTimeAt(cum, times, a);
      if (plannedS <= 0) continue;
      final plannedKph = (z - a) / plannedS * 3.6;
      hits.add((a, z, (math.max(s.speedKph, 5) / plannedKph).clamp(0.0, 1.5)));
    }
    hits.sort((x, y) => x.$1.compareTo(y.$1));
    final covered = [for (final h in hits) (h.$1, h.$2)];

    // Slowed stretches, merged across short gaps between slowed sensors.
    final slow = [
      for (final h in hits)
        if (h.$3 < slowRatio) h,
    ];
    final merged = <(double, double, double, double)>[]; // start, end, plannedS, lostS
    double lost(double a, double z, double ratio) {
      final p = plannedTimeAt(cum, times, z) - plannedTimeAt(cum, times, a);
      return p / ratio - p;
    }

    for (final h in slow) {
      final p = plannedTimeAt(cum, times, h.$2) - plannedTimeAt(cum, times, h.$1);
      if (merged.isNotEmpty && h.$1 - merged.last.$2 <= bridgeM && h.$1 >= merged.last.$2) {
        final m = merged.removeLast();
        // Gap: no measure, assume the average slowness of both ends.
        final prevRatio = m.$3 / (m.$3 + m.$4);
        final gapLost = lost(m.$2, h.$1, (prevRatio + h.$3) / 2);
        final gapPlanned = plannedTimeAt(cum, times, h.$1) - plannedTimeAt(cum, times, m.$2);
        merged.add((m.$1, h.$2, m.$3 + gapPlanned + p, m.$4 + gapLost + lost(h.$1, h.$2, h.$3)));
      } else if (merged.isNotEmpty && h.$1 < merged.last.$2) {
        // Overlapping sensors: keep the slower reading on the overlap.
        final m = merged.removeLast();
        final end = math.max(m.$2, h.$2);
        final extraPlanned = plannedTimeAt(cum, times, end) - plannedTimeAt(cum, times, m.$2);
        merged.add((m.$1, end, m.$3 + extraPlanned, m.$4 + math.max(0.0, lost(m.$2, end, h.$3))));
      } else {
        merged.add((h.$1, h.$2, p, lost(h.$1, h.$2, h.$3)));
      }
    }
    return (
      [
        for (final m in merged)
          if (m.$4 >= minDelayS)
            Slowdown(
              startM: m.$1,
              endM: m.$2,
              delayS: m.$4,
              speedRatio: m.$3 / (m.$3 + m.$4),
              source: SlowdownSource.live,
            ),
      ],
      covered,
    );
  }

  /// Where sensor [s] lies on the route (start, end along it), or null if
  /// it is not on it or measures the other direction.
  static (double, double)? _span(TrafficSensor s, List<GeoPoint> shape, List<double> cum) {
    final a = locateOnRoute(s.from, shape, cum);
    if (a.offM > maxOffM) return null;
    if (s.isPoint) {
      final h = s.headingDeg;
      if (h == null) return null;
      final b0 = math.max(0.0, a.alongM - 150), b1 = math.min(cum.last, a.alongM + 150);
      final part = shapeBetween(shape, cum, b0, b1);
      if (part.length < 2) return null;
      final d = (bearingDeg(part.first, part.last) - h).abs() % 360;
      if (math.min(d, 360 - d) > 90) return null;
      final half = math.max(150.0, s.lengthM / 2);
      return (math.max(0.0, a.alongM - half), math.min(cum.last, a.alongM + half));
    }
    final z = locateOnRoute(s.to, shape, cum);
    if (z.offM > maxOffM) return null;
    final straight = distanceM(s.from, s.to);
    final along = z.alongM - a.alongM;
    // Reversed order: the other carriageway. Much longer: not the same road.
    if (along < straight * 0.6 || along > straight * 2.5 + 200) return null;
    return (a.alongM, z.alongM);
  }

  /// Among the fast routes ("Rapide", "Alternative"), the quickest with
  /// traffic becomes "Rapide" (and takes the first fast place) when it
  /// saves at least a minute.
  static void rankFastest(List<NavRoute> routes) {
    final fast = routes.indexWhere((r) => r.label == 'Rapide');
    if (fast < 0) return;
    var best = fast;
    for (var i = 0; i < routes.length; i++) {
      if (routes[i].label == 'Alternative' && routes[i].durationWithTrafficS + 60 < routes[best].durationWithTrafficS) {
        best = i;
      }
    }
    if (best == fast) return;
    final a = routes[fast], b = routes[best];
    a.label = 'Alternative';
    b.label = 'Rapide';
    routes[fast] = b;
    routes[best] = a;
  }
}

/// Day types with different traffic.
int dayType(DateTime t) => switch (t.weekday) {
  DateTime.saturday => 1,
  DateTime.sunday => 2,
  _ => 0,
};

/// My own "historical traffic": how much slower than planned each piece
/// of road was when I drove it, by direction, day type and hour. Learnt
/// on the phone only, from the trips guided by the app.
class TrafficMemory {
  TrafficMemory();

  /// Grid cell (~450 m north–south, ~300 m east–west in France).
  static const cellDeg = 0.004;
  static const chunkM = 500.0;
  static const maxEntries = 20000;
  static const keepDays = 180;

  /// Smaller extra time is not worth showing.
  static const minRatio = 1.15;

  /// key → (ratio, count, day of last observation since epoch)
  final Map<String, (double, int, int)> entries = {};

  static String key(GeoPoint p, double headingDeg, DateTime at) {
    final la = (p.lat / cellDeg).floor(), lo = (p.lon / cellDeg).floor();
    final h = ((headingDeg % 360) / 45).round() % 8;
    return '$la:$lo:$h:${dayType(at)}:${at.hour}';
  }

  static int _day(DateTime t) => t.millisecondsSinceEpoch ~/ 86400000;

  /// Records one driven piece: [actualS] seconds where [plannedS] were
  /// planned, started at [at].
  void observe(GeoPoint mid, double headingDeg, DateTime at, double plannedS, double actualS) {
    if (plannedS < 5 || actualS <= 0) return;
    final ratio = actualS / plannedS;
    // A stop (fuel, break, drop-off) is not traffic.
    if (ratio > 6) return;
    final k = key(mid, headingDeg, at);
    final old = entries[k];
    final r = ratio.clamp(0.5, 5.0);
    if (old == null) {
      entries[k] = (r, 1, _day(at));
    } else {
      final w = math.max(1 / (old.$2 + 1), 0.3); // recent trips weigh more
      entries[k] = (old.$1 + (r - old.$1) * w, math.min(old.$2 + 1, 50), _day(at));
    }
    if (entries.length > maxEntries) prune(at);
  }

  /// Slowness ratio for that place, direction and time, or null when not
  /// learnt (at least two trips needed: one could be a fluke).
  double? ratioAt(GeoPoint p, double headingDeg, DateTime at) {
    double? get(DateTime t) {
      final e = entries[key(p, headingDeg, t)];
      return e != null && e.$2 >= 2 ? e.$1 : null;
    }

    final exact = get(at);
    if (exact != null) return exact;
    // Next or previous hour, when close to it.
    final other = at.minute >= 30 ? at.add(const Duration(hours: 1)) : at.subtract(const Duration(hours: 1));
    return get(other);
  }

  /// Usual slowdowns along [r] if leaving at [departure].
  List<Slowdown> slowdownsFor(
    NavRoute r,
    List<double> cum,
    List<double> times,
    DateTime departure, {
    double fromAlongM = 0,
  }) {
    if (entries.isEmpty || cum.length < 2) return const [];
    final out = <Slowdown>[];
    var extraS = 0.0;
    final t0 = plannedTimeAt(cum, times, fromAlongM);
    for (var a = fromAlongM; a < cum.last - 1; a += chunkM) {
      final z = math.min(cum.last, a + chunkM);
      final part = shapeBetween(r.shape, cum, a, z);
      if (part.length < 2 || z - a < 100) continue;
      final planned = plannedTimeAt(cum, times, z) - plannedTimeAt(cum, times, a);
      final reach = plannedTimeAt(cum, times, a) - t0 + extraS;
      final at = departure.add(Duration(seconds: reach.round()));
      final ratio = ratioAt(part[part.length ~/ 2], bearingDeg(part.first, part.last), at);
      if (ratio == null || ratio < minRatio) continue;
      final lost = planned * (ratio - 1);
      extraS += lost;
      final prev = out.isEmpty ? null : out.last;
      if (prev != null && (prev.endM - a).abs() < 1) {
        final p = prev.lengthM <= 0 ? 0.0 : prev.delayS / (1 / prev.speedRatio - 1);
        final plannedAll = p + planned;
        final lostAll = prev.delayS + lost;
        out[out.length - 1] = prev.copyWith(endM: z, delayS: lostAll, speedRatio: plannedAll / (plannedAll + lostAll));
      } else {
        out.add(Slowdown(startM: a, endM: z, delayS: lost, speedRatio: 1 / ratio, source: SlowdownSource.usual));
      }
    }
    return out;
  }

  void prune(DateTime now) {
    final today = _day(now);
    entries.removeWhere((_, e) => today - e.$3 > keepDays);
    if (entries.length <= maxEntries) return;
    final byAge = entries.entries.toList()..sort((a, b) => a.value.$3.compareTo(b.value.$3));
    for (final e in byAge.take(entries.length - maxEntries)) {
      entries.remove(e.key);
    }
  }

  Map<String, dynamic> toJson() => {
    'v': 1,
    'e': {
      for (final e in entries.entries) e.key: [double.parse(e.value.$1.toStringAsFixed(2)), e.value.$2, e.value.$3],
    },
  };

  static TrafficMemory fromJson(Map<String, dynamic> j) {
    final m = TrafficMemory();
    final e = j['e'];
    if (e is Map) {
      for (final x in e.entries) {
        final v = x.value as List;
        m.entries[x.key as String] = ((v[0] as num).toDouble(), (v[1] as num).toInt(), (v[2] as num).toInt());
      }
    }
    return m;
  }
}

/// Measures, while driving, how long each [TrafficMemory.chunkM] piece of
/// the route really took, and feeds [memory].
class TrafficRecorder {
  TrafficRecorder(this.route, this.memory) : _cum = cumulativeDistances(route.shape), _times = const [] {
    _times = plannedTimes(route, _cum);
  }

  final NavRoute route;
  final TrafficMemory memory;
  final List<double> _cum;
  List<double> _times;

  /// Last valid sample.
  (DateTime, double)? _last;

  /// Start of the piece being measured (time, along), null until a piece
  /// boundary is crossed (the first piece starts from a standstill).
  (DateTime, double)? _start;

  /// Number of pieces recorded (for tests and the trip log).
  int recorded = 0;

  /// [valid] false while off route or without GPS: the piece in progress is
  /// dropped.
  void feed(DateTime now, double alongM, {bool valid = true}) {
    if (!valid || _cum.length < 2) {
      _last = null;
      _start = null;
      return;
    }
    final last = _last;
    _last = (now, alongM);
    if (last == null || alongM <= last.$2) return;
    final chunk = TrafficMemory.chunkM;
    final b0 = (last.$2 / chunk).floor(), b1 = (alongM / chunk).floor();
    if (b1 == b0) return;
    // Crossed one or more boundaries: interpolate the crossing times.
    final dt = now.difference(last.$1).inMilliseconds;
    for (var b = b0 + 1; b <= b1; b++) {
      final at = b * chunk;
      final f = (at - last.$2) / (alongM - last.$2);
      final t = last.$1.add(Duration(milliseconds: (dt * f).round()));
      final s = _start;
      // The last piece ends at the destination (parking): not recorded.
      if (s != null && at < _cum.last - 200) {
        final planned = plannedTimeAt(_cum, _times, at) - plannedTimeAt(_cum, _times, s.$2);
        final actual = t.difference(s.$1).inMilliseconds / 1000;
        final part = shapeBetween(route.shape, _cum, s.$2, at);
        if (part.length >= 2) {
          memory.observe(part[part.length ~/ 2], bearingDeg(part.first, part.last), s.$1, planned, actual);
          recorded++;
        }
      }
      _start = (t, at);
    }
  }
}
