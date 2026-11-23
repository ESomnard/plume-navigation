import 'package:flutter/material.dart';

import '../models/nav_route.dart';

/// Maps Valhalla maneuver types to Material icons.
IconData maneuverIcon(int type) => switch (type) {
  1 || 2 || 3 => Icons.navigation,
  4 || 5 || 6 => Icons.flag,
  9 => Icons.turn_slight_right,
  10 => Icons.turn_right,
  11 => Icons.turn_sharp_right,
  12 => Icons.u_turn_right,
  13 => Icons.u_turn_left,
  14 => Icons.turn_sharp_left,
  15 => Icons.turn_left,
  16 => Icons.turn_slight_left,
  18 || 20 => Icons.ramp_right,
  19 || 21 => Icons.ramp_left,
  23 => Icons.fork_right,
  24 => Icons.fork_left,
  25 || 37 || 38 => Icons.merge,
  26 || 27 => Icons.roundabout_right,
  28 || 29 => Icons.directions_boat,
  _ => Icons.straight,
};

/// Maneuver icon with the roundabout exit number when there is one
/// ("prenez la 2e sortie" shows a small "2" badge).
class ManeuverIcon extends StatelessWidget {
  const ManeuverIcon({super.key, required this.maneuver, this.size = 48, this.color});

  final Maneuver? maneuver;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final m = maneuver;
    final icon = Icon(maneuverIcon(m?.type ?? 8), size: size, color: color);
    final exit = m?.roundaboutExit;
    if (m == null || m.type != 26 || exit == null || exit <= 0) return icon;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        icon,
        Positioned(
          right: -6,
          bottom: -4,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
            child: Text(
              '$exit',
              semanticsLabel: 'sortie $exit',
              style: TextStyle(
                fontSize: size * 0.33,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
