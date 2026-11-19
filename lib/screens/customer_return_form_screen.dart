import 'dart:math';

import 'package:flutter/material.dart';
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

/// Takes items back from a paid order: what can still be returned, a reason,
/// how to refund and whether the goods go back on the shelf.
class CustomerReturnFormScreen extends StatefulWidget {
  final String orderId;
  const CustomerReturnFormScreen({super.key, required this.orderId});

  @override
  State<CustomerReturnFormScreen> createState() => _CustomerReturnFormScreenState();
}

class _CrLine {
  final int productId;
  final Map<String, dynamic> row;
  final bool byWeight;
  final double returnable;
  final TextEditingController qty = TextEditingController();
  _CrLine(this.productId, this.row, this.byWeight, this.returnable);
}

class _CustomerReturnFormScreenState extends State<CustomerReturnFormScreen> {
  static final _wholePattern = RegExp(r'^\d+$');
  static final _decimalPattern = RegExp(r'^\d+(\.\d{1,3})?$');

  // One reference per open form so a retry cannot return the items twice.
  final String _clientRef = 'adm-${DateTime.now().millisecondsSinceEpoch}-${Random().nextInt(1 << 30)}';

  Map<String, dynamic>? _info;
  final List<_CrLine> _lines = [];
  String? _reason;
  String _refundMethod = 'ORIGINAL';
  bool _restock = true;
  final _note = TextEditingController();
  bool _loading = true;
  bool _saving = false;

  bool get _paidInCash => _info?['paidInCash'] == true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _note.dispose();
    for (final x in _lines) {
      x.qty.dispose();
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
      final info = await ApiClient().getOrderReturnInfo(token, widget.orderId);
      if (!mounted) return;
      setState(() {
        _info = info;
        _refundMethod = info['paidInCash'] == true ? 'CASH' : 'ORIGINAL';
        for (final it in ((info['lines'] as List?) ?? const []).cast<Map<String, dynamic>>()) {
          final rem = (it['returnableQuantity'] as num?)?.toDouble() ?? 0;
          if (rem <= 0) continue;
          _lines.add(_CrLine((it['productId'] as num).toInt(), it, it['soldByWeight'] == true, rem));
        }
        _loading = false;
      });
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

  Future<void> _save() async {
    final l = context.l;
    if (_info?['status'] != 'PAID') {
      await showErrorDialog(context, l.crOnlyPaid);
      return;
    }
    if (_reason == null) {
      await showErrorDialog(context, l.crPickReason);
      return;
    }
    final used = _lines.where((x) => x.qty.text.trim().isNotEmpty).toList();
    if (used.isEmpty) {
      await showErrorDialog(context, l.crNothing);
      return;
    }
    for (final x in used) {
      final q = x.qty.text.trim();
      final ok = x.byWeight ? _decimalPattern.hasMatch(q) : _wholePattern.hasMatch(q);
      if (!ok || double.parse(q) <= 0) {
        await showErrorDialog(context, l.crBadQty);
        return;
      }
      if (double.parse(q) > x.returnable + 0.0005) {
        await showErrorDialog(context, l.crOverQty);
        return;
      }
    }
    final token = context.read<AuthState>().token;
    if (token == null) return;
    final body = <String, dynamic>{
      'reason': _reason,
      'refundMethod': _refundMethod,
      'restock': _restock,
      if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
      'clientRef': _clientRef,
      'lines': [
        for (final x in used) {'productId': x.productId, 'quantity': num.parse(x.qty.text.trim())},
      ],
    };
    setState(() => _saving = true);
    try {
      final r = await ApiClient().createOrderReturn(token, widget.orderId, body);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(r['alreadySaved'] == true ? l.crAlreadySaved : l.crSaved)));
      Navigator.of(context).pushReplacementNamed(Routes.customerReturns);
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
          const AdminSidebar(currentRoute: Routes.customerReturns),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: EdgeInsets.fromLTRB(pagePad(context), 24, pagePad(context), 100),
                    children: [
                      Text(l.crStartTitle,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      if (_info != null) ...[
                        const SizedBox(height: 4),
                        Text('${l.crInvoice}: ${_info!['invoiceNumber'] ?? widget.orderId}',
                            style: TextStyle(fontSize: 13, color: scheme.outline)),
                      ],
                      const SizedBox(height: 16),
                      FramedCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                WizardFilterDropdown<String?>(
                                  value: _reason,
                                  hint: l.crSelectReason,
                                  items: [
                                    DropdownMenuItem(value: null, child: Text(l.crSelectReason)),
                                    for (final r in kCustomerReturnReasons)
                                      DropdownMenuItem(value: r, child: Text(customerReturnReasonLabel(context, r))),
                                  ],
                                  onChanged: (v) => setState(() => _reason = v),
                                ),
                                SegmentedButton<String>(
                                  segments: [
                                    if (_paidInCash) ButtonSegment(value: 'CASH', label: Text(l.crRefundCash)),
                                    ButtonSegment(value: 'ORIGINAL', label: Text(l.crRefundOriginal)),
                                  ],
                                  selected: {_refundMethod},
                                  showSelectedIcon: false,
                                  onSelectionChanged: (s) => setState(() => _refundMethod = s.first),
                                ),
                              ],
                            ),
                            if (!_paidInCash) ...[
                              const SizedBox(height: 8),
                              Text(l.crCashOnlyHint, style: TextStyle(fontSize: 12, color: scheme.outline)),
                            ],
                            const SizedBox(height: 8),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(l.crRestock),
                              value: _restock,
                              onChanged: (v) => setState(() => _restock = v),
                            ),
                            SizedBox(
                              width: 420,
                              child: TextField(controller: _note, decoration: InputDecoration(labelText: l.note)),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      FramedCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (_lines.isEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 16),
                                child: Text(l.crNothingLeft, style: TextStyle(color: scheme.outline)),
                              )
                            else
                              for (final x in _lines)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(productNameFromRow(context, x.row), overflow: TextOverflow.ellipsis),
                                            Text(
                                              '${l.crSold}: ${fmtQty(x.row['quantity'])}   ·   '
                                              '${l.crAlreadyReturned}: ${fmtQty(x.row['returnedQuantity'])}   ·   '
                                              '${l.crReturnable}: ${fmtQty(x.returnable)}',
                                              style: TextStyle(fontSize: 12, color: scheme.outline),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      SizedBox(
                                        width: 120,
                                        child: TextField(
                                          controller: x.qty,
                                          textDirection: TextDirection.ltr,
                                          keyboardType: TextInputType.numberWithOptions(decimal: x.byWeight),
                                          decoration: InputDecoration(labelText: l.crReturnQty, isDense: true),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: FilledButton(
                          onPressed: _saving || _lines.isEmpty ? null : _save,
                          child: _saving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : Text(l.crSave),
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
