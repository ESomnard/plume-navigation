import 'package:flutter_test/flutter_test.dart';
import 'package:plume_gps/core/geo.dart';
import 'package:plume_gps/navigation/navigation_engine.dart';
import 'package:plume_gps/navigation/route_simulator.dart';

import 'helpers.dart';

List<String> spoken(NavUpdate u) => [
  for (final e in u.events)
    if (e is SpeakEvent) e.text,
];

void main() {
  test('announces departure on first fix', () {
    final e = NavigationEngine(lShapedRoute());
    final u = e.update(const GeoPoint(48.85, 2.30), speedMps: 10);
    expect(spoken(u), ['Conduisez vers l\'est.']);
    expect(u.progress.nextManeuverIndex, 1);
    expect(u.progress.remainingM, closeTo(2000, 30));
  });

  test('progress, alert then pre-turn announcement, each once', () {
    final e = NavigationEngine(lShapedRoute());
    e.update(const GeoPoint(48.85, 2.30), speedMps: 10);

    // ~600 m before the turn: too early to announce at 10 m/s.
    var u = e.update(const GeoPoint(48.8501, 2.3054), speedMps: 10);
    expect(u.progress.distanceToManeuverM, closeTo(600, 30));
    expect(spoken(u), isEmpty);

    // ~410 m before the turn: alert.
    u = e.update(const GeoPoint(48.8501, 2.3080), speedMps: 10);
    expect(spoken(u).single, startsWith('Dans 400 mètres, tournez à gauche'));

    // Same place again: nothing new.
    u = e.update(const GeoPoint(48.8501, 2.3081), speedMps: 10);
    expect(spoken(u), isEmpty);

    // ~60 m before the turn: pre-turn.
    u = e.update(const GeoPoint(48.85, 2.3128), speedMps: 10);
    expect(spoken(u), ['Tournez à gauche sur Rue B.']);
  });

  test('remaining time decreases with progress', () {
    final e = NavigationEngine(lShapedRoute());
    final a = e.update(const GeoPoint(48.85, 2.30)).progress.remainingS;
    final b = e.update(const GeoPoint(48.85, 2.3068)).progress.remainingS;
    expect(a, closeTo(200, 5));
    expect(b, closeTo(150, 10));
  });

  test('off-route only after several bad fixes', () {
    final e = NavigationEngine(lShapedRoute());
    e.update(const GeoPoint(48.85, 2.302));
    const away = GeoPoint(48.852, 2.302); // ~220 m north of the road
    expect(e.update(away).events.whereType<OffRouteEvent>(), isEmpty);
    expect(e.update(away).events.whereType<OffRouteEvent>(), isEmpty);
    expect(e.update(away).events.whereType<OffRouteEvent>(), hasLength(1));
    // Back on route resets the counter.
    e.update(const GeoPoint(48.85, 2.303));
    expect(e.update(away).events.whereType<OffRouteEvent>(), isEmpty);
  });

  test('GPS jitter does not trigger off-route', () {
    final e = NavigationEngine(lShapedRoute());
    for (var i = 0; i < 10; i++) {
      final u = e.update(GeoPoint(48.85 + (i.isEven ? 0.0002 : -0.0002), 2.30 + i * 0.0005), accuracyM: 15);
      expect(u.events.whereType<OffRouteEvent>(), isEmpty);
    }
  });

  test('dead reckoning advances along the route', () {
    final e = NavigationEngine(lShapedRoute());
    e.update(const GeoPoint(48.85, 2.30));
    final u = e.advanceBy(300);
    expect(u.progress.distanceAlongM, closeTo(300, 5));
  });

  test('real fix after an estimate that went too far pulls the car back', () {
    // App left a few seconds, GPS silent: the estimate ran ahead (past the
    // turn) while the car was stopped. The next real fix must win.
    final e = NavigationEngine(lShapedRoute());
    e.update(const GeoPoint(48.85, 2.30));
    e.update(const GeoPoint(48.85, 2.302));
    e.advanceBy(1600);
    for (var i = 0; i < 4; i++) {
      final u = e.update(const GeoPoint(48.85, 2.3022));
      expect(u.events.whereType<OffRouteEvent>(), isEmpty);
      expect(u.progress.distanceAlongM, closeTo(162, 15));
    }
    // Normal jitter rule is back once a real fix was accepted.
    expect(e.update(const GeoPoint(48.85, 2.300)).progress.distanceAlongM, closeTo(162, 15));
  });

  test('turn passed by an estimate is announced again after pull-back', () {
    final e = NavigationEngine(lShapedRoute());
    e.update(const GeoPoint(48.85, 2.30), speedMps: 10);
    e.update(const GeoPoint(48.85, 2.302), speedMps: 10);
    // Estimate runs past the turn (announcements consumed)...
    for (var i = 0; i < 16; i++) {
      e.advanceBy(100);
    }
    // ...but the car is ~60 m before the turn.
    final u = e.update(const GeoPoint(48.85, 2.3128), speedMps: 10);
    expect(spoken(u), ['Tournez à gauche sur Rue B.']);
  });

  test('an estimate never declares arrival', () {
    final e = NavigationEngine(lShapedRoute());
    e.update(const GeoPoint(48.85, 2.30));
    final u = e.advanceBy(5000);
    expect(u.events.whereType<ArrivedEvent>(), isEmpty);
    expect(e.arrived, isFalse);
  });

  test('simulated drive reaches arrival exactly once', () async {
    final route = lShapedRoute();
    final e = NavigationEngine(route);
    var arrivals = 0;
    final texts = <String>[];
    await for (final f in RouteSimulator(route.shape, speedMps: 100_000, tick: const Duration(milliseconds: 1)).run()) {
      final u = e.update(f.point, speedMps: 15);
      arrivals += u.events.whereType<ArrivedEvent>().length;
      texts.addAll(spoken(u));
      if (u.progress.arrived) break;
    }
    expect(arrivals, 1);
    expect(e.arrived, isTrue);
    expect(texts.last, 'Vous êtes arrivé à destination.');
    expect(texts.where((t) => t == 'Tournez à gauche sur Rue B.'), hasLength(1));
  });

  test('off-route event repeats while still off route (retry after failed reroute)', () {
    final e = NavigationEngine(lShapedRoute());
    e.update(const GeoPoint(48.85, 2.302));
    const away = GeoPoint(48.852, 2.302);
    var count = 0;
    for (var i = 0; i < 3 + 2 * NavigationEngine.offRouteRepeatFixes; i++) {
      count += e.update(away).events.whereType<OffRouteEvent>().length;
    }
    expect(count, 3);
    expect(e.isOffRoute, isTrue);
  });
}
