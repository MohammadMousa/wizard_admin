import 'package:flutter/material.dart';

import '../l10n/l10n_ext.dart';
import '../models/subscription.dart';
import '../services/api_client.dart';
import '../utils/locale_format.dart';
import '../utils/number_format.dart';
import 'subscription_dialogs.dart';
import 'error_dialog.dart';

/// Writes a message to subscribers. With [to] it goes to that company; without,
/// the sender picks one of [companies] or all of them.
Future<void> showMessageDialog(BuildContext context,
    {required String token,
    SubscriptionSummary? to,
    List<SubscriptionSummary> companies = const []}) async {
  final titleEn = TextEditingController();
  final titleAr = TextEditingController();
  final bodyEn = TextEditingController();
  final bodyAr = TextEditingController();
  int? organizationId = to?.organizationId;
  var sentTo = 0;

  Widget field(TextEditingController c, String label, {int lines = 1, int max = 200}) =>
      ContentDirection(
        controller: c,
        builder: (_, direction) => TextField(
          controller: c,
          textDirection: direction,
          minLines: lines,
          maxLines: lines,
          maxLength: max,
          decoration: InputDecoration(labelText: label),
        ),
      );

  final sent = await showFormDialog(
    context,
    FormDialog(
      title: context.l.msgSend,
      action: context.l.invSend,
      fields: (context, refresh) => [
        DropdownButtonFormField<int?>(
          initialValue: organizationId,
          isExpanded: true,
          decoration: InputDecoration(labelText: context.l.msgTo),
          items: [
            if (to != null)
              DropdownMenuItem(value: to.organizationId, child: Text(to.companyName))
            else ...[
              DropdownMenuItem(value: null, child: Text(context.l.msgAll)),
              for (final c in companies)
                DropdownMenuItem(value: c.organizationId, child: Text(c.companyName)),
            ],
          ],
          onChanged: (v) => refresh(() => organizationId = v),
        ),
        field(titleEn, context.l.msgTitleEn),
        field(bodyEn, context.l.msgBodyEn, lines: 3, max: 2000),
        field(titleAr, context.l.msgTitleAr),
        field(bodyAr, context.l.msgBodyAr, lines: 3, max: 2000),
        Text(context.l.msgOneLanguage,
            style: TextStyle(
                fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ],
      submit: (context) async {
        String text(TextEditingController c) => c.text.trim();
        if ((text(titleEn).isEmpty && text(titleAr).isEmpty) ||
            (text(bodyEn).isEmpty && text(bodyAr).isEmpty)) {
          await showErrorDialog(context, context.l.msgErrEmpty);
          return false;
        }
        if (organizationId == null &&
            !await confirmDialog(context,
                title: context.l.msgSend,
                message: context.l.msgConfirmAll,
                action: context.l.invSend)) {
          return false;
        }
        sentTo = await ApiClient().sendSubscriptionMessage(token,
            organizationId: organizationId,
            title: {'en': text(titleEn), 'ar': text(titleAr)},
            body: {'en': text(bodyEn), 'ar': text(bodyAr)});
        return true;
      },
    ),
  );
  if (sent && context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(context.l.msgSent(fmtCount(sentTo)))));
  }
}
