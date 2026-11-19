import 'package:flutter/material.dart';

import '../l10n/l10n_ext.dart';

const kPoStatuses = ['DRAFT', 'ORDERED', 'PARTIALLY_RECEIVED', 'RECEIVED', 'CANCELLED'];

String poStatusLabel(BuildContext context, String? status) {
  final l = context.l;
  return switch (status) {
    'DRAFT' => l.poStatusDraftShort,
    'ORDERED' => l.poStatusOrdered,
    'PARTIALLY_RECEIVED' => l.poStatusPartial,
    'RECEIVED' => l.poStatusReceived,
    'CANCELLED' => l.statusCancelled,
    _ => status ?? '—',
  };
}

Color poStatusColor(String? status) => switch (status) {
      'ORDERED' => const Color(0xFF1565C0),
      'PARTIALLY_RECEIVED' => const Color(0xFFF57C00),
      'RECEIVED' => const Color(0xFF2E7D32),
      'CANCELLED' => const Color(0xFFC62828),
      _ => const Color(0xFF607D8B),
    };

class PoStatusChip extends StatelessWidget {
  final String? status;
  const PoStatusChip(this.status, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = poStatusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
      child: Text(poStatusLabel(context, status),
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c)),
    );
  }
}

/// Product name from a row carrying nameEn / nameAr, in the current language.
String productNameFromRow(BuildContext context, Map<String, dynamic> row) {
  final ar = Localizations.localeOf(context).languageCode == 'ar';
  final first = (ar ? row['nameAr'] : row['nameEn'])?.toString() ?? '';
  final second = (ar ? row['nameEn'] : row['nameAr'])?.toString() ?? '';
  if (first.trim().isNotEmpty) return first;
  if (second.trim().isNotEmpty) return second;
  return row['barcode']?.toString() ?? '—';
}

const kSupplierReturnReasons = ['DAMAGED', 'EXPIRED', 'WRONG_ITEM', 'OTHER'];

String supplierReturnReasonLabel(BuildContext context, String? reason) {
  final l = context.l;
  return switch (reason) {
    'DAMAGED' => l.srDamaged,
    'EXPIRED' => l.srExpired,
    'WRONG_ITEM' => l.srWrongItem,
    'OTHER' => l.srOther,
    _ => reason ?? '—',
  };
}

const kCustomerReturnReasons = ['CHANGED_MIND', 'DAMAGED', 'EXPIRED', 'WRONG_ITEM', 'PRICE_ISSUE', 'OTHER'];

String customerReturnReasonLabel(BuildContext context, String? reason) {
  final l = context.l;
  return switch (reason) {
    'CHANGED_MIND' => l.crChangedMind,
    'DAMAGED' => l.crDamaged,
    'EXPIRED' => l.crExpired,
    'WRONG_ITEM' => l.crWrongItem,
    'PRICE_ISSUE' => l.crPriceIssue,
    'OTHER' => l.crOther,
    _ => reason ?? '—',
  };
}

const kPaymentMethods = ['CASH', 'BANK_TRANSFER', 'CHEQUE', 'CARD', 'OTHER'];

String paymentMethodLabel(BuildContext context, String? m) {
  final l = context.l;
  return switch (m) {
    'CASH' => l.payCash,
    'BANK_TRANSFER' => l.payBank,
    'CHEQUE' => l.payCheque,
    'CARD' => l.payCard,
    'OTHER' => l.payOther,
    _ => m ?? '—',
  };
}
