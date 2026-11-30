import '../core/geo.dart';
import '../models/nav_route.dart';

/// Another way to the destination, found while driving: shown on the map
/// as a thick grey line with its time difference, tappable to take it.
class LiveAlternative {
  LiveAlternative({required this.route, required this.divergent, required this.forkAlongM, required this.deltaS});

  final NavRoute route;

  /// Only the part that differs from my route (shared parts are hidden).
  final List<GeoPoint> divergent;

  /// Where it leaves my route, in meters along my route: once driven
  /// past, the alternative is no longer reachable.
  final double forkAlongM;

  /// Arrival compared with my route when found (+ = later).
  final double deltaS;

  /// Point where the time bubble is drawn (middle of the different part).
  GeoPoint get labelAt {
    final cum = cumulativeDistances(divergent);
    final mid = cum.last / 2;
    var i = 0;
    while (i < cum.length - 2 && cum[i + 1] < mid) {
      i++;
    }
    final seg = cum[i + 1] - cum[i];
    return lerp(divergent[i], divergent[i + 1], seg <= 0 ? 0 : (mid - cum[i]) / seg);
  }

  /// "+4 min", "-2 min", "même temps".
  String get label {
    final m = (deltaS / 60).round();
    if (m == 0) return 'même temps';
    return m > 0 ? '+$m min' : '−${-m} min';
  }

  /// Off my route by more than this: the roads differ.
  static const sameM = 35.0;

  /// Differences shorter than this are not worth showing.
  static const minDivergentM = 300.0;

  /// Builds the alternative, or null when [alt] is in fact my route.
  /// [activeRemainingS] is my route's remaining time when [alt] was
  /// computed (same moment, same position), traffic included.
  static LiveAlternative? compare(NavRoute alt, NavRoute active, {required double activeRemainingS}) {
    if (alt.shape.length < 2 || active.shape.length < 2) return null;
    final mine = _thin(active.shape);
    final mineCum = cumulativeDistances(mine);
    final pts = _thin(alt.shape);
    final where = [for (final p in pts) locateOnRoute(p, mine, mineCum)];
    final first = where.indexWhere((w) => w.offM > sameM);
    if (first < 0) return null;
    final last = where.lastIndexWhere((w) => w.offM > sameM);
    final start = first > 0 ? first - 1 : 0;
    final end = last < pts.length - 1 ? last + 1 : last;
    final divergent = pts.sublist(start, end + 1);
    if (divergent.length < 2 || cumulativeDistances(divergent).last < minDivergentM) return null;
    return LiveAlternative(
      route: alt,
      divergent: divergent,
      forkAlongM: where[start].alongM,
      deltaS: alt.durationWithTrafficS - activeRemainingS,
    );
  }

  /// Keeps the shape light (one point every ~40 m) for comparisons.
  static List<GeoPoint> _thin(List<GeoPoint> shape) {
    final out = [shape.first];
    for (final p in shape.skip(1)) {
      if (distanceM(out.last, p) >= 40) out.add(p);
    }
    if (out.last != shape.last) out.add(shape.last);
    return out;
  }

  /// The alternative whose line is within [maxM] of [p] (a tap), if any.
  static LiveAlternative? near(List<LiveAlternative> alts, GeoPoint p, {double maxM = 80}) {
    LiveAlternative? best;
    var bestD = maxM;
    for (final a in alts) {
      final d = locateOnRoute(p, a.divergent, cumulativeDistances(a.divergent)).offM;
      if (d <= bestD) {
        bestD = d;
        best = a;
      }
    }
    return best;
  }
}
