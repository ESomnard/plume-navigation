import '../core/geo.dart';

class Place {
  const Place({required this.name, required this.location, this.subtitle = ''});

  final String name;
  final String subtitle;
  final GeoPoint location;

  String get label => subtitle.isEmpty ? name : '$name, $subtitle';

  Map<String, dynamic> toJson() => {'name': name, 'subtitle': subtitle, 'lat': location.lat, 'lon': location.lon};

  factory Place.fromJson(Map<String, dynamic> j) => Place(
    name: j['name'] as String,
    subtitle: (j['subtitle'] as String?) ?? '',
    location: GeoPoint((j['lat'] as num).toDouble(), (j['lon'] as num).toDouble()),
  );
}
