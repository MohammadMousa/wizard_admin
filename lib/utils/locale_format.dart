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

/// Digits stay 0-9 in both languages, to match the amounts.
DateFormat _format(DateFormat format) => format..useNativeDigits = false;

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

String currencyLabel(String code, String language) =>
    language == 'ar' && code == 'EGP' ? 'ج.م' : code;

/// "1,250.00 EGP" / "1,250.00 ج.م", ready to sit inside a sentence.
String moneyText(Object? value, String currency, String language) =>
    isolate('${fmtMoney(value)} ${currencyLabel(currency, language)}'.trim());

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
