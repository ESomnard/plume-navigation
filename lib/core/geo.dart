import 'dart:math' as math;

/// Minimal immutable coordinate, independent of any map SDK so the
/// navigation logic stays pure Dart and unit-testable.
class GeoPoint {
  const GeoPoint(this.lat, this.lon);

  final double lat;
  final double lon;

  @override
  bool operator ==(Object other) => other is GeoPoint && other.lat == lat && other.lon == lon;

  @override
  int get hashCode => Object.hash(lat, lon);

  @override
  String toString() => 'GeoPoint($lat, $lon)';
}

const double earthRadiusM = 6371008.8;

double _rad(double deg) => deg * math.pi / 180.0;
double _deg(double rad) => rad * 180.0 / math.pi;

/// Great-circle distance in meters.
double distanceM(GeoPoint a, GeoPoint b) {
  final dLat = _rad(b.lat - a.lat);
  final dLon = _rad(b.lon - a.lon);
  final h =
      math.pow(math.sin(dLat / 2), 2) + math.cos(_rad(a.lat)) * math.cos(_rad(b.lat)) * math.pow(math.sin(dLon / 2), 2);
  return 2 * earthRadiusM * math.asin(math.min(1.0, math.sqrt(h)));
}

/// Initial bearing from [a] to [b], in degrees [0, 360).
double bearingDeg(GeoPoint a, GeoPoint b) {
  final phi1 = _rad(a.lat);
  final phi2 = _rad(b.lat);
  final dLon = _rad(b.lon - a.lon);
  final y = math.sin(dLon) * math.cos(phi2);
  final x = math.cos(phi1) * math.sin(phi2) - math.sin(phi1) * math.cos(phi2) * math.cos(dLon);
  return (_deg(math.atan2(y, x)) + 360) % 360;
}

/// Linear interpolation between two points (fine for short segments).
GeoPoint lerp(GeoPoint a, GeoPoint b, double t) => GeoPoint(a.lat + (b.lat - a.lat) * t, a.lon + (b.lon - a.lon) * t);

/// Result of projecting a point on a segment.
class SegmentProjection {
  const SegmentProjection(this.point, this.t, this.distanceM);

  /// Closest point on the segment.
  final GeoPoint point;

  /// Position along the segment, 0 = start, 1 = end.
  final double t;

  /// Distance from the query point to [point], in meters.
  final double distanceM;
}

/// Projects [p] on segment [a]-[b] using a local equirectangular
/// approximation (accurate to well under a meter for road segments).
SegmentProjection projectOnSegment(GeoPoint p, GeoPoint a, GeoPoint b) {
  final cosLat = math.cos(_rad(p.lat));
  final ax = (a.lon - p.lon) * cosLat, ay = a.lat - p.lat;
  final bx = (b.lon - p.lon) * cosLat, by = b.lat - p.lat;
  final dx = bx - ax, dy = by - ay;
  final len2 = dx * dx + dy * dy;
  var t = len2 == 0 ? 0.0 : -(ax * dx + ay * dy) / len2;
  t = t.clamp(0.0, 1.0);
  final proj = lerp(a, b, t);
  return SegmentProjection(proj, t, distanceM(p, proj));
}

/// Decodes an encoded polyline. Valhalla uses precision 6.
List<GeoPoint> decodePolyline(String encoded, {int precision = 6}) {
  final factor = math.pow(10, precision).toDouble();
  final out = <GeoPoint>[];
  var index = 0, lat = 0, lon = 0;
  while (index < encoded.length) {
    for (var coord = 0; coord < 2; coord++) {
      var shift = 0, result = 0, byte = 0;
      do {
        byte = encoded.codeUnitAt(index++) - 63;
        result |= (byte & 0x1f) << shift;
        shift += 5;
      } while (byte >= 0x20 && index < encoded.length);
      final delta = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      if (coord == 0) {
        lat += delta;
      } else {
        lon += delta;
      }
    }
    out.add(GeoPoint(lat / factor, lon / factor));
  }
  return out;
}

