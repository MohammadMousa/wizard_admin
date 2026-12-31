import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../l10n/l10n_ext.dart';
import '../models/invoice.dart';
import '../models/subscription.dart';
import '../utils/browser_return.dart';
import '../utils/locale_format.dart';
import '../utils/subscription_text.dart';
import 'error_dialog.dart';
import 'subscription_dialogs.dart';
import 'written_text.dart';

const _maxReceipt = 3 * 1024 * 1024;

/// A new invoice: the plan (the company's own by default) and how long it pays for.
Future<bool> showNewInvoiceDialog(BuildContext context,
    {required SubscriptionSummary summary,
    required List<SubscriptionPlan> plans,
    required bool replacesOpen,
    required Future<void> Function(int? planId, String billing) send}) {
  final next = summary.next;
  int? planId;
  var billing = 'MONTHLY';

  String price(BuildContext c) {
    final annual = billing == 'ANNUAL';
    final chosen = planId == null ? null : plans.where((p) => p.id == planId).firstOrNull;
    if (chosen != null) {
      return priceText(c, annual ? chosen.annualPrice : chosen.monthlyPrice, chosen.currency);
    }
    if (next == null) return '—';
    return priceText(c, annual ? next.annualPrice : next.monthlyPrice, next.currency);
  }

  return showFormDialog(
    context,
    FormDialog(
      title: context.l.invNew,
      action: context.l.invCreate,
      fields: (c, refresh) => [
        DropdownButtonFormField<int?>(
          initialValue: planId,
          isExpanded: true,
          decoration: InputDecoration(labelText: c.l.subPlan),
          items: [
            DropdownMenuItem(value: null, child: Text(next?.planName ?? c.l.subChoosePlan)),
            for (final p in plans)
              if (p.id != next?.planId) DropdownMenuItem(value: p.id, child: Text(p.name)),
          ],
          onChanged: (v) => refresh(() => planId = v),
        ),
        DropdownButtonFormField<String>(
          initialValue: billing,
          isExpanded: true,
          decoration: InputDecoration(labelText: c.l.subBilling),
          items: [
            DropdownMenuItem(value: 'MONTHLY', child: Text(c.l.subMonthly)),
            DropdownMenuItem(value: 'ANNUAL', child: Text(c.l.subAnnual)),
          ],
          onChanged: (v) => refresh(() => billing = v ?? billing),
        ),
        Text('${c.l.invAmount}: ${price(c)}',
            style: const TextStyle(fontWeight: FontWeight.w700)),
        if (replacesOpen)
          Text(c.l.invReplaces,
              style: TextStyle(fontSize: 12, color: Theme.of(c).colorScheme.outline)),
      ],
      submit: (c) async {
        if (next == null && planId == null) {
          await showErrorDialog(c, c.l.subChoosePlan);
          return false;
        }
        await send(planId, billing);
        return true;
      },
    ),
  );
}

/// Which payment provider to pay at, when more than one is offered.
Future<String?> choosePayProvider(BuildContext context, List<PayMethod> gateways) async {
  if (gateways.length == 1) return gateways.single.key;
  return showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: Text(ctx.l.invPayOnline),
      children: [
        for (final m in gateways)
          SimpleDialogOption(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            onPressed: () => Navigator.pop(ctx, m.key),
            child: Text(m.name(languageOf(ctx))),
          ),
      ],
    ),
  );
}

/// Before paying by Stripe: keep the card for automatic renewal? Null when
/// cancelled, otherwise the checkbox.
Future<bool?> askKeepCard(BuildContext context) {
  var keep = false;
  return showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: Text(ctx.l.invPayOnline),
        content: CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: keep,
          onChanged: (v) => set(() => keep = v == true),
          title: Text(ctx.l.cardKeep),
          subtitle: Text(ctx.l.cardKeepHint),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.l.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, keep), child: Text(ctx.l.invPayOnline)),
        ],
      ),
    ),
  );
}

