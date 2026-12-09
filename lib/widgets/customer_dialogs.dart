import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/localized_name.dart';
import '../utils/locale_format.dart';
import 'accounting_ui.dart';
import 'error_dialog.dart';
import 'wizard_date_picker.dart';

/// A customer's name in the interface language.
String customerName(Map<String, dynamic> c) => nameInUi(c['name'], c['nameAr']);

String customerMethodLabel(Object? method, BuildContext context) {
  final l = context.l;
  return switch (method) {
    'CASH' => l.custMethodCash,
    'BANK_TRANSFER' => l.custMethodBank,
    'CHEQUE' => l.custMethodCheque,
    'CARD' => l.custMethodCard,
    _ => l.custMethodOther,
  };
}

/// Asks for a payment received from [customer] and records it. True if saved.
Future<bool> receiveCustomerPayment(BuildContext context, Map<String, dynamic> customer) async {
  final token = context.read<AuthState>().token;
  if (token == null) return false;
  var accounts = <Map<String, dynamic>>[];
  try {
    accounts = (await ApiClient().getTreasuryAccounts(token)).where((a) => a['active'] == true).toList();
  } catch (_) {} // no permission to see accounts: the payment is simply not filed in one
  if (!context.mounted) return false;
  final body = await showDialog<Map<String, dynamic>>(
    context: context,
    builder: (_) => _PaymentDialog(customer: customer, accounts: accounts),
  );
  if (body == null || !context.mounted) return false;
  return _run(context, () => ApiClient().createCustomerPayment(token, body));
}

/// Asks for a balance adjustment (a note is required). True if saved.
Future<bool> adjustCustomerBalance(BuildContext context, Map<String, dynamic> customer) async {
  final token = context.read<AuthState>().token;
  if (token == null) return false;
  final body = await showDialog<Map<String, dynamic>>(
    context: context,
    builder: (_) => _AdjustmentDialog(customer: customer),
  );
  if (body == null || !context.mounted) return false;
  return _run(context, () => ApiClient().createCustomerAdjustment(token, body));
}

Future<bool> _run(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.l.saved)));
    }
    return true;
  } on ApiException catch (e) {
    if (context.mounted) await showErrorDialog(context, e.message);
  } catch (e) {
    if (context.mounted) await showErrorDialog(context, '$e');
  }
  return false;
}

Widget _owedLine(BuildContext context, Map<String, dynamic> customer) {
  final owed = (customer['owed'] as num?) ?? 0;
  return Text('${isolate(customerName(customer))} · ${context.l.custOwed}: ${riyalSignedText(owed)}',
      style: const TextStyle(fontWeight: FontWeight.w600));
}

class _PaymentDialog extends StatefulWidget {
  final Map<String, dynamic> customer;
  final List<Map<String, dynamic>> accounts;
  const _PaymentDialog({required this.customer, required this.accounts});

  @override
  State<_PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends State<_PaymentDialog> {
  // One reference per dialog, so pressing Save twice records the payment once.
  final _clientRef = 'portal-${DateTime.now().microsecondsSinceEpoch}';
  String _method = 'CASH';
  int? _accountId;
  DateTime _date = DateTime.now();
  late final _amount = TextEditingController(text: _suggested());
  final _reference = TextEditingController();
  final _note = TextEditingController();
  String? _amountError;

  /// What the customer owes, as the amount to take.
  String _suggested() {
    final owed = (widget.customer['owed'] as num?) ?? 0;
    return owed > 0 ? owed.toStringAsFixed(2) : '';
  }

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    _note.dispose();
    super.dispose();
  }

  void _submit() {
    final amount = parseAmount(_amount.text);
    setState(() => _amountError = (amount == null || amount <= 0) ? context.l.amountInvalid : null);
    if (_amountError != null) return;
    Navigator.pop(context, {
      'clientRef': _clientRef,
      'customerId': widget.customer['id'],
      'amount': amount,
      'method': _method,
      'occurredAt': DateFormat('yyyy-MM-dd').format(_date),
      if (_accountId != null) 'treasuryAccountId': _accountId,
      if (_reference.text.trim().isNotEmpty) 'reference': _reference.text.trim(),
      if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return AlertDialog(
      title: Text(l.receivePayment),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            _owedLine(context, widget.customer),
            const SizedBox(height: 12),
            TextField(
              controller: _amount,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: l.amount, errorText: _amountError),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _method,
              decoration: InputDecoration(labelText: l.custPaymentMethod),
              items: [
                for (final m in const ['CASH', 'BANK_TRANSFER', 'CHEQUE', 'CARD', 'OTHER'])
                  DropdownMenuItem(value: m, child: Text(customerMethodLabel(m, context))),
              ],
              onChanged: (v) => setState(() => _method = v ?? _method),
            ),
            if (widget.accounts.isNotEmpty) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<int?>(
                initialValue: _accountId,
                decoration: InputDecoration(labelText: l.custTreasuryAccount, helperText: l.custTreasuryHint, helperMaxLines: 2),
                items: [
                  DropdownMenuItem<int?>(value: null, child: Text(l.none)),
                  for (final a in widget.accounts)
                    DropdownMenuItem<int?>(value: (a['id'] as num).toInt(), child: Text(treasuryName(a))),
                ],
                onChanged: (v) => setState(() => _accountId = v),
              ),
            ],
            const SizedBox(height: 12),
            InkWell(
              onTap: () async {
                final d = await showWizardDatePicker(context, initial: _date, allowFuture: true);
                if (d != null) setState(() => _date = d);
              },
              child: InputDecorator(
                decoration: InputDecoration(
                    labelText: l.date, suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18)),
                child: Text(DateFormat('yyyy-MM-dd').format(_date)),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _reference,
              maxLength: 100,
              decoration: InputDecoration(labelText: l.ledgerReference, counterText: ''),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              maxLength: 500,
              decoration: InputDecoration(labelText: l.note, counterText: ''),
            ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.cancel)),
        FilledButton(onPressed: _submit, child: Text(l.save)),
      ],
    );
  }
}

