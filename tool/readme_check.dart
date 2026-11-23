// dart run tool/readme_check.dart [plume-server-url]
// Live checks of the README features against the real servers.
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:plume_gps/core/geo.dart';
import 'package:plume_gps/models/preferences.dart';
import 'package:plume_gps/navigation/meeting_point.dart';
import 'package:plume_gps/services/charge_service.dart';
import 'package:plume_gps/services/fuel_service.dart';
import 'package:plume_gps/services/geocoding_service.dart';
import 'package:plume_gps/services/routing_service.dart';

Future<void> main(List<String> args) async {
  const paris = GeoPoint(48.8566, 2.3522);
  final routing = RoutingService();

  // 1. EV: chargers on Paris → Lyon with a 250 km range.
  final route = (await routing.route([paris, const GeoPoint(45.764, 4.8357)],
          const RoutePreferences(vehicle: VehicleProfile.electric)))
      .first;
  final cum = cumulativeDistances(route.shape);
  final needs = ChargeService.chargeNeeds(route.lengthM, rangeKm: 250);
  print('VE : Paris → Lyon ${(route.lengthM / 1000).round()} km, recharges conseillées à '
      '${needs.map((n) => '${(n / 1000).round()} km').join(', ')}');
  final from = needs.first - 70000;
  final boxes = ChargeService.corridor(route.shape, cum, from, aheadM: 70000);
  final stations = await ChargeService().search(boxes, minKw: 50);
  final ranked = ChargeService.rank(stations, me: paris, minKw: 50, route: route.shape, cum: cum, myAlongM: from);
  print('  ${stations.length} bornes ≥ 50 kW dans le couloir, ${ranked.length} à moins de 4 km de détour');
  for (final o in ranked.take(3)) {
    print('  - ${o.station.name} (${o.station.powerLabel}, ${o.station.points} pts) '
        'à ${((o.distanceM + from) / 1000).round()} km du départ');
  }

  // 2. Meeting point between Versailles and Vincennes.
  final cars = [const GeoPoint(48.8049, 2.1204), const GeoPoint(48.8475, 2.4390)];
  final center = MeetingPoint.centroid(cars);
  final candidates = await GeocodingService().meetingPlaces(center);
  final times = await routing.matrix(cars, [for (final c in candidates) c.location], const RoutePreferences());
  final best = MeetingPoint.rank(candidates, times);
  print('Rendez-vous : ${candidates.length} lieux candidats, meilleurs :');
  for (final o in best.take(3)) {
    print('  - ${o.place.name} : ${o.timesS.map((t) => '${(t! / 60).round()} min').join(' / ')}');
  }

  // 3. Community fuel prices on a Plume server (optional).
  if (args.isNotEmpty) {
    final c = CommunityFuelService();
    await c.report(args.first, '75001001', FuelType.gazole, 1.849);
    final m = await c.list(args.first, ['75001001']);
    print('Prix communautaire relu : ${m[('75001001', FuelType.gazole)]?.price} €');
  }
  exit(0);
}
