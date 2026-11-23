import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';

import 'services/deep_links.dart';
import 'services/error_log.dart';

import 'state/app_controller.dart';
import 'state/community_controller.dart';
import 'state/convoy_controller.dart';
import 'ui/map_screen.dart';
import 'ui/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Crashes are kept on the phone (Réglages > Erreurs), never sent.
  final errors = ErrorLog.instance;
  unawaited(errors.load());
  final previous = FlutterError.onError;
  FlutterError.onError = (d) {
    errors.record(d.exception, d.stack);
    previous?.call(d);
  };
  PlatformDispatcher.instance.onError = (e, s) {
    errors.record(e, s);
    return true;
  };
  final app = AppController();
  final convoy = ConvoyController(app);
  final community = CommunityController(app, convoy);
  runApp(PlumeApp(app: app, convoy: convoy, community: community));
  app.init();
  convoy.init();
  community.start();
  // Convoy invites opened from a link (plumegps://join?code=…).
  DeepLinks.listen((uri) async {
    if (await convoy.handleLink(uri)) return;
    final place = DeepLinks.placeFromLink(uri);
    if (place != null) {
      await app.openSharedPlace(place);
      return;
    }
    final address = DeepLinks.addressFromLink(uri);
    if (address != null) app.openSharedAddress(address);
  });
}

class PlumeApp extends StatelessWidget {
  const PlumeApp({super.key, required this.app, required this.convoy, required this.community});

  final AppController app;
  final ConvoyController convoy;
  final CommunityController community;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Plume GPS',
      debugShowCheckedModeBanner: false,
      theme: plumeTheme(Brightness.light),
      darkTheme: plumeTheme(Brightness.dark),
      home: MapScreen(app: app, convoy: convoy, community: community),
    );
  }
}
