import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../l10n/l10n_ext.dart';
import 'wizard_date_picker.dart';

/// A line's optional batch number and expiry date (yyyy-MM-dd), for stock coming in.
class LineBatchFields extends StatelessWidget {
  final TextEditingController batch;
  final TextEditingController expiry;
  const LineBatchFields({super.key, required this.batch, required this.expiry});

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      const SizedBox(width: 8),
      SizedBox(
        width: 120,
        child: TextField(
          controller: batch,
          maxLength: 60,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(labelText: l.batchNoOptional, isDense: true, counterText: ''),
        ),
      ),
      const SizedBox(width: 8),
      SizedBox(
        width: 150,
        child: TextField(
          controller: expiry,
          readOnly: true,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(
            labelText: l.expiryOptional,
            isDense: true,
            suffixIcon: ValueListenableBuilder<TextEditingValue>(
              valueListenable: expiry,
              builder: (_, v, _) => v.text.isEmpty
                  ? const Icon(Icons.calendar_today_outlined, size: 16)
                  : InkWell(onTap: expiry.clear, child: const Icon(Icons.close, size: 16)),
            ),
          ),
          onTap: () async {
            final current = DateTime.tryParse(expiry.text);
            final picked = await showWizardDatePicker(context, initial: current ?? DateTime.now(), allowFuture: true);
            if (picked != null) expiry.text = DateFormat('yyyy-MM-dd').format(picked);
          },
        ),
      ),
    ]);
  }
}
