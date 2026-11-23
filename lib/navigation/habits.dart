import '../core/format.dart';
import '../core/geo.dart';
import '../models/place.dart';

/// One finished trip, kept on the phone only (destination rounded to
/// ~100 m, no route, no start point).
class TripRecord {
  const TripRecord({required this.dest, required this.destName, required this.start, required this.durationS});

  final GeoPoint dest;
  final String destName;
  final DateTime start;
  final int durationS;

  Map<String, dynamic> toJson() => {
    'lat': double.parse(dest.lat.toStringAsFixed(3)),
    'lon': double.parse(dest.lon.toStringAsFixed(3)),
    'n': destName,
    't': start.millisecondsSinceEpoch ~/ 1000,
    'd': durationS,
  };

  static TripRecord? fromJson(Object? j) {
    if (j is! Map || j['lat'] is! num || j['lon'] is! num || j['t'] is! num || j['d'] is! num) return null;
    return TripRecord(
      dest: GeoPoint((j['lat'] as num).toDouble(), (j['lon'] as num).toDouble()),
      destName: '${j['n'] ?? ''}',
      start: DateTime.fromMillisecondsSinceEpoch((j['t'] as num).toInt() * 1000),
      durationS: (j['d'] as num).toInt(),
    );
  }
}

/// A route choice in the preview: did I pick a toll-free / motorway-free
/// route while a faster one with tolls / motorway was offered?
class RouteChoice {
  const RouteChoice({required this.avoidedTolls, required this.avoidedHighways});
  final bool? avoidedTolls;
  final bool? avoidedHighways;

  Map<String, dynamic> toJson() => {'tolls': avoidedTolls, 'hw': avoidedHighways};
  static RouteChoice fromJson(Object? j) => j is Map
      ? RouteChoice(avoidedTolls: j['tolls'] as bool?, avoidedHighways: j['hw'] as bool?)
      : const RouteChoice(avoidedTolls: null, avoidedHighways: null);
}

/// Suggested setting learnt from my choices.
enum HabitSuggestion {
  avoidTolls('Vous choisissez souvent l\'itinéraire sans péage. Éviter les péages par défaut ?'),
  avoidHighways('Vous évitez souvent l\'autoroute. Éviter les autoroutes par défaut ?');

  const HabitSuggestion(this.question);
  final String question;
}

/// Habit learning, entirely on the device (README: "remembers what you
/// avoid without manual setup", "suggested departure time", "automatic
/// start"): usual trips by time of day, faster departure times from my
/// own past trips, and settings suggested from repeated route choices.
class Habits {
  Habits({List<TripRecord>? trips, List<RouteChoice>? choices, Set<HabitSuggestion>? dismissed})
    : trips = trips ?? [],
      choices = choices ?? [],
      dismissed = dismissed ?? {};

  final List<TripRecord> trips;
  final List<RouteChoice> choices;

  /// Suggestions already answered (never asked again).
  final Set<HabitSuggestion> dismissed;

  static const maxTrips = 300;
  static const keep = Duration(days: 120);
  static const samePlaceM = 300.0;

  void addTrip(TripRecord t, {DateTime? now}) {
    trips.add(t);
    final limit = (now ?? DateTime.now()).subtract(keep);
    trips.removeWhere((x) => x.start.isBefore(limit));
    if (trips.length > maxTrips) trips.removeRange(0, trips.length - maxTrips);
  }

  void addChoice(RouteChoice c) {
    choices.add(c);
    if (choices.length > 10) choices.removeAt(0);
  }

  static bool _weekend(DateTime t) => t.weekday >= DateTime.saturday;
  static int _minuteOfDay(DateTime t) => t.hour * 60 + t.minute;

  /// Where I usually go at this time (same kind of day, ±45 min, at least
  /// 3 times), unless I am already there.
  Place? usualDestination(DateTime now, {GeoPoint? me}) {
    final m = _minuteOfDay(now);
    final groups = <List<TripRecord>>[];
    for (final t in trips) {
      if (_weekend(t.start) != _weekend(now)) continue;
      if ((_minuteOfDay(t.start) - m).abs() > 45) continue;
      final g = groups.where((g) => distanceM(g.first.dest, t.dest) < samePlaceM).firstOrNull;
      g == null ? groups.add([t]) : g.add(t);
    }
    groups.sort((a, b) => b.length.compareTo(a.length));
    final best = groups.firstOrNull;
    if (best == null || best.length < 3) return null;
    final dest = best.last.dest;
    if (me != null && distanceM(me, dest) < 1000) return null;
    return Place(name: best.last.destName.isEmpty ? 'Trajet habituel' : best.last.destName, location: dest);
  }

