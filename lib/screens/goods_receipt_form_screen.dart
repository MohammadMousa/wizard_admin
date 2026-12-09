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
import '../widgets/line_batch_fields.dart';
import '../widgets/line_unit_picker.dart';
import '../widgets/framed_card.dart';
import '../widgets/product_search_field.dart';
import '../widgets/wizard_filter_controls.dart';

/// Receives goods from a supplier, against an open purchase order or directly.
/// Saving adds the quantities to stock and sets each product's cost.
class GoodsReceiptFormScreen extends StatefulWidget {
  final int? purchaseOrderId;
  const GoodsReceiptFormScreen({super.key, this.purchaseOrderId});

  @override
  State<GoodsReceiptFormScreen> createState() => _GoodsReceiptFormScreenState();
}

class _GrLine {
  final int productId;
  final String name;
  final double? remaining; // only for lines that come from an order
  final TextEditingController qty;
  final TextEditingController cost;
  // Larger units a hand-added product can be bought in; null = base. Lines that
  // come from an order are already in base units.
  List<Map<String, dynamic>> units = const [];
  int? unitId;
  final TextEditingController batch = TextEditingController();
  final TextEditingController expiry = TextEditingController();
  _GrLine(this.productId, this.name, {this.remaining, String qty = '', String cost = ''})
      : qty = TextEditingController(text: qty),
        cost = TextEditingController(text: cost);
  void dispose() {
    qty.dispose();
    cost.dispose();
    batch.dispose();
    expiry.dispose();
  }
}

class _GoodsReceiptFormScreenState extends State<GoodsReceiptFormScreen> {
  static const _maxLines = 500;
  static final _qtyPattern = RegExp(r'^\d+(\.\d{1,3})?$');
  static final _costPattern = RegExp(r'^\d+(\.\d{1,4})?$');

  // One reference per open form: a retry after a dropped answer returns the
  // first receipt instead of receiving twice.
  final String _clientRef = 'adm-${DateTime.now().millisecondsSinceEpoch}-${Random().nextInt(1 << 30)}';

