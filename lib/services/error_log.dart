import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Privacy-friendly crash reports: errors are kept on the phone only (no
/// Sentry, nothing sent), and shared only when the user copies them into
/// a bug report. No coordinates are ever written here.
class ErrorLog {
  ErrorLog._();
  static final instance = ErrorLog._();

  static const _key = 'error_log_v1';
  static const maxEntries = 30;

  final List<String> _entries = [];
  bool _loaded = false;

  List<String> get entries => List.unmodifiable(_entries);

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw != null) _entries.insertAll(0, (jsonDecode(raw) as List).cast<String>());
    } catch (_) {}
  }

  /// Keeps the error and the top of its stack trace, without coordinates.
  void record(Object error, StackTrace? stack, {DateTime? now}) {
    final t = (now ?? DateTime.now()).toIso8601String().substring(0, 19);
    final frames = '$stack'.split('\n').where((l) => l.trim().isNotEmpty).take(8).join('\n');
    _entries.add(scrub('$t  $error\n$frames'));
    if (_entries.length > maxEntries) _entries.removeAt(0);
    _save();
  }

  /// Removes anything that looks like a position (decimal lat/lon pairs).
  static String scrub(String s) => s
      .replaceAll(RegExp(r'-?\d{1,3}\.\d{3,}\s*,\s*-?\d{1,3}\.\d{3,}'), '<position>')
      .replaceAll(RegExp(r'(lat|lon|latitude|longitude)=?[:=]\s*-?\d+\.\d+'), r'<position>');

  String export() => _entries.isEmpty ? 'Aucune erreur enregistrée.' : _entries.join('\n\n');

  Future<void> clear() async {
    _entries.clear();
    await _save();
  }

  Future<void> _save() async {
    try {
      await (await SharedPreferences.getInstance()).setString(_key, jsonEncode(_entries));
    } catch (_) {}
  }
}
