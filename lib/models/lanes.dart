import '../core/geo.dart';

/// One lane at an intersection.
class Lane {
  const Lane({required this.indications, required this.valid, required this.preferred, this.validIndication});

  /// Arrows painted on the road: straight, left, right, slight left,
  /// sharp right, uturn...
  final List<String> indications;

  /// Lane leads where the route goes.
  final bool valid;

  /// Best lane(s) to be in (subset of valid).
  final bool preferred;

  /// The arrow of this lane that matches the route.
  final String? validIndication;
}

/// Lanes at one point of the route.
class LaneSet {
  const LaneSet({required this.location, required this.lanes, this.alongM = 0});

  final GeoPoint location;
  final List<Lane> lanes;

  /// Distance from route start (set when matched to the route).
  final double alongM;

  /// Only worth showing when some lanes are wrong for the route.
  bool get hasChoice => lanes.length > 1 && lanes.any((l) => !l.valid) && lanes.any((l) => l.valid);

  LaneSet at(double along) => LaneSet(location: location, lanes: lanes, alongM: along);
}

/// Lane sets matched to the route, looked up by distance.
class RouteLanes {
  RouteLanes(List<LaneSet> sets) : sets = [...sets]..sort((a, b) => a.alongM.compareTo(b.alongM));

  final List<LaneSet> sets;

  /// Lanes to show before a maneuver located at [maneuverAlongM]: the
  /// last useful lane set in the 300 m before it (or right at it).
  LaneSet? forManeuver(double maneuverAlongM, {required double currentAlongM}) {
    LaneSet? best;
    for (final s in sets) {
      if (s.alongM < currentAlongM - 5) continue;
      if (s.alongM > maneuverAlongM + 30) break;
      if (s.alongM >= maneuverAlongM - 300 && s.hasChoice) best = s;
    }
    return best;
  }
}
