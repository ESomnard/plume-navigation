import 'dart:math' as math;

import '../core/format.dart';
import '../core/geo.dart';
import '../services/danger_zone_service.dart';

/// A danger zone along the route, in meters from the route start.
class DangerZone {
  const DangerZone(this.startM, this.endM);
  final double startM;
  final double endM;
  double get lengthM => endM - startM;
}

/// Danger zones while navigating, the way French rules allow (décret
/// 2012-3): only a zone of 300 m / 2 km / 4 km is announced, never the
/// position or kind of the control device. The device is placed somewhere
/// inside its zone (stable pseudo-random offset), not at a guessable spot.
class DangerZoneTracker {
  /// A control point this close to the route is on it.
  static const onRouteM = 30.0;

  /// Zones closer than this are merged into one.
  static const mergeGapM = 300.0;

  List<DangerZone> _zones = const [];
  final Set<int> _announced = {};

  List<DangerZone> get zones => _zones;

  /// Where in its zone the device lies (20-85 %), stable per location.
  static double offsetFraction(GeoPoint p) {
    final h = ((p.lat * 100000).round() * 73856093) ^ ((p.lon * 100000).round() * 19349663);
    return 0.2 + (h.abs() % 1000) / 1000 * 0.65;
  }

  /// Builds the zones of a route. Call when the route changes.
  void match(List<DangerPoint> points, List<GeoPoint> route, List<double> cum) {
    _announced.clear();
    if (route.length < 2 || points.isEmpty) {
      _zones = const [];
      return;
    }
    final b = boundsOf(route);
    const pad = 0.002;
    final raw = <DangerZone>[];
    for (final p in points) {
      final l = p.location;
      if (l.lat < b[0] - pad || l.lat > b[2] + pad || l.lon < b[1] - pad || l.lon > b[3] + pad) continue;
      final at = locateOnRoute(l, route, cum);
      if (at.offM > onRouteM) continue;
      final start = at.alongM - offsetFraction(l) * p.lengthM;
      raw.add(DangerZone(math.max(0, start), math.min(cum.last, start + p.lengthM)));
    }
    raw.sort((a, b) => a.startM.compareTo(b.startM));
    final merged = <DangerZone>[];
    for (final z in raw) {
      if (merged.isNotEmpty && z.startM - merged.last.endM < mergeGapM) {
        final last = merged.removeLast();
        merged.add(DangerZone(last.startM, math.max(last.endM, z.endM)));
      } else {
        merged.add(z);
      }
    }
    _zones = merged;
  }

  /// The zone I am in, with what is left of it.
  ({DangerZone zone, double leftM})? current(double myAlongM) {
    for (final z in _zones) {
      if (myAlongM >= z.startM && myAlongM < z.endM) return (zone: z, leftM: z.endM - myAlongM);
      if (z.startM > myAlongM) break;
    }
    return null;
  }

  /// Next zone ahead (not entered yet), with its distance.
  ({DangerZone zone, double inM})? next(double myAlongM) {
    for (final z in _zones) {
      if (z.startM > myAlongM) return (zone: z, inM: z.startM - myAlongM);
    }
    return null;
  }

  /// Voice text when reaching a zone (once per zone): a few seconds
  /// before its start, or right away if starting inside one.
  String? announcement(double myAlongM, double speedMps, {int? limitKph}) {
    final lead = math.max(150.0, speedMps * 8);
    for (var i = 0; i < _zones.length; i++) {
      final z = _zones[i];
      if (z.endM <= myAlongM) continue;
      if (z.startM - myAlongM > lead) break;
      if (!_announced.add(i)) return null;
      final left = math.min(z.lengthM, z.endM - myAlongM);
      final limit = limitKph == null ? '' : ' Limite $limitKph.';
      return 'Zone de danger sur ${spokenDistance(left)}.$limit';
    }
    return null;
  }
}
