import 'dart:math' as math;

import '../core/format.dart';
import '../core/geo.dart';
import '../models/road_report.dart';

/// A report located on my route.
class ReportAhead {
  const ReportAhead(this.report, this.alongM, this.distanceM);
  final RoadReport report;
  final double alongM;

  /// Distance from me along the route.
  final double distanceM;
}

/// Pure-Dart logic for community reports while navigating: which reports
/// are on my route and in my direction, when to announce them (once), and
/// when to ask "still there?" after passing one.
class ReportTracker {
  static const onRouteM = 40.0;
  static const maxHeadingGapDeg = 70.0;
  static const askAfterPassingM = 30.0;
  static const askWindow = Duration(minutes: 2);

  final Set<String> _announced = {};
  final Set<String> _asked = {};
  List<ReportAhead> _onRoute = const [];

  List<ReportAhead> get onRoute => _onRoute;

  /// Matches reports to the route. Call when reports or the route change.
  void match(List<RoadReport> reports, List<GeoPoint> route, List<double> cum) {
    final out = <ReportAhead>[];
    if (route.length < 2) {
      _onRoute = out;
      return;
    }
    for (final r in reports) {
      var best = double.infinity, along = 0.0, seg = 0;
      for (var i = 0; i < route.length - 1; i++) {
        final pr = projectOnSegment(r.location, route[i], route[i + 1]);
        if (pr.distanceM < best) {
          best = pr.distanceM;
          along = cum[i] + pr.t * (cum[i + 1] - cum[i]);
          seg = i;
        }
      }
      if (best > onRouteM) continue;
      final h = r.headingDeg;
      if (h != null) {
        final diff = ((bearingDeg(route[seg], route[seg + 1]) - h + 540) % 360 - 180).abs();
        if (diff > maxHeadingGapDeg) continue; // other direction of a dual carriageway
      }
      out.add(ReportAhead(r, along, 0));
    }
    out.sort((a, b) => a.alongM.compareTo(b.alongM));
    _onRoute = out;
  }

  /// Next report ahead of [myAlongM], with its distance.
  ReportAhead? next(double myAlongM) {
    for (final r in _onRoute) {
      if (r.alongM > myAlongM) return ReportAhead(r.report, r.alongM, r.alongM - myAlongM);
    }
    return null;
  }

  /// Text to say for a report coming up, once per report.
  String? announcement(double myAlongM, double speedMps) {
    final n = next(myAlongM);
    if (n == null) return null;
    final range = math.max(800.0, speedMps * 35);
    if (n.distanceM > range || n.distanceM < 50 || !_announced.add(n.report.id)) return null;
    return '${n.report.kind.spoken} à ${spokenDistance(n.distanceM)}.';
  }

  /// Report just driven past, to ask "still there?" (once per report).
  RoadReport? justPassed(double myAlongM) {
    for (final r in _onRoute) {
      final past = myAlongM - r.alongM;
      if (r.report.official) continue; // official events are not voted on
      if (past >= askAfterPassingM && past < 400 && _asked.add(r.report.id)) return r.report;
    }
    return null;
  }
}
