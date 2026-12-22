import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../l10n/app_localizations.dart';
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
    // Payments that came from an invoice name its method.
    'STRIPE' => 'Stripe',
    'MYFATOORAH' => 'MyFatoorah',
    'INSTAPAY' => 'InstaPay',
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
    'COURTESY_REQUESTED' => l.subEvCourtesyRequested,
    'COURTESY_APPROVED' => l.subEvCourtesyApproved,
    'COURTESY_REJECTED' => l.subEvCourtesyRejected,
    'COURTESY_CANCELLED' => l.subEvCourtesyCancelled,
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

const featureKeys = [
  'OFFERS_COUPONS',
  'BATCHES_EXPIRY',
  'ONLINE_ORDERING',
  'WAREHOUSES_TRANSFERS',
  'PURCHASING',
  'CUSTOMER_CREDIT',
  'ADVANCED_REPORTS',
  'CUSTOM_ROLES',
  'ACCOUNTING',
  'ODOO',
];

String featureText(BuildContext context, String key) => featureLabel(context.l, key);

String featureLabel(AppLocalizations l, String key) {
  return switch (key) {
    'OFFERS_COUPONS' => l.subFeatOffers,
    'BATCHES_EXPIRY' => l.subFeatBatches,
    'ONLINE_ORDERING' => l.subFeatOnline,
    'WAREHOUSES_TRANSFERS' => l.subFeatWarehouses,
    'PURCHASING' => l.subFeatPurchasing,
    'CUSTOMER_CREDIT' => l.subFeatCredit,
    'ADVANCED_REPORTS' => l.subFeatReports,
    'CUSTOM_ROLES' => l.subFeatRoles,
    'ACCOUNTING' => l.subFeatAccounting,
    'ODOO' => l.subFeatOdoo,
    _ => key,
  };
}

String renewalText(BuildContext context, String? mode, String? billing) => switch (mode) {
      'AUTO' => '${context.l.subRenewalAuto} · ${billingText(context, billing)}',
      'MANUAL' => context.l.subRenewalManual,
      _ => '—',
    };

/// The label of a value in a history entry; null for internal ones.
String? _historyField(BuildContext context, String key) {
  final l = context.l;
  return switch (key) {
    'name' => l.subPlanName,
    'planId' || 'trialPlanId' => l.subPlan,
    'monthlyPrice' => l.subMonthlyPrice,
    'annualPrice' => l.subAnnualPrice,
    'ownMonthlyPrice' => l.subOwnMonthly,
    'ownAnnualPrice' => l.subOwnAnnual,
    'prices' => l.subPrice,
    'price' => l.subPrice,
    'amount' => l.subAmount,
    'currency' => l.subCurrency,
    'billing' => l.subBilling,
    'branchLimit' || 'ownBranchLimit' => l.subBranchLimit,
    'tillLimit' || 'ownTillLimit' => l.subTillLimit,
    'ownLimits' => l.subOwnLimits,
    'features' => l.subFeatures,
    'offered' => l.subOffered,
    'cancelled' => l.subCancelledChip,
    'renewalMode' => l.subRenewal,
    'renewalBilling' => l.subRenewalBilling,
    'days' => l.subDays,
    'unit' => l.subExtendUnit,
    'count' => l.subExtendCount,
    'startsOn' => l.subFrom,
    'endsOn' => l.subTo,
    'trialDays' => l.subTrialLength,
    'graceDays' => l.subGraceLength,
    _ => null,
  };
}

String _historyValue(
    BuildContext context, String key, Object? value, Map<int, String> plans) {
  final l = context.l;
  if (value == null) return '—';
  if (value is bool) return value ? l.subYes : l.subNo;
  if (key == 'planId' || key == 'trialPlanId') {
    return plans[(value as num).toInt()] ?? '#$value';
  }
  if (key == 'billing' || key == 'renewalBilling') return billingText(context, '$value');
  if (key == 'renewalMode') {
    return value == 'AUTO' ? l.subRenewalAuto : l.subRenewalManual;
  }
  if (key == 'unit') return value == 'WEEKS' ? l.subWeeks : l.subMonths;
  if (key == 'startsOn' || key == 'endsOn') return dayText(context, value);
  if (key == 'features' && value is List) {
    return value.map((f) => featureText(context, '$f')).join(', ');
  }
  if (key == 'prices' && value is List) {
    return value
        .whereType<Map>()
        .map((p) => isolateLtr(
            '${p['currency']} ${p['monthlyPrice'] == null ? '—' : fmtMoney(p['monthlyPrice'] as num)}'
            ' / ${p['annualPrice'] == null ? '—' : fmtMoney(p['annualPrice'] as num)}'))
        .join(', ');
  }
  if (value is num) {
    return key.endsWith('Price') || key == 'price' || key == 'amount'
        ? fmtMoney(value)
        : fmtCount(value.toInt());
  }
  return '$value';
}

/// The values a history entry changed (or set), one per line.
String historyChanges(BuildContext context, Object? before, Object? after, Map<int, String> plans) {
  final old = _object(before);
  final next = _object(after);
  final one = next ?? old;
  if (one == null) return '';
  final both = old != null && next != null;
  final lines = <String>[];
  for (final key in one.keys) {
    final label = _historyField(context, key);
    if (label == null) continue;
    if (both) {
      if (jsonEncode(old[key]) == jsonEncode(next[key])) continue;
      lines.add('$label: ${_historyValue(context, key, old[key], plans)} '
          '${context.l.subChangedTo} ${_historyValue(context, key, next[key], plans)}');
    } else if (one[key] != null) {
      lines.add('$label: ${_historyValue(context, key, one[key], plans)}');
    }
  }
  return lines.join('\n');
}

/// The note on a history entry: the server's two fixed ones in the interface
/// language, otherwise what the person typed. A plan's code is left out.
String historyDetails(BuildContext context, String action, Object? raw) {
  final text = '${raw ?? ''}';
  if (action == 'PLAN_CREATED' || action == 'PLAN_CHANGED') return '';
  return switch (text) {
    'applied now' => context.l.subAppliedNow,
    'from the next period' => context.l.subAppliedNext,
    _ => text,
  };
}

/// Days until a subscription ends; once it has ended, how long ago.
String daysLeftText(BuildContext context, num days) =>
    days < 0 ? context.l.pfOverdue(fmtCount(-days)) : fmtCount(days);

/// "2 weeks", "1 month", "3 days": a length of time asked for or paid for.
String periodText(BuildContext context, {String? unit, int? count, int? days}) {
  final l = context.l;
  if (days != null) return l.crtDaysCount(days, fmtCount(days));
  final n = count ?? 1;
  return unit == 'MONTHS' ? l.crtMonths(n, fmtCount(n)) : l.crtWeeks(n, fmtCount(n));
}

/// PENDING, APPROVED, REJECTED or CANCELLED.
String courtesyStatusText(BuildContext context, String status) => switch (status) {
      'PENDING' => context.l.crtPending,
      'APPROVED' => context.l.crtApproved,
      'REJECTED' => context.l.crtRejected,
      'CANCELLED' => context.l.crtCancelled,
      _ => status,
    };
