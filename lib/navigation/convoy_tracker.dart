import 'dart:math' as math;

import '../core/geo.dart';
import '../models/convoy.dart';

/// Where another vehicle is relative to me.
class ConvoyGap {
  const ConvoyGap({
    required this.member,
    required this.distanceM,
    required this.timeS,
    required this.ahead,
    required this.onMyRoute,
  });

  final ConvoyMember member;

  /// Distance between us: along my route when the member is on it,
  /// straight line otherwise.
  final double distanceM;

  /// Estimated time gap (how long the one behind needs to reach the other).
  final double timeS;

  /// True when the member is ahead of me on my route.
  final bool ahead;

  /// False when the member is not on my route (different road).
  final bool onMyRoute;
}

/// Separation alert for one member.
class SeparationAlert {
  const SeparationAlert(this.member, this.reason);
  final ConvoyMember member;
  final String reason;
}

/// Pure-Dart convoy logic: time/distance gaps and separation alerts with
/// hysteresis (alert once, re-arm only after the vehicles are together
/// again). No I/O, fully testable.
class ConvoyTracker {
  /// Member farther than this from my route is considered on another road.
  static const offRouteM = 250.0;

  /// Alert when the time gap goes above this...
  static const separateAfterS = 5 * 60.0;

  /// ...or when a member stays on another road for this many updates.
  static const offRouteUpdates = 15;

  /// Back together below this gap (re-arms the alert).
  static const rejoinBelowS = 3 * 60.0;

  /// Speed used to turn distance into time when nobody is moving.
  static const fallbackSpeedMps = 13.9; // 50 km/h

  final Map<String, int> _offRouteCount = {};
  final Set<String> _alerted = {};

  /// Computes the gaps to every other sharing member. [route] / [cum] /
  /// [myAlongM] describe my active route (null when not navigating).
  List<ConvoyGap> gaps({
    required GeoPoint me,
    required double mySpeedMps,
    required List<ConvoyMember> members,
    required String? myId,
    List<GeoPoint>? route,
    List<double>? cum,
    double? myAlongM,
  }) {
    final out = <ConvoyGap>[];
    for (final m in members) {
      final pos = m.position;
      if (m.id == myId || pos == null || !m.sharing) continue;
      final speed = math.max(fallbackSpeedMps, math.max(mySpeedMps, m.speedMps ?? 0) * 0.9);
      if (route != null && cum != null && myAlongM != null && route.length >= 2) {
        final (along, off) = _project(pos, route, cum);
        if (off <= offRouteM) {
          final d = along - myAlongM;
          out.add(ConvoyGap(member: m, distanceM: d.abs(), timeS: d.abs() / speed, ahead: d > 0, onMyRoute: true));
          continue;
        }
        final straight = distanceM(me, pos);
        out.add(ConvoyGap(member: m, distanceM: straight, timeS: straight / speed, ahead: false, onMyRoute: false));
        continue;
      }
      final straight = distanceM(me, pos);
      // Road distance is usually ~1.3x the straight line.
      out.add(
        ConvoyGap(
          member: m,
          distanceM: straight,
          timeS: straight * 1.3 / speed,
          ahead: false,
          onMyRoute: route == null,
        ),
      );
    }
    out.sort((a, b) => a.timeS.compareTo(b.timeS));
    return out;
  }

  /// New separation alerts since the last call (each member alerts once
  /// until back together).
  List<SeparationAlert> alerts(List<ConvoyGap> gaps, {required bool navigating}) {
    final out = <SeparationAlert>[];
    final seen = <String>{};
    for (final g in gaps) {
      final id = g.member.id;
      seen.add(id);
      if (g.member.isStale) continue;
      final off = navigating && !g.onMyRoute;
      _offRouteCount[id] = off ? (_offRouteCount[id] ?? 0) + 1 : 0;

      final together = g.timeS < rejoinBelowS && !off;
      if (together) {
        _alerted.remove(id);
        continue;
      }
      if (_alerted.contains(id)) continue;
      String? reason;
      if (g.timeS > separateAfterS) {
        final min = (g.timeS / 60).round();
        reason = g.onMyRoute
            ? '${g.member.name} est à $min min ${g.ahead ? 'devant' : 'derrière'}'
            : '${g.member.name} est à $min min';
      } else if ((_offRouteCount[id] ?? 0) >= offRouteUpdates) {
        reason = '${g.member.name} a pris une autre route';
      }
      if (reason != null) {
        _alerted.add(id);
        out.add(SeparationAlert(g.member, reason));
      }
    }
    _offRouteCount.removeWhere((id, _) => !seen.contains(id));
    _alerted.removeWhere((id) => !seen.contains(id));
    return out;
  }

  /// (distance along route, distance to route) of [p].
  static (double, double) _project(GeoPoint p, List<GeoPoint> route, List<double> cum) {
    var bestD = double.infinity, bestAlong = 0.0;
    for (var i = 0; i < route.length - 1; i++) {
      final pr = projectOnSegment(p, route[i], route[i + 1]);
      if (pr.distanceM < bestD) {
        bestD = pr.distanceM;
        bestAlong = cum[i] + pr.t * (cum[i + 1] - cum[i]);
      }
    }
    return (bestAlong, bestD);
  }
}
