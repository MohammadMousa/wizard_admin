import 'dart:math';

import 'package:flutter/material.dart';

import '../l10n/l10n_ext.dart';
import '../models/subscription.dart';
import '../utils/locale_format.dart';
import '../utils/number_format.dart';
import '../utils/subscription_text.dart';
import 'error_dialog.dart';

/// A form in a dialog. [submit] sends it and returns true to close; it returns
/// false to stay open (a check failed, or the user did not confirm). An error
/// from the server shows in a dialog and the form stays.
class _FormDialog extends StatefulWidget {
  final String title;
  final String action;
  final List<Widget> Function(BuildContext context, void Function(VoidCallback) refresh) fields;
  final Future<bool> Function(BuildContext context) submit;
  const _FormDialog(
      {required this.title, required this.action, required this.fields, required this.submit});

  @override
  State<_FormDialog> createState() => _FormDialogState();
}

class _FormDialogState extends State<_FormDialog> {
  bool _saving = false;

  Future<void> _submit() async {
    setState(() => _saving = true);
    try {
      final done = await widget.submit(context);
      if (!mounted) return;
      if (done) {
        Navigator.pop(context, true);
      } else {
        setState(() => _saving = false);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      await showErrorDialog(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_saving,
        child: AlertDialog(
          title: Text(widget.title),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: AbsorbPointer(
                absorbing: _saving,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final field in widget.fields(context, setState))
                      Padding(padding: const EdgeInsets.only(top: 6, bottom: 6), child: field),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: _saving ? null : () => Navigator.pop(context, false),
                child: Text(context.l.cancel)),
            FilledButton(
              onPressed: _saving ? null : _submit,
              child: _saving
                  ? const SizedBox(
                      width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(widget.action),
            ),
          ],
        ),
      );
}

Future<bool> _show(BuildContext context, Widget dialog) async =>
    await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => dialog) ==
    true;

Future<bool> confirmDialog(BuildContext context,
    {required String title, required String message, required String action}) async {
  return await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.l.cancel)),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
          ],
        ),
      ) ==
      true;
}

TextField _text(TextEditingController c, String label,
        {String? help, bool number = false, int? lines}) =>
    TextField(
      controller: c,
      minLines: lines,
      maxLines: lines ?? 1,
      keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : null,
      textDirection: number ? TextDirection.ltr : null,
      decoration: InputDecoration(labelText: label, helperText: help, helperMaxLines: 3),
    );

DropdownButtonFormField<T> _dropdown<T>(
        String label, T value, List<DropdownMenuItem<T>> items, ValueChanged<T?> changed) =>
    DropdownButtonFormField<T>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: items,
      onChanged: changed,
    );

/// Plans a company may be given: the offered ones, and the one it already has.
List<SubscriptionPlan> _choices(List<SubscriptionPlan> plans, int? current) =>
    [for (final p in plans) if (p.offered || p.id == current) p];

String _number(num? v) => v == null ? '' : (v == v.roundToDouble() ? '${v.round()}' : '$v');

/// Empty -> null; anything that is not a number -> [invalid].
const Object invalid = Object();

Object? parseAmount(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  final v = double.tryParse(text);
  if (v == null || v < 0) return invalid;
  return v;
}

Object? parseWhole(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  final v = int.tryParse(text);
  if (v == null || v < 0) return invalid;
  return v;
}

Future<bool> showTrialDialog(BuildContext context,
    {required List<SubscriptionPlan> plans,
    required Future<void> Function(Map<String, dynamic> body) send}) {
  int? planId;
  final days = TextEditingController();
  return _show(
    context,
    _FormDialog(
      title: context.l.subStartTrial,
      action: context.l.subStartTrial,
      fields: (c, refresh) => [
        _dropdown<int?>(c.l.subPlan, planId, [
          DropdownMenuItem(value: null, child: Text(c.l.subDefaultTrialPlan)),
          for (final p in _choices(plans, null))
            DropdownMenuItem(value: p.id, child: Text(p.name)),
        ], (v) => planId = v),
        _text(days, c.l.subDays, help: c.l.subTrialDaysHelp, number: true),
      ],
      submit: (c) async {
        final length = parseWhole(days.text);
        if (length == invalid) {
          await showErrorDialog(c, c.l.subErrWhole);
          return false;
        }
        await send({if (planId != null) 'planId': planId, if (length != null) 'days': length});
        return true;
      },
    ),
  );
}

