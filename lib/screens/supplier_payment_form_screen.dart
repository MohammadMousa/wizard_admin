import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/number_format.dart';
import '../utils/purchasing_ui.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/error_dialog.dart';
import '../widgets/framed_card.dart';
import '../widgets/wizard_filter_controls.dart';

/// Records a payment to a supplier. By default it settles the oldest unpaid
/// invoices first; you can also choose which invoices it pays.
class SupplierPaymentFormScreen extends StatefulWidget {
  final int? supplierId;
  const SupplierPaymentFormScreen({super.key, this.supplierId});

  @override
  State<SupplierPaymentFormScreen> createState() => _SupplierPaymentFormScreenState();
}

class _InvLine {
  final int receiptId;
  final Map<String, dynamic> row;
  final double unpaid;
  final TextEditingController pay = TextEditingController();
  _InvLine(this.receiptId, this.row, this.unpaid);
}

class _SupplierPaymentFormScreenState extends State<SupplierPaymentFormScreen> {
  static final _moneyPattern = RegExp(r'^\d+(\.\d{1,2})?$');
  static final _dayFmt = DateFormat('yyyy-MM-dd');

  // One reference per open form so a retry cannot pay twice.
  final String _clientRef = 'adm-${DateTime.now().millisecondsSinceEpoch}-${Random().nextInt(1 << 30)}';

