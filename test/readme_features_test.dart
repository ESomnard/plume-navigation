import 'package:flutter_test/flutter_test.dart';
import 'package:plume_gps/core/geo.dart';
import 'package:plume_gps/models/place.dart';
import 'package:plume_gps/models/preferences.dart';
import 'package:plume_gps/models/road_report.dart';
import 'package:plume_gps/navigation/habits.dart';
import 'package:plume_gps/navigation/meeting_point.dart';
import 'package:plume_gps/navigation/report_tracker.dart';
import 'package:plume_gps/services/charge_service.dart';
import 'package:plume_gps/services/deep_links.dart';
import 'package:plume_gps/services/error_log.dart';
import 'package:plume_gps/services/fuel_service.dart';
import 'package:plume_gps/services/routing_service.dart';
import 'package:plume_gps/services/traffic_events_service.dart';
import 'package:plume_gps/state/convoy_controller.dart';

const _datex = '''<?xml version="1.0"?><d2LogicalModel xmlns:ns2="http://datex2.eu/schema/2/2_0">
<ns2:situation id="s1"><ns2:situationRecord xsi:type="ns2:Accident" id="r1" version="1">
<ns2:validity><ns2:validityStatus>definedByValidityTimeSpec</ns2:validityStatus><ns2:validityTimeSpecification>
<ns2:overallStartTime>2026-11-19T07:30:00+01:00</ns2:overallStartTime></ns2:validityTimeSpecification></ns2:validity>
<ns2:generalPublicComment><ns2:comment><ns2:values><ns2:value lang="fr">De Paris vers Lyon</ns2:value></ns2:values></ns2:comment><ns2:commentType>locationDescriptor</ns2:commentType></ns2:generalPublicComment>
<ns2:groupOfLocations><ns2:tpegLinearLocation>
<ns2:to xsi:type="ns2:TpegNonJunctionPoint"><ns2:pointCoordinates><ns2:latitude>48.700</ns2:latitude><ns2:longitude>2.400</ns2:longitude></ns2:pointCoordinates></ns2:to>
<ns2:from xsi:type="ns2:TpegNonJunctionPoint"><ns2:pointCoordinates><ns2:latitude>48.710</ns2:latitude><ns2:longitude>2.400</ns2:longitude></ns2:pointCoordinates></ns2:from>
</ns2:tpegLinearLocation><ns2:linearElement><ns2:roadNumber>A0006</ns2:roadNumber></ns2:linearElement></ns2:groupOfLocations>
</ns2:situationRecord></ns2:situation>
<ns2:situation id="s2"><ns2:situationRecord xsi:type="ns2:MaintenanceWorks" id="r2" version="1">
<ns2:validity><ns2:validityTimeSpecification><ns2:overallStartTime>2023-01-01T00:00:00+01:00</ns2:overallStartTime></ns2:validityTimeSpecification></ns2:validity>
<ns2:pointCoordinates><ns2:latitude>45.0</ns2:latitude><ns2:longitude>4.0</ns2:longitude></ns2:pointCoordinates>
</ns2:situationRecord></ns2:situation>
<ns2:situation id="s3"><ns2:situationRecord xsi:type="ns2:RoadOrCarriagewayOrLaneManagement" id="r3" version="1">
<ns2:validity><ns2:validityTimeSpecification><ns2:overallStartTime>2026-11-18T22:00:00+01:00</ns2:overallStartTime>
<ns2:overallEndTime>2026-11-20T06:00:00+01:00</ns2:overallEndTime></ns2:validityTimeSpecification></ns2:validity>
<ns2:pointCoordinates><ns2:latitude>46.0</ns2:latitude><ns2:longitude>5.0</ns2:longitude></ns2:pointCoordinates>
<ns2:roadOrCarriagewayOrLaneManagementType>roadClosed</ns2:roadOrCarriagewayOrLaneManagementType>
</ns2:situationRecord></ns2:situation>
<ns2:situation id="s4"><ns2:situationRecord xsi:type="ns2:SpeedManagement" id="r4" version="1">
<ns2:pointCoordinates><ns2:latitude>46.0</ns2:latitude><ns2:longitude>5.0</ns2:longitude></ns2:pointCoordinates>
</ns2:situationRecord></ns2:situation>
</d2LogicalModel>''';

