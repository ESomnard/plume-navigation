import 'dart:math' as math;

import 'package:maplibre_gl/maplibre_gl.dart';

import '../core/geo.dart';

/// Pre-downloads map tiles along the route (TomTom-style offline map), so
/// the map keeps showing in areas without network. Only the latest route
/// is kept: older Plume regions are deleted first.
class OfflineMapService {
  static const _tag = 'plume_route';

  /// Zooms used while driving (camera zoom is 15.5-17, tiles at 14-15
  /// still render sharply when overzoomed).
  static const minZoom = 11.0, maxZoom = 15.0;

  /// Rough tile count of [boxes] for the zoom range (to warn about data).
  static int estimateTiles(List<List<double>> boxes) {
    var n = 0;
    for (final b in boxes) {
      for (var z = minZoom.toInt(); z <= maxZoom.toInt(); z++) {
        final scale = math.pow(2, z) / 360.0;
        final w = ((b[3] - b[1]) * scale).ceil() + 1;
        final latRad = (b[0] + b[2]) / 2 * math.pi / 180;
        final h = ((b[2] - b[0]) * scale / math.cos(latRad)).ceil() + 1;
        n += w * h;
      }
    }
    return n;
  }

  /// Boxes [minLat, minLon, maxLat, maxLon] covering the route in ~8 km
  /// pieces with a margin, so the corridor is covered without downloading
  /// the whole rectangle around a long trip.
  static List<List<double>> corridorBoxes(List<GeoPoint> shape, {double pieceM = 8000, double marginDeg = 0.012}) {
    if (shape.length < 2) return const [];
    final cum = cumulativeDistances(shape);
    final out = <List<double>>[];
    for (var d = 0.0; d < cum.last; d += pieceM) {
      final pts = shapeBetween(shape, cum, d, math.min(cum.last, d + pieceM));
      if (pts.isEmpty) continue;
      final b = boundsOf(pts);
      out.add([b[0] - marginDeg, b[1] - marginDeg, b[2] + marginDeg, b[3] + marginDeg]);
    }
    return out;
  }

  /// Average size of one vector tile (OpenFreeMap, zooms 11-15), to show
  /// an honest download size. Rough: city tiles are heavier.
  static const avgTileKb = 35.0;

  static int estimateMb(int tiles) => (tiles * avgTileKb / 1024).ceil();

  /// MapLibre refuses offline downloads above 6000 tiles by default (an old
  /// Mapbox rule); Plume has no such limit, whatever the trip length.
  static const tileCountLimit = 1000000;

  /// Starts downloading in the background, for the whole route whatever
  /// its length. Returns the number of tiles requested (0: empty route).
  Future<int> prepareRoute(List<GeoPoint> shape, String styleUrl) async {
    final boxes = corridorBoxes(shape);
    if (boxes.isEmpty) return 0;
    final tiles = estimateTiles(boxes);
    await setOfflineTileCountLimit(tileCountLimit);
    await clear();
    for (final b in boxes) {
      await downloadOfflineRegion(
        OfflineRegionDefinition(
          bounds: LatLngBounds(southwest: LatLng(b[0], b[1]), northeast: LatLng(b[2], b[3])),
          mapStyleUrl: styleUrl,
          minZoom: minZoom,
          maxZoom: maxZoom,
        ),
        metadata: {_tag: true},
      );
    }
    return tiles;
  }

  /// Deletes the regions downloaded for previous trips.
  Future<void> clear() async {
    for (final r in await getListOfRegions()) {
      if (r.metadata[_tag] == true) await deleteOfflineRegion(r.id);
    }
  }
}
