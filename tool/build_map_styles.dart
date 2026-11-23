// Builds Plume's own map styles (day and night) from the OpenFreeMap
// "liberty" style: same data, layers, icons and fonts, with a calmer,
// modern palette, French labels and soft 3D buildings.
//
//   dart run tool/build_map_styles.dart
//
// Writes assets/map/plume_day.json and assets/map/plume_night.json.
import 'dart:convert';
import 'dart:io';

const source = 'https://tiles.openfreemap.org/styles/liberty';

/// Colors of one theme. Roads: fill / casing per class.
class Palette {
  const Palette({
    required this.land,
    required this.residential,
    required this.park,
    required this.wood,
    required this.grass,
    required this.ice,
    required this.sport,
    required this.hospital,
    required this.school,
    required this.sand,
    required this.water,
    required this.waterLabel,
    required this.aeroway,
    required this.runway,
    required this.building,
    required this.buildingOutline,
    required this.building3d,
    required this.minor,
    required this.minorCasing,
    required this.secondary,
    required this.secondaryCasing,
    required this.primary,
    required this.primaryCasing,
    required this.motorway,
    required this.motorwayCasing,
    required this.tunnel,
    required this.path,
    required this.rail,
    required this.boundary,
    required this.text,
    required this.textStrong,
    required this.textSoft,
    required this.halo,
    required this.iconOpacity,
    required this.patternOpacity,
  });

  final String land, residential, park, wood, grass, ice, sport, hospital, school, sand;
  final String water, waterLabel, aeroway, runway, building, buildingOutline, building3d;
  final String minor, minorCasing, secondary, secondaryCasing, primary, primaryCasing;
  final String motorway, motorwayCasing, tunnel, path, rail, boundary;
  final String text, textStrong, textSoft, halo;
  final double iconOpacity;

  /// Hatched areas (pedestrian squares, wetlands): discreet.
  final double patternOpacity;
}

const day = Palette(
  land: '#F5F3EF',
  residential: '#EFECE6',
  park: '#D5EACB',
  wood: '#CBE3BE',
  grass: '#DBECCF',
  ice: '#F4F8FB',
  sport: '#D3EAC8',
  hospital: '#F7E4E4',
  school: '#F3EEDF',
  sand: '#F2EAD3',
  water: '#A6D2F1',
  waterLabel: '#3F7DB3',
  aeroway: '#E9E8EF',
  runway: '#FFFFFF',
  building: '#E7E2DA',
  buildingOutline: '#DCD5CB',
  building3d: '#ECE8E2',
  minor: '#FFFFFF',
  minorCasing: '#E2DDD4',
  secondary: '#FFFFFF',
  secondaryCasing: '#D8D1C5',
  primary: '#FFF3CF',
  primaryCasing: '#E5C886',
  motorway: '#FFD98E',
  motorwayCasing: '#DDA548',
  tunnel: '#F1EEE9',
  path: '#C8C0B3',
  rail: '#CEC8BF',
  boundary: '#B6AACB',
  text: '#4B5563',
  textStrong: '#1F2937',
  textSoft: '#6B7280',
  halo: '#FFFFFF',
  iconOpacity: 0.9,
  patternOpacity: 0.35,
);

const night = Palette(
  land: '#131A24',
  residential: '#161F2B',
  park: '#17271F',
  wood: '#172720',
  grass: '#192A22',
  ice: '#1D2631',
  sport: '#182A21',
  hospital: '#271C24',
  school: '#211F2C',
  sand: '#24241E',
  water: '#0C2136',
  waterLabel: '#5C8CBA',
  aeroway: '#1B2330',
  runway: '#2A3445',
  building: '#1B2330',
  buildingOutline: '#212A38',
  building3d: '#202938',
  minor: '#283243',
  minorCasing: '#0F151D',
  secondary: '#313D52',
  secondaryCasing: '#0F151D',
  primary: '#3B4862',
  primaryCasing: '#0F151D',
  motorway: '#4E5F80',
  motorwayCasing: '#0F151D',
  tunnel: '#1E2735',
  path: '#3A4352',
  rail: '#2D3644',
  boundary: '#4A5468',
  text: '#AEB8C7',
  textStrong: '#E2E8F0',
  textSoft: '#8792A3',
  halo: '#131A24',
  iconOpacity: 0.75,
  patternOpacity: 0.06,
);

/// French name first, then the local one.
const frName = [
  'coalesce',
  ['get', 'name:fr'],
  ['get', 'name'],
];

