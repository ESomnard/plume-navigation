import 'package:flutter/material.dart';

import '../models/road_report.dart';

/// Icon and color of each report kind (UI only; the model stays pure Dart).
extension ReportKindStyle on ReportKind {
  IconData get icon => switch (this) {
    ReportKind.accident => Icons.car_crash_rounded,
    ReportKind.traffic => Icons.traffic_rounded,
    ReportKind.roadworks => Icons.construction_rounded,
    ReportKind.hazard => Icons.warning_rounded,
    ReportKind.stoppedVehicle => Icons.minor_crash_rounded,
    ReportKind.closure => Icons.do_not_disturb_on_rounded,
  };

  Color get color => switch (this) {
    ReportKind.accident => const Color(0xFFE5484D),
    ReportKind.traffic => const Color(0xFFF2994A),
    ReportKind.roadworks => const Color(0xFFE0B020),
    ReportKind.hazard => const Color(0xFFFF6B57),
    ReportKind.stoppedVehicle => const Color(0xFF9B51E0),
    ReportKind.closure => const Color(0xFF0E2A47),
  };

  String get hex => '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
}
