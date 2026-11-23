/// Legal speed limits along a route, as distance intervals.
///
/// Built from Valhalla `trace_attributes` edges (each edge has a length and,
/// when OSM knows it, a `maxspeed`). Distances are measured from the start of
/// the route, so lookups use the navigation engine's distance along route.
class SpeedLimits {
  SpeedLimits();

  final List<double> _starts = [];
  final List<double> _ends = [];
  final List<int?> _kph = [];

  /// Distance (m) up to which limits are known.
  double get coveredUntilM => _ends.isEmpty ? 0 : _ends.last;
  bool get isEmpty => _starts.isEmpty;

  /// Appends consecutive edges starting at [offsetM]. Each record is
  /// `(lengthM, kph)`; `kph` is null when unknown.
  void addEdges(double offsetM, List<(double, int?)> edges) {
    var at = offsetM;
    for (final (len, kph) in edges) {
      if (len <= 0) continue;
      // Merge with the previous interval when the limit is the same.
      if (_kph.isNotEmpty && _kph.last == kph && (_ends.last - at).abs() < 1) {
        _ends[_ends.length - 1] = at + len;
      } else {
        _starts.add(at);
        _ends.add(at + len);
        _kph.add(kph);
      }
      at += len;
    }
  }

  /// Speed limit (km/h) at [distanceAlongM], or null if unknown.
  int? at(double distanceAlongM) {
    if (_starts.isEmpty) return null;
    // Binary search for the last interval starting at or before the distance.
    var lo = 0, hi = _starts.length - 1, found = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (_starts[mid] <= distanceAlongM) {
        found = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    if (found < 0 || distanceAlongM > _ends[found]) return null;
    return _kph[found];
  }
}
