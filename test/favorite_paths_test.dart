import 'package:flutter_test/flutter_test.dart';
import 'package:plume_gps/core/geo.dart';
import 'package:plume_gps/models/nav_route.dart';
import 'package:plume_gps/models/preferences.dart';
import 'package:plume_gps/navigation/favorite_paths.dart';
import 'package:plume_gps/services/routing_service.dart';

/// Points every ~50 m along the polyline through [corners].
List<GeoPoint> path(List<GeoPoint> corners) {
  final out = <GeoPoint>[];
  for (var i = 0; i < corners.length - 1; i++) {
    final n = (distanceM(corners[i], corners[i + 1]) / 50).ceil();
    for (var k = 0; k < n; k++) {
      out.add(lerp(corners[i], corners[i + 1], k / n));
    }
  }
  return out..add(corners.last);
}

const home = GeoPoint(48.80, 2.30), work = GeoPoint(48.80, 2.36);
// My shortcut goes north; the router's way goes south.
final viaNorth = path([home, const GeoPoint(48.81, 2.33), work]);
final viaSouth = path([home, const GeoPoint(48.79, 2.33), work]);

NavRoute route(List<GeoPoint> shape) =>
    NavRoute(shape: shape, maneuvers: const [], lengthM: 1, durationS: 1, style: RouteStyle.fastest);

void main() {
  test('a path is offered only after being driven 3 times', () {
    final f = FavoritePaths();
    final t0 = DateTime(2026, 11, 1);
    for (var i = 0; i < 2; i++) {
      expect(f.record(viaNorth, now: t0.add(Duration(days: i))), isTrue);
    }
    expect(f.paths, hasLength(1));
    expect(f.preferredFor(home, work), isNull);
    f.record(viaNorth, now: t0.add(const Duration(days: 2)));
    expect(f.preferredFor(home, work)?.uses, 3);
    // Another destination: nothing.
    expect(f.preferredFor(home, const GeoPoint(48.85, 2.36)), isNull);
  });

  test('a different way between the same places is a separate path', () {
    final f = FavoritePaths();
    f.record(viaNorth);
    f.record(viaSouth);
    expect(f.paths, hasLength(2));
  });

  test('GPS jitter still counts as the same path', () {
    final jittered = [for (final (i, p) in viaNorth.indexed) GeoPoint(p.lat + (i.isEven ? 0.0003 : -0.0003), p.lon)];
    final f = FavoritePaths()..record(viaNorth);
    f.record(jittered);
    expect(f.paths.single.uses, 2);
  });

  test('too short trips are not learnt', () {
    expect(FavoritePaths().record(path([home, const GeoPoint(48.801, 2.301)])), isFalse);
  });

  test('saved and loaded', () {
    final f = FavoritePaths()..record(viaNorth);
    final g = FavoritePaths.fromJson(f.toJson());
    expect(g.paths.single.uses, 1);
    expect(FavoritePaths.samePath(g.paths.single.trace, f.paths.single.trace), isTrue);
  });

  test('through points are sent to the router after the start', () {
    final vias = FavoritePaths.viasOf(viaNorth);
    expect(vias, hasLength(FavoritePaths.viaCount));
    final body = RoutingService.buildRequest([home, work], const RoutePreferences(), alternates: 2, vias: vias);
    final locs = body['locations'] as List;
    expect(locs, hasLength(2 + vias.length));
    expect(locs.first['type'], 'break');
    expect(locs.last['type'], 'break');
    expect(locs.skip(1).take(vias.length).every((l) => l['type'] == 'through'), isTrue);
    expect(body.containsKey('alternates'), isFalse);
  });

  test('the usual path comes first as "Préféré"', () {
    final fast = route(viaSouth)..label = 'Rapide';
    final usual = route(viaNorth);
    final out = RoutingService.withPreferred([fast], usual, viaNorth);
    expect(out.map((r) => r.label), ['Préféré', 'Rapide']);
  });

  test('a proposed route already on my path is marked, not duplicated', () {
    final fast = route(viaNorth)..label = 'Rapide';
    final calm = route(viaSouth)..label = 'Calme';
    final out = RoutingService.withPreferred([calm, fast], route(viaNorth), viaNorth);
    expect(out.map((r) => r.label), ['Préféré', 'Calme']);
  });

  test('a forced route that strays from my path is dropped', () {
    final fast = route(viaSouth)..label = 'Rapide';
    final out = RoutingService.withPreferred([fast], route(viaSouth), viaNorth);
    expect(out.map((r) => r.label), ['Rapide']);
  });
}
