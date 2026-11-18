import 'package:flutter/material.dart';

/// Wizard brand colors. Everything else in the UI derives from the color
/// scheme built from these, so changing the look is a change in this file.
class Brand {
  static const Color seed = Color(0xFF0F766E); // deep teal
  static const Color accent = Color(0xFFF59E0B); // amber

  /// Fixed series color for charts (same in light and dark).
  static const Color chart = Color(0xFF14B8A6);

  static ColorScheme scheme(Brightness b) {
    final base = ColorScheme.fromSeed(seedColor: seed, brightness: b);
    final dark = b == Brightness.dark;
    return base.copyWith(
      secondary: dark ? const Color(0xFFFBBF24) : accent,
      onSecondary: const Color(0xFF1F1300),
      secondaryContainer: dark ? const Color(0xFF4A3300) : const Color(0xFFFFEFC7),
      onSecondaryContainer: dark ? const Color(0xFFFFE2A3) : const Color(0xFF3D2A00),
    );
  }
}
