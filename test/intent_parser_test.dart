import 'package:flutter_test/flutter_test.dart';
import 'package:plume_gps/models/preferences.dart';
import 'package:plume_gps/navigation/intent_parser.dart';

void main() {
  test('plain search stays a search', () {
    final i = IntentParser.parse('10 rue de Rivoli');
    expect(i.destination, '10 rue de Rivoli');
    expect(i.hasOptions, isFalse);
  });

  test('destination with options after it', () {
    final i = IntentParser.parse('Lyon sans péage avec une pause déjeuner');
    expect(i.destination, 'Lyon');
    expect(i.avoidTolls, isTrue);
    expect(i.wantsBreak, isTrue);
  });

  test('options first, then "vers"', () {
    final i = IntentParser.parse("Itinéraire calme en évitant l'autoroute vers Gare de Lyon, Paris");
    expect(i.destination, 'Gare de Lyon, Paris');
    expect(i.style, RouteStyle.calm);
    expect(i.avoidHighways, isTrue);
  });

  test('vehicle and fuel', () {
    final i = IntentParser.parse('aller à Fontainebleau à moto par les petites routes et faire le plein');
    expect(i.destination, 'Fontainebleau');
    expect(i.vehicle, VehicleProfile.motorcycle);
    expect(i.style, RouteStyle.scenic);
    expect(i.wantsFuel, isTrue);
  });

  test('settings only', () {
    final i = IntentParser.parse('sans péage');
    expect(i.destination, isNull);
    expect(i.avoidTolls, isTrue);
    expect(i.apply(const RoutePreferences()).avoidTolls, isTrue);
  });

  test('"Marché" in a place name does not switch to walking', () {
    final i = IntentParser.parse('Place du Marché sans péage');
    expect(i.vehicle, isNull);
    expect(i.destination, 'Place du Marché');
    expect(IntentParser.parse('vers Lyon à pied').vehicle, VehicleProfile.pedestrian);
    expect(IntentParser.parse('en marchant vers la gare').vehicle, VehicleProfile.pedestrian);
  });

  test('place names containing a keyword are not cut when no option', () {
    // "Aire" alone is a break request, but "rue de la Paix" is not.
    expect(IntentParser.parse('rue de la Paix').destination, 'rue de la Paix');
  });
}
