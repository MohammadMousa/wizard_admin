import 'package:flutter/material.dart';

import 'brand.dart';

/// One of the looks a company may choose. The server stores only the key; every
/// look has a light and a dark side.
class CompanyTheme {
  final String key;
  /// Top bar.
  final Color ink, onInk;
  /// The accent on the top bar.
  final Color accent;
  final Color paper, card, text, muted, primary, onPrimary;
  final Color darkPaper, darkCard, darkText, darkMuted, darkPrimary;

  const CompanyTheme({
    required this.key,
    required this.ink,
    this.onInk = const Color(0xFFEDF0F6),
    required this.accent,
    required this.paper,
    this.card = const Color(0xFFFFFFFF),
    required this.text,
    required this.muted,
    required this.primary,
    this.onPrimary = const Color(0xFFFFFFFF),
    required this.darkPaper,
    required this.darkCard,
    required this.darkText,
    required this.darkMuted,
    required this.darkPrimary,
  });

  Color primaryFor(Brightness b) => b == Brightness.dark ? darkPrimary : primary;
  Color onPrimaryFor(Brightness b) => b == Brightness.dark ? darkPaper : onPrimary;

  /// Status colours stay the brand's: green and red mean the same everywhere.
  WizardColors colors(Brightness b) {
    final dark = b == Brightness.dark;
    final status = dark ? WizardColors.dark : WizardColors.light;
    final sheet = dark ? darkCard : card;
    final main = primaryFor(b);
    Color mix(Color to, double amount) => Color.lerp(sheet, to, amount)!;
    final tint = dark ? Colors.white : ink;
    return WizardColors(
      ground: dark ? darkPaper : paper,
      sheet: sheet,
      sheet2: mix(tint, 0.035),
      ink: dark ? darkText : text,
      ink2: dark ? darkMuted : muted,
      ink3: dark ? darkMuted : muted,
      rule: mix(tint, 0.12),
      bar: main,
      barDim: mix(main, 0.3),
      link: main,
      navActive: main,
      onNavActive: onPrimaryFor(b),
      good: status.good,
      goodBg: status.goodBg,
      bad: status.bad,
      badBg: status.badBg,
      warn: status.warn,
      warnBg: status.warnBg,
      topbar: dark ? Color.lerp(darkPaper, Colors.black, 0.4)! : ink,
      topbarInk: onInk,
    );
  }

  static const all = [
    CompanyTheme(
      key: 'classic',
      ink: Color(0xFF14234B), accent: Color(0xFFE9A5B2),
      paper: Color(0xFFEEF1F8), text: Color(0xFF1B2236), muted: Color(0xFF596177),
      primary: Color(0xFF14234B),
      darkPaper: Color(0xFF0C1222), darkCard: Color(0xFF141C31), darkText: Color(0xFFE8ECF6),
      darkMuted: Color(0xFFA3AEC8), darkPrimary: Color(0xFF9DB0EA),
    ),
    CompanyTheme(
      key: 'midnight',
      ink: Color(0xFF060B17), accent: Color(0xFFE8CF7E),
      paper: Color(0xFFEEF0F6), text: Color(0xFF131B2F), muted: Color(0xFF57607A),
      primary: Color(0xFF7A5F12),
      darkPaper: Color(0xFF0A1020), darkCard: Color(0xFF131B2F), darkText: Color(0xFFE8ECF6),
      darkMuted: Color(0xFFA3AEC8), darkPrimary: Color(0xFFD4AF37),
    ),
    CompanyTheme(
      key: 'ocean',
      ink: Color(0xFF0B3C49), accent: Color(0xFF8FD3D8),
      paper: Color(0xFFE8F3F5), text: Color(0xFF0E2A33), muted: Color(0xFF4B6670),
      primary: Color(0xFF0E6E78),
      darkPaper: Color(0xFF081A1F), darkCard: Color(0xFF0F272E), darkText: Color(0xFFE4F2F4),
      darkMuted: Color(0xFFA5C4CB), darkPrimary: Color(0xFF6FC7CF),
    ),
    CompanyTheme(
      key: 'forest',
      ink: Color(0xFF12301F), accent: Color(0xFFA5DDB8),
      paper: Color(0xFFEDF4EF), text: Color(0xFF14251B), muted: Color(0xFF4C6355),
      primary: Color(0xFF1F6B43),
      darkPaper: Color(0xFF0D1812), darkCard: Color(0xFF15251C), darkText: Color(0xFFE4EFE6),
      darkMuted: Color(0xFFA0B5A7), darkPrimary: Color(0xFF5FB87F),
    ),
    CompanyTheme(
      key: 'sand',
      ink: Color(0xFF3B2A1A), accent: Color(0xFFEBC08F),
      paper: Color(0xFFF4EEE2), card: Color(0xFFFFFBF3), text: Color(0xFF2B2118),
      muted: Color(0xFF6A5B49), primary: Color(0xFF8A4B12),
      darkPaper: Color(0xFF1A140E), darkCard: Color(0xFF261E15), darkText: Color(0xFFF3E9DA),
      darkMuted: Color(0xFFC4B39B), darkPrimary: Color(0xFFEBC08F),
    ),
    CompanyTheme(
      key: 'rose',
      ink: Color(0xFF4A1230), accent: Color(0xFFF2A6BF),
      paper: Color(0xFFFBF0F3), text: Color(0xFF2A1520), muted: Color(0xFF6E4F5C),
      primary: Color(0xFFA02A57),
      darkPaper: Color(0xFF1C0A13), darkCard: Color(0xFF2A111D), darkText: Color(0xFFF6E3EB),
      darkMuted: Color(0xFFCDA3B6), darkPrimary: Color(0xFFF2A6BF),
    ),
  ];
}

/// A stored key ("ocean", "ocean-dark") taken apart. Without a suffix the
/// person's own light or dark switch applies.
({CompanyTheme? theme, ThemeMode? mode}) readThemeKey(String? key) {
  final parts = (key ?? '').split('-');
  return (
    theme: CompanyTheme.all.where((t) => t.key == parts.first).firstOrNull,
    mode: switch (parts.length > 1 ? parts[1] : '') {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => null,
    },
  );
}

/// How the menu is laid out on a wide screen; the first is the default.
const navLayouts = ['top', 'sidebar', 'rail'];