/// The plan, own prices and own limits. Only what changed is sent.
Future<bool> showTermsDialog(BuildContext context,
    {required SubscriptionDetail detail,
    required List<SubscriptionPlan> plans,
    required Future<void> Function(Map<String, dynamic> body) send}) {
  final startPlan = detail.summary.next?.planId;
  int? planId = startPlan;
  final monthly = TextEditingController(text: _number(detail.ownMonthlyPrice));
  final annual = TextEditingController(text: _number(detail.ownAnnualPrice));
  var ownLimits = detail.ownLimits;
  final branches = TextEditingController(text: _number(detail.ownBranchLimit));
  final tills = TextEditingController(text: _number(detail.ownTillLimit));
  var applyNow = false;
  return _show(
    context,
    _FormDialog(
      title: context.l.subChangeTerms,
      action: context.l.save,
      fields: (c, refresh) => [
        _dropdown<int?>(c.l.subPlan, planId, [
          for (final p in _choices(plans, startPlan))
            DropdownMenuItem(value: p.id, child: Text(p.name)),
        ], (v) => planId = v),
        _text(monthly, c.l.subOwnMonthly, help: c.l.subOwnPriceHelp, number: true),
        _text(annual, c.l.subOwnAnnual, help: c.l.subOwnPriceHelp, number: true),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(c.l.subOwnLimits),
          value: ownLimits,
          onChanged: (v) => refresh(() => ownLimits = v),
        ),
        if (ownLimits) ...[
          _text(branches, c.l.subBranchLimit, help: c.l.subLimitHelp, number: true),
          _text(tills, c.l.subTillLimit, help: c.l.subLimitHelp, number: true),
        ],
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(c.l.subApplyNow),
          subtitle: Text(applyNow ? c.l.subApplyNowOn : c.l.subApplyNowOff),
          value: applyNow,
          onChanged: (v) => refresh(() => applyNow = v),
        ),
      ],
      submit: (c) async {
        final m = parseAmount(monthly.text);
        final a = parseAmount(annual.text);
        final b = parseWhole(branches.text);
        final t = parseWhole(tills.text);
        if (m == invalid || a == invalid) {
          await showErrorDialog(c, c.l.subErrAmount);
          return false;
        }
        if (ownLimits && (b == invalid || t == invalid)) {
          await showErrorDialog(c, c.l.subErrWhole);
          return false;
        }
        final body = <String, dynamic>{
          if (planId != startPlan) 'planId': planId,
          if (m != detail.ownMonthlyPrice) 'ownMonthlyPrice': m,
          if (a != detail.ownAnnualPrice) 'ownAnnualPrice': a,
          if (ownLimits != detail.ownLimits) 'ownLimits': ownLimits,
          if (ownLimits && (b != detail.ownBranchLimit || !detail.ownLimits)) 'ownBranchLimit': b,
          if (ownLimits && (t != detail.ownTillLimit || !detail.ownLimits)) 'ownTillLimit': t,
          if (applyNow) 'applyNow': true,
        };
        if (body.isEmpty) {
          await showErrorDialog(c, c.l.payNothingToSave);
          return false;
        }
        await send(body);
        return true;
      },
    ),
  );
}

String _newClientRef() {
  final random = Random.secure();
  return List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join();
}

