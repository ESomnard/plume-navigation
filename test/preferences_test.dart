import 'package:flutter_test/flutter_test.dart';
import 'package:plume_gps/models/preferences.dart';

void main() {
  test('auto map theme: dark at night or when the phone is dark', () {
    DateTime at(int h) => DateTime(2026, 6, 1, h);
    expect(useDarkMap(MapTheme.auto, systemDark: false, now: at(12)), isFalse);
    expect(useDarkMap(MapTheme.auto, systemDark: false, now: at(22)), isTrue);
    expect(useDarkMap(MapTheme.auto, systemDark: false, now: at(5)), isTrue);
    expect(useDarkMap(MapTheme.auto, systemDark: true, now: at(12)), isTrue);
    expect(useDarkMap(MapTheme.light, systemDark: true, now: at(23)), isFalse);
    expect(useDarkMap(MapTheme.dark, systemDark: false, now: at(12)), isTrue);
  });

  test('preferences survive a JSON round trip; old saves get defaults', () {
    const p = RoutePreferences(vehicle: VehicleProfile.van, avoidTolls: true, mapTheme: MapTheme.dark);
    final back = RoutePreferences.fromJson(p.toJson());
    expect(back.vehicle, VehicleProfile.van);
    expect(back.avoidTolls, isTrue);
    expect(back.mapTheme, MapTheme.dark);
    final old = RoutePreferences.fromJson({'vehicle': 'car'});
    expect(old.mapTheme, MapTheme.auto);
    expect(old.stayOnMainRoads, isTrue);
  });
}
