// Smoke test against the real routing/search servers (not run in CI).
// ignore_for_file: avoid_print
import 'package:plume_gps/core/geo.dart';
import 'package:plume_gps/models/preferences.dart';
import 'package:plume_gps/services/fuel_service.dart';
import 'package:plume_gps/services/geocoding_service.dart';
import 'package:plume_gps/services/routing_service.dart';

Future<void> main() async {
  final g = GeocodingService();
  final res = await g.search('gare de lyon', near: const GeoPoint(48.85, 2.35));
  print('photon: ${res.take(3).map((p) => p.label).toList()}');
  final rev = await g.reverse(const GeoPoint(48.8584, 2.2945));
  print('reverse: ${rev?.label}');

  final r = RoutingService();
  final routes = await r.compareRoutes(
      const GeoPoint(48.8443, 2.3744), const GeoPoint(48.8049, 2.1204), const RoutePreferences());
  for (final x in routes) {
    print('${x.label}: ${(x.lengthM / 1000).toStringAsFixed(1)} km ${(x.durationS / 60).round()} min, '
        '${x.maneuverCount} man, toll=${x.hasToll} shape=${x.shape.length}');
  }
  print(routes.first.maneuvers.take(3).map((m) => '${m.type} ${m.instruction} | ${m.verbalAlert}').join('\n'));
  final roundabouts = routes.first.maneuvers.where((m) => m.type == 26).map((m) => m.roundaboutExit);
  print('roundabout exits: ${roundabouts.toList()}');

  final edges = await r.speedLimitEdges(routes.first.shape, VehicleProfile.car);
  final known = edges.where((e) => e.$2 != null).fold<double>(0, (a, e) => a + e.$1);
  final total = edges.fold<double>(0, (a, e) => a + e.$1);
  print('speed limits: ${edges.length} edges, ${(100 * known / total).round()}% of distance known, '
      'values ${edges.map((e) => e.$2).whereType<int>().toSet()}');

  final lanes = await r.lanes(
      const [GeoPoint(48.8443, 2.3744), GeoPoint(48.8049, 2.1204)], const RoutePreferences(), routes.first);
  print('lanes: ${lanes.sets.length} lane sets matched, ${lanes.sets.where((s) => s.hasChoice).length} with a choice; '
      'exit signs: ${routes.first.maneuvers.where((m) => m.exitToward != null || m.exitNumber != null).map((m) => '${m.exitNumber ?? ''} ${m.exitToward}').take(3).toList()}');
  final alt = routes.last;
  final altLanes = await r.lanes(const [GeoPoint(48.8443, 2.3744), GeoPoint(48.8049, 2.1204)], const RoutePreferences(), alt);
  print('lanes on "${alt.label}": ${altLanes.sets.length} matched');

  final fuel = FuelService();
  final cum = cumulativeDistances(routes.first.shape);
  final circles = FuelService.corridor(routes.first.shape, cum, 0);
  final stations = await fuel.search(circles);
  final now = DateTime.now();
  final dept = await fuel.departmentAverages(FuelType.gazole, {for (final s in stations) s.department});
  final ranked = FuelService.rank(stations, FuelType.gazole,
      me: routes.first.shape.first,
      reference: FuelReference(stations, now: now, departmentAverages: dept),
      route: routes.first.shape, cum: cum, myAlongM: 0);
  final est = ranked.where((o) => o.info.isEstimate).length;
  print('fuel: ${stations.length} stations, ${ranked.length} on route selling gazole: ${ranked.length - est} official, '
      '$est estimated; dept averages $dept');
  print('fuel cheapest: ${ranked.take(3).map((o) => '${o.info.isEstimate ? '≈' : ''}${o.price.toStringAsFixed(3)} ${o.station.city}${o.station.motorway ? ' (A)' : ''}').toList()}');

  final moto = await r.compareRoutes(const GeoPoint(48.8443, 2.3744), const GeoPoint(48.4047, 2.7016),
      const RoutePreferences(vehicle: VehicleProfile.motorcycle));
  print('moto Paris -> Fontainebleau: ${moto.map((x) => '${x.label} ${(x.lengthM / 1000).round()} km ${(x.durationS / 60).round()} min highway=${x.hasHighway}').toList()}');
  final order = await r.optimizeStops(const GeoPoint(48.8443, 2.3744),
      const [GeoPoint(48.8049, 2.1204), GeoPoint(48.8400, 2.3800)], const GeoPoint(48.8738, 2.2950), const RoutePreferences());
  print('optimized stop order: $order');
  final areas = await g.restAreas(const [GeoPoint(48.62, 2.40), GeoPoint(48.40, 2.60)]);
  print('rest areas: ${areas.length}: ${areas.take(3).map((a) => a.name).toList()}');

  final withStop = await r.compareRoutes(const GeoPoint(48.8443, 2.3744), const GeoPoint(48.8049, 2.1204),
      const RoutePreferences(), stops: const [GeoPoint(48.8584, 2.2945)]);
  final ws = withStop.first;
  print('with stop (Tour Eiffel): ${withStop.length} routes, ${(ws.lengthM / 1000).toStringAsFixed(1)} km, '
      'legs end at ${ws.legEndShapeIndices}, stop maneuvers '
      '${[for (final m in ws.maneuvers) if (m.isArrival) m.verbalPre ?? m.instruction]}');

  final mh = await r.route(const [GeoPoint(48.8443, 2.3744), GeoPoint(48.8049, 2.1204)],
      const RoutePreferences(vehicle: VehicleProfile.motorhome, avoidTolls: true),
      style: RouteStyle.calm);
  print('motorhome calm: ${(mh.first.lengthM / 1000).toStringAsFixed(1)} km');
}
