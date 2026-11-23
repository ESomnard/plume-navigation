import '../core/geo.dart';
import 'place.dart';

/// One vehicle of a convoy, as broadcast by the convoy server.
class ConvoyMember {
  const ConvoyMember({
    required this.id,
    required this.name,
    required this.color,
    required this.isHost,
    required this.sharing,
    this.position,
    this.speedMps,
    this.headingDeg,
    this.ageS,
  });

  final String id;
  final String name;

  /// '#RRGGBB', assigned by the server.
  final String color;
  final bool isHost;
  final bool sharing;
  final GeoPoint? position;
  final double? speedMps;
  final double? headingDeg;

  /// Seconds since the position was received by the server.
  final int? ageS;

  /// Position older than this is shown as "signal perdu".
  static const staleAfterS = 60;
  bool get isStale => position == null || (ageS ?? 0) > staleAfterS;

  factory ConvoyMember.fromJson(Map<String, dynamic> j) {
    double? d(Object? v) => v is num ? v.toDouble() : null;
    final lat = d(j['lat']), lon = d(j['lon']);
    return ConvoyMember(
      id: '${j['id']}',
      name: '${j['name'] ?? ''}',
      color: '${j['color'] ?? '#2F80ED'}',
      isHost: j['host'] == true,
      sharing: j['sharing'] != false,
      position: lat == null || lon == null ? null : GeoPoint(lat, lon),
      speedMps: d(j['spd']),
      headingDeg: d(j['hdg']),
      ageS: (j['age'] as num?)?.toInt(),
    );
  }
}

class ConvoyState {
  const ConvoyState({this.members = const [], this.destination});

  final List<ConvoyMember> members;
  final Place? destination;

  factory ConvoyState.fromJson(Map<String, dynamic> j) {
    final dest = j['dest'];
    return ConvoyState(
      members: [for (final m in (j['members'] as List? ?? const [])) ConvoyMember.fromJson(m as Map<String, dynamic>)],
      destination: dest is Map && dest['lat'] is num && dest['lon'] is num
          ? Place(
              name: '${dest['name'] ?? 'Destination du convoi'}',
              location: GeoPoint((dest['lat'] as num).toDouble(), (dest['lon'] as num).toDouble()),
            )
          : null,
    );
  }
}
