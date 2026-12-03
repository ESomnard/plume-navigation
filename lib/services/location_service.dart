import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../core/geo.dart';

/// A position fix, decoupled from the geolocator plugin so the simulator
/// and tests can produce the same type.
class Fix {
  const Fix({required this.point, this.accuracyM = 10, this.speedMps = 0, this.headingDeg, required this.time});

  final GeoPoint point;
  final double accuracyM;
  final double speedMps;
  final double? headingDeg;
  final DateTime time;
}

enum LocationAccess { granted, denied, deniedForever, serviceDisabled }

/// Location is only read while the app is in use / navigating. No
/// background collection (README: "no collection outside navigation").
class LocationService {
  Future<LocationAccess> ensurePermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) return LocationAccess.serviceDisabled;
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    return switch (perm) {
      LocationPermission.always || LocationPermission.whileInUse => LocationAccess.granted,
      LocationPermission.deniedForever => LocationAccess.deniedForever,
      _ => LocationAccess.denied,
    };
  }

  /// Permission still granted (no prompt).
  Future<bool> hasPermission() async {
    try {
      final p = await Geolocator.checkPermission();
      return p == LocationPermission.always || p == LocationPermission.whileInUse;
    } catch (_) {
      return true;
    }
  }

  Future<Fix?> current() async {
    try {
      final last = await Geolocator.getLastKnownPosition();
      if (last != null && DateTime.now().difference(last.timestamp).inMinutes < 2) return _toFix(last);
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 15)),
      );
      return _toFix(p);
    } catch (e) {
      debugPrint('location error: $e');
      return null;
    }
  }

  Stream<Fix> watch({bool navigation = false}) {
    final LocationSettings settings;
    if (defaultTargetPlatform == TargetPlatform.android) {
      settings = AndroidSettings(
        accuracy: navigation ? LocationAccuracy.bestForNavigation : LocationAccuracy.high,
        distanceFilter: 0,
        intervalDuration: const Duration(seconds: 1),
        foregroundNotificationConfig: navigation
            ? const ForegroundNotificationConfig(
                notificationTitle: 'Plume GPS',
                notificationText: 'Navigation en cours — la position est utilisée pour le guidage.',
                enableWakeLock: true,
                setOngoing: true,
              )
            : null,
      );
    } else if (defaultTargetPlatform == TargetPlatform.iOS) {
      settings = AppleSettings(
        accuracy: navigation ? LocationAccuracy.bestForNavigation : LocationAccuracy.high,
        activityType: ActivityType.automotiveNavigation,
        distanceFilter: 0,
        pauseLocationUpdatesAutomatically: false,
        showBackgroundLocationIndicator: navigation,
      );
    } else {
      settings = const LocationSettings(accuracy: LocationAccuracy.high);
    }
    return Geolocator.getPositionStream(locationSettings: settings).map(_toFix);
  }

  static Fix _toFix(Position p) => Fix(
    point: GeoPoint(p.latitude, p.longitude),
    accuracyM: p.accuracy,
    speedMps: p.speed < 0 ? 0 : p.speed,
    headingDeg: p.heading >= 0 && p.speed > 1 ? p.heading : null,
    time: p.timestamp,
  );
}
