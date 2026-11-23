import 'package:flutter/services.dart';

import '../core/geo.dart';
import '../models/place.dart';

/// Links that open the app: convoy invites and positions shared by other
/// apps. Native side: android MainActivity.kt / iOS AppDelegate.swift.
class DeepLinks {
  static const _channel = MethodChannel('plume/links');

  static void listen(Future<void> Function(Uri) onLink) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onLink' && call.arguments is String) await _dispatch(call.arguments as String, onLink);
    });
    _channel
        .invokeMethod<String>('initialLink')
        .then((l) async {
          if (l != null) await _dispatch(l, onLink);
        })
        .catchError((_) {});
  }

  static Future<void> _dispatch(String text, Future<void> Function(Uri) onLink) async {
    final t = text.trim();
    // No link in a shared text: treat it as an address to search.
    final uri =
        firstLink(t) ??
        (t.length >= 3 && t.length <= 200 ? Uri(scheme: 'geo', path: '0,0', queryParameters: {'q': t}) : null);
    if (uri != null) await onLink(uri);
  }

  /// The first link in a shared text ("Rejoins mon convoi : https://…").
  static Uri? firstLink(String text) {
    final m = RegExp(r'''(plumegps://\S+|geo:\S+|https?://\S+)''').firstMatch(text);
    if (m != null) return Uri.tryParse(m.group(1)!.replaceAll(RegExp(r'[).,;!]+$'), ''));
    // Plain coordinates pasted or shared: "48.8566, 2.3522".
    final c = parseCoordinates(text);
    return c == null ? null : Uri.parse('geo:${c.lat},${c.lon}');
  }

  /// "48.8566, 2.3522" or "48.8566 2.3522".
  static GeoPoint? parseCoordinates(String text) {
    final m = RegExp(r'(-?\d{1,2}\.\d+)\s*[,; ]\s*(-?\d{1,3}\.\d+)').firstMatch(text);
    if (m == null) return null;
    final lat = double.parse(m.group(1)!), lon = double.parse(m.group(2)!);
    if (lat.abs() > 90 || lon.abs() > 180) return null;
    return GeoPoint(lat, lon);
  }

  /// geo:48.85,2.35 · geo:0,0?q=48.85,2.35(Nom) · Google/OSM map links
  /// with coordinates. Returns null when no position is in the link.
  static Place? placeFromLink(Uri uri) {
    String? label;
    GeoPoint? p;
    if (uri.scheme == 'geo') {
      final raw = Uri.decodeComponent(uri.toString().substring(4));
      final q = uri.queryParameters['q'] ?? (raw.contains('?q=') ? raw.split('?q=').last : null);
      if (q != null) {
        p = parseCoordinates(q);
        final l = RegExp(r'\(([^)]+)\)').firstMatch(q);
        label = l?.group(1);
        if (p == null && q.trim().isNotEmpty) return null; // an address: needs a search
      }
      p ??= parseCoordinates(raw.split('?').first);
      if (p != null && p.lat == 0 && p.lon == 0) p = null;
    } else if (uri.scheme == 'http' || uri.scheme == 'https') {
      final s = Uri.decodeComponent(uri.toString());
      final m =
          RegExp(r'[@=/](-?\d{1,2}\.\d{3,})[,/](-?\d{1,3}\.\d{3,})').firstMatch(s) ??
          RegExp(r'mlat=(-?\d+\.\d+)&mlon=(-?\d+\.\d+)').firstMatch(s);
      if (m != null) p = GeoPoint(double.parse(m.group(1)!), double.parse(m.group(2)!));
    }
    if (p == null) return null;
    return Place(name: label ?? 'Position partagée', location: p, subtitle: label == null ? '' : 'Position partagée');
  }

  /// Address of a geo: link without coordinates (geo:0,0?q=10 rue…).
  static String? addressFromLink(Uri uri) {
    if (uri.scheme != 'geo') return null;
    final q = uri.queryParameters['q'];
    if (q == null || parseCoordinates(q) != null) return null;
    return q.trim().isEmpty ? null : q.trim();
  }
}
