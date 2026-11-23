import '../core/geo.dart';

/// Kinds of community reports. No police / speed checks (French law).
enum ReportKind {
  accident('accident', 'Accident', 'Accident signalé'),
  traffic('traffic', 'Bouchon', 'Bouchon signalé'),
  roadworks('roadworks', 'Travaux', 'Travaux signalés'),
  hazard('hazard', 'Danger', 'Danger signalé'),
  stoppedVehicle('stoppedVehicle', 'Véhicule arrêté', 'Véhicule arrêté signalé'),
  closure('closure', 'Route fermée', 'Route fermée signalée');

  const ReportKind(this.wire, this.label, this.spoken);

  /// Name used by the server.
  final String wire;
  final String label;

  /// Start of the voice alert ("Accident signalé à 800 mètres").
  final String spoken;

  static ReportKind? fromWire(Object? w) {
    for (final k in values) {
      if (k.wire == w) return k;
    }
    return null;
  }
}

class RoadReport {
  const RoadReport({
    required this.id,
    required this.kind,
    required this.location,
    this.headingDeg,
    this.ageS = 0,
    this.confirmations = 1,
    this.official = false,
    this.description,
  });

  final String id;
  final ReportKind kind;
  final GeoPoint location;

  /// Direction of travel of the reporter (to ignore the other carriageway).
  final double? headingDeg;
  final int ageS;
  final int confirmations;

  /// From official open data (Bison Futé): not voted on by drivers.
  final bool official;

  /// Short text from the source ("De Lorient vers Rennes · voie fermée").
  final String? description;

  static RoadReport? fromJson(Map<String, dynamic> j) {
    final kind = ReportKind.fromWire(j['type']);
    final lat = j['lat'], lon = j['lon'];
    if (kind == null || lat is! num || lon is! num) return null;
    return RoadReport(
      id: '${j['id']}',
      kind: kind,
      location: GeoPoint(lat.toDouble(), lon.toDouble()),
      headingDeg: (j['hdg'] as num?)?.toDouble(),
      ageS: (j['age'] as num?)?.toInt() ?? 0,
      confirmations: (j['confirmations'] as num?)?.toInt() ?? 1,
    );
  }
}
