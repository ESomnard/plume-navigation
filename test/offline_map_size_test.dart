import 'package:flutter_test/flutter_test.dart';
import 'package:plume_gps/core/geo.dart';
import 'package:plume_gps/services/offline_map_service.dart';

void main() {
  test('long trips are no longer refused; size grows with distance', () {
    // ~100 km and ~800 km north-south routes.
    List<GeoPoint> line(double km) => [for (var i = 0; i <= 100; i++) GeoPoint(48.85 - km / 111 * i / 100, 2.35)];
    final t100 = OfflineMapService.estimateTiles(OfflineMapService.corridorBoxes(line(100)));
    final t800 = OfflineMapService.estimateTiles(OfflineMapService.corridorBoxes(line(800)));
    // ignore: avoid_print
    print('100 km: $t100 tuiles ≈ ${OfflineMapService.estimateMb(t100)} Mo · 800 km: $t800 ≈ ${OfflineMapService.estimateMb(t800)} Mo');
    expect(t800, greaterThan(6000), reason: 'used to be refused');
    expect(t800 / t100, closeTo(8, 1.5));
  });
}
