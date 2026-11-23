import 'package:flutter_test/flutter_test.dart';
import 'package:plume_gps/core/geo.dart';
import 'package:plume_gps/models/convoy.dart';
import 'package:plume_gps/navigation/convoy_tracker.dart';
import 'package:plume_gps/services/convoy_service.dart';

import 'helpers.dart';

ConvoyMember member(String id, GeoPoint? p, {bool sharing = true, int age = 1}) => ConvoyMember(
    id: id, name: id, color: '#FF6B57', isHost: false, sharing: sharing, position: p, speedMps: 14, ageS: age);

void main() {
  final route = lShapedRoute(); // ~1 km east then ~1 km north
  final cum = cumulativeDistances(route.shape);
  const me = GeoPoint(48.85, 2.30272); // ~200 m along

  List<ConvoyGap> gaps(ConvoyTracker t, List<ConvoyMember> ms, {bool nav = true}) => t.gaps(
        me: me,
        mySpeedMps: 14,
        members: ms,
        myId: 'me',
        route: nav ? route.shape : null,
        cum: nav ? cum : null,
        myAlongM: nav ? 200 : null,
      );

  test('gap along my route: ahead / behind, distance and time', () {
    final t = ConvoyTracker();
    final g = gaps(t, [
      member('me', me),
      member('ahead', const GeoPoint(48.8545, 2.3136)), // on the north leg, ~1.3 km along
      member('behind', const GeoPoint(48.85, 2.30)),
      member('paused', null, sharing: false),
    ]);
    expect(g.map((x) => x.member.id), ['behind', 'ahead']); // sorted by time, me and paused excluded
    final ahead = g.last;
    expect(ahead.ahead, isTrue);
    expect(ahead.onMyRoute, isTrue);
    expect(ahead.distanceM, closeTo(1300, 60));
    expect(ahead.timeS, closeTo(1300 / 13.9, 10));
    expect(g.first.ahead, isFalse);
  });

  test('member on another road is flagged after a while, once', () {
    final t = ConvoyTracker();
    final away = member('cam', const GeoPoint(48.853, 2.303)); // ~330 m off the route
    final alerts = <SeparationAlert>[];
    for (var i = 0; i < ConvoyTracker.offRouteUpdates + 10; i++) {
      alerts.addAll(t.alerts(gaps(t, [away]), navigating: true));
    }
    expect(alerts, hasLength(1));
    expect(alerts.single.reason, 'cam a pris une autre route');
  });

  test('large time gap alerts once, re-arms after rejoining', () {
    final t = ConvoyTracker();
    final far = member('far', const GeoPoint(48.85, 2.20)); // ~7 km away, not on route
    expect(t.alerts(gaps(t, [far], nav: false), navigating: false).single.reason, startsWith('far est à'));
    expect(t.alerts(gaps(t, [far], nav: false), navigating: false), isEmpty);
    final near = member('far', const GeoPoint(48.85, 2.305));
    expect(t.alerts(gaps(t, [near], nav: false), navigating: false), isEmpty);
    expect(t.alerts(gaps(t, [far], nav: false), navigating: false), hasLength(1));
  });

  test('stale positions never trigger alerts', () {
    final t = ConvoyTracker();
    final old = member('old', const GeoPoint(48.85, 2.10), age: 600);
    expect(t.alerts(gaps(t, [old], nav: false), navigating: false), isEmpty);
  });

  test('codes are normalised and displayed in two halves', () {
    expect(ConvoyService.normalizeCode(' abc-23x '), 'ABC23X');
    expect(ConvoyService.displayCode('abc23x'), 'ABC-23X');
  });

  test('server state is parsed (members, missing positions, destination)', () {
    final s = ConvoyState.fromJson({
      'members': [
        {'id': 'a', 'name': 'Alex', 'color': '#2F80ED', 'host': true, 'sharing': true, 'lat': 48.8, 'lon': 2.3, 'age': 3},
        {'id': 'b', 'name': 'Bea', 'color': '#FF6B57', 'sharing': false},
      ],
      'dest': {'name': 'Plage', 'lat': 43.5, 'lon': 7.0},
    });
    expect(s.members.first.isHost, isTrue);
    expect(s.members.first.position, const GeoPoint(48.8, 2.3));
    expect(s.members.last.position, isNull);
    expect(s.destination!.name, 'Plage');
  });
}
