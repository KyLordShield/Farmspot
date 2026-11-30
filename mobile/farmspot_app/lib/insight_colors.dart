import 'package:flutter/material.dart';

import 'theme.dart';

abstract final class InsightColors {
  static const deep = AppColors.darkGreen;
  static const green = AppColors.primaryGreen;
  static const comparison = AppColors.mutedGreen;
  static const tint = Color(0xFFEAF1E9);
  static const canvas = Color(0xFFF5F6F3);
  static const surface = Colors.white;
  static const line = Color(0xFFE2E7E1);
  static const ink = Color(0xFF202722);
  static const muted = Color(0xFF525F55);

  /// Farmer insights accent palette.
  /// https://colorhunt.co/palette/396000dab716ff671afa3518
  static const olive = Color(0xFF396000);
  static const gold = Color(0xFFDAB716);
  static const orange = Color(0xFFFF671A);
  static const red = Color(0xFFFA3518);

  /// https://coolors.co/palette/a8d5e2-f9a620-ffd449-548c2f-104911
  static const chartPalette = [
    Color(0xFFA8D5E2),
    Color(0xFFF9A620),
    Color(0xFFFFD449),
    Color(0xFF548C2F),
    Color(0xFF104911),
  ];
}