  /// "Partez à 7 h 40 : 12 min de moins" — from my own past trips to the
  /// same place, comparing 20-minute departure slots within ±1 h of now.
  /// Needs 2 trips in both slots; only advises a gain of 5 min or more.
  String? departureAdvice(GeoPoint dest, DateTime now) {
    const slotMin = 20;
    final bySlot = <int, List<int>>{};
    for (final t in trips) {
      if (distanceM(t.dest, dest) > samePlaceM || _weekend(t.start) != _weekend(now)) continue;
      bySlot.putIfAbsent(_minuteOfDay(t.start) ~/ slotMin, () => []).add(t.durationS);
    }
    final nowSlot = _minuteOfDay(now) ~/ slotMin;
    double? avg(int slot) {
      final v = bySlot[slot];
      if (v == null || v.length < 2) return null;
      final s = [...v]..sort();
      return s[s.length ~/ 2].toDouble(); // median: one jam does not decide
    }

    final current = avg(nowSlot);
    if (current == null) return null;
    int? bestSlot;
    var bestGain = 0.0;
    for (var d = -3; d <= 3; d++) {
      if (d == 0) continue;
      final a = avg(nowSlot + d);
      if (a == null) continue;
      // Leaving later only helps if I still arrive no later than now.
      final gain = current - a;
      final arrivesLater = d > 0 && d * slotMin * 60 + a > current;
      if (gain >= 300 && gain > bestGain && !arrivesLater) {
        bestGain = gain;
        bestSlot = nowSlot + d;
      }
    }
    if (bestSlot == null) return null;
    final at = DateTime(now.year, now.month, now.day).add(Duration(minutes: bestSlot * slotMin + slotMin ~/ 2));
    final verb = bestSlot < nowSlot ? 'Habituellement, en partant vers' : 'En partant vers';
    return '$verb ${formatClock(at)}, ce trajet prend ${formatDuration(bestGain)} de moins.';
  }

  /// A setting to suggest: 4 of my last 5 relevant choices avoided it.
  HabitSuggestion? suggestion({required bool avoidTolls, required bool avoidHighways}) {
    bool repeated(bool? Function(RouteChoice) f) {
      final relevant = choices.map(f).whereType<bool>().toList();
      final last = relevant.length > 5 ? relevant.sublist(relevant.length - 5) : relevant;
      return last.length >= 4 && last.where((v) => v).length >= 4;
    }

    if (!avoidTolls && !dismissed.contains(HabitSuggestion.avoidTolls) && repeated((c) => c.avoidedTolls)) {
      return HabitSuggestion.avoidTolls;
    }
    if (!avoidHighways && !dismissed.contains(HabitSuggestion.avoidHighways) && repeated((c) => c.avoidedHighways)) {
      return HabitSuggestion.avoidHighways;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    'trips': [for (final t in trips) t.toJson()],
    'choices': [for (final c in choices) c.toJson()],
    'dismissed': [for (final d in dismissed) d.name],
  };

  factory Habits.fromJson(Map<String, dynamic> j) => Habits(
    trips: [for (final t in (j['trips'] as List? ?? const [])) ?TripRecord.fromJson(t)],
    choices: [for (final c in (j['choices'] as List? ?? const [])) RouteChoice.fromJson(c)],
    dismissed: {
      for (final d in (j['dismissed'] as List? ?? const []))
        for (final s in HabitSuggestion.values)
          if (s.name == d) s,
    },
  );

  /// Choice made in the preview, from the routes offered.
  static RouteChoice choiceFrom({
    required bool chosenToll,
    required bool chosenHighway,
    required bool anyToll,
    required bool anyHighway,
  }) => RouteChoice(avoidedTolls: anyToll ? !chosenToll : null, avoidedHighways: anyHighway ? !chosenHighway : null);
}
