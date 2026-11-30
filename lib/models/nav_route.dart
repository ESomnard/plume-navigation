import '../core/geo.dart';
import 'preferences.dart';
import 'traffic.dart';

/// One maneuver (instruction) of a route, as returned by Valhalla.
class Maneuver {
  const Maneuver({
    required this.type,
    required this.instruction,
    required this.beginShapeIndex,
    required this.endShapeIndex,
    required this.lengthM,
    required this.timeS,
    this.verbalAlert,
    this.verbalPre,
    this.verbalPost,
    this.streetNames = const [],
    this.roundaboutExit,
    this.exitNumber,
    this.exitToward,
  });

  /// Valhalla maneuver type (see https://valhalla.github.io/valhalla/api/turn-by-turn/api-reference/).
  final int type;
  final String instruction;
  final String? verbalAlert;
  final String? verbalPre;
  final String? verbalPost;
  final int beginShapeIndex;
  final int endShapeIndex;
  final double lengthM;
  final double timeS;
  final List<String> streetNames;
  final int? roundaboutExit;

  /// Motorway exit signage, as on the road sign: "12", "A 6b".
  final String? exitNumber;

  /// Where the exit leads: "Versailles · Orly".
  final String? exitToward;

  bool get isArrival => type == 4 || type == 5 || type == 6;
  bool get isDeparture => type == 1 || type == 2 || type == 3;

  Maneuver shifted(int offset) => Maneuver(
    type: type,
    instruction: instruction,
    verbalAlert: verbalAlert,
    verbalPre: verbalPre,
    verbalPost: verbalPost,
    beginShapeIndex: beginShapeIndex + offset,
    endShapeIndex: endShapeIndex + offset,
    lengthM: lengthM,
    timeS: timeS,
    streetNames: streetNames,
    roundaboutExit: roundaboutExit,
    exitNumber: exitNumber,
    exitToward: exitToward,
  );
}

class NavRoute {
  NavRoute({
    required this.shape,
    required this.maneuvers,
    required this.lengthM,
    required this.durationS,
    required this.style,
    this.hasToll = false,
    this.hasHighway = false,
    this.hasFerry = false,
    this.legEndShapeIndices = const [],
  });

  final List<GeoPoint> shape;
  final List<Maneuver> maneuvers;
  final double lengthM;
  final double durationS;
  final RouteStyle style;
  final bool hasToll;
  final bool hasHighway;
  final bool hasFerry;

  /// Shape index where each leg ends (one leg per stop, plus the last one
  /// at the destination).
  final List<int> legEndShapeIndices;

  /// Shape indices of the intermediate stops (all leg ends but the last).
  List<int> get stopShapeIndices =>
      legEndShapeIndices.length <= 1 ? const [] : legEndShapeIndices.sublist(0, legEndShapeIndices.length - 1);

  /// Display label, set when routes are compared (e.g. "Rapide", "Calme").
  String label = '';

  /// Traffic expected on this route (live sensors, my usual slowdowns).
  RouteTraffic traffic = RouteTraffic.none;

  /// Planned time plus the expected traffic delay.
  double get durationWithTrafficS => durationS + traffic.delayS;

  /// Through points the route was forced to follow (my usual path), kept
  /// so a reroute stays on that path.
  List<GeoPoint> vias = const [];

  /// Number of maneuvers that are not "continue"-like: a rough stress
  /// indicator shown next to each alternative.
  int get maneuverCount => maneuvers.where((m) => !const {0, 7, 8, 17, 22}.contains(m.type)).length;
}
