/// Community fuel prices ("j'ai payé 1,89 €"), to replace estimates where
/// stations do not publish. In memory only, 3-day lifetime, median of the
/// drivers' reports (one report per driver, station and fuel), with
/// sanity bounds and rate limits.
library;

const fuels = {'gazole', 'e10', 'sp95', 'sp98', 'e85', 'gplc'};

class _PriceReport {
  _PriceReport(this.price, this.at);
  final double price;
  final DateTime at;
}

class FuelPriceStore {
  FuelPriceStore({this.lifetime = const Duration(days: 3), this.maxPerIpPerHour = 20});

  final Duration lifetime;
  final int maxPerIpPerHour;

  /// station|fuel -> driver -> report
  final Map<String, Map<String, _PriceReport>> _prices = {};
  final Map<String, List<DateTime>> _byIp = {};

  static final _stationId = RegExp(r'^[0-9]{5,12}$');

  /// Returns an error message, or null when stored.
  String? add({
    required String who,
    required Object? station,
    required Object? fuel,
    required Object? price,
    required DateTime now,
  }) {
    if (station is! String || !_stationId.hasMatch(station)) return 'Station inconnue.';
    if (fuel is! String || !fuels.contains(fuel)) return 'Carburant inconnu.';
    if (price is! num || price < 0.5 || price > 4.0) return 'Prix invraisemblable.';
    final l = _byIp.putIfAbsent(who, () => []);
    l.removeWhere((t) => now.difference(t) > const Duration(hours: 1));
    if (l.length >= maxPerIpPerHour) return 'Trop de prix envoyés. Réessayez plus tard.';
    l.add(now);
    _prices.putIfAbsent('$station|$fuel', () => {})[who] = _PriceReport(price.toDouble(), now);
    return null;
  }

  /// Current community prices of the given stations.
  List<Map<String, dynamic>> forStations(Iterable<String> stations, DateTime now) {
    sweep(now);
    final out = <Map<String, dynamic>>[];
    for (final st in stations.take(100)) {
      for (final f in fuels) {
        final m = _prices['$st|$f'];
        if (m == null || m.isEmpty) continue;
        final values = [for (final r in m.values) r.price]..sort();
        final n = values.length;
        final median = n.isOdd ? values[n ~/ 2] : (values[n ~/ 2 - 1] + values[n ~/ 2]) / 2;
        final latest = m.values.map((r) => r.at).reduce((a, b) => a.isAfter(b) ? a : b);
        out.add({
          'station': st,
          'fuel': f,
          'price': double.parse(median.toStringAsFixed(3)),
          'n': n,
          'age': now.difference(latest).inSeconds,
        });
      }
    }
    return out;
  }

  void sweep(DateTime now) {
    _prices.removeWhere((_, m) {
      m.removeWhere((_, r) => now.difference(r.at) > lifetime);
      return m.isEmpty;
    });
    _byIp.removeWhere((_, l) {
      l.removeWhere((t) => now.difference(t) > const Duration(hours: 1));
      return l.isEmpty;
    });
  }
}
