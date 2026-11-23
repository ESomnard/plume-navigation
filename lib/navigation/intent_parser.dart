import '../models/preferences.dart';

/// What a sentence like "sans péage vers Lyon avec une pause déjeuner"
/// asks for.
class TripIntent {
  const TripIntent({
    this.destination,
    this.avoidTolls,
    this.avoidHighways,
    this.avoidFerries,
    this.style,
    this.vehicle,
    this.wantsFuel = false,
    this.wantsCharge = false,
    this.wantsBreak = false,
  });

  /// What to search for (null when the sentence only changes settings).
  final String? destination;
  final bool? avoidTolls;
  final bool? avoidHighways;
  final bool? avoidFerries;
  final RouteStyle? style;
  final VehicleProfile? vehicle;
  final bool wantsFuel;
  final bool wantsCharge;
  final bool wantsBreak;

  bool get changesSettings => avoidTolls != null || avoidHighways != null || avoidFerries != null || vehicle != null;
  bool get hasOptions => changesSettings || style != null || wantsFuel || wantsCharge || wantsBreak;

  RoutePreferences apply(RoutePreferences p) => p.copyWith(
    avoidTolls: avoidTolls,
    avoidHighways: avoidHighways,
    avoidFerries: avoidFerries,
    vehicle: vehicle,
    offerScenic: style == RouteStyle.scenic ? true : null,
  );

  /// Chips shown under the search field ("Sans péage", "Calme"…).
  List<String> get labels => [
    if (avoidTolls == true) 'Sans péage',
    if (avoidTolls == false) 'Péages acceptés',
    if (avoidHighways == true) 'Sans autoroute',
    if (avoidHighways == false) 'Autoroute acceptée',
    if (avoidFerries == true) 'Sans ferry',
    if (style != null) style!.label,
    if (vehicle != null) vehicle!.label,
    if (wantsFuel) 'Station sur la route',
    if (wantsCharge) 'Recharge sur la route',
    if (wantsBreak) 'Pause',
  ];
}

/// Small, private assistant: understands everyday French requests on the
/// phone itself, with keyword rules (no language model, nothing sent).
class IntentParser {
  static String _fold(String s) {
    const from = 'àâäéèêëîïôöùûüçœ';
    const to = 'aaaeeeeiioouuuco';
    final b = StringBuffer();
    for (final ch in s.toLowerCase().split('')) {
      final i = from.indexOf(ch);
      b.write(i < 0 ? ch : to[i]);
    }
    return b.toString().replaceAll('’', "'");
  }

  static final _rules = <(RegExp, void Function(_Builder))>[
    (RegExp(r"\b(sans|eviter?|evitant|pas de|pas d'|aucun) (les? )?peages?\b"), (b) => b.avoidTolls = true),
    (RegExp(r"\b(avec|par) (les? )?peages?\b"), (b) => b.avoidTolls = false),
    (RegExp(r"\b(sans|eviter?|evitant|pas d'|pas de|aucune?) (les? |l')?autoroutes?\b"), (b) => b.avoidHighways = true),
    (RegExp(r"\b(par|avec) (les? |l')?autoroutes?\b"), (b) => b.avoidHighways = false),
    (RegExp(r"\b(sans|eviter?|pas de) (les? )?(ferry|ferries|bacs?)\b"), (b) => b.avoidFerries = true),
    (RegExp(r'\b(calme|tranquille|zen|sans stress|facile|detendu)\b'), (b) => b.style = RouteStyle.calm),
    (
      RegExp(r'\b(balade|promenade|pittoresque|jolie route|petites routes|touristique)\b'),
      (b) => b.style = RouteStyle.scenic,
    ),
    (RegExp(r'\b(le plus vite|rapide|vite|presse|au plus court)\b'), (b) => b.style = RouteStyle.fastest),
    // Not a bare "marche": it would match "Marché" in place names ("Place
    // du Marché") and silently switch the whole app to walking times.
    (RegExp(r"\b(a pied|en marchant|a la marche)\b"), (b) => b.vehicle = VehicleProfile.pedestrian),
    (RegExp(r'\b(a velo|en velo|a bicyclette)\b'), (b) => b.vehicle = VehicleProfile.bicycle),
    (RegExp(r'\b(a moto|en moto)\b'), (b) => b.vehicle = VehicleProfile.motorcycle),
    (
      RegExp(r"\b(faire le plein|essence|carburant|gazole|diesel|station[- ]service|mettre de l'essence)\b"),
      (b) => b.wantsFuel = true,
    ),
    (RegExp(r'\b(recharger?|recharge|borne|superchargeur)\b'), (b) => b.wantsCharge = true),
    (
      RegExp(r"\b(pause|dejeuner|diner|manger|cafe|aire|m'arreter|s'arreter|faire une pause)\b"),
      (b) => b.wantsBreak = true,
    ),
  ];

  /// Words that introduce the destination.
  static final _to = RegExp(
    r"\b(vers|pour|a destination de|jusqu'a|direction|aller a|aller au|aller chez|emmene-moi a|emmene moi a|va a|aller)\s+(.+)$",
  );

  /// Filler removed from the destination.
  static final _noise = RegExp(
    r"\b(s'il te plait|stp|svp|merci|je veux|j'aimerais|je voudrais|on va|allons|itineraire|trajet|route|en evitant|evitant|et|avec|sans|par|puis)\b\s*$",
  );

  static TripIntent parse(String text) {
    final original = text.trim();
    final t = _fold(original);
    final b = _Builder();
    var cut = t.length;
    for (final (re, apply) in _rules) {
      for (final m in re.allMatches(t)) {
        apply(b);
        if (m.start < cut) cut = m.start;
      }
    }
    String? dest;
    final m = _to.firstMatch(t);
    if (m != null) {
      // Destination: after "vers", up to the first option phrase after it.
      final start = m.end - m.group(2)!.length;
      var end = t.length;
      for (final (re, _) in _rules) {
        for (final o in re.allMatches(t, start)) {
          if (o.start < end) end = o.start;
        }
      }
      dest = original.substring(start, end);
    } else if (!b.any) {
      dest = original; // plain search
    } else if (cut > 0) {
      dest = original.substring(0, cut); // "Lyon sans péage"
    }
    if (dest != null) {
      var d = dest.trim();
      for (var i = 0; i < 4; i++) {
        final f = _fold(d);
        final n = _noise.firstMatch(f);
        if (n == null) break;
        d = d.substring(0, n.start).trim();
      }
      d = d.replaceAll(RegExp(r'[,;.!?]+$'), '').trim();
      dest = d.length >= 2 ? d : null;
    }
    return TripIntent(
      destination: dest,
      avoidTolls: b.avoidTolls,
      avoidHighways: b.avoidHighways,
      avoidFerries: b.avoidFerries,
      style: b.style,
      vehicle: b.vehicle,
      wantsFuel: b.wantsFuel,
      wantsCharge: b.wantsCharge,
      wantsBreak: b.wantsBreak,
    );
  }
}

class _Builder {
  bool? avoidTolls, avoidHighways, avoidFerries;
  RouteStyle? style;
  VehicleProfile? vehicle;
  bool wantsFuel = false, wantsCharge = false, wantsBreak = false;

  bool get any =>
      avoidTolls != null ||
      avoidHighways != null ||
      avoidFerries != null ||
      style != null ||
      vehicle != null ||
      wantsFuel ||
      wantsCharge ||
      wantsBreak;
}
