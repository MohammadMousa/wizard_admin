import 'dart:math';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/localized_name.dart';
import '../utils/number_format.dart';
import '../utils/purchasing_ui.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/error_dialog.dart';
import '../widgets/line_unit_picker.dart';
import '../widgets/framed_card.dart';
import '../widgets/product_search_field.dart';
import '../widgets/wizard_filter_controls.dart';

/// Sends goods back to a supplier, from a goods receipt or on its own.
/// Saving takes the quantities out of stock at once.
class SupplierReturnFormScreen extends StatefulWidget {
  final int? goodsReceiptId;
  const SupplierReturnFormScreen({super.key, this.goodsReceiptId});

  @override
  State<SupplierReturnFormScreen> createState() => _SupplierReturnFormScreenState();
}

class _SrLine {
  final int productId;
  final String name;
  final double? received; // only for lines that come from a receipt
  final TextEditingController qty = TextEditingController();
  final TextEditingController cost;
  // Larger units a hand-added product can be returned in; null = base. Lines
  // that come from a receipt are in base units.
  List<Map<String, dynamic>> units = const [];
  int? unitId;
  _SrLine(this.productId, this.name, {this.received, String cost = ''})
      : cost = TextEditingController(text: cost);
  void dispose() {
    qty.dispose();
    cost.dispose();
  }
}

class _SupplierReturnFormScreenState extends State<SupplierReturnFormScreen> {
  static const _maxLines = 500;
  static final _qtyPattern = RegExp(r'^\d+(\.\d{1,3})?$');
  static final _costPattern = RegExp(r'^\d+(\.\d{1,4})?$');

  // One reference per open form so a retry cannot return the goods twice.
  final String _clientRef = 'adm-${DateTime.now().millisecondsSinceEpoch}-${Random().nextInt(1 << 30)}';

