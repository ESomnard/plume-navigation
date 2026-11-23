import 'package:flutter_test/flutter_test.dart';
import 'package:plume_gps/navigation/speed_alert.dart';

void main() {
  List<String?> run(SpeedAlert a, int limit, List<double> speeds) =>
      [for (final s in speeds) a.update(limitKph: limit, speedKph: s)];

  test('warns once after a few seconds over limit + tolerance', () {
    final a = SpeedAlert();
    expect(run(a, 50, [54, 54, 54, 54, 54]).whereType<String>(), isEmpty); // within tolerance
    final said = run(a, 50, [60, 60, 60, 60, 60, 60, 60]).whereType<String>().toList();
    expect(said, ['Attention, vitesse limitée à 50.']);
  });

  test('a short burst does not trigger', () {
    final a = SpeedAlert();
    expect(run(a, 90, [100, 100, 100, 90, 100, 100, 100]).whereType<String>(), isEmpty);
  });

  test('re-arms after slowing down for a while, or on a new limit', () {
    final a = SpeedAlert();
    run(a, 50, [60, 60, 60, 60]);
    expect(run(a, 50, [48, 48, 48, 60, 60, 60, 60]).whereType<String>(), isEmpty); // not long enough below
    expect(run(a, 50, [...List.filled(8, 45.0), 60, 60, 60, 60]).whereType<String>(), hasLength(1));
    expect(run(a, 70, [80, 80, 80, 80]).whereType<String>(), hasLength(1));
  });

  test('unknown limit: silent', () {
    final a = SpeedAlert();
    for (var i = 0; i < 10; i++) {
      expect(a.update(limitKph: null, speedKph: 200), isNull);
    }
  });
}
