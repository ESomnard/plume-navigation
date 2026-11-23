import 'package:plume_gps/core/geo.dart';
import 'package:plume_gps/models/nav_route.dart';
import 'package:plume_gps/models/preferences.dart';

/// A route going east for ~1 km, then north for ~1 km (one right... left turn).
/// At lat 48.85, 0.01° lon ≈ 733 m and 0.009° lat ≈ 1000 m.
NavRoute lShapedRoute() {
  final shape = <GeoPoint>[
    for (var i = 0; i <= 10; i++) GeoPoint(48.85, 2.30 + i * 0.00136), // ~1 km east
    for (var i = 1; i <= 10; i++) GeoPoint(48.85 + i * 0.0009, 2.3136), // ~1 km north
  ];
  return NavRoute(
    shape: shape,
    lengthM: 2000,
    durationS: 200,
    style: RouteStyle.fastest,
    maneuvers: const [
      Maneuver(type: 1, instruction: 'Conduisez vers l\'est.', verbalPre: 'Conduisez vers l\'est.',
          beginShapeIndex: 0, endShapeIndex: 10, lengthM: 1000, timeS: 100),
      Maneuver(type: 15, instruction: 'Tournez à gauche.', verbalAlert: 'Tournez à gauche.',
          verbalPre: 'Tournez à gauche sur Rue B.', beginShapeIndex: 10, endShapeIndex: 20, lengthM: 1000, timeS: 100),
      Maneuver(type: 4, instruction: 'Vous êtes arrivé.', verbalPre: 'Vous êtes arrivé à destination.',
          beginShapeIndex: 20, endShapeIndex: 20, lengthM: 0, timeS: 0),
    ],
  );
}
