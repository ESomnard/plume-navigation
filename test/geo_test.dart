import 'package:flutter_test/flutter_test.dart';
import 'package:plume_gps/core/format.dart';
import 'package:plume_gps/core/geo.dart';

void main() {
  test('distance Paris–Lyon is about 392 km', () {
    final d = distanceM(const GeoPoint(48.8566, 2.3522), const GeoPoint(45.7640, 4.8357));
    expect(d / 1000, closeTo(392, 3));
  });

  test('bearing east is 90°', () {
    expect(bearingDeg(const GeoPoint(0, 0), const GeoPoint(0, 1)), closeTo(90, 0.01));
  });

  test('polyline6 round-trip', () {
    const pts = [GeoPoint(48.856614, 2.352222), GeoPoint(48.857, 2.353), GeoPoint(45.764043, 4.835659)];
    final decoded = decodePolyline(encodePolyline(pts));
    expect(decoded.length, 3);
    for (var i = 0; i < 3; i++) {
      expect(decoded[i].lat, closeTo(pts[i].lat, 1e-6));
      expect(decoded[i].lon, closeTo(pts[i].lon, 1e-6));
    }
  });

  test('decodes Google reference polyline at precision 5', () {
    final pts = decodePolyline('_p~iF~ps|U_ulLnnqC_mqNvxq`@', precision: 5);
    expect(pts.first.lat, closeTo(38.5, 1e-5));
    expect(pts.first.lon, closeTo(-120.2, 1e-5));
    expect(pts.last.lat, closeTo(43.252, 1e-5));
  });

  test('projection on segment', () {
    final pr = projectOnSegment(const GeoPoint(48.8505, 2.305), const GeoPoint(48.85, 2.30), const GeoPoint(48.85, 2.31));
    expect(pr.t, closeTo(0.5, 0.01));
    expect(pr.distanceM, closeTo(55.6, 1));
  });

  test('formatting', () {
    expect(formatDistance(42), '40 m');
    expect(formatDistance(780), '800 m');
    expect(formatDistance(1530), '1,5 km');
    expect(formatDistance(23400), '23 km');
    expect(formatDuration(25 * 60), '25 min');
    expect(formatDuration(95 * 60), '1 h 35');
    expect(spokenDistance(780), '800 mètres');
    expect(spokenDistance(1500), '1,5 kilomètres');
    expect(spokenDistance(2000), '2 kilomètres');
    expect(formatDurationRange(25 * 60), '25–29 min');
  });
}
