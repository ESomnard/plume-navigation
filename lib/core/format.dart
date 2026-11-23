// Formatting helpers (French UI).

String formatDistance(double meters) {
  if (meters < 1000) {
    final rounded = meters < 100 ? (meters / 10).round() * 10 : (meters / 50).round() * 50;
    return '$rounded m';
  }
  final km = meters / 1000;
  return km < 10 ? '${km.toStringAsFixed(1).replaceAll('.', ',')} km' : '${km.round()} km';
}

/// Distance phrased for voice ("800 mètres", "1,5 kilomètre").
String spokenDistance(double meters) {
  if (meters < 1000) {
    final r = meters < 300 ? (meters / 50).round() * 50 : (meters / 100).round() * 100;
    return '${r < 50 ? 50 : r} mètres';
  }
  final km = (meters / 500).round() / 2;
  if (km == km.roundToDouble()) {
    final k = km.round();
    return '$k kilomètre${k > 1 ? 's' : ''}';
  }
  return '${km.toString().replaceAll('.', ',')} kilomètres';
}

String formatDuration(double seconds) {
  final totalMin = (seconds / 60).round();
  if (totalMin < 60) return '$totalMin min';
  final h = totalMin ~/ 60;
  final m = totalMin % 60;
  return m == 0 ? '$h h' : '$h h ${m.toString().padLeft(2, '0')}';
}

/// Honest ETA range: the routing engine's estimate is the optimistic bound;
/// the pessimistic bound adds a margin that grows with trip length.
({double low, double high}) etaRangeSeconds(double seconds) {
  final high = seconds * 1.12 + 60;
  return (low: seconds, high: high);
}

String formatDurationRange(double seconds) {
  final r = etaRangeSeconds(seconds);
  final lowMin = (r.low / 60).round();
  final highMin = (r.high / 60).round();
  if (highMin - lowMin <= 1) return formatDuration(r.low);
  if (highMin < 60) return '$lowMin–$highMin min';
  return '${formatDuration(r.low)} – ${formatDuration(r.high)}';
}

String formatClock(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String formatArrivalRange(double seconds, {DateTime? now}) {
  final base = now ?? DateTime.now();
  final r = etaRangeSeconds(seconds);
  final a = formatClock(base.add(Duration(seconds: r.low.round())));
  final b = formatClock(base.add(Duration(seconds: r.high.round())));
  return a == b ? a : '$a–$b';
}

/// Message sent with "Partager mon arrivée". Holds the arrival time only:
/// no position, no link that could track the driver.
String arrivalMessage({required String destination, required DateTime eta, required double remainingM}) {
  final to = destination.isEmpty ? '' : ' vers $destination';
  return 'Je suis en route$to. Arrivée prévue vers ${formatClock(eta)} '
      '(encore ${formatDistance(remainingM)}). — Plume GPS';
}
