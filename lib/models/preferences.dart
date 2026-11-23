enum VehicleProfile {
  car('Voiture'),
  motorcycle('Moto'),
  motorhome('Camping-car'),
  van('Utilitaire'),
  electric('Électrique'),
  bicycle('Vélo'),
  pedestrian('À pied');

  const VehicleProfile(this.label);
  final String label;

  /// Car-like vehicles: speed limits, lanes, fuel/charging, motorway rules.
  bool get motorized => this != bicycle && this != pedestrian;
}

/// Vehicle dimensions sent to the router (meters, tonnes) so it avoids low
/// bridges, narrow streets and weight limits.
class VehicleSize {
  const VehicleSize({required this.height, required this.width, required this.length, required this.weight});

  final double height;
  final double width;
  final double length;
  final double weight;

  /// Typical values when the user has not entered their own.
  static VehicleSize? defaultsFor(VehicleProfile v) => switch (v) {
    VehicleProfile.motorhome => const VehicleSize(height: 3.3, width: 2.35, length: 7.5, weight: 3.5),
    VehicleProfile.van => const VehicleSize(height: 2.6, width: 2.1, length: 6.0, weight: 3.5),
    _ => null,
  };

  VehicleSize copyWith({double? height, double? width, double? length, double? weight}) => VehicleSize(
    height: height ?? this.height,
    width: width ?? this.width,
    length: length ?? this.length,
    weight: weight ?? this.weight,
  );

  Map<String, dynamic> toJson() => {'height': height, 'width': width, 'length': length, 'weight': weight};

  static VehicleSize? fromJson(Object? j) {
    if (j is! Map) return null;
    double? d(Object? v) => v is num ? v.toDouble() : null;
    final h = d(j['height']), w = d(j['width']), l = d(j['length']), t = d(j['weight']);
    if (h == null || w == null || l == null || t == null) return null;
    return VehicleSize(height: h, width: w, length: l, weight: t);
  }

  @override
  bool operator ==(Object other) =>
      other is VehicleSize &&
      other.height == height &&
      other.width == width &&
      other.length == length &&
      other.weight == weight;

  @override
  int get hashCode => Object.hash(height, width, length, weight);
}

enum RouteStyle {
  fastest('Rapide'),
  calm('Calme'),

  /// Leisure drive: small roads, no motorway (bikers, Sunday drives).
  scenic('Balade');

  const RouteStyle(this.label);
  final String label;
}

enum VoiceVerbosity {
  off('Muet'),
  minimal('Essentiel'),
  normal('Normal');

  const VoiceVerbosity(this.label);
  final String label;
}

enum MapTheme {
  auto('Auto'),
  light('Clair'),
  dark('Sombre');

  const MapTheme(this.label);
  final String label;
}

/// Whether the map should be dark: forced, or in auto mode when the phone
/// is in dark mode or at night (20:00-07:00), to avoid dazzling the driver.
bool useDarkMap(MapTheme theme, {required bool systemDark, required DateTime now}) => switch (theme) {
  MapTheme.light => false,
  MapTheme.dark => true,
  MapTheme.auto => systemDark || now.hour >= 20 || now.hour < 7,
};

/// User routing preferences, persisted on device only.
class RoutePreferences {
  const RoutePreferences({
    this.vehicle = VehicleProfile.car,
    this.avoidTolls = false,
    this.avoidHighways = false,
    this.avoidFerries = false,
    this.stayOnMainRoads = true,
    this.voice = VoiceVerbosity.normal,
    this.mapTheme = MapTheme.auto,
    this.customSize,
    this.speedAlert = true,
    this.offerScenic = false,
    this.offlineRouteMap = false,
    this.trailer = false,
    this.wheelchair = false,
    this.roundPosition = true,
    this.evRangeKm = 300,
    this.officialEvents = true,
    this.learnHabits = true,
    this.dangerZones = true,
  });

  final VehicleProfile vehicle;
  final bool avoidTolls;
  final bool avoidHighways;
  final bool avoidFerries;

  /// Penalise residential / service streets (README: on by default).
  final bool stayOnMainRoads;
  final VoiceVerbosity voice;
  final MapTheme mapTheme;

  /// User-entered dimensions for motorhome / van; null = typical values.
  final VehicleSize? customSize;

  /// Spoken warning when driving over the speed limit.
  final bool speedAlert;

  /// Also propose a "Balade" route (always on for motorcycles).
  final bool offerScenic;

  /// Download the map along the route when starting (uses mobile data).
  final bool offlineRouteMap;

  /// Towing a trailer or caravan: slower top speed, fewer tight streets,
  /// and (motorhome / van) 5 m more length.
  final bool trailer;

  /// Walking: wheelchair-accessible paths only (no steps).
  final bool wheelchair;

  /// Round my position (~100 m) in searches sent to third-party servers.
  final bool roundPosition;

  /// Electric vehicle: real range on a full battery, in km.
  final int evRangeKm;

