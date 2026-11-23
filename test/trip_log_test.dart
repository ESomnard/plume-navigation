import 'package:flutter_test/flutter_test.dart';
import 'package:plume_gps/services/trip_log.dart';

void main() {
  test('records timestamped events and exports them', () {
    final log = TripLog(persist: false);
    log.start('Rapide, 12 km', now: DateTime(2026, 11, 18, 8, 0, 5));
    log.add('GPS perdu à 3,2 km', now: DateTime(2026, 11, 18, 8, 6, 30));
    expect(log.entries, ['08:00:05  Départ · Rapide, 12 km', '08:06:30  GPS perdu à 3,2 km']);
    expect(log.export(), contains('GPS perdu'));
  });

  test('caps its size but keeps the departure line', () {
    final log = TripLog(persist: false)..start('x');
    for (var i = 0; i < TripLog.maxEntries + 50; i++) {
      log.add('event $i');
    }
    expect(log.entries.length, TripLog.maxEntries);
    expect(log.entries.first, contains('Départ'));
    expect(log.entries.last, contains('event ${TripLog.maxEntries + 49}'));
  });
}
