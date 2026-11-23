import '../core/geo.dart';
import '../models/place.dart';

/// A candidate meeting place and how long each vehicle needs to get there.
class MeetingOption {
  const MeetingOption(this.place, this.timesS);
  final Place place;

  /// Driving time of each vehicle (same order as the vehicles), null when
  /// unreachable.
  final List<double?> timesS;

  double get worstS => timesS.fold<double>(0, (a, t) => t == null || t > a ? (t ?? double.infinity) : a);
  double get totalS => timesS.fold<double>(0, (a, t) => a + (t ?? 1e9));

  /// Gap between the first and the last to arrive.
  double get spreadS {
    final known = timesS.whereType<double>();
    if (known.isEmpty) return 0;
    return known.reduce((a, b) => a > b ? a : b) - known.reduce((a, b) => a < b ? a : b);
  }
}

/// Smart meeting point: a real place (car park, service area, café…)
/// where the group meets with the least waiting, i.e. the one that
/// minimises the longest drive of anyone; ties by total driving time.
class MeetingPoint {
  /// Geographic middle of the vehicles, where candidates are searched.
  static GeoPoint centroid(List<GeoPoint> pts) {
    var lat = 0.0, lon = 0.0;
    for (final p in pts) {
      lat += p.lat;
      lon += p.lon;
    }
    return GeoPoint(lat / pts.length, lon / pts.length);
  }

  /// Best options first; candidates unreachable by someone are dropped.
  static List<MeetingOption> rank(List<Place> candidates, List<List<double?>> timesByVehicle) {
    final out = <MeetingOption>[];
    for (var c = 0; c < candidates.length; c++) {
      final times = [for (final row in timesByVehicle) c < row.length ? row[c] : null];
      if (times.any((t) => t == null)) continue;
      out.add(MeetingOption(candidates[c], times));
    }
    out.sort((a, b) {
      // Within 2 minutes the longest drives are considered equal.
      final w = (a.worstS / 120).round().compareTo((b.worstS / 120).round());
      return w != 0 ? w : a.totalS.compareTo(b.totalS);
    });
    return out;
  }
}