/// Records a payment made outside Wizard. Nothing is charged or moved.
Future<bool> showPaymentDialog(BuildContext context,
    {required SubscriptionDetail detail,
    required String companyName,
    required List<SubscriptionPlan> plans,
    required Future<bool> Function(Map<String, dynamic> body) send}) {
  // One reference per opened form: sending it again cannot record it twice.
  final clientRef = _newClientRef();
  var billing = 'MONTHLY';
  int? planId;
  final needsPlan = !detail.summary.hasSubscription;
  final amount = TextEditingController();
  final currency = TextEditingController();
  var method = paymentMethodCodes.first;
  DateTime? paidOn;
  final reference = TextEditingController();
  final note = TextEditingController();
  var alreadySaved = false;

  String listPrice(BuildContext c) {
    final next = detail.summary.next;
    final chosen = planId == null ? null : plans.where((p) => p.id == planId).firstOrNull;
    final annualBilling = billing == 'ANNUAL';
    if (chosen != null) {
      return priceText(
          c, annualBilling ? chosen.annualPrice : chosen.monthlyPrice, chosen.currency);
    }
    if (next == null) return '—';
    return priceText(c, annualBilling ? next.annualPrice : next.monthlyPrice, next.currency);
  }

  return _show(
    context,
    _FormDialog(
      title: context.l.subRecordPayment,
      action: context.l.subRecordPayment,
      fields: (c, refresh) => [
        Text(c.l.subPaymentOutside,
            style: TextStyle(fontSize: 12, color: Theme.of(c).colorScheme.outline)),
        _dropdown<String>(c.l.subBilling, billing, [
          DropdownMenuItem(value: 'MONTHLY', child: Text(c.l.subMonthly)),
          DropdownMenuItem(value: 'ANNUAL', child: Text(c.l.subAnnual)),
        ], (v) => refresh(() => billing = v ?? billing)),
        _dropdown<int?>(c.l.subPlan, planId, [
          if (!needsPlan) DropdownMenuItem(value: null, child: Text(c.l.subKeepPlan)),
          if (needsPlan) DropdownMenuItem(value: null, child: Text(c.l.subChoosePlan)),
          for (final p in _choices(plans, detail.summary.next?.planId))
            DropdownMenuItem(value: p.id, child: Text(p.name)),
        ], (v) => refresh(() => planId = v)),
        _text(amount, c.l.subAmount, help: c.l.subListPrice(listPrice(c)), number: true),
        _text(currency, c.l.subCurrencyOptional, help: c.l.subCurrencyHelp),
        _dropdown<String>(c.l.subMethod, method, [
          for (final m in paymentMethodCodes)
            DropdownMenuItem(value: m, child: Text(paymentMethodText(c, m))),
        ], (v) => method = v ?? method),
        OutlinedButton.icon(
          icon: const Icon(Icons.calendar_today_outlined, size: 16),
          label: Text('${c.l.subPaidOn}: '
              '${paidOn == null ? c.l.subToday : dayText(c, paidOn!.toIso8601String())}'),
          onPressed: () async {
            final now = DateTime.now();
            final picked = await showDatePicker(
              context: c,
              initialDate: paidOn ?? now,
              firstDate: DateTime(now.year - 2, now.month, now.day),
              lastDate: now,
            );
            if (picked != null) refresh(() => paidOn = picked);
          },
        ),
        _text(reference, c.l.subReference),
        _text(note, c.l.subNote, lines: 2),
      ],
      submit: (c) async {
        final value = parseAmount(amount.text);
        final code = currency.text.trim().toUpperCase();
        if (value == null || value == invalid) {
          await showErrorDialog(c, c.l.subErrAmount);
          return false;
        }
        if (needsPlan && planId == null) {
          await showErrorDialog(c, c.l.subChoosePlan);
          return false;
        }
        if (code.isNotEmpty && !RegExp(r'^[A-Z]{3}$').hasMatch(code)) {
          await showErrorDialog(c, c.l.errCompanyCurrency);
          return false;
        }
        final shownCurrency = code.isNotEmpty
            ? code
            : (plans.where((p) => p.id == planId).firstOrNull?.currency ??
                detail.summary.next?.currency ??
                '');
        // A recorded payment is never edited, so it is read back first.
        final ok = await confirmDialog(c,
            title: c.l.subRecordPayment,
            message: c.l.subConfirmPayment(
                isolate('${fmtMoney(value)} ${currencyLabel(shownCurrency, languageOf(c))}'),
                billingText(c, billing),
                isolate(companyName)),
            action: c.l.confirm);
        if (!ok || !c.mounted) return false;
        alreadySaved = await send({
          'clientRef': clientRef,
          'billing': billing,
          'amount': value,
          'method': method,
          if (code.isNotEmpty) 'currency': code,
          if (planId != null) 'planId': planId,
          if (paidOn != null) 'paidOn': paidOn!.toIso8601String().substring(0, 10),
          if (reference.text.trim().isNotEmpty) 'reference': reference.text.trim(),
          if (note.text.trim().isNotEmpty) 'note': note.text.trim(),
        });
        if (alreadySaved && c.mounted) {
          await showErrorDialog(c, c.l.subAlreadyRecorded, title: c.l.subRecordPayment);
        }
        return true;
      },
    ),
  );
}

