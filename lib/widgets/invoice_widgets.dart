import 'package:flutter/material.dart';

import '../l10n/l10n_ext.dart';
import '../models/invoice.dart';
import '../utils/locale_format.dart';
import '../utils/subscription_text.dart';
import 'framed_card.dart';
import 'subscription_widgets.dart';

String invoiceStatusText(BuildContext context, String status) {
  final l = context.l;
  return switch (status) {
    'OPEN' => l.invOpen,
    'AWAITING_CONFIRMATION' => l.invAwaiting,
    'PAID' => l.invPaid,
    'CANCELLED' => l.invCancelled,
    'REVERSED' => l.invReversed,
    _ => status,
  };
}

class InvoiceStatusChip extends StatelessWidget {
  final String status;
  const InvoiceStatusChip(this.status, {super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = switch (status) {
      'PAID' => Colors.green.shade700,
      'OPEN' => scheme.primary,
      'AWAITING_CONFIRMATION' => Colors.orange.shade800,
      'REVERSED' => scheme.error,
      _ => scheme.outline,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(invoiceStatusText(context, status),
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color)),
    );
  }
}

/// One invoice, with the buttons the viewer may use under it.
class InvoiceCard extends StatelessWidget {
  final SubscriptionInvoice invoice;
  /// Shown to the super admin only.
  final bool showCompany;
  /// The paying method's name, when known.
  final String? methodName;
  final List<Widget> actions;
  const InvoiceCard(this.invoice,
      {this.showCompany = false, this.methodName, this.actions = const [], super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final small = TextStyle(fontSize: 12, color: scheme.onSurfaceVariant);
    final claim = invoice.claim;
    final rejected = invoice.rejectionReason;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SizedBox(
        width: double.infinity,
        child: FramedCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text(isolateLtr(invoice.number),
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              InvoiceStatusChip(invoice.status),
              if (invoice.source == 'AUTO') Text(l.invAuto, style: small),
              if (invoice.isTopUp)
                Text(
                    '${l.crtShortRenewal} · ${periodText(context, unit: invoice.extendUnit, count: invoice.extendCount)}',
                    style: small),
              if (showCompany)
                Text(invoice.companyName, style: const TextStyle(fontWeight: FontWeight.w600)),
            ]),
            const SizedBox(height: 10),
            Wrap(spacing: 28, runSpacing: 10, children: [
              Fact(l.subPlan, invoice.planName),
              Fact(l.subBilling, billingText(context, invoice.billing)),
              Fact(l.invAmount, priceText(context, invoice.amount, invoice.currency)),
              Fact(l.invCreated, momentText(context, invoice.createdAt)),
              if (invoice.paidAt != null) Fact(l.subPaidOn, momentText(context, invoice.paidAt)),
              if (invoice.periodStartsOn != null) ...[
                Fact(l.subFrom, dayText(context, invoice.periodStartsOn)),
                Fact(l.subTo, dayText(context, invoice.periodEndsOn)),
              ],
              if (methodName != null) Fact(l.subMethod, methodName!),
            ]),
            if (claim != null) ...[
              const SizedBox(height: 8),
              Text('${l.subReference}: ${claim.reference}  ·  ${momentText(context, claim.at)}',
                  style: small),
              if ((claim.note ?? '').isNotEmpty) Text('${l.subNote}: ${claim.note}', style: small),
            ],
            if (rejected != null && rejected.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(l.invRejected(rejected), style: TextStyle(fontSize: 12, color: scheme.error)),
            ],
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: actions),
            ],
          ]),
        ),
      ),
    );
  }
}
