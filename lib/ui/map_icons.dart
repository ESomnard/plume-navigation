import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Map markers drawn in code (crisp at any density, no image files):
/// the navigation arrow, my position dot, the destination pin and stops.
/// Each is rendered at [ratio]× and registered with that pixel ratio, so
/// its size on the map is the logical size below.
class MapIcons {
  MapIcons._();

  static const ratio = 3.0;

  static const navArrow = 'plume-nav-arrow';
  static const navArrowNight = 'plume-nav-arrow-night';
  static const myDot = 'plume-my-dot';
  static const destPin = 'plume-dest-pin';
  static const stop = 'plume-stop';

  static const blue = Color(0xFF2F80ED);
  static const blueDeep = Color(0xFF1A56C7);
  static const coral = Color(0xFFFF6B57);

  /// All icons, by name.
  static Future<Map<String, Uint8List>> all() async => {
    navArrow: await _png(64, 64, (c, s) => _arrow(c, s, night: false)),
    navArrowNight: await _png(64, 64, (c, s) => _arrow(c, s, night: true)),
    myDot: await _png(40, 40, _dot),
    destPin: await _png(44, 56, _pin),
    stop: await _png(28, 28, _stop),
  };

  static Future<Uint8List> _png(double w, double h, void Function(Canvas, Size) paint) async {
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec)..scale(ratio);
    paint(canvas, Size(w, h));
    final img = await rec.endRecording().toImage((w * ratio).round(), (h * ratio).round());
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }

  static Paint _shadow(double blur, [double alpha = 0.28]) => Paint()
    ..color = Colors.black.withValues(alpha: alpha)
    ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur);

  /// Navigation arrow, pointing up (the map rotates it to my heading):
  /// a white disc with a soft shadow and a blue gradient arrowhead.
  static void _arrow(Canvas c, Size s, {required bool night}) {
    final center = Offset(s.width / 2, s.height / 2);
    const r = 22.0;
    c.drawCircle(center.translate(0, 2), r, _shadow(5));
    c.drawCircle(center, r, Paint()..color = night ? const Color(0xFF1C2533) : Colors.white);
    c.drawCircle(
      center,
      r - 0.75,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = (night ? Colors.white : blue).withValues(alpha: night ? 0.18 : 0.15),
    );
    final arrow = Path()
      ..moveTo(center.dx, center.dy - 14)
      ..lineTo(center.dx + 11, center.dy + 12)
      ..lineTo(center.dx, center.dy + 6)
      ..lineTo(center.dx - 11, center.dy + 12)
      ..close();
    final bounds = arrow.getBounds();
    c.drawPath(
      arrow,
      Paint()
        ..shader = ui.Gradient.linear(bounds.topCenter, bounds.bottomCenter, [
          const Color(0xFF4C9BFF),
          blueDeep,
        ])
        ..isAntiAlias = true,
    );
    // Light edge on the left half: a hint of volume.
    final shine = Path()
      ..moveTo(center.dx, center.dy - 14)
      ..lineTo(center.dx, center.dy + 6)
      ..lineTo(center.dx - 11, center.dy + 12)
      ..close();
    c.drawPath(shine, Paint()..color = Colors.white.withValues(alpha: 0.16));
  }

  /// My position when not navigating: blue dot, white ring, soft shadow.
  static void _dot(Canvas c, Size s) {
    final center = Offset(s.width / 2, s.height / 2);
    c.drawCircle(center.translate(0, 1.5), 11, _shadow(3.5));
    c.drawCircle(center, 11, Paint()..color = Colors.white);
    c.drawCircle(
      center,
      7.5,
      Paint()
        ..shader = ui.Gradient.radial(center.translate(-2, -2), 9, [const Color(0xFF5AA5FF), blueDeep]),
    );
  }

  /// Destination: coral teardrop pin with a white core, tip at the bottom.
  static void _pin(Canvas c, Size s) {
    final cx = s.width / 2;
    const r = 16.0, top = 4.0;
    final head = Offset(cx, top + r);
    final tip = Offset(cx, s.height - 3);
    Path pin() {
      final a = math.asin(r / (tip.dy - head.dy));
      final p = Path()..moveTo(tip.dx, tip.dy);
      final left = Offset(head.dx - r * math.cos(a), head.dy + r * math.sin(a));
      p.lineTo(left.dx, left.dy);
      p.arcTo(Rect.fromCircle(center: head, radius: r), math.pi - a, math.pi + 2 * a, false);
      return p..close();
    }

    c.drawPath(pin().shift(const Offset(0, 2)), _shadow(4));
    final shape = pin();
    c.drawPath(
      shape,
      Paint()..shader = ui.Gradient.linear(Offset(cx, top), tip, [const Color(0xFFFF8A73), const Color(0xFFE5482F)]),
    );
    c.drawCircle(head, 6.5, Paint()..color = Colors.white);
  }

  /// Intermediate stop: white disc with a blue ring.
  static void _stop(Canvas c, Size s) {
    final center = Offset(s.width / 2, s.height / 2);
    c.drawCircle(center.translate(0, 1), 9, _shadow(2.5));
    c.drawCircle(center, 9, Paint()..color = Colors.white);
    c.drawCircle(
      center,
      7,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5
        ..color = blue,
    );
  }
}
