import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../l10n/l10n_ext.dart';
import 'locale_format.dart';
import 'number_format.dart';

/// Words and values on the subscription screens.

String subscriptionState(BuildContext context, String state) {
  final l = context.l;
  return switch (state) {
    'UNLIMITED' => l.subStateNone,
    'TRIAL' => l.subStateTrial,
    'ACTIVE' => l.subStateActive,
    'GRACE' => l.subStateGrace,
    'RESTRICTED' => l.subStateRestricted,
    'SUSPENDED' => l.subStateSuspended,
    _ => state,
  };
}

String billingText(BuildContext context, String? billing) => switch (billing) {
      'MONTHLY' => context.l.subMonthly,
      'ANNUAL' => context.l.subAnnual,
      _ => '—',
    };

const paymentMethodCodes = ['BANK_TRANSFER', 'CASH', 'CARD', 'WALLET', 'OTHER'];

String paymentMethodText(BuildContext context, String code) {
  final l = context.l;
  return switch (code) {
    'BANK_TRANSFER' => l.subMethodBank,
    'CASH' => l.subMethodCash,
    'CARD' => l.subMethodCard,
    'WALLET' => l.subMethodWallet,
    'OTHER' => l.subMethodOther,
    _ => code,
  };
}

/// "2026-11-26" -> "Nov 26, 2026" in the interface language.
String dayText(BuildContext context, Object? raw) {
  final parsed = DateTime.tryParse('${raw ?? ''}');
  if (parsed == null) return '—';
  final format = DateFormat.yMMMd(languageOf(context))..useNativeDigits = false;
  return isolate(format.format(parsed));
}

/// A moment from the server, in this computer's time.
String momentText(BuildContext context, Object? raw) {
  final parsed = raw is num
      ? DateTime.fromMillisecondsSinceEpoch(raw.toInt())
      : DateTime.tryParse('${raw ?? ''}')?.toLocal();
  if (parsed == null) return '—';
  return isolate(shortDateTime(parsed, languageOf(context)));
}

String priceText(BuildContext context, Object? amount, String currency) => amount == null
    ? context.l.subAgreed
    : moneyText(amount, currency, languageOf(context));

String limitText(BuildContext context, int? limit) =>
    limit == null ? context.l.subNoLimit : fmtCount(limit);

/// "2 of 3" (or "2 · no limit").
String usageText(BuildContext context, int used, int? limit) => limit == null
    ? '${fmtCount(used)} · ${context.l.subNoLimit}'
    : context.l.subUsageOf(fmtCount(used), fmtCount(limit));

String historyAction(BuildContext context, String action) {
  final l = context.l;
  return switch (action) {
    'PLAN_CREATED' => l.subEvPlanCreated,
    'PLAN_CHANGED' => l.subEvPlanChanged,
    'SETTINGS_CHANGED' => l.subEvSettingsChanged,
    'TRIAL_STARTED' => l.subEvTrialStarted,
    'SUBSCRIPTION_CHANGED' => l.subEvChanged,
    'RUNNING_PERIOD_CHANGED' => l.subEvRunningChanged,
    'PAYMENT_RECORDED' => l.subEvPayment,
    'PAYMENT_REVERSED' => l.subEvPaymentReversed,
    'EXTENSION_REVERSED' => l.subEvExtensionReversed,
    'EXTENDED' => l.subEvExtended,
    'SUSPENDED' => l.subEvSuspended,
    'RESUMED' => l.subEvResumed,
    'CANCELLED' => l.subEvCancelled,
    'CANCEL_WITHDRAWN' => l.subEvCancelWithdrawn,
    _ => action,
  };
}

Map<String, dynamic>? _object(Object? raw) {
  if (raw is Map) return raw.cast<String, dynamic>();
  if (raw is! String || raw.isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    return decoded is Map ? decoded.cast<String, dynamic>() : null;
  } on FormatException {
    return null;
  }
}

/// The values a history entry changed (or set), one per line. Field names are
/// the server's own.
String historyChanges(Object? before, Object? after) {
  final old = _object(before);
  final next = _object(after);
  if (old != null && next != null) {
    return [
      for (final key in next.keys)
        if (key != 'id' && '${old[key]}' != '${next[key]}')
          isolateLtr('$key: ${old[key] ?? '—'} → ${next[key] ?? '—'}'),
    ].join('\n');
  }
  final one = next ?? old;
  if (one == null) return '';
  return [
    for (final e in one.entries)
      if (e.value != null && e.key != 'id') isolateLtr('${e.key}: ${e.value}'),
  ].join('\n');
}
