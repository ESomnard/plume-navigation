/// Spoken speeding warning, designed not to nag: it needs a few seconds
/// over the limit (plus a tolerance), speaks once, and re-arms only after
/// slowing down or when the limit changes.
class SpeedAlert {
  static const overForS = 4;
  static const belowToRearmS = 8;

  int _overS = 0;
  int _belowS = 0;
  int? _lastLimit;
  bool _armed = true;

  /// Tolerance like most drivers expect: +5 km/h in town, +7 above.
  static int toleranceKph(int limit) => limit <= 50 ? 5 : 7;

  /// Call about once per second. Returns the text to say, or null.
  String? update({required int? limitKph, required double speedKph}) {
    if (limitKph == null) {
      _overS = 0;
      return null;
    }
    if (limitKph != _lastLimit) {
      _lastLimit = limitKph;
      _armed = true;
      _overS = 0;
    }
    if (speedKph > limitKph + toleranceKph(limitKph)) {
      _belowS = 0;
      _overS++;
      if (_armed && _overS >= overForS) {
        _armed = false;
        return 'Attention, vitesse limitée à $limitKph.';
      }
    } else {
      _overS = 0;
      if (speedKph <= limitKph && ++_belowS >= belowToRearmS) _armed = true;
    }
    return null;
  }
}