/// Asks why before an action that the history keeps a reason for.
Future<bool> showReasonDialog(BuildContext context,
    {required String title,
    required String message,
    required String action,
    required Future<void> Function(String reason) send}) {
  final reason = TextEditingController();
  return _show(
    context,
    _FormDialog(
      title: title,
      action: action,
      fields: (c, refresh) => [
        Text(message),
        _text(reason, c.l.subReason, lines: 2),
      ],
      submit: (c) async {
        if (reason.text.trim().isEmpty) {
          await showErrorDialog(c, c.l.subErrReason);
          return false;
        }
        await send(reason.text.trim());
        return true;
      },
    ),
  );
}

Future<bool> showExtendDialog(BuildContext context,
    {required Future<void> Function(int days, String reason) send}) {
  final days = TextEditingController();
  final reason = TextEditingController();
  return _show(
    context,
    _FormDialog(
      title: context.l.subExtend,
      action: context.l.subExtend,
      fields: (c, refresh) => [
        Text(c.l.subExtendHelp),
        _text(days, c.l.subDays, number: true),
        _text(reason, c.l.subReason, lines: 2),
      ],
      submit: (c) async {
        final length = parseWhole(days.text);
        if (length is! int || length < 1 || length > 365) {
          await showErrorDialog(c, c.l.subErrDays);
          return false;
        }
        if (reason.text.trim().isEmpty) {
          await showErrorDialog(c, c.l.subErrReason);
          return false;
        }
        await send(length, reason.text.trim());
        return true;
      },
    ),
  );
}

/// A new plan, or the changed fields of [plan].
Future<bool> showPlanDialog(BuildContext context,
    {SubscriptionPlan? plan, required Future<void> Function(Map<String, dynamic> body) send}) {
  final name = TextEditingController(text: plan?.name ?? '');
  final monthly = TextEditingController(text: _number(plan?.monthlyPrice));
  final annual = TextEditingController(text: _number(plan?.annualPrice));
  final currency = TextEditingController(text: plan?.currency ?? 'EGP');
  final branches = TextEditingController(text: _number(plan?.branchLimit));
  final tills = TextEditingController(text: _number(plan?.tillLimit));
  var offered = plan?.offered ?? true;
  return _show(
    context,
    _FormDialog(
      title: plan == null ? context.l.subNewPlan : context.l.subEditPlan,
      action: context.l.save,
      fields: (c, refresh) => [
        if (plan != null)
          Text(c.l.subPlanEditNote,
              style: TextStyle(fontSize: 12, color: Theme.of(c).colorScheme.outline)),
        _text(name, c.l.subPlanName),
        _text(monthly, c.l.subMonthlyPrice, help: c.l.subAgreedHelp, number: true),
        _text(annual, c.l.subAnnualPrice, help: c.l.subAgreedHelp, number: true),
        _text(currency, c.l.companyCurrency),
        _text(branches, c.l.subBranchLimit, help: c.l.subLimitHelp, number: true),
        _text(tills, c.l.subTillLimit, help: c.l.subLimitHelp, number: true),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(c.l.subOffered),
          value: offered,
          onChanged: (v) => refresh(() => offered = v),
        ),
      ],
      submit: (c) async {
        final title = name.text.trim();
        final code = currency.text.trim().toUpperCase();
        final m = parseAmount(monthly.text);
        final a = parseAmount(annual.text);
        final b = parseWhole(branches.text);
        final t = parseWhole(tills.text);
        String? problem;
        if (title.isEmpty) problem = c.l.subErrPlanName;
        if (m == invalid || a == invalid) problem = c.l.subErrAmount;
        if (b == invalid || t == invalid) problem = c.l.subErrWhole;
        if (!RegExp(r'^[A-Z]{3}$').hasMatch(code)) problem = c.l.errCompanyCurrency;
        if (problem != null) {
          await showErrorDialog(c, problem);
          return false;
        }
        final all = <String, dynamic>{
          'name': title,
          'monthlyPrice': m,
          'annualPrice': a,
          'currency': code,
          'branchLimit': b,
          'tillLimit': t,
          'offered': offered,
        };
        if (plan != null) {
          final before = <String, dynamic>{
            'name': plan.name,
            'monthlyPrice': plan.monthlyPrice,
            'annualPrice': plan.annualPrice,
            'currency': plan.currency,
            'branchLimit': plan.branchLimit,
            'tillLimit': plan.tillLimit,
            'offered': plan.offered,
          };
          all.removeWhere((key, value) => before[key] == value);
          if (all.isEmpty) {
            await showErrorDialog(c, c.l.payNothingToSave);
            return false;
          }
        }
        await send(all);
        return true;
      },
    ),
  );
}