void main() {
  final now = DateTime.parse('2026-11-19T09:00:00+01:00');

  group('Bison Futé (DATEX II)', () {
    final events = TrafficEventsService.parse(_datex, now: now);

    test('keeps current, useful events; drops old open-ended works and speed rules', () {
      expect(events.map((e) => e.kind), [ReportKind.accident, ReportKind.closure]);
      expect(events.every((e) => e.official), isTrue);
    });

    test('direction of travel from the linear location, road and direction text', () {
      final acc = events.first;
      expect(acc.location, const GeoPoint(48.71, 2.4));
      expect(acc.headingDeg!.round(), 180); // from north to south
      expect(acc.description, 'A6 · De Paris vers Lyon');
    });

    test('official events are announced but never voted on', () {
      final route = [const GeoPoint(48.72, 2.4), const GeoPoint(48.69, 2.4)];
      final t = ReportTracker()..match([events.first], route, cumulativeDistances(route));
      expect(t.announcement(500, 30), contains('Accident'));
      expect(t.justPassed(1200), isNull);
    });
  });

  group('EV charging', () {
    test('stations are grouped and deduplicated, coordinates from the consolidated fields', () {
      final list = ChargeService.parse({
        'results': [
          {'id_station_itinerance': 'A', 'nom_station': 'Lobau', 'consolidated_latitude': 48.8564, 'consolidated_longitude': 2.3538, 'kw': 100.0, 'pdc': 4, 'horaires': '24/7'},
          {'id_station_itinerance': 'A', 'nom_station': 'Lobau', 'consolidated_latitude': 48.8564, 'consolidated_longitude': 2.3538, 'kw': 22.0, 'pdc': 4},
          {'id_station_itinerance': 'B', 'nom_station': 'Hôtel de Ville', 'consolidated_latitude': 48.8568, 'consolidated_longitude': 2.3493, 'kw': 22.08, 'pdc': 8},
        ],
      });
      expect(list, hasLength(2));
      expect(list.first.maxKw, 100);
      expect(list.first.open24h, isTrue);
      expect(list.last.powerLabel, '22 kW');
    });

    test('charge stops along a long trip, none when the battery is enough', () {
      expect(ChargeService.chargeNeeds(200000, rangeKm: 300), isEmpty);
      // 300 km range: first stop before 270 km, then every 210 km (80 % − 30 km).
      expect(ChargeService.chargeNeeds(700000, rangeKm: 300), [270000, 480000, 690000]);
    });

    test('ranking keeps stations ahead and near the route, filtered by power', () {
      final route = [const GeoPoint(48.0, 2.0), const GeoPoint(48.5, 2.0)];
      final cum = cumulativeDistances(route);
      const near = ChargeStation(id: '1', name: 'n', operator: '', address: '', location: GeoPoint(48.2, 2.001), maxKw: 150, points: 4);
      const slow = ChargeStation(id: '2', name: 's', operator: '', address: '', location: GeoPoint(48.3, 2.001), maxKw: 22, points: 2);
      const behind = ChargeStation(id: '3', name: 'b', operator: '', address: '', location: GeoPoint(48.01, 2.0), maxKw: 150, points: 4);
      final r = ChargeService.rank([near, slow, behind], me: route.first, minKw: 50, route: route, cum: cum, myAlongM: 5000);
      expect(r.map((o) => o.station.id), ['1']);
    });
  });

  group('smart meeting point', () {
    test('minimises the longest drive, then the total', () {
      const a = Place(name: 'Parking A', location: GeoPoint(48.0, 2.0));
      const b = Place(name: 'Aire B', location: GeoPoint(48.1, 2.1));
      const c = Place(name: 'Café C', location: GeoPoint(48.2, 2.2));
      // vehicle × candidate times (s)
      final ranked = MeetingPoint.rank([a, b, c], [
        [600, 1500, 900],
        [2400, 1500, null],
      ]);
      expect(ranked.map((o) => o.place.name), ['Aire B', 'Parking A']); // C unreachable for car 2
      expect(ranked.first.worstS, 1500);
      expect(ranked.first.spreadS, 0);
      expect(MeetingPoint.centroid([const GeoPoint(48, 2), const GeoPoint(49, 3)]), const GeoPoint(48.5, 2.5));
    });

    test('parses the Valhalla matrix', () {
      final m = RoutingService.parseMatrix({
        'sources_to_targets': [
          [{'time': 1905}, {'time': null}],
        ],
      });
      expect(m, [
        [1905.0, null],
      ]);
    });
  });

  group('habits (on the phone)', () {
    const work = GeoPoint(48.89, 2.24);
    Habits withMornings(List<(int, int, int)> startsAndMinutes) {
      final h = Habits();
      for (final (day, minuteOfDay, durMin) in startsAndMinutes) {
        h.addTrip(
            TripRecord(
                dest: work,
                destName: 'Bureau',
                start: DateTime(2026, 11, day, minuteOfDay ~/ 60, minuteOfDay % 60),
                durationS: durMin * 60),
            now: DateTime(2026, 11, 19));
      }
      return h;
    }

    test('usual destination on weekday mornings after 3 trips', () {
      final h = withMornings([(16, 8 * 60, 40), (17, 8 * 60 + 10, 42)]);
      final monday8 = DateTime(2026, 11, 23, 8, 5);
      expect(h.usualDestination(monday8), isNull);
      h.addTrip(TripRecord(dest: work, destName: 'Bureau', start: DateTime(2026, 11, 18, 7, 55), durationS: 2400));
      expect(h.usualDestination(monday8)?.name, 'Bureau');
      expect(h.usualDestination(DateTime(2026, 11, 22, 8, 5)), isNull, reason: 'Sunday');
      expect(h.usualDestination(monday8, me: work), isNull, reason: 'already there');
    });

    test('departure advice from my own trips', () {
      // Leaving ~8:10 takes 45 min; leaving ~7:30 takes 30 min.
      final h = withMornings([(16, 490, 45), (17, 492, 46), (18, 450, 30), (12, 452, 31)]);
      final advice = h.departureAdvice(work, DateTime(2026, 11, 19, 8, 12));
      expect(advice, contains('7:30'));
      expect(advice, contains('15 min de moins'));
      expect(h.departureAdvice(const GeoPoint(45, 4), DateTime(2026, 11, 19, 8, 12)), isNull);
    });

    test('suggests avoiding tolls after 4 toll-free choices out of 5, once', () {
      final h = Habits();
      for (var i = 0; i < 4; i++) {
        h.addChoice(Habits.choiceFrom(chosenToll: false, chosenHighway: true, anyToll: true, anyHighway: true));
      }
      expect(h.suggestion(avoidTolls: false, avoidHighways: false), HabitSuggestion.avoidTolls);
      expect(h.suggestion(avoidTolls: true, avoidHighways: false), isNull);
      h.dismissed.add(HabitSuggestion.avoidTolls);
      expect(h.suggestion(avoidTolls: false, avoidHighways: false), isNull);
      final back = Habits.fromJson(h.toJson());
      expect(back.dismissed, {HabitSuggestion.avoidTolls});
      expect(back.choices, hasLength(4));
    });
  });

  group('links', () {
    test('convoy invites: custom scheme and web page', () {
      expect(ConvoyController.parseInvite(Uri.parse('plumegps://join?code=abc-234&server=http://192.168.1.23:8090')),
          (code: 'ABC234', server: 'http://192.168.1.23:8090'));
      expect(ConvoyController.parseInvite(Uri.parse('https://plume.example.org/j/ABC234')),
          (code: 'ABC234', server: 'https://plume.example.org'));
      expect(ConvoyController.parseInvite(Uri.parse('https://example.org/other')), isNull);
      expect(ConvoyController.parseInvite(Uri.parse('plumegps://join?code=AB&server=javascript:x')), isNull);
    });

    test('positions shared by other apps', () {
      expect(DeepLinks.placeFromLink(Uri.parse('geo:48.8566,2.3522'))!.location, const GeoPoint(48.8566, 2.3522));
      final named = DeepLinks.placeFromLink(Uri.parse('geo:0,0?q=48.85,2.35(Tour%20Eiffel)'))!;
      expect(named.name, 'Tour Eiffel');
      expect(DeepLinks.placeFromLink(Uri.parse('geo:0,0?q=10%20rue%20de%20Rivoli')), isNull);
      expect(DeepLinks.addressFromLink(Uri.parse('geo:0,0?q=10%20rue%20de%20Rivoli')), '10 rue de Rivoli');
      expect(DeepLinks.placeFromLink(Uri.parse('https://www.openstreetmap.org/?mlat=48.8584&mlon=2.2945'))!.location,
          const GeoPoint(48.8584, 2.2945));
      expect(DeepLinks.firstLink('Rejoins mon convoi : https://p.example/j/ABC234.')!.path, '/j/ABC234');
      expect(DeepLinks.firstLink('RDV 48.8566, 2.3522 !')!.scheme, 'geo');
    });
  });

  group('vehicles, trailer, accessibility', () {
    test('bicycle and wheelchair routing options', () {
      expect(RoutingService.costingFor(VehicleProfile.bicycle), 'bicycle');
      final walk = RoutingService.costingOptions(
          const RoutePreferences(vehicle: VehicleProfile.pedestrian, wheelchair: true), RouteStyle.fastest);
      expect(walk['type'], 'wheelchair');
      expect(walk['step_penalty'], greaterThan(1000));
      expect(walk.containsKey('use_tolls'), isFalse);
      expect(VehicleProfile.pedestrian.motorized, isFalse);
      expect(RoutingService.costingFor(VehicleProfile.electric), 'auto');
    });

    test('trailer: 90 km/h, fewer tight streets, +5 m for a motorhome', () {
      final car = RoutingService.costingOptions(const RoutePreferences(trailer: true), RouteStyle.fastest);
      expect(car['top_speed'], 90);
      const rv = RoutePreferences(vehicle: VehicleProfile.motorhome, trailer: true);
      expect(rv.size!.length, 12.5);
      expect(const RoutePreferences(vehicle: VehicleProfile.motorcycle, trailer: true).trailerAllowed, isFalse);
      final back = RoutePreferences.fromJson(rv.toJson());
      expect(back.trailer, isTrue);
      expect(back.evRangeKm, 300);
      expect(back.roundPosition, isTrue);
    });
  });

  group('privacy', () {
    test('rounded position stays within ~100 m', () {
      const p = GeoPoint(48.856613, 2.352222);
      final r = roundPoint(p);
      expect(distanceM(p, r), lessThan(80));
      expect(roundPoint(const GeoPoint(48.8567, 2.3523)), r, reason: 'nearby points look the same');
    });

    test('error log never keeps positions', () {
      expect(ErrorLog.scrub('failed at 48.85661, 2.35222 in foo'), 'failed at <position> in foo');
      expect(ErrorLog.scrub('lat=48.8566 ok'), '<position> ok');
    });
  });

  group('community fuel prices', () {
    final station = FuelStation(
      id: '75001001',
      address: 'x',
      city: 'Paris',
      location: const GeoPoint(48.85, 2.35),
      prices: {FuelType.gazole: 1.79},
      updated: {FuelType.gazole: now.subtract(const Duration(days: 10))},
    );

    test('drivers\' price replaces an estimate and an older official price', () {
      final ref = FuelReference(const [], now: now, departmentAverages: const {});
      final info = station.priceFor(FuelType.gazole, ref, now,
          community: CommunityPrice(1.87, 3, now.subtract(const Duration(hours: 2))))!;
      expect(info.isCommunity, isTrue);
      expect(info.value, 1.87);
      expect(info.reports, 3);
    });

    test('an official price newer than the drivers\' wins; old community prices are ignored', () {
      final fresh = FuelStation(
        id: '75001001',
        address: 'x',
        city: 'Paris',
        location: const GeoPoint(48.85, 2.35),
        prices: {FuelType.gazole: 1.82},
        updated: {FuelType.gazole: now.subtract(const Duration(hours: 1))},
      );
      final ref = FuelReference(const [], now: now);
      expect(
          fresh.priceFor(FuelType.gazole, ref, now, community: CommunityPrice(1.87, 1, now.subtract(const Duration(hours: 5))))!.value,
          1.82);
      expect(station.priceFor(FuelType.gazole, ref, now, community: CommunityPrice(1.87, 1, now.subtract(const Duration(days: 4)))),
          isNull);
    });

    test('parses the server answer', () {
      final m = CommunityFuelService.parse({
        'prices': [
          {'station': '75001001', 'fuel': 'e10', 'price': 1.739, 'n': 2, 'age': 3600},
        ],
      }, now);
      expect(m[('75001001', FuelType.e10)]!.price, 1.739);
      expect(m[('75001001', FuelType.e10)]!.at, now.subtract(const Duration(hours: 1)));
    });
  });
}