  bool _fromReceipt = true;
  List<Map<String, dynamic>> _receipts = [];
  List<Map<String, dynamic>> _suppliers = [];
  List<Map<String, dynamic>> _locations = [];
  int? _receiptId;
  Map<String, dynamic>? _receipt;
  int? _supplierId;
  int? _locationId;
  String? _reason;
  final _creditNote = TextEditingController();
  final _note = TextEditingController();
  final List<_SrLine> _lines = [];
  int _pickerKey = 0;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _creditNote.dispose();
    _note.dispose();
    for (final x in _lines) {
      x.dispose();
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
      final api = ApiClient();
      final r = await api.getGoodsReceipts(token, size: 100);
      final s = await api.getSuppliers(token, active: true, size: 100);
      final locs = await api.getInventoryLocations(token);
      if (!mounted) return;
      setState(() {
        _receipts = ((r['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
        _suppliers = ((s['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
        _locations = locs.where((p) => p['active'] != false && p['active'] != 0).toList();
      });
      if (widget.goodsReceiptId != null) await _pickReceipt(widget.goodsReceiptId);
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

  static String _plain(dynamic v) {
    if (v == null) return '';
    final d = (v as num).toDouble();
    return d == d.roundToDouble() ? d.toInt().toString() : d.toString();
  }

  void _clearLines() {
    for (final x in _lines) {
      x.dispose();
    }
    _lines.clear();
  }

  Future<void> _pickReceipt(int? id) async {
    if (id == null) {
      setState(() {
        _receiptId = null;
        _receipt = null;
        _clearLines();
      });
      return;
    }
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      final g = await ApiClient().getGoodsReceipt(token, id);
      if (!mounted) return;
      setState(() {
        _receiptId = id;
        _receipt = g;
        _clearLines();
        for (final it in ((g['items'] as List?) ?? const []).cast<Map<String, dynamic>>()) {
          _lines.add(_SrLine((it['productId'] as num).toInt(), productNameFromRow(context, it),
              received: (it['quantity'] as num?)?.toDouble(), cost: _plain(it['unitCost'])));
        }
      });
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        _redirectLogin();
        return;
      }
      if (mounted) await showErrorDialog(context, e.message);
    }
  }

  String _placeLabel(Map<String, dynamic> p) =>
      parseLocalizedName(p['display_name'], fallback: p['name']?.toString() ?? '—') +
      (p['kind'] == 'WAREHOUSE' ? '  (${context.l.warehouse})' : '');

  String _receiptPlace() {
    final id = (_receipt?['locationId'] as num?)?.toInt();
    for (final p in _locations) {
      if ((p['location_id'] as num?)?.toInt() == id) return _placeLabel(p);
    }
    return '${_receipt?['locationName'] ?? '—'}';
  }

  void _addProduct(Map<String, dynamic>? p) {
    if (p == null) return;
    final id = (p['id'] as num).toInt();
    if (_lines.any((x) => x.productId == id)) {
      showErrorDialog(context, context.l.alreadyAdded);
      return;
    }
    if (_lines.length >= _maxLines) {
      showErrorDialog(context, context.l.tooManyLines);
      return;
    }
    final line = _SrLine(id, parseLocalizedName(p['name']));
    setState(() {
      _lines.add(line);
      _pickerKey++;
    });
    activeUnitsOf(context, id).then((units) {
      if (mounted && units.isNotEmpty) setState(() => line.units = units);
    });
  }

  Future<void> _save() async {
    final l = context.l;
    if (_reason == null) {
      await showErrorDialog(context, l.srPickReason);
      return;
    }
    if (_fromReceipt) {
      if (_receiptId == null) {
        await showErrorDialog(context, l.srSelectReceipt);
        return;
      }
    } else if (_supplierId == null || _locationId == null) {
      await showErrorDialog(context, l.grPickSupplierPlace);
      return;
    }
    final used = _lines.where((x) => x.qty.text.trim().isNotEmpty).toList();
    if (used.isEmpty) {
      await showErrorDialog(context, l.srNothing);
      return;
    }
    for (final x in used) {
      final q = x.qty.text.trim();
      final c = x.cost.text.trim();
      if (!_qtyPattern.hasMatch(q) || double.parse(q) <= 0 || (c.isNotEmpty && !_costPattern.hasMatch(c))) {
        await showErrorDialog(context, l.srBadLines);
        return;
      }
      if (x.received != null && double.parse(q) > x.received! + 0.0005) {
        await showErrorDialog(context, l.grOverRemaining);
        return;
      }
    }
    final token = context.read<AuthState>().token;
    if (token == null) return;
    final body = <String, dynamic>{
      if (_fromReceipt) 'goodsReceiptId': _receiptId else ...{'supplierId': _supplierId, 'locationId': _locationId},
      'reason': _reason,
      if (_creditNote.text.trim().isNotEmpty) 'creditNoteNo': _creditNote.text.trim(),
      if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
      'clientRef': _clientRef,
      'lines': [
        for (final x in used)
          {
            'productId': x.productId,
            'quantity': num.parse(x.qty.text.trim()),
            if (x.cost.text.trim().isNotEmpty) 'unitCost': num.parse(x.cost.text.trim()),
            if (x.unitId != null) 'unitId': x.unitId,
          },
      ],
    };
    setState(() => _saving = true);
    try {
      final r = await ApiClient().createSupplierReturn(token, body);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(r['alreadySaved'] == true ? l.srAlreadySaved : l.srSaved)));
      Navigator.of(context).pushReplacementNamed(Routes.supplierReturns);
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

  Widget _lineRow(_SrLine x, int i) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(x.name, overflow: TextOverflow.ellipsis),
                if (x.received != null)
                  Text('${l.srReceived}: ${fmtQty(x.received)}',
                      style: TextStyle(fontSize: 12, color: scheme.outline)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (x.units.isNotEmpty) ...[
            LineUnitDropdown(
              units: x.units,
              value: x.unitId,
              onChanged: (v) => setState(() => x.unitId = v),
            ),
            const SizedBox(width: 8),
          ],
          SizedBox(
            width: 120,
            child: TextField(
              controller: x.qty,
              textDirection: TextDirection.ltr,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: l.srReturnQty, isDense: true),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 150,
            child: TextField(
              controller: x.cost,
              textDirection: TextDirection.ltr,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: l.srCostOptional, isDense: true),
            ),
          ),
          if (!_fromReceipt)
            IconButton(
              tooltip: l.remove,
              icon: const Icon(Icons.close, size: 18),
              onPressed: () => setState(() => _lines.removeAt(i).dispose()),
            ),
        ],
      ),
    );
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
          const AdminSidebar(currentRoute: Routes.supplierReturns),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: EdgeInsets.fromLTRB(pagePad(context), 24, pagePad(context), 100),
                    children: [
                      Text(l.srNew,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text(l.srHint, style: TextStyle(fontSize: 13, color: scheme.outline)),
                      const SizedBox(height: 16),
                      FramedCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SegmentedButton<bool>(
                              segments: [
                                ButtonSegment(value: true, label: Text(l.srFromReceipt)),
                                ButtonSegment(value: false, label: Text(l.srNoReceipt)),
                              ],
                              selected: {_fromReceipt},
                              showSelectedIcon: false,
                              onSelectionChanged: (s) => setState(() {
                                _fromReceipt = s.first;
                                _receiptId = null;
                                _receipt = null;
                                _clearLines();
                              }),
                            ),
                            const SizedBox(height: 12),
                            if (_fromReceipt) ...[
                              if (_receipts.isEmpty)
                                Text(l.srNoReceipts, style: TextStyle(color: scheme.outline))
                              else
                                WizardFilterDropdown<int?>(
                                  value: _receiptId,
                                  hint: l.srSelectReceipt,
                                  items: [
                                    DropdownMenuItem(value: null, child: Text(l.srSelectReceipt)),
                                    for (final g in _receipts)
                                      DropdownMenuItem(
                                        value: (g['id'] as num).toInt(),
                                        child: Text('#${g['id']} · ${g['supplierName'] ?? ''}'
                                            '${(g['supplierInvoiceNo'] ?? '').toString().isEmpty ? '' : ' · ${g['supplierInvoiceNo']}'}'),
                                      ),
                                  ],
                                  onChanged: _pickReceipt,
                                ),
                              if (_receipt != null) ...[
                                const SizedBox(height: 8),
                                Text('${l.poSupplier}: ${_receipt!['supplierName'] ?? '—'}   ·   ${l.place}: ${_receiptPlace()}',
                                    style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
                              ],
                            ] else
                              Wrap(
                                spacing: 12,
                                runSpacing: 12,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  WizardFilterDropdown<int?>(
                                    value: _supplierId,
                                    hint: l.poSelectSupplier,
                                    items: [
                                      DropdownMenuItem(value: null, child: Text(l.poSelectSupplier)),
                                      for (final s in _suppliers)
                                        DropdownMenuItem(value: (s['id'] as num).toInt(), child: Text('${s['name']}')),
                                    ],
                                    onChanged: (v) => setState(() => _supplierId = v),
                                  ),
                                  const Icon(Icons.arrow_back, size: 18),
                                  WizardFilterDropdown<int?>(
                                    value: _locationId,
                                    hint: l.selectPlace,
                                    items: [
                                      DropdownMenuItem(value: null, child: Text(l.selectPlace)),
                                      for (final p in _locations)
                                        DropdownMenuItem(value: (p['location_id'] as num).toInt(), child: Text(_placeLabel(p))),
                                    ],
                                    onChanged: (v) => setState(() => _locationId = v),
                                  ),
                                ],
                              ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                WizardFilterDropdown<String?>(
                                  value: _reason,
                                  hint: l.srSelectReason,
                                  items: [
                                    DropdownMenuItem(value: null, child: Text(l.srSelectReason)),
                                    for (final r in kSupplierReturnReasons)
                                      DropdownMenuItem(value: r, child: Text(supplierReturnReasonLabel(context, r))),
                                  ],
                                  onChanged: (v) => setState(() => _reason = v),
                                ),
                                SizedBox(
                                  width: 220,
                                  child: TextField(
                                    controller: _creditNote,
                                    decoration: InputDecoration(labelText: l.srCreditNote),
                                  ),
                                ),
                                SizedBox(
                                  width: 360,
                                  child: TextField(controller: _note, decoration: InputDecoration(labelText: l.note)),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      FramedCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (!_fromReceipt) ...[
                              Text(l.addProduct, style: TextStyle(fontSize: 12, color: scheme.outline)),
                              const SizedBox(height: 8),
                              ProductSearchField(
                                key: ValueKey(_pickerKey),
                                width: 320,
                                hintText: l.searchProduct,
                                onSearch: (q) async {
                                  final token = context.read<AuthState>().token;
                                  if (token == null) return [];
                                  return ApiClient().getAdminProducts(token, search: q);
                                },
                                labelBuilder: (p) => parseLocalizedName(p['name']),
                                onSelected: _addProduct,
                              ),
                              const SizedBox(height: 12),
                            ],
                            if (_lines.isEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 16),
                                child: Text(l.noLinesYet, style: TextStyle(color: scheme.outline)),
                              )
                            else
                              for (var i = 0; i < _lines.length; i++) _lineRow(_lines[i], i),
                          ],
                        ),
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
                              : Text(l.srSave),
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
