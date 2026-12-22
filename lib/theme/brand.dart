import 'package:flutter/material.dart';

import 'company_themes.dart';

/// Wizard brand: plum ink and a saffron spark on a cool lilac ground. Green and
/// red are reserved for status. Changing the look is a change in this file.
class Brand {
  static const String fontUi = 'InstrumentSans';
  static const String fontDisplay = 'BricolageGrotesque';
  static const String fontArabic = 'IBMPlexSansArabic';
  /// Only the Saudi Riyal sign (U+20C1); always last in the fallback list.
  static const String fontRiyal = 'SaudiRiyal';

  static const Color saffron = Color(0xFFF4A62A);
  static const Color onSaffron = Color(0xFF2A1646);

  /// Fixed series color for charts that do not read the theme.
  static const Color chart = Color(0xFF7B55B5);

  /// The Wizard look, or with [company] that company's chosen theme.
  static ColorScheme scheme(Brightness b, [CompanyTheme? company]) {
    final dark = b == Brightness.dark;
    final c = company?.colors(b) ?? (dark ? WizardColors.dark : WizardColors.light);
    final main = company?.primaryFor(b);
    final base = ColorScheme.fromSeed(seedColor: const Color(0xFF3B1F5E), brightness: b);
    return base.copyWith(
      primary: main ?? (dark ? const Color(0xFFB79BEA) : const Color(0xFF3B1F5E)),
      onPrimary: company?.onPrimaryFor(b) ?? (dark ? const Color(0xFF1E1230) : Colors.white),
      primaryContainer: main != null
          ? Color.lerp(c.sheet, main, 0.18)
          : dark ? const Color(0xFF3E2B5E) : const Color(0xFFEBE3F7),
      onPrimaryContainer:
          main != null ? c.ink : dark ? const Color(0xFFF1EBFA) : const Color(0xFF2A1646),
      secondary: company?.accent ?? saffron,
      onSecondary: company?.ink ?? onSaffron,
      secondaryContainer: c.warnBg,
      onSecondaryContainer: c.warn,
      error: c.bad,
      surface: c.sheet,
      onSurface: c.ink,
      onSurfaceVariant: c.ink2,
      outline: c.ink3,
      outlineVariant: c.rule,
      // Screens paint their background with the lowest container: that is the sheet.
      surfaceContainerLowest: c.sheet,
      surfaceContainerLow: c.sheet2,
      surfaceContainer: c.sheet2,
      surfaceContainerHigh: c.sheet2,
      surfaceContainerHighest: main != null
          ? Color.lerp(c.sheet, main, dark ? 0.14 : 0.07)
          : dark ? const Color(0xFF2F2046) : const Color(0xFFEFEBF7),
      surfaceTint: Colors.transparent,
      inverseSurface: c.ink,
      onInverseSurface: c.sheet,
    );
  }
}

/// Design tokens that have no slot in [ColorScheme].
class WizardColors extends ThemeExtension<WizardColors> {
  final Color ground, sheet, sheet2, ink, ink2, ink3, rule;
  final Color bar, barDim, link, navActive, onNavActive;
  final Color good, goodBg, bad, badBg, warn, warnBg;
  final Color topbar, topbarInk;

  const WizardColors({
    required this.ground,
    required this.sheet,
    required this.sheet2,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.rule,
    required this.bar,
    required this.barDim,
    required this.link,
    required this.navActive,
    required this.onNavActive,
    required this.good,
    required this.goodBg,
    required this.bad,
    required this.badBg,
    required this.warn,
    required this.warnBg,
    required this.topbar,
    required this.topbarInk,
  });

  static const light = WizardColors(
    ground: Color(0xFFEDEAF4),
    sheet: Color(0xFFFFFFFF),
    sheet2: Color(0xFFF7F5FB),
    ink: Color(0xFF24172F),
    ink2: Color(0xFF5E5470),
    ink3: Color(0xFF6F6680),
    rule: Color(0xFFE4DFEE),
    bar: Color(0xFF4B2A7A),
    barDim: Color(0xFFCFC3E4),
    link: Color(0xFF5A3590),
    navActive: Color(0xFF3B1F5E),
    onNavActive: Colors.white,
    good: Color(0xFF16794F),
    goodBg: Color(0xFFDDF2E7),
    bad: Color(0xFFB3342F),
    badBg: Color(0xFFFBE3E1),
    warn: Color(0xFF8A5A00),
    warnBg: Color(0xFFFDEFCF),
    topbar: Color(0xFF2A1646),
    topbarInk: Color(0xFFE9E2F5),
  );

  static const dark = WizardColors(
    ground: Color(0xFF150C20),
    sheet: Color(0xFF1E1230),
    sheet2: Color(0xFF251839),
    ink: Color(0xFFF1EBFA),
    ink2: Color(0xFFBDB1D1),
    ink3: Color(0xFFA495BD),
    rule: Color(0xFF33244B),
    bar: Color(0xFFA98BE6),
    barDim: Color(0xFF3E2B5E),
    link: Color(0xFFC9B3F2),
    navActive: Color(0xFFB79BEA),
    onNavActive: Color(0xFF1E1230),
    good: Color(0xFF5FD39B),
    goodBg: Color(0xFF12392A),
    bad: Color(0xFFFF8A84),
    badBg: Color(0xFF43191A),
    warn: Color(0xFFF4C66A),
    warnBg: Color(0xFF3F2E0B),
    topbar: Color(0xFF0E0617),
    topbarInk: Color(0xFFE9E2F5),
  );

  static WizardColors of(BuildContext context) =>
      Theme.of(context).extension<WizardColors>() ?? light;

  @override
  WizardColors copyWith() => this;

  @override
  WizardColors lerp(ThemeExtension<WizardColors>? other, double t) =>
      t < 0.5 || other is! WizardColors ? this : other;
}