Map<String, dynamic> build(Map<String, dynamic> base, Palette c, String name) {
  final s = jsonDecode(jsonEncode(base)) as Map<String, dynamic>;
  s['name'] = name;
  final layers = (s['layers'] as List).cast<Map<String, dynamic>>();
  final out = <Map<String, dynamic>>[];
  for (final l in layers) {
    final id = l['id'] as String;
    final type = l['type'] as String;
    final paint = (l['paint'] as Map<String, dynamic>?) ?? <String, dynamic>{};
    final layout = (l['layout'] as Map<String, dynamic>?) ?? <String, dynamic>{};
    void fill(String color, [double? opacity]) {
      paint['fill-color'] = color;
      if (opacity != null) paint['fill-opacity'] = opacity;
      paint.remove('fill-outline-color');
    }

    // Shaded relief: only a hint at country scale.
    if (id == 'natural_earth') paint['raster-opacity'] = 0.25;
    if (id == 'background') paint['background-color'] = c.land;
    if (id == 'park') fill(c.park, 0.9);
    if (id == 'park_outline') paint['line-color'] = c.park;
    if (id == 'landuse_residential') fill(c.residential);
    if (id == 'landcover_wood') fill(c.wood, 0.7);
    if (id == 'landcover_grass') fill(c.grass, 0.6);
    if (id == 'landcover_ice') fill(c.ice, 0.8);
    if (id == 'landcover_wetland' || id == 'road_area_pattern') paint['fill-opacity'] = c.patternOpacity;
    if (id == 'landuse_pitch' || id == 'landuse_track') fill(c.sport);
    if (id == 'landuse_cemetery') fill(c.grass);
    if (id == 'landuse_hospital') fill(c.hospital);
    if (id == 'landuse_school') fill(c.school);
    if (id == 'landcover_sand') fill(c.sand);
    if (id == 'water') fill(c.water);
    if (id.startsWith('waterway') && type == 'line') paint['line-color'] = c.water;
    if (id == 'aeroway_fill') fill(c.aeroway, 0.8);
    if (id == 'aeroway_runway' || id == 'aeroway_taxiway') paint['line-color'] = c.runway;
    if (id == 'building') {
      paint['fill-color'] = c.building;
      paint['fill-outline-color'] = c.buildingOutline;
    }
    if (id == 'building-3d') {
      paint['fill-extrusion-color'] = c.building3d;
      paint['fill-extrusion-opacity'] = 0.7;
    }
    if (id.startsWith('boundary') && type == 'line') paint['line-color'] = c.boundary;

    // Roads and rails.
    if (type == 'line' && l['source-layer'] == 'transportation') {
      final casing = id.endsWith('_casing');
      final tunnel = id.startsWith('tunnel_');
      String? color;
      if (id.contains('rail')) {
        color = c.rail;
      } else if (id.contains('path_pedestrian')) {
        color = casing ? c.minorCasing : c.path;
      } else if (id.contains('motorway')) {
        color = casing ? c.motorwayCasing : c.motorway;
      } else if (id.contains('trunk_primary')) {
        color = casing ? c.primaryCasing : c.primary;
      } else if (id.contains('secondary_tertiary')) {
        color = casing ? c.secondaryCasing : c.secondary;
      } else {
        color = casing ? c.minorCasing : c.minor; // minor, street, link, service
      }
      if (tunnel && !casing && !id.contains('rail')) color = c.tunnel;
      paint['line-color'] = color;
      if (tunnel) paint['line-opacity'] = 0.7;
    }

    // Labels: French names, one font family, soft colors.
    if (type == 'symbol') {
      if (layout['text-field'] != null && !id.startsWith('highway-shield') && !id.startsWith('road_shield')) {
        layout['text-field'] = frName;
      }
      final strong = id == 'label_city' || id == 'label_city_capital' || id.startsWith('label_country');
      final soft = id.startsWith('poi') || id == 'label_other' || id == 'label_state' || id == 'airport';
      final water = id.startsWith('water');
      if (paint.containsKey('text-color') || layout['text-field'] != null) {
        paint['text-color'] = water ? c.waterLabel : (strong ? c.textStrong : (soft ? c.textSoft : c.text));
        paint['text-halo-color'] = c.halo;
        paint['text-halo-width'] = 1.6;
        paint['text-halo-blur'] = 0.4;
      }
      if (id.startsWith('poi')) {
        paint['icon-opacity'] = c.iconOpacity;
        // Italic reads old-fashioned: regular weight.
        layout['text-font'] = ['Noto Sans Regular'];
      }
      if (strong) layout['text-font'] = ['Noto Sans Bold'];
    }

    if (paint.isNotEmpty) l['paint'] = paint;
    if (layout.isNotEmpty) l['layout'] = layout;
    out.add(l);
  }
  s['layers'] = out;
  return s;
}

Future<void> main() async {
  final client = HttpClient();
  final req = await client.getUrl(Uri.parse(source));
  final res = await req.close();
  if (res.statusCode != 200) {
    stderr.writeln('HTTP ${res.statusCode} for $source');
    exit(1);
  }
  final base = jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
  client.close();
  Directory('assets/map').createSync(recursive: true);
  for (final (file, palette, name) in [
    ('assets/map/plume_day.json', day, 'Plume Jour'),
    ('assets/map/plume_night.json', night, 'Plume Nuit'),
  ]) {
    File(file).writeAsStringSync(jsonEncode(build(base, palette, name)));
    stdout.writeln('wrote $file');
  }
}