/// Encodes points as a polyline (used by tests and for compact storage).
String encodePolyline(List<GeoPoint> points, {int precision = 6}) {
  final factor = math.pow(10, precision).toDouble();
  final sb = StringBuffer();
  var prevLat = 0, prevLon = 0;
  void enc(int v) {
    var s = v < 0 ? ~(v << 1) : (v << 1);
    while (s >= 0x20) {
      sb.writeCharCode((0x20 | (s & 0x1f)) + 63);
      s >>= 5;
    }
    sb.writeCharCode(s + 63);
  }

  for (final p in points) {
    final lat = (p.lat * factor).round();
    final lon = (p.lon * factor).round();
    enc(lat - prevLat);
    enc(lon - prevLon);
    prevLat = lat;
    prevLon = lon;
  }
  return sb.toString();
}

/// Cumulative distance (m) at each vertex of [shape].
List<double> cumulativeDistances(List<GeoPoint> shape) {
  final out = List<double>.filled(shape.length, 0);
  for (var i = 1; i < shape.length; i++) {
    out[i] = out[i - 1] + distanceM(shape[i - 1], shape[i]);
  }
  return out;
}

/// Bounding box `[minLat, minLon, maxLat, maxLon]`.
List<double> boundsOf(Iterable<GeoPoint> pts) {
  var minLat = 90.0, minLon = 180.0, maxLat = -90.0, maxLon = -180.0;
  for (final p in pts) {
    minLat = math.min(minLat, p.lat);
    maxLat = math.max(maxLat, p.lat);
    minLon = math.min(minLon, p.lon);
    maxLon = math.max(maxLon, p.lon);
  }
  return [minLat, minLon, maxLat, maxLon];
}

/// Part of [shape] still ahead: starts at [from] (the snapped position) on
/// segment [segmentIndex] and follows the remaining vertices. Used to erase
/// the already-driven part of the route line.
List<GeoPoint> remainingShape(List<GeoPoint> shape, int segmentIndex, GeoPoint from) {
  if (shape.isEmpty) return const [];
  final start = segmentIndex + 1;
  if (start >= shape.length) return [from, shape.last];
  return [from, ...shape.sublist(start)];
}

/// Vertices of [shape] between distances [fromM] and [toM] (using the
/// cumulative distances [cum]), with interpolated end points.
List<GeoPoint> shapeBetween(List<GeoPoint> shape, List<double> cum, double fromM, double toM) {
  if (shape.length < 2 || toM <= fromM) return const [];
  GeoPoint pointAt(double d) {
    var i = 0;
    while (i < cum.length - 2 && cum[i + 1] < d) {
      i++;
    }
    final seg = cum[i + 1] - cum[i];
    final t = seg <= 0 ? 0.0 : ((d - cum[i]) / seg).clamp(0.0, 1.0);
    return lerp(shape[i], shape[i + 1], t);
  }

  final from = fromM.clamp(0.0, cum.last), to = toM.clamp(0.0, cum.last);
  return [
    pointAt(from),
    for (var i = 0; i < shape.length; i++)
      if (cum[i] > from && cum[i] < to) shape[i],
    pointAt(to),
  ];
}

/// Where [p] lies relative to a route: its distance to the route and its
/// position along it (meters from the start).
({double offM, double alongM}) locateOnRoute(GeoPoint p, List<GeoPoint> shape, List<double> cum) {
  var best = double.infinity, along = 0.0;
  for (var i = 0; i < shape.length - 1; i++) {
    final pr = projectOnSegment(p, shape[i], shape[i + 1]);
    if (pr.distanceM < best) {
      best = pr.distanceM;
      along = cum[i] + pr.t * (cum[i + 1] - cum[i]);
    }
  }
  return (offM: best, alongM: along);
}

/// [p] rounded to a grid of about [meters] (privacy: searches sent to
/// third-party servers do not reveal the exact position).
GeoPoint roundPoint(GeoPoint p, {double meters = 100}) {
  double r(double v, double step) => (v / step).round() * step;
  final lat = r(p.lat, meters / 111320.0);
  // Longitude grid from the rounded latitude, so nearby points share it.
  final stepLon = meters / (111320.0 * math.cos(_rad(lat)).abs().clamp(0.1, 1.0));
  return GeoPoint(lat, r(p.lon, stepLon));
}
