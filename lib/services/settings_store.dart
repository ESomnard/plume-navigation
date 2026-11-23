import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/place.dart';
import '../models/preferences.dart';

/// On-device persistence only. Nothing here ever leaves the phone.
class SettingsStore {
  static const _prefsKey = 'route_prefs_v1';
  static const _recentsKey = 'recent_places_v1';
  static const maxRecents = 10;

  Future<SharedPreferences> get _sp => SharedPreferences.getInstance();

  Future<RoutePreferences> loadPreferences() async {
    try {
      final raw = (await _sp).getString(_prefsKey);
      if (raw == null) return const RoutePreferences();
      return RoutePreferences.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const RoutePreferences();
    }
  }

  Future<void> savePreferences(RoutePreferences p) async => (await _sp).setString(_prefsKey, jsonEncode(p.toJson()));

  Future<List<Place>> loadRecents() async {
    try {
      final raw = (await _sp).getStringList(_recentsKey) ?? const [];
      return raw.map((s) => Place.fromJson(jsonDecode(s) as Map<String, dynamic>)).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> addRecent(Place p) async {
    final list = await loadRecents();
    list.removeWhere((e) => e.label == p.label);
    list.insert(0, p);
    await (await _sp).setStringList(_recentsKey, list.take(maxRecents).map((e) => jsonEncode(e.toJson())).toList());
  }

  Future<void> clearRecents() async => (await _sp).remove(_recentsKey);

  /// Erases everything this app stored on the phone.
  Future<void> clearAll() async => (await _sp).clear();

  Future<String?> loadString(String key) async {
    try {
      return (await _sp).getString('${key}_v1');
    } catch (_) {
      return null;
    }
  }

  Future<void> saveString(String key, String value) async => (await _sp).setString('${key}_v1', value);

  /// Saved shortcut (e.g. 'home', 'work'), or null.
  Future<Place?> loadFavorite(String key) async {
    try {
      final raw = (await _sp).getString('favorite_${key}_v1');
      return raw == null ? null : Place.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveFavorite(String key, Place? p) async {
    final sp = await _sp;
    if (p == null) {
      await sp.remove('favorite_${key}_v1');
    } else {
      await sp.setString('favorite_${key}_v1', jsonEncode(p.toJson()));
    }
  }
}