  bool _againstOrder = true;
  List<Map<String, dynamic>> _openOrders = [];
  List<Map<String, dynamic>> _suppliers = [];
  List<Map<String, dynamic>> _locations = [];
  int? _orderId;
  Map<String, dynamic>? _order;
  int? _supplierId;
  int? _locationId;
  final _invoiceNo = TextEditingController();
  final _note = TextEditingController();
  final List<_GrLine> _lines = [];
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
    _invoiceNo.dispose();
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
      final ordered = await api.getPurchaseOrders(token, status: 'ORDERED', size: 100);
      final partial = await api.getPurchaseOrders(token, status: 'PARTIALLY_RECEIVED', size: 100);
      final s = await api.getSuppliers(token, active: true, size: 100);
      final locs = await api.getInventoryLocations(token);
      if (!mounted) return;
      setState(() {
        _openOrders = [
          ...((ordered['items'] as List?) ?? const []).cast<Map<String, dynamic>>(),
          ...((partial['items'] as List?) ?? const []).cast<Map<String, dynamic>>(),
        ];
        _suppliers = ((s['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
        _locations = locs.where((p) => p['active'] != false && p['active'] != 0).toList();
      });
      if (widget.purchaseOrderId != null) await _pickOrder(widget.purchaseOrderId);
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

  Future<void> _pickOrder(int? id) async {
    if (id == null) {
      setState(() {
        _orderId = null;
        _order = null;
        _clearLines();
      });
      return;
    }
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      final o = await ApiClient().getPurchaseOrder(token, id);
      if (!mounted) return;
      setState(() {
        _orderId = id;
        _order = o;
        _clearLines();
        for (final it in ((o['items'] as List?) ?? const []).cast<Map<String, dynamic>>()) {
          final rem = (it['remainingQuantity'] as num?)?.toDouble() ?? 0;
          if (rem <= 0) continue;
          _lines.add(_GrLine((it['productId'] as num).toInt(), productNameFromRow(context, it),
              remaining: rem, qty: _plain(rem), cost: _plain(it['unitCost'])));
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

  String _orderPlace() {
    final id = (_order?['locationId'] as num?)?.toInt();
    for (final p in _locations) {
      if ((p['location_id'] as num?)?.toInt() == id) return _placeLabel(p);
    }
    return '${_order?['locationName'] ?? '—'}';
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
    final line = _GrLine(id, parseLocalizedName(p['name']));
    setState(() {
      _lines.add(line);
      _pickerKey++;
    });
    activeUnitsOf(context, id).then((units) {
      if (mounted && units.isNotEmpty) setState(() => line.units = units);
    });
  }

  double _total() {
    var t = 0.0;
    for (final x in _lines) {
      final q = double.tryParse(x.qty.text.trim());
      final c = double.tryParse(x.cost.text.trim());
      if (q != null && c != null) t += q * c;
    }
    return t;
  }

  Future<void> _save() async {
    final l = context.l;
    if (_againstOrder) {
      if (_orderId == null) {
        await showErrorDialog(context, l.grSelectOrder);
        return;
      }
    } else if (_supplierId == null || _locationId == null) {
      await showErrorDialog(context, l.grPickSupplierPlace);
      return;
    }
    // A line with an empty quantity is skipped (partial delivery).
    final used = _lines.where((x) => x.qty.text.trim().isNotEmpty).toList();
    if (used.isEmpty) {
      await showErrorDialog(context, l.grNothingToReceive);
      return;
    }
    for (final x in used) {
      final q = x.qty.text.trim();
      final c = x.cost.text.trim();
      if (!_qtyPattern.hasMatch(q) || double.parse(q) <= 0 || !_costPattern.hasMatch(c)) {
        await showErrorDialog(context, l.grBadLines);
        return;
      }
      if (x.remaining != null && double.parse(q) > x.remaining! + 0.0005) {
        await showErrorDialog(context, l.grOverRemaining);
        return;
      }
    }
    final token = context.read<AuthState>().token;
    if (token == null) return;
    final body = <String, dynamic>{
      if (_againstOrder) 'purchaseOrderId': _orderId else ...{'supplierId': _supplierId, 'locationId': _locationId},
      if (_invoiceNo.text.trim().isNotEmpty) 'supplierInvoiceNo': _invoiceNo.text.trim(),
      if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
      'clientRef': _clientRef,
      'lines': [
        for (final x in used)
          {
            'productId': x.productId,
            'quantity': num.parse(x.qty.text.trim()),
            'unitCost': num.parse(x.cost.text.trim()),
            if (x.unitId != null) 'unitId': x.unitId,
            if (x.batch.text.trim().isNotEmpty) 'batchNo': x.batch.text.trim(),
            if (x.expiry.text.trim().isNotEmpty) 'expiryDate': x.expiry.text.trim(),
          },
      ],
    };
    setState(() => _saving = true);
    try {
      final r = await ApiClient().createGoodsReceipt(token, body);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(r['alreadySaved'] == true ? l.grAlreadySaved : l.grSaved)));
      Navigator.of(context).pushReplacementNamed(Routes.goodsReceipts);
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

  Widget _lineRow(_GrLine x, int i) {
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
                if (x.remaining != null)
                  Text('${l.grRemaining}: ${fmtQty(x.remaining)}',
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
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: l.grReceiveNow, isDense: true),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 110,
            child: TextField(
              controller: x.cost,
              textDirection: TextDirection.ltr,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: l.poUnitCost, isDense: true),
            ),
          ),
          LineBatchFields(batch: x.batch, expiry: x.expiry),
          if (!_againstOrder)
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
          const AdminSidebar(currentRoute: Routes.goodsReceipts),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: EdgeInsets.fromLTRB(pagePad(context), 24, pagePad(context), 100),
                    children: [
                      Text(l.grNew,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text(l.grHint, style: TextStyle(fontSize: 13, color: scheme.outline)),
                      const SizedBox(height: 16),
                      FramedCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SegmentedButton<bool>(
                              segments: [
                                ButtonSegment(value: true, label: Text(l.grAgainstOrder)),
                                ButtonSegment(value: false, label: Text(l.grNoOrder)),
                              ],
                              selected: {_againstOrder},
                              showSelectedIcon: false,
                              onSelectionChanged: (s) => setState(() {
                                _againstOrder = s.first;
                                _orderId = null;
                                _order = null;
                                _clearLines();
                              }),
                            ),
                            const SizedBox(height: 12),
                            if (_againstOrder) ...[
                              if (_openOrders.isEmpty)
                                Text(l.grNoOpenOrders, style: TextStyle(color: scheme.outline))
                              else
                                WizardFilterDropdown<int?>(
                                  value: _orderId,
                                  hint: l.grSelectOrder,
                                  items: [
                                    DropdownMenuItem(value: null, child: Text(l.grSelectOrder)),
                                    for (final o in _openOrders)
                                      DropdownMenuItem(
                                        value: (o['id'] as num).toInt(),
                                        child: Text('#${o['id']} · ${o['supplierName'] ?? ''}'
                                            '${(o['reference'] ?? '').toString().isEmpty ? '' : ' · ${o['reference']}'}'),
                                      ),
                                  ],
                                  onChanged: _pickOrder,
                                ),
                              if (_order != null) ...[
                                const SizedBox(height: 8),
                                Text('${l.poSupplier}: ${_order!['supplierName'] ?? '—'}   ·   ${l.poDeliverTo}: ${_orderPlace()}',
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
                                  const Icon(Icons.arrow_forward, size: 18),
                                  WizardFilterDropdown<int?>(
                                    value: _locationId,
                                    hint: l.poDeliverTo,
                                    items: [
                                      DropdownMenuItem(value: null, child: Text(l.poDeliverTo)),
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
                              children: [
                                SizedBox(
                                  width: 240,
                                  child: TextField(
                                    controller: _invoiceNo,
                                    decoration: InputDecoration(labelText: l.grSupplierInvoice),
                                  ),
                                ),
                                SizedBox(
                                  width: 420,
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
                            if (!_againstOrder) ...[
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
                            else ...[
                              for (var i = 0; i < _lines.length; i++) _lineRow(_lines[i], i),
                              const Divider(),
                              Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: Text('${l.grTotalCost}: ${fmtMoney(_total())}',
                                    style: const TextStyle(fontWeight: FontWeight.w700)),
                              ),
                            ],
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
                              : Text(l.grSave),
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
