// dart run tool/heading_check.dart — why starting while driving can give a
// longer route: without the driving direction, the origin may be snapped to
// the other carriageway.
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:plume_gps/core/geo.dart';
import 'package:plume_gps/models/preferences.dart';
import 'package:plume_gps/services/routing_service.dart';

Future<void> main() async {
  final r = RoutingService();
  const prefs = RoutePreferences();
  const dest = GeoPoint(48.4047, 2.7016); // Fontainebleau
  final base = (await r.route([const GeoPoint(48.8566, 2.3522), dest], prefs)).first;
  final cum = cumulativeDistances(base.shape);
  for (final km in [12.0, 25.0, 35.0]) {
    final pts = shapeBetween(base.shape, cum, km * 1000, km * 1000 + 60);
    final p = pts.first, cap = bearingDeg(pts.first, pts.last);
    String fmt(List l) => '${(l.first.durationS / 60).round()} min';
    final none = await r.route([p, dest], prefs);
    final good = await r.route([p, dest], prefs, headingDeg: cap);
    final bad = await r.route([p, dest], prefs, headingDeg: (cap + 180) % 360);
    print('à $km km sur la route : sans cap ${fmt(none)} · bon cap ${fmt(good)} · cap opposé ${fmt(bad)} '
        '(reste prévu ${((base.durationS * (1 - km * 1000 / cum.last)) / 60).round()} min environ)');
  }
  exit(0);
}