class _AdjustmentDialog extends StatefulWidget {
  final Map<String, dynamic> customer;
  const _AdjustmentDialog({required this.customer});

  @override
  State<_AdjustmentDialog> createState() => _AdjustmentDialogState();
}

class _AdjustmentDialogState extends State<_AdjustmentDialog> {
  bool _owesMore = true;
  final _amount = TextEditingController();
  final _note = TextEditingController();
  String? _amountError;
  String? _noteError;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _submit() {
    final l = context.l;
    final amount = parseAmount(_amount.text);
    setState(() {
      _amountError = (amount == null || amount <= 0) ? l.amountInvalid : null;
      _noteError = _note.text.trim().isEmpty ? l.custAdjustNoteRequired : null;
    });
    if (_amountError != null || _noteError != null) return;
    Navigator.pop(context, {
      'customerId': widget.customer['id'],
      'amount': _owesMore ? amount : -amount!,
      'note': _note.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return AlertDialog(
      title: Text(l.adjustBalance),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            _owedLine(context, widget.customer),
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: true, label: Text(l.custOwesMore)),
                ButtonSegment(value: false, label: Text(l.custOwesLess)),
              ],
              selected: {_owesMore},
              onSelectionChanged: (s) => setState(() => _owesMore = s.first),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amount,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: l.amount, errorText: _amountError),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              maxLength: 500,
              maxLines: 2,
              decoration: InputDecoration(labelText: l.custAdjustNote, errorText: _noteError, counterText: ''),
            ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.cancel)),
        FilledButton(onPressed: _submit, child: Text(l.save)),
      ],
    );
  }
}

/// The add/edit form for a customer. Returns the request body, or null.
class CustomerDialog extends StatefulWidget {
  final Map<String, dynamic>? existing;
  const CustomerDialog({super.key, this.existing});

  @override
  State<CustomerDialog> createState() => _CustomerDialogState();
}

class _CustomerDialogState extends State<CustomerDialog> {
  static const _fields = ['name', 'nameAr', 'phone', 'email', 'creditLimit', 'paymentTermsDays', 'note'];
  late final Map<String, TextEditingController> _c;
  late bool _active;
  String? _nameError;
  String? _limitError;
  String? _termsError;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _c = {
      for (final f in _fields)
        f: TextEditingController(
            text: e?[f] == null ? '' : (f == 'creditLimit' ? (e![f] as num).toStringAsFixed(2) : '${e![f]}'))
    };
    _active = e == null ? true : e['active'] == true;
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _submit() {
    final l = context.l;
    final name = _c['name']!.text.trim();
    final limitText = _c['creditLimit']!.text.trim();
    final limit = limitText.isEmpty ? null : parseAmount(limitText);
    final termsText = _c['paymentTermsDays']!.text.trim();
    final terms = termsText.isEmpty ? null : int.tryParse(termsText);
    setState(() {
      _nameError = name.isEmpty ? l.nameRequired : null;
      _limitError = (limitText.isNotEmpty && (limit == null || limit < 0)) ? l.custLimitInvalid : null;
      _termsError = (termsText.isNotEmpty && (terms == null || terms < 0 || terms > 3650)) ? l.custTermsInvalid : null;
    });
    if (_nameError != null || _limitError != null || _termsError != null) return;
    // Empty fields are sent empty, so editing a customer can clear them.
    Navigator.pop(context, {
      'name': name,
      'nameAr': _c['nameAr']!.text.trim(),
      'phone': _c['phone']!.text.trim(),
      'email': _c['email']!.text.trim(),
      'creditLimit': limit,
      'paymentTermsDays': terms,
      'note': _c['note']!.text.trim(),
      'active': _active,
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    Widget field(String key, String label,
            {String? error, TextInputType? type, int lines = 1, bool ltr = false, bool rtl = false, String? helper, int? max}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: ContentDirection(
            controller: _c[key]!,
            builder: (_, dir) => TextField(
              controller: _c[key],
              keyboardType: type,
              maxLines: lines,
              maxLength: max,
              textDirection: ltr ? TextDirection.ltr : (rtl ? TextDirection.rtl : dir),
              decoration: InputDecoration(
                  labelText: label, errorText: error, helperText: helper, helperMaxLines: 3, counterText: ''),
            ),
          ),
        );
    return AlertDialog(
      title: Text(widget.existing == null ? l.newCustomer : l.editCustomer),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            field('name', l.name, error: _nameError, max: 150),
            field('nameAr', l.nameArOptional, rtl: true, max: 150),
            field('phone', l.phone, type: TextInputType.phone, ltr: true, max: 40),
            field('email', l.email, type: TextInputType.emailAddress, ltr: true, max: 255),
            field('creditLimit', l.custCreditLimit,
                error: _limitError,
                type: const TextInputType.numberWithOptions(decimal: true),
                ltr: true,
                helper: l.custCreditLimitHint),
            field('paymentTermsDays', l.paymentTermsDays,
                error: _termsError, type: TextInputType.number, ltr: true),
            field('note', l.notes, lines: 2, max: 500),
            if (widget.existing != null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l.active),
                value: _active,
                onChanged: (v) => setState(() => _active = v),
              ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.cancel)),
        FilledButton(onPressed: _submit, child: Text(l.save)),
      ],
    );
  }
}
