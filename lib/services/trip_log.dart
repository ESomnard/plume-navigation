import 'package:shared_preferences/shared_preferences.dart';

import '../core/format.dart';

/// Local log of the last trip, to report bugs after a road test.
/// Stays on the device; holds no coordinates (only distances and events),
/// and is only shared when the user copies it explicitly.
class TripLog {
  TripLog({this.persist = true});

  final bool persist;
  static const _key = 'last_trip_log_v1';
  static const maxEntries = 400;

  final List<String> _entries = [];
  DateTime? _startedAt;

  List<String> get entries => List.unmodifiable(_entries);

  void start(String summary, {DateTime? now}) {
    _entries.clear();
    _startedAt = now ?? DateTime.now();
    add('Départ · $summary', now: _startedAt);
  }

  void add(String event, {DateTime? now}) {
    final t = now ?? DateTime.now();
    final s = t.second.toString().padLeft(2, '0');
    _entries.add('${formatClock(t)}:$s  $event');
    if (_entries.length > maxEntries) _entries.removeAt(1); // keep the header
    if (persist) _save();
  }

  /// Text to paste into a bug report.
  String export({String appVersion = ''}) {
    final b = StringBuffer('Plume GPS – journal du trajet');
    if (appVersion.isNotEmpty) b.write(' ($appVersion)');
    if (_startedAt != null) b.write('\nDébut : ${_startedAt!.toIso8601String().substring(0, 16)}');
    b.writeln();
    for (final e in _entries) {
      b.writeln(e);
    }
    return b.toString();
  }

  Future<void> load() async {
    if (!persist) return;
    try {
      final saved = (await SharedPreferences.getInstance()).getStringList(_key);
      if (saved != null && _entries.isEmpty) _entries.addAll(saved);
    } catch (_) {}
  }

  Future<void> clear() async {
    _entries.clear();
    _startedAt = null;
    if (persist) {
      try {
        await (await SharedPreferences.getInstance()).remove(_key);
      } catch (_) {}
    }
  }

  void _save() {
    SharedPreferences.getInstance().then((sp) => sp.setStringList(_key, _entries)).catchError((_) => false);
  }
}
