import 'package:flutter/material.dart';

import '../l10n/l10n_ext.dart';
import '../theme/brand.dart';

/// Why a payment method cannot be used yet, whatever its switch says.
class PaymentUnavailableNote extends StatelessWidget {
  final String? reason;
  const PaymentUnavailableNote(this.reason, {super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final text = switch (reason) {
      'ACCOUNT_NOT_SET_UP' => l.payNoAccount,
      'PAYMENT_URL_NOT_SET' => l.payNoUrl,
      'DEMO_OFF' => l.payDemoOff,
      _ => l.payUnavailable,
    };
    final color = WizardColors.of(context).ink2;
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.warning_amber_rounded, size: 15, color: Theme.of(context).colorScheme.error),
        const SizedBox(width: 5),
        Flexible(child: Text(text, style: TextStyle(fontSize: 12, color: color))),
      ]),
    );
  }
}
