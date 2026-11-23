import 'dart:async';

import '../core/geo.dart';
import '../services/location_service.dart';

/// Replays a route as a stream of fixes. Used for development on an
/// emulator and for demoing without driving.
class RouteSimulator {
  RouteSimulator(this.shape, {this.speedMps = 14, this.tick = const Duration(seconds: 1)})
    : _cum = cumulativeDistances(shape);

  final List<GeoPoint> shape;
  final double speedMps;
  final Duration tick;
  final List<double> _cum;

  Stream<Fix> run() async* {
    if (shape.length < 2) return;
    var along = 0.0;
    var i = 0;
    while (along <= _cum.last) {
      while (i < _cum.length - 2 && _cum[i + 1] < along) {
        i++;
      }
      final segLen = _cum[i + 1] - _cum[i];
      final t = segLen <= 0 ? 0.0 : ((along - _cum[i]) / segLen).clamp(0.0, 1.0);
      yield Fix(
        point: lerp(shape[i], shape[i + 1], t),
        accuracyM: 5,
        speedMps: speedMps,
        headingDeg: bearingDeg(shape[i], shape[i + 1]),
        time: DateTime.now(),
      );
      if (along == _cum.last) break;
      along = (along + speedMps * tick.inMilliseconds / 1000).clamp(0, _cum.last);
      await Future<void>.delayed(tick);
    }
  }
}
