import '../core/geo.dart';

/// Where a slowdown comes from.
enum SlowdownSource {
  /// Speeds measured right now by road sensors (Bison Futé).
  live,

  /// Learnt from my own past trips at this time of day.
  usual,
}

/// A stretch of a route slower than the routing engine planned.
class Slowdown {
  const Slowdown({
    required this.startM,
    required this.endM,
    required this.delayS,
    required this.speedRatio,
    required this.source,
  });

  /// Start and end, in meters along the route.
  final double startM, endM;

  /// Time lost compared with the planned time.
  final double delayS;

  /// Expected speed / planned speed (0.3 = three times slower).
  final double speedRatio;

  final SlowdownSource source;

  double get lengthM => endM - startM;

  /// 0 = slow, 1 = heavy, 2 = almost stopped (map colours).
  int get level => speedRatio < 0.25
      ? 2
      : speedRatio < 0.5
      ? 1
      : 0;

  Slowdown copyWith({double? startM, double? endM, double? delayS, double? speedRatio}) => Slowdown(
    startM: startM ?? this.startM,
    endM: endM ?? this.endM,
    delayS: delayS ?? this.delayS,
    speedRatio: speedRatio ?? this.speedRatio,
    source: source,
  );
}

/// Traffic expected along one route.
class RouteTraffic {
  const RouteTraffic(this.slowdowns, {this.liveCoverage = const []});

  static const none = RouteTraffic([]);

  /// Sorted by [Slowdown.startM], not overlapping.
  final List<Slowdown> slowdowns;

  /// Stretches (start, end) where live sensors measured the traffic, slow
  /// or not: shown as "measured" rather than guessed.
  final List<(double, double)> liveCoverage;

  double get delayS => slowdowns.fold(0.0, (s, x) => s + x.delayS);

  bool get isEmpty => slowdowns.isEmpty;

  /// Delay still ahead from [alongM] (a slowdown being driven through
  /// counts for its remaining part only).
  double delayAheadS(double alongM) {
    var s = 0.0;
    for (final x in slowdowns) {
      if (x.endM <= alongM) continue;
      if (x.startM >= alongM || x.lengthM <= 0) {
        s += x.delayS;
      } else {
        s += x.delayS * (x.endM - alongM) / x.lengthM;
      }
    }
    return s;
  }

  /// Next slowdown starting ahead of [alongM].
  Slowdown? nextAhead(double alongM) {
    for (final x in slowdowns) {
      if (x.startM > alongM) return x;
    }
    return null;
  }

  /// Middle of each slowdown of at least [minDelayS], for a request that
  /// avoids them.
  List<GeoPoint> jamPoints(List<GeoPoint> shape, List<double> cum, {double minDelayS = 180, int max = 3}) {
    final big = [...slowdowns.where((s) => s.delayS >= minDelayS)]..sort((a, b) => b.delayS.compareTo(a.delayS));
    return [
      for (final s in big.take(max))
        if (shapeBetween(shape, cum, s.startM, s.endM) case final part when part.length >= 2) part[part.length ~/ 2],
    ];
  }
}
