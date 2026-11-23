import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plume_gps/core/geo.dart';
import 'package:plume_gps/models/place.dart';
import 'package:plume_gps/state/app_controller.dart';
import 'package:plume_gps/models/preferences.dart';
import 'package:plume_gps/navigation/habits.dart';
import 'package:plume_gps/state/convoy_controller.dart';
import 'package:plume_gps/ui/charge_screen.dart';
import 'package:plume_gps/ui/convoy_screen.dart';
import 'package:plume_gps/ui/error_log_screen.dart';
import 'package:plume_gps/ui/panels.dart';
import 'package:plume_gps/ui/search_screen.dart';
import 'package:plume_gps/ui/settings_screen.dart';
import 'package:plume_gps/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

/// Renders each screen on a small phone (360x690 dp) in light and dark
/// themes; any layout overflow fails the test.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> pump(WidgetTester t, Widget child, {Brightness b = Brightness.light}) async {
    t.view.physicalSize = const Size(1080, 2070);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: plumeTheme(b), home: child));
    await t.pump();
  }

  AppController appWithData() {
    final app = AppController();
    app.shortcuts[Shortcut.home] = const Place(name: '12 rue des Lilas', subtitle: 'Paris', location: GeoPoint(48.85, 2.35));
    app.recents = [
      const Place(name: 'Gare de Lyon', subtitle: 'Place Louis Armand 75012 Paris', location: GeoPoint(48.844, 2.374)),
    ];
    return app;
  }

  for (final b in Brightness.values) {
    testWidgets('settings screen ($b)', (t) async {
      await pump(t, SettingsScreen(app: appWithData()), b: b);
      expect(find.text('Mon véhicule'), findsOneWidget);
    });

    testWidgets('search screen with shortcuts and recents ($b)', (t) async {
      await pump(t, SearchScreen(app: appWithData()), b: b);
      expect(find.text('Maison'), findsOneWidget);
      expect(find.text('Gare de Lyon'), findsOneWidget);
    });

    testWidgets('route preview and navigation panels ($b)', (t) async {
      final app = appWithData()
        ..destination = const Place(name: 'Château de Versailles', subtitle: 'Place d\'Armes, Versailles', location: GeoPoint(48.80, 2.12))
        ..stops = const [
          Place(name: 'Station essence', location: GeoPoint(48.83, 2.25)),
          Place(name: 'Chez Camille', location: GeoPoint(48.82, 2.2)),
        ]
        ..routes = [lShapedRoute()..label = 'Rapide', lShapedRoute()..label = 'Calme', lShapedRoute()..label = 'Alternative'];
      await pump(
        t,
        // Same layering as MapScreen: banner on top, sheet at the bottom.
        Scaffold(
          body: Stack(
            children: [
              SafeArea(child: ManeuverBanner(app: app)),
              const Positioned(left: 16, top: 200, child: SpeedLimitSign(limitKph: 110, speedKph: 121)),
              Positioned(left: 0, right: 0, bottom: 0, child: RoutePreviewPanel(app: app)),
            ],
          ),
        ),
        b: b,
      );
      expect(find.text('C\'est parti'), findsOneWidget);
      expect(find.text('110'), findsOneWidget);
    });
  }

  for (final v in [VehicleProfile.electric, VehicleProfile.pedestrian, VehicleProfile.van]) {
    testWidgets('settings for ${v.label}', (t) async {
      final app = appWithData()..prefs = RoutePreferences(vehicle: v, trailer: v == VehicleProfile.van);
      await pump(t, SettingsScreen(app: app));
      if (v == VehicleProfile.electric) expect(find.textContaining('Autonomie réelle'), findsOneWidget);
      if (v == VehicleProfile.pedestrian) expect(find.text('Fauteuil roulant'), findsOneWidget);
      if (v == VehicleProfile.van) expect(find.text('Remorque ou caravane'), findsOneWidget);
    });
  }

  testWidgets('preview hints: departure advice, EV charging, wishes', (t) async {
    final now = DateTime.now();
    final app = appWithData()
      ..prefs = const RoutePreferences(vehicle: VehicleProfile.electric, evRangeKm: 100)
      ..mode = AppMode.preview
      ..destination = const Place(name: 'Lyon', location: GeoPoint(45.76, 4.83))
      ..tripWishes = (fuel: false, charge: false, pause: true, style: null)
      ..routes = [lShapedRoute()..label = 'Rapide'];
    for (final (m, d) in [(-40, 45), (-38, 46), (0, 30), (2, 31)]) {
      // Two slow departures 40 min ago (same slot as now ± 1), two fast ones now.
      final start = DateTime(2026, 11, 16, now.hour, now.minute).add(Duration(minutes: m));
      if (start.day != 16) continue;
      app.habits.addTrip(TripRecord(dest: const GeoPoint(45.76, 4.83), destName: 'Lyon', start: start, durationS: d * 60));
    }
    await pump(t, Scaffold(body: Align(alignment: Alignment.bottomCenter, child: RoutePreviewPanel(app: app))));
    expect(find.text('Ajouter une pause'), findsOneWidget);
  });

  testWidgets('convoy screen with an invite received', (t) async {
    final convoy = ConvoyController(appWithData())..pendingJoinCode = 'ABC234';
    await pump(t, ConvoyScreen(convoy: convoy));
    expect(find.text('Invitation reçue'), findsOneWidget);
    expect(find.text('ABC-234'), findsWidgets); // pre-filled field (+ hint)
  });

  testWidgets('charge screen without position, error log screen', (t) async {
    await pump(t, ChargeScreen(app: appWithData()));
    expect(find.textContaining('Position inconnue'), findsOneWidget);
    await pump(t, const ErrorLogScreen());
    expect(find.textContaining('Aucune erreur'), findsOneWidget);
  });
}
