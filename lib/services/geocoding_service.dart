import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';
import '../core/geo.dart';
import '../models/place.dart';

/// Photon (OSM) geocoder: forward search with location bias and reverse
/// geocoding. Queries are sent without any identifier.
class GeocodingService {
  GeocodingService({http.Client? client, this.baseUrl = AppConfig.photonUrl}) : _client = client ?? http.Client();

  final http.Client _client;
  final String baseUrl;

  Future<List<Place>> search(String query, {GeoPoint? near}) async {
    final q = query.trim();
    if (q.length < 2) return const [];
    final params = {
      'q': q,
      'limit': '8',
      'lang': 'fr',
      if (near != null) 'lat': near.lat.toStringAsFixed(4),
      if (near != null) 'lon': near.lon.toStringAsFixed(4),
    };
    final json = await _get(Uri.parse('$baseUrl/api/').replace(queryParameters: params));
    return parseFeatures(json);
  }

  Future<Place?> reverse(GeoPoint p) async {
    final params = {'lat': '${p.lat}', 'lon': '${p.lon}', 'lang': 'fr', 'limit': '1'};
    try {
      final json = await _get(Uri.parse('$baseUrl/reverse').replace(queryParameters: params));
      final places = parseFeatures(json);
      if (places.isEmpty) return null;
      // Keep the exact tapped point, not the matched feature's centroid.
      return Place(name: places.first.name, subtitle: places.first.subtitle, location: p);
    } catch (_) {
      return null;
    }
  }

  /// Motorway service areas and rest areas near each of [points]
  /// (OpenStreetMap `highway=services` / `highway=rest_area`).
  Future<List<Place>> restAreas(List<GeoPoint> points) =>
      _nearPoints(points, 'aire', ['highway:services', 'highway:rest_area']);

  /// Restaurants and fast food near each of [points], to eat on the way.
  Future<List<Place>> foodPlaces(List<GeoPoint> points) =>
      _nearPoints(points, 'restaurant', ['amenity:restaurant', 'amenity:fast_food']);

  Future<List<Place>> _nearPoints(List<GeoPoint> points, String q, List<String> tags) async {
    final results = await Future.wait([
      for (final p in points.take(4))
        _get(
          Uri.parse('$baseUrl/api/').replace(
            queryParameters: {
              'q': q,
              'lat': p.lat.toStringAsFixed(4),
              'lon': p.lon.toStringAsFixed(4),
              'limit': '10',
              'lang': 'fr',
              'osm_tag': tags,
            },
          ),
        ).then(parseFeatures).catchError((_) => <Place>[]),
    ]);
    final seen = <String>{};
    return [
      for (final list in results)
        for (final p in list)
          if (seen.add('${p.location.lat.toStringAsFixed(4)},${p.location.lon.toStringAsFixed(4)}')) p,
    ];
  }

  /// Places where a group can meet and park near [center]: car parks,
  /// service and rest areas, fuel stations, cafés.
  Future<List<Place>> meetingPlaces(GeoPoint center) async {
    Future<List<Place>> q(String text, List<String> tags) => _get(
      Uri.parse('$baseUrl/api/').replace(
        queryParameters: {
          'q': text,
          'lat': center.lat.toStringAsFixed(3),
          'lon': center.lon.toStringAsFixed(3),
          'limit': '6',
          'lang': 'fr',
          'osm_tag': tags,
        },
      ),
    ).then(parseFeatures).catchError((_) => <Place>[]);
    final lists = await Future.wait([
      q('parking', ['amenity:parking']),
      q('aire', ['highway:services', 'highway:rest_area']),
      q('station', ['amenity:fuel']),
      q('café', ['amenity:cafe', 'amenity:fast_food', 'amenity:restaurant']),
    ]);
    final seen = <String>{};
    final out = <Place>[];
    for (final list in lists) {
      for (final p in list) {
        // Within 25 km of the middle, one per ~200 m.
        if (distanceM(p.location, center) > 25000) continue;
        // Not a place to meet: hydrogen / LPG-only pumps, EV-only spots.
        if (RegExp(r'hydrog|GNV|GPL seul', caseSensitive: false).hasMatch(p.name)) continue;
        if (seen.add('${(p.location.lat * 500).round()},${(p.location.lon * 500).round()}')) out.add(p);
      }
    }
    return out.take(20).toList();
  }

  Future<Map<String, dynamic>> _get(Uri uri) async {
    final res = await _client
        .get(uri, headers: {'User-Agent': AppConfig.userAgent})
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) throw Exception('Recherche indisponible (${res.statusCode})');
    return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  }

  static List<Place> parseFeatures(Map<String, dynamic> json) {
    final features = (json['features'] as List?) ?? const [];
    return features.map((f) {
      final props = (f['properties'] as Map).cast<String, dynamic>();
      final coords = (f['geometry']['coordinates'] as List).cast<num>();
      final street = [props['housenumber'], props['street']].whereType<String>().join(' ');
      final name = (props['name'] as String?) ?? (street.isNotEmpty ? street : 'Lieu sans nom');
      final parts = <String>[
        if (props['name'] != null && street.isNotEmpty) street,
        if (props['postcode'] is String) props['postcode'] as String,
        if (props['city'] is String && props['city'] != name) props['city'] as String,
        if (props['city'] == null && props['county'] is String) props['county'] as String,
      ];
      return Place(
        name: name,
        subtitle: parts.join(' '),
        location: GeoPoint(coords[1].toDouble(), coords[0].toDouble()),
      );
    }).toList();
  }
}
