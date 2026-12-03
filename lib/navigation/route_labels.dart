import 'dart:math' as math;

import '../core/geo.dart';

/// Where to write "durée · km" on each route of the comparison: on the
/// part of the route farthest from the others, so labels don't overlap
/// and clearly belong to their line. One point per shape.
List<GeoPoint> routeLabelPoints(List<List<GeoPoint>> shapes) {
  List<GeoPoint> sample(List<GeoPoint> s, int n, {double from = 0, double to = 1}) {
    if (s.isEmpty) return const [];
    final a = (s.length * from).floor(), b = math.max(a + 1, (s.length * to).ceil());
    final step = math.max(1, (b - a) ~/ n);
    return [for (var i = a; i < b && i < s.length; i += step) s[i]];
  }

  final others = [for (final s in shapes) sample(s, 200)];
  final out = [
    for (var k = 0; k < shapes.length; k++)
      if (shapes[k].isEmpty)
        const GeoPoint(0, 0)
      else if (shapes.length == 1)
        shapes[k][shapes[k].length ~/ 2]
      else
        _farthest(sample(shapes[k], 60, from: 0.2, to: 0.8), [
          for (var j = 0; j < shapes.length; j++)
            if (j != k) ...others[j],
        ]),
  ];
  // Near-identical routes give the same spot: spread the labels along
  // the route instead of stacking them.
  for (var k = 1; k < out.length; k++) {
    final s = shapes[k];
    if (s.length < 2) continue;
    for (var j = 0; j < k; j++) {
      if (distanceM(out[k], out[j]) < 300) {
        out[k] = s[((0.3 + 0.15 * k) % 0.9 * (s.length - 1)).round()];
        break;
      }
    }
  }
  return out;
}

GeoPoint _farthest(List<GeoPoint> candidates, List<GeoPoint> others) {
  var best = candidates.first;
  var bestD = -1.0;
  for (final c in candidates) {
    var d = double.infinity;
    for (final o in others) {
      d = math.min(d, distanceM(c, o));
    }
    if (d > bestD) {
      bestD = d;
      best = c;
    }
  }
  return best;
}