  List<Map<String, dynamic>> _suppliers = [];
  int? _supplierId;
  bool _choose = false;
  String _method = 'BANK_TRANSFER';
  final _amount = TextEditingController();
  final _reference = TextEditingController();
  final _note = TextEditingController();
  final List<_InvLine> _lines = [];
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    _note.dispose();
    for (final x in _lines) {
      x.pay.dispose();
    }
    super.dispose();
  }

  void _redirectLogin() {
    context.read<AuthState>().logout();
    Navigator.of(context).pushReplacementNamed(Routes.login);
  }

  Future<void> _init() async {
    final token = context.read<AuthState>().token;
    if (token == null) {
      _redirectLogin();
      return;
    }
    try {
      final s = await ApiClient().getSuppliers(token, size: 100);
      if (!mounted) return;
      setState(() => _suppliers = ((s['items'] as List?) ?? const []).cast<Map<String, dynamic>>());
      if (widget.supplierId != null) await _pickSupplier(widget.supplierId);
      if (mounted) setState(() => _loading = false);
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        _redirectLogin();
        return;
      }
      if (mounted) {
        setState(() => _loading = false);
        await showErrorDialog(context, e.message);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        await showErrorDialog(context, e.toString());
      }
    }
  }

  Future<void> _pickSupplier(int? id) async {
    for (final x in _lines) {
      x.pay.dispose();
    }
    _lines.clear();
    setState(() => _supplierId = id);
    if (id == null) return;
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      final d = await ApiClient().getPayables(token, supplierId: id, includeSettled: true);
      final sup = ((d['suppliers'] as List?) ?? const []).cast<Map<String, dynamic>>();
      if (!mounted || sup.isEmpty) return;
      setState(() {
        for (final i in ((sup.first['invoices'] as List?) ?? const []).cast<Map<String, dynamic>>()) {
          final unpaid = (i['unpaid'] as num?)?.toDouble() ?? 0;
          if (unpaid <= 0) continue;
          _lines.add(_InvLine((i['goodsReceiptId'] as num).toInt(), i, unpaid));
        }
      });
    } on ApiException catch (e) {
      if (mounted) await showErrorDialog(context, e.message);
    }
  }

  double _allocated() {
    var t = 0.0;
    for (final x in _lines) {
      t += double.tryParse(x.pay.text.trim()) ?? 0;
    }
    return t;
  }

  static String _day(dynamic v) {
    try {
      return _dayFmt.format(DateTime.parse('$v').toLocal());
    } catch (_) {
      return '—';
    }
  }

  Future<void> _save() async {
    final l = context.l;
    if (_supplierId == null) {
      await showErrorDialog(context, l.payPickSupplier);
      return;
    }
    final amountText = _amount.text.trim();
    if (!_moneyPattern.hasMatch(amountText) || double.parse(amountText) <= 0) {
      await showErrorDialog(context, l.payBadAmount);
      return;
    }
    final amount = double.parse(amountText);
    List<Map<String, dynamic>>? allocations;
    if (_choose) {
      allocations = [];
      for (final x in _lines) {
        final t = x.pay.text.trim();
        if (t.isEmpty) continue;
        if (!_moneyPattern.hasMatch(t) || double.parse(t) <= 0 || double.parse(t) > x.unpaid + 0.005) {
          await showErrorDialog(context, l.payBadAllocation);
          return;
        }
        allocations.add({'goodsReceiptId': x.receiptId, 'amount': num.parse(t)});
      }
      if (_allocated() > amount + 0.005) {
        await showErrorDialog(context, l.payBadAllocation);
        return;
      }
    }
    final token = context.read<AuthState>().token;
    if (token == null) return;
    final body = <String, dynamic>{
      'supplierId': _supplierId,
      'amount': num.parse(amountText),
      'method': _method,
      if (_reference.text.trim().isNotEmpty) 'reference': _reference.text.trim(),
      if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
      if (allocations != null && allocations.isNotEmpty) 'allocations': allocations,
      'clientRef': _clientRef,
    };
    setState(() => _saving = true);
    try {
      final r = await ApiClient().createSupplierPayment(token, body);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(r['alreadySaved'] == true ? l.payAlreadySaved : l.paySaved)));
      Navigator.of(context).pop();
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        _redirectLogin();
        return;
      }
      if (mounted) await showErrorDialog(context, e.message);
    } catch (e) {
      if (mounted) await showErrorDialog(context, 'Save failed: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = context.l;
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSidebar(currentRoute: Routes.supplierPayments),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: EdgeInsets.fromLTRB(pagePad(context), 24, pagePad(context), 100),
                    children: [
                      Text(l.payRecord,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text(l.payHint, style: TextStyle(fontSize: 13, color: scheme.outline)),
                      const SizedBox(height: 16),
                      FramedCard(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
                            WizardFilterDropdown<int?>(
                              value: _supplierId,
                              hint: l.poSelectSupplier,
                              items: [
                                DropdownMenuItem(value: null, child: Text(l.poSelectSupplier)),
                                for (final s in _suppliers)
                                  DropdownMenuItem(value: (s['id'] as num).toInt(), child: Text('${s['name']}')),
                              ],
                              onChanged: _pickSupplier,
                            ),
                            WizardFilterDropdown<String>(
                              value: _method,
                              hint: l.payMethod,
                              items: [
                                for (final m in kPaymentMethods)
                                  DropdownMenuItem(value: m, child: Text(paymentMethodLabel(context, m))),
                              ],
                              onChanged: (v) => setState(() => _method = v ?? 'BANK_TRANSFER'),
                            ),
                            SizedBox(
                              width: 160,
                              child: TextField(
                                controller: _amount,
                                textDirection: TextDirection.ltr,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                onChanged: (_) => setState(() {}),
                                decoration: InputDecoration(labelText: l.payAmount),
                              ),
                            ),
                          ]),
                          const SizedBox(height: 12),
                          Wrap(spacing: 12, runSpacing: 12, children: [
                            SizedBox(
                              width: 240,
                              child: TextField(
                                controller: _reference,
                                decoration: InputDecoration(labelText: l.payReference),
                              ),
                            ),
                            SizedBox(
                              width: 380,
                              child: TextField(controller: _note, decoration: InputDecoration(labelText: l.note)),
                            ),
                          ]),
                        ]),
                      ),
                      const SizedBox(height: 16),
                      FramedCard(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          SegmentedButton<bool>(
                            segments: [
                              ButtonSegment(value: false, label: Text(l.payHowOldest)),
                              ButtonSegment(value: true, label: Text(l.payHowChoose)),
                            ],
                            selected: {_choose},
                            showSelectedIcon: false,
                            onSelectionChanged: (s) => setState(() => _choose = s.first),
                          ),
                          if (_choose) ...[
                            const SizedBox(height: 12),
                            if (_supplierId == null)
                              Text(l.payPickSupplier, style: TextStyle(color: scheme.outline))
                            else if (_lines.isEmpty)
                              Text(l.payNoInvoices, style: TextStyle(color: scheme.outline))
                            else ...[
                              for (final x in _lines)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Row(children: [
                                    Expanded(
                                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                        Text('${x.row['supplierInvoiceNo'] ?? '#${x.receiptId}'}'),
                                        Text(
                                          '${l.payReceivedOn}: ${_day(x.row['receivedAt'])}   ·   ${l.payDue}: ${_day(x.row['dueDate'])}'
                                          '   ·   ${l.payUnpaid}: ${fmtMoney(x.unpaid)}',
                                          style: TextStyle(fontSize: 12, color: scheme.outline),
                                        ),
                                      ]),
                                    ),
                                    SizedBox(
                                      width: 130,
                                      child: TextField(
                                        controller: x.pay,
                                        textDirection: TextDirection.ltr,
                                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                        onChanged: (_) => setState(() {}),
                                        decoration: InputDecoration(labelText: l.payAllocate, isDense: true),
                                      ),
                                    ),
                                  ]),
                                ),
                              const Divider(),
                              Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: Text('${l.payAllocated}: ${fmtMoney(_allocated())}',
                                    style: const TextStyle(fontWeight: FontWeight.w700)),
                              ),
                            ],
                          ],
                        ]),
                      ),
                      const SizedBox(height: 16),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: FilledButton(
                          onPressed: _saving ? null : _save,
                          child: _saving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : Text(l.payRecord),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