  /// Learn my habits on this phone (usual trips, avoided tolls).
  final bool learnHabits;

  /// Show and announce official road events (Bison Futé open data).
  final bool officialEvents;

  /// Announce official danger zones (fixed control points, French rules).
  final bool dangerZones;

  bool get wantsScenic => offerScenic || vehicle == VehicleProfile.motorcycle;

  /// Dimensions actually used for routing (null for car and motorcycle).
  VehicleSize? get size => switch (vehicle) {
    VehicleProfile.motorhome || VehicleProfile.van => _withTrailer(customSize ?? VehicleSize.defaultsFor(vehicle)!),
    _ => null,
  };

  VehicleSize _withTrailer(VehicleSize s) => trailer ? s.copyWith(length: s.length + 5) : s;

  /// Whether a trailer can be set for this vehicle.
  bool get trailerAllowed => vehicle.motorized && vehicle != VehicleProfile.motorcycle;

  RoutePreferences copyWith({
    VehicleProfile? vehicle,
    bool? avoidTolls,
    bool? avoidHighways,
    bool? avoidFerries,
    bool? stayOnMainRoads,
    VoiceVerbosity? voice,
    MapTheme? mapTheme,
    VehicleSize? customSize,
    bool clearCustomSize = false,
    bool? speedAlert,
    bool? offerScenic,
    bool? offlineRouteMap,
    bool? trailer,
    bool? wheelchair,
    bool? roundPosition,
    int? evRangeKm,
    bool? officialEvents,
    bool? learnHabits,
    bool? dangerZones,
  }) => RoutePreferences(
    vehicle: vehicle ?? this.vehicle,
    avoidTolls: avoidTolls ?? this.avoidTolls,
    avoidHighways: avoidHighways ?? this.avoidHighways,
    avoidFerries: avoidFerries ?? this.avoidFerries,
    stayOnMainRoads: stayOnMainRoads ?? this.stayOnMainRoads,
    voice: voice ?? this.voice,
    mapTheme: mapTheme ?? this.mapTheme,
    customSize: clearCustomSize ? null : (customSize ?? this.customSize),
    speedAlert: speedAlert ?? this.speedAlert,
    offerScenic: offerScenic ?? this.offerScenic,
    offlineRouteMap: offlineRouteMap ?? this.offlineRouteMap,
    trailer: trailer ?? this.trailer,
    wheelchair: wheelchair ?? this.wheelchair,
    roundPosition: roundPosition ?? this.roundPosition,
    evRangeKm: evRangeKm ?? this.evRangeKm,
    learnHabits: learnHabits ?? this.learnHabits,
    officialEvents: officialEvents ?? this.officialEvents,
    dangerZones: dangerZones ?? this.dangerZones,
  );

  Map<String, dynamic> toJson() => {
    'vehicle': vehicle.name,
    'avoidTolls': avoidTolls,
    'avoidHighways': avoidHighways,
    'avoidFerries': avoidFerries,
    'stayOnMainRoads': stayOnMainRoads,
    'voice': voice.name,
    'mapTheme': mapTheme.name,
    if (customSize != null) 'customSize': customSize!.toJson(),
    'speedAlert': speedAlert,
    'offerScenic': offerScenic,
    'offlineRouteMap': offlineRouteMap,
    'trailer': trailer,
    'wheelchair': wheelchair,
    'roundPosition': roundPosition,
    'evRangeKm': evRangeKm,
    'learnHabits': learnHabits,
    'officialEvents': officialEvents,
    'dangerZones': dangerZones,
  };

  factory RoutePreferences.fromJson(Map<String, dynamic> j) {
    T byName<T extends Enum>(List<T> values, Object? name, T fallback) =>
        values.firstWhere((v) => v.name == name, orElse: () => fallback);
    return RoutePreferences(
      vehicle: byName(VehicleProfile.values, j['vehicle'], VehicleProfile.car),
      avoidTolls: j['avoidTolls'] == true,
      avoidHighways: j['avoidHighways'] == true,
      avoidFerries: j['avoidFerries'] == true,
      stayOnMainRoads: j['stayOnMainRoads'] != false,
      voice: byName(VoiceVerbosity.values, j['voice'], VoiceVerbosity.normal),
      mapTheme: byName(MapTheme.values, j['mapTheme'], MapTheme.auto),
      customSize: VehicleSize.fromJson(j['customSize']),
      speedAlert: j['speedAlert'] != false,
      offerScenic: j['offerScenic'] == true,
      offlineRouteMap: j['offlineRouteMap'] == true,
      trailer: j['trailer'] == true,
      wheelchair: j['wheelchair'] == true,
      roundPosition: j['roundPosition'] != false,
      evRangeKm: (j['evRangeKm'] as num?)?.toInt().clamp(50, 1000) ?? 300,
      learnHabits: j['learnHabits'] != false,
      officialEvents: j['officialEvents'] != false,
      dangerZones: j['dangerZones'] != false,
    );
  }
}
