import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../l10n/app_localizations.dart';
import 'number_format.dart';

/// Text that follows the interface language: dates, names, currency and
/// durations, plus direction isolation for values placed inside a sentence.

String languageOf(BuildContext context) => Localizations.localeOf(context).languageCode;

/// Keeps an inserted value in one piece when Arabic and Latin text or numbers
/// meet in the same line (Unicode first-strong isolate).
String isolate(String value) => '\u2068$value\u2069';

/// For ranges such as "0–100" that must read left to right in any language.
String isolateLtr(String value) => '\u2066$value\u2069';

final _strongRtl = RegExp(r'[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFC]');
final _strongLtr = RegExp(r'[A-Za-z\u00C0-\u024F\u0370-\u03FF\u0400-\u04FF]');

/// Direction of [text] from its first strong character, like the browser's
/// dir="auto"; null when it has none (digits only, empty), so the field keeps
/// the interface direction.
TextDirection? contentDirection(String text) {
  for (final ch in text.characters) {
    if (_strongRtl.hasMatch(ch)) return TextDirection.rtl;
    if (_strongLtr.hasMatch(ch)) return TextDirection.ltr;
  }
  return null;
}

/// Rebuilds [builder] with the direction of [controller]'s current text, for
/// fields holding user data (addresses, names) that may be Latin or Arabic.
class ContentDirection extends StatelessWidget {
  final TextEditingController controller;
  final Widget Function(BuildContext context, TextDirection? direction) builder;
  const ContentDirection({super.key, required this.controller, required this.builder});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) => builder(context, contentDirection(value.text)),
      );
}

/// Digits stay 0-9 in both languages, to match the amounts.
DateFormat _format(DateFormat format) => format..useNativeDigits = false;

/// "Dec 21, 2026" / "21 ديسمبر 2026", digits 0-9.
String dayLabel(DateTime day, String language) =>
    _format(DateFormat.yMMMd(language)).format(day);

/// "6:27 PM" / "6:27 م".
String timeLabel(DateTime time, String language) =>
    _format(DateFormat.jm(language)).format(time);

/// "December 2026" / "ديسمبر 2026".
String monthLabel(DateTime day, String language) =>
    _format(DateFormat.yMMMM(language)).format(day);

/// One letter per weekday, Sunday first, in [language].
List<String> narrowWeekdays(String language) =>
    DateFormat('', language).dateSymbols.NARROWWEEKDAYS;

/// "Nov 26 6:27 AM" / "26 نوفمبر 6:27 ص".
String shortDateTime(DateTime time, String language) =>
    _format(DateFormat.MMMd(language).add_jm()).format(time);

/// The server sends daily chart labels as English text ("Nov 26"). Anything in
/// another shape is shown as it came. 2000 is a leap year, so Feb 29 parses.
String chartDayLabel(String label, String language) {
  if (language == 'en') return label;
  try {
    final day = DateFormat('MMM d yyyy', 'en_US').parseStrict('$label 2000');
    return _format(DateFormat.MMMd(language)).format(day);
  } on FormatException {
    return label;
  }
}

/// The name in [language] from a `{"en":..,"ar":..}` map or its JSON text,
/// then the other language. Null when there is no usable name.
String? nameFor(Object? raw, String language) {
  if (raw == null) return null;
  try {
    final map = raw is Map ? raw : jsonDecode('$raw') as Map;
    for (final value in [map[language], map['en'], map['ar']]) {
      final name = '${value ?? ''}'.trim();
      if (name.isNotEmpty) return name;
    }
  } catch (_) {}
  return null;
}

/// The official Saudi Riyal sign (Unicode 17). Drawn by the bundled
/// SaudiRiyal font, the last entry in every fallback list.
const riyalSign = '\u20C1';

/// Saudi riyals are the default: a blank code means SAR.
bool isRiyal(String code) {
  final c = code.trim().toUpperCase();
  return c.isEmpty || c == 'SAR';
}

String currencyLabel(String code, String language) {
  if (isRiyal(code)) return riyalSign;
  return language == 'ar' && code == 'EGP' ? 'ج.م' : code;
}

/// "1,250.00 ⃁" in both languages: amount first, a no-break space, then the
/// sign, all in one left-to-right isolate (the minus sign stays inside).
/// Other currencies keep their code: "1,250.00 EGP" / "1,250.00 ج.م".
String moneyText(Object? value, String currency, String language) =>
    isolateLtr('${fmtMoney(value)}\u00A0${currencyLabel(currency, language)}');

/// [moneyText] for the default currency (Saudi riyal).
String riyalText(Object? value) => moneyText(value, 'SAR', 'en');

/// Like [fmtDuration] with translated units: "1d 9h 4m" / "1 ي 9 س 4 د".
String durationText(int totalMinutes, AppLocalizations l) {
  final days = totalMinutes ~/ 1440;
  final hours = (totalMinutes % 1440) ~/ 60;
  final minutes = totalMinutes % 60;
  return [
    if (days > 0) l.durationDays(days),
    if (hours > 0) l.durationHours(hours),
    if (minutes > 0 || (days == 0 && hours == 0)) l.durationMinutes(minutes),
  ].join(' ');
}

/// A payment provider key from the server ("cash", "simulated", "stripe"…) as
/// a label. A split payment ("cash,card") is labelled part by part.
String paymentProviderLabel(Object? raw, AppLocalizations l) {
  final text = '${raw ?? ''}'.trim();
  if (text.isEmpty || text == 'null') return '—';
  String one(String key) {
    final k = key.trim().toLowerCase();
    return switch (k) {
      'cash' => l.payProvCash,
      'card' || 'terminal' => l.payProvCard,
      'simulated' => l.payProvOnline,
      'credit' => l.payProvOnAccount,
      'stripe' => 'Stripe',
      'myfatoorah' => 'MyFatoorah',
      _ => k
          .split(RegExp(r'[_\s-]+'))
          .where((w) => w.isNotEmpty)
          .map((w) => w[0].toUpperCase() + w.substring(1))
          .join(' '),
    };
  }
  final parts = text.split(RegExp(r'\s*[,+/]\s*')).where((p) => p.isNotEmpty).map(one).toSet();
  return parts.join(' + ');
}

/// [riyalText] with a "+" on gains, for variances ("+12.50 ⃁").
String riyalSignedText(num value) =>
    value > 0 ? isolateLtr('+${fmtMoney(value)} $riyalSign') : riyalText(value);

/// "2026-12-04 10:34", kept on one line and left to right in both languages.
String numericDateTime(DateTime time) =>
    isolateLtr(_format(DateFormat('yyyy-MM-dd HH:mm')).format(time));
