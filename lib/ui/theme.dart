import 'package:flutter/material.dart';

/// Plume brand palette: light and airy (sky, feather white), a deep ink for
/// contrast while driving, coral for destinations and mint for arrivals.
class PlumeColors {
  PlumeColors._();

  static const blue = Color(0xFF2F80ED); // primary, matches the app icon
  static const blueDeep = Color(0xFF0B4F9C);
  static const ink = Color(0xFF0E2A47); // navigation banner, titles
  static const sky = Color(0xFFEAF2FE); // light tinted surfaces
  static const mist = Color(0xFFF6F8FB); // page background
  static const coral = Color(0xFFFF6B57); // destination, stop
  static const mint = Color(0xFF16A37F); // ETA, arrival, calm route
  static const slate = Color(0xFF64748B); // secondary text
  static const routeAlt = Color(0xFFA9B6C8);

  /// Accent per route label, so each option is recognisable at a glance.
  static Color forRouteLabel(String label) => switch (label) {
    'Calme' || 'Rapide et calme' => mint,
    'Alternative' => slate,
    'Balade' => Color(0xFF9B51E0),
    'Préféré' => Color(0xFFE0A100),
    'Sans bouchon' => Color(0xFF27AE9E),
    _ => blue,
  };

  /// One distinct color per route of the comparison (map line, card,
  /// label). No orange or red: those mean traffic.
  static const routePalette = [
    blue,
    Color(0xFF9B51E0),
    Color(0xFF16A085),
    Color(0xFFD4A017),
    Color(0xFFD6489B),
    Color(0xFF6D4C41),
  ];
  static Color forRouteIndex(int i) => routePalette[i % routePalette.length];

  /// Darker edge drawn under a route line.
  static Color casingOf(Color c) => Color.lerp(c, const Color(0xFF000000), 0.4)!;

  static String hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
}

ThemeData plumeTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(seedColor: PlumeColors.blue, brightness: brightness).copyWith(
    primary: dark ? const Color(0xFF7DB2FF) : PlumeColors.blue,
    onPrimary: dark ? const Color(0xFF002F66) : Colors.white,
    secondary: PlumeColors.mint,
    tertiary: PlumeColors.coral,
    error: const Color(0xFFE5484D),
    surface: dark ? const Color(0xFF131A24) : Colors.white,
    surfaceContainerLowest: dark ? const Color(0xFF0C121A) : PlumeColors.mist,
    surfaceContainerHighest: dark ? const Color(0xFF233042) : PlumeColors.sky,
    onSurfaceVariant: dark ? const Color(0xFFA7B4C6) : PlumeColors.slate,
  );
  final radius = BorderRadius.circular(18);
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surfaceContainerLowest,
    textTheme: Typography.material2021(platform: TargetPlatform.android).black
        .apply(bodyColor: dark ? Colors.white : PlumeColors.ink, displayColor: dark ? Colors.white : PlumeColors.ink)
        .copyWith(
          titleLarge: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: -0.3),
          titleMedium: const TextStyle(fontWeight: FontWeight.w700),
        ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w800,
        color: dark ? Colors.white : PlumeColors.ink,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 56),
        shape: RoundedRectangleBorder(borderRadius: radius),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 56),
        shape: RoundedRectangleBorder(borderRadius: radius),
        side: BorderSide(color: scheme.outlineVariant),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      side: BorderSide.none,
      backgroundColor: scheme.surface,
      labelStyle: const TextStyle(fontWeight: FontWeight.w600),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surface,
      shape: RoundedRectangleBorder(borderRadius: radius),
      margin: EdgeInsets.zero,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : null),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? scheme.primary : null),
    ),
    listTileTheme: const ListTileThemeData(contentPadding: EdgeInsets.symmetric(horizontal: 16)),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}

/// Soft, diffuse shadow used by floating cards over the map.
const plumeShadow = [
  BoxShadow(color: Color(0x1A0E2A47), blurRadius: 24, offset: Offset(0, 8)),
  BoxShadow(color: Color(0x0D0E2A47), blurRadius: 4, offset: Offset(0, 1)),
];

/// Small brand mark: a feather in a blue rounded square.
class PlumeMark extends StatelessWidget {
  const PlumeMark({super.key, this.size = 36});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [Color(0xFF4C95F5), PlumeColors.blueDeep],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: BorderRadius.circular(size * 0.32),
    ),
    child: CustomPaint(painter: _FeatherPainter()),
  );
}

/// Same feather as the Android launcher icon (108-unit canvas, cropped).
class _FeatherPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    // Artwork spans roughly x 30..78 and y 26..82 of the 108 canvas.
    final k = size.width / 62;
    canvas.translate(-23 * k, -23 * k);
    canvas.scale(k);
    final vane = Path()
      ..moveTo(74, 28)
      ..cubicTo(58, 30, 42, 42, 36, 60)
      ..cubicTo(34, 66, 34, 72, 35, 76)
      ..cubicTo(40, 74, 46, 72, 52, 66)
      ..cubicTo(62, 56, 70, 44, 74, 28)
      ..close();
    canvas.drawPath(vane, Paint()..color = Colors.white);
    final quill = Paint()
      ..color = PlumeColors.blueDeep
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.5;
    canvas.drawLine(const Offset(70, 33), const Offset(33, 80), quill);
    quill.strokeWidth = 1.6;
    canvas.drawLine(const Offset(60, 46), const Offset(52, 44), quill);
    canvas.drawLine(const Offset(54, 54), const Offset(46, 53), quill);
    canvas.drawLine(const Offset(48, 61), const Offset(41, 61), quill);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