/// "I've paid": how, the reference, and optionally the receipt.
Future<bool> showClaimDialog(BuildContext context,
    {required SubscriptionInvoice invoice,
    required List<PayMethod> methods,
    required Future<void> Function(Map<String, dynamic> body) send}) {
  var key = methods.first.key;
  final reference = TextEditingController();
  final note = TextEditingController();
  PlatformFile? receipt;

  return showFormDialog(
    context,
    FormDialog(
      title: context.l.invClaim,
      action: context.l.invSend,
      fields: (c, refresh) {
        final how = methods.firstWhere((m) => m.key == key).instructions(languageOf(c));
        return [
          Text('${isolateLtr(invoice.number)}  ·  '
              '${priceText(c, invoice.amount, invoice.currency)}',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          DropdownButtonFormField<String>(
            initialValue: key,
            isExpanded: true,
            decoration: InputDecoration(labelText: c.l.subMethod),
            items: [
              for (final m in methods)
                DropdownMenuItem(value: m.key, child: Text(m.name(languageOf(c)))),
            ],
            onChanged: (v) => refresh(() => key = v ?? key),
          ),
          if (how.isNotEmpty) WrittenText(how, selectable: true),
          TextField(
              controller: reference,
              decoration: InputDecoration(labelText: c.l.subReference)),
          TextField(
              controller: note,
              minLines: 2,
              maxLines: 2,
              decoration: InputDecoration(labelText: c.l.subNote)),
          OutlinedButton.icon(
            icon: const Icon(Icons.attach_file, size: 16),
            label: Text(receipt?.name ?? c.l.invAttach),
            onPressed: () async {
              final picked = await FilePicker.platform.pickFiles(
                  type: FileType.custom,
                  allowedExtensions: const ['png', 'jpg', 'jpeg', 'pdf'],
                  withData: true);
              final file = picked?.files.firstOrNull;
              if (file == null || file.bytes == null || !c.mounted) return;
              if (file.size > _maxReceipt) {
                await showErrorDialog(c, c.l.invTooLarge);
                return;
              }
              refresh(() => receipt = file);
            },
          ),
        ];
      },
      submit: (c) async {
        if (reference.text.trim().isEmpty) {
          await showErrorDialog(c, c.l.invErrReference);
          return false;
        }
        final file = receipt;
        await send({
          'methodKey': key,
          'reference': reference.text.trim(),
          if (note.text.trim().isNotEmpty) 'note': note.text.trim(),
          if (file != null)
            'receipt': {
              'type': _receiptType(file.name),
              'data': base64Encode(file.bytes!),
            },
        });
        return true;
      },
    ),
  );
}

String _receiptType(String name) {
  final lower = name.toLowerCase();
  if (lower.endsWith('.pdf')) return 'application/pdf';
  return lower.endsWith('.png') ? 'image/png' : 'image/jpeg';
}

/// An image is shown; any other file is saved.
Future<void> showReceipt(
    BuildContext context, String number, Future<ReceiptFile> Function() load) async {
  try {
    final file = await load();
    if (!context.mounted) return;
    final type = file.contentType.split(';').first.trim();
    if (!type.startsWith('image/')) {
      saveFile(file.bytes, type, '$number.pdf');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isolateLtr(number)),
        content: SizedBox(
          width: 520,
          child: InteractiveViewer(child: Image.memory(Uint8List.fromList(file.bytes))),
        ),
        actions: [
          FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.l.ok)),
        ],
      ),
    );
  } catch (e) {
    if (context.mounted) await showErrorDialog(context, '$e');
  }
}

/// Marking an invoice paid when the owner has not said how they paid.
Future<bool> showApproveDialog(BuildContext context,
    {required SubscriptionInvoice invoice,
    required List<PayMethod> methods,
    required Future<void> Function(Map<String, dynamic> body) send}) {
  var key = methods.where((m) => !m.isGateway).firstOrNull?.key ?? methods.first.key;
  final reference = TextEditingController();
  return showFormDialog(
    context,
    FormDialog(
      title: context.l.invApprove,
      action: context.l.invApprove,
      fields: (c, refresh) => [
        Text(c.l.invApproveNoClaim(isolateLtr(invoice.number))),
        DropdownButtonFormField<String>(
          initialValue: key,
          isExpanded: true,
          decoration: InputDecoration(labelText: c.l.subMethod),
          items: [
            for (final m in methods)
              DropdownMenuItem(value: m.key, child: Text(m.name(languageOf(c)))),
          ],
          onChanged: (v) => key = v ?? key,
        ),
        TextField(
            controller: reference,
            decoration: InputDecoration(labelText: c.l.subReference)),
      ],
      submit: (c) async {
        if (reference.text.trim().isEmpty) {
          await showErrorDialog(c, c.l.invErrReference);
          return false;
        }
        await send({'methodKey': key, 'reference': reference.text.trim()});
        return true;
      },
    ),
  );
}

/// A method's names and instructions, in both languages.
Future<bool> showPayMethodDialog(BuildContext context,
    {PayMethod? method, required Future<void> Function(Map<String, dynamic> body) send}) {
  final nameEn = TextEditingController(text: method?.nameEn);
  final nameAr = TextEditingController(text: method?.nameAr);
  final howEn = TextEditingController(text: method?.instructionsEn);
  final howAr = TextEditingController(text: method?.instructionsAr);

  Widget field(TextEditingController controller, String label,
          {bool arabic = false, bool long = false}) =>
      TextField(
        controller: controller,
        minLines: long ? 3 : 1,
        maxLines: long ? 5 : 1,
        textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
        decoration: InputDecoration(labelText: label),
      );

  return showFormDialog(
    context,
    FormDialog(
      title: method == null ? context.l.invAddMethod : method.name(languageOf(context)),
      action: context.l.save,
      fields: (c, refresh) => [
        field(nameEn, c.l.invNameEn),
        field(nameAr, c.l.invNameAr, arabic: true),
        field(howEn, c.l.invHowEn, long: true),
        field(howAr, c.l.invHowAr, arabic: true, long: true),
      ],
      submit: (c) async {
        if (nameEn.text.trim().isEmpty && nameAr.text.trim().isEmpty) {
          await showErrorDialog(c, c.l.invErrName);
          return false;
        }
        await send({
          'name': {'en': nameEn.text.trim(), 'ar': nameAr.text.trim()},
          'instructions': {'en': howEn.text.trim(), 'ar': howAr.text.trim()},
        });
        return true;
      },
    ),
  );
}
