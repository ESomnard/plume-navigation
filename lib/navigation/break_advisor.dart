/// Break reminders (French road-safety advice: a break every 2 hours),
/// plus one meal-time suggestion on long drives. Pure Dart: the caller
/// feeds it once per second with the clock and the speed.
class BreakAdvisor {
  static const driveBeforeBreak = Duration(hours: 2);
  static const remindEvery = Duration(minutes: 30);

  /// A stop at least this long counts as a real break.
  static const breakLength = Duration(minutes: 15);
  static const mealAfterDriving = Duration(minutes: 90);

  Duration _driving = Duration.zero;
  Duration _stopped = Duration.zero;
  DateTime? _last;
  DateTime? _lastReminder;
  final Set<String> _mealsSuggested = {};

  /// Driving time since the last real break.
  Duration get drivingSinceBreak => _driving;

  /// True once a break is due (the UI shows a "Pause conseillée" chip).
  bool get breakDue => _driving >= driveBeforeBreak;

  /// Returns a sentence to say, or null.
  String? update({required DateTime now, required double speedMps}) {
    final last = _last;
    _last = now;
    if (last == null) return null;
    final dt = now.difference(last);
    if (dt.isNegative || dt > const Duration(minutes: 1)) return null; // clock jump, app paused

    if (speedMps > 2) {
      _driving += dt;
      _stopped = Duration.zero;
    } else {
      _stopped += dt;
      if (_stopped >= breakLength) {
        _driving = Duration.zero;
        _lastReminder = null;
      }
      return null; // never talk while stopped
    }

    if (breakDue && (_lastReminder == null || now.difference(_lastReminder!) >= remindEvery)) {
      _lastReminder = now;
      final h = _driving.inMinutes ~/ 60, m = _driving.inMinutes % 60;
      final since = m < 10
          ? '$h heure${h > 1 ? 's' : ''}'
          : '$h heure${h > 1 ? 's' : ''} ${m.toString().padLeft(2, '0')}';
      return 'Vous roulez depuis $since. Une pause d\'un quart d\'heure est recommandée.';
    }

    final meal = _mealWindow(now);
    if (meal != null && _driving >= mealAfterDriving && _mealsSuggested.add('${now.day}-$meal')) {
      return meal == 'midi'
          ? 'C\'est bientôt l\'heure du déjeuner. Pensez à une pause repas.'
          : 'C\'est l\'heure du dîner. Pensez à une pause repas.';
    }
    return null;
  }

  static String? _mealWindow(DateTime t) {
    final m = t.hour * 60 + t.minute;
    if (m >= 11 * 60 + 45 && m <= 13 * 60 + 30) return 'midi';
    if (m >= 19 * 60 + 15 && m <= 20 * 60 + 45) return 'soir';
    return null;
  }
}
