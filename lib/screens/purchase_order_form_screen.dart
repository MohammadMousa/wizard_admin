import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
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
import '../widgets/framed_card.dart';
import '../widgets/line_unit_picker.dart';
import '../widgets/product_search_field.dart';
import '../widgets/wizard_filter_controls.dart';

/// Creates a purchase order as a draft, or edits a draft ([orderId] set).
class PurchaseOrderFormScreen extends StatefulWidget {
  final int? orderId;
  const PurchaseOrderFormScreen({super.key, this.orderId});

  @override
  State<PurchaseOrderFormScreen> createState() => _PurchaseOrderFormScreenState();
}

class _PoLine {
  final int productId;
  final String name;
  final TextEditingController qty;
  final TextEditingController cost;
  // Larger units this product can be bought in, and the one chosen (null = base).
  List<Map<String, dynamic>> units = const [];
  int? unitId;
  _PoLine(this.productId, this.name, {String qty = '', String cost = ''})
      : qty = TextEditingController(text: qty),
        cost = TextEditingController(text: cost);
  void dispose() {
    qty.dispose();
    cost.dispose();
  }
}

class _PurchaseOrderFormScreenState extends State<PurchaseOrderFormScreen> {
  static const _maxLines = 500;
  static final _qtyPattern = RegExp(r'^\d+(\.\d{1,3})?$');
  static final _costPattern = RegExp(r'^\d+(\.\d{1,4})?$');
  static final _dateFmt = DateFormat('yyyy-MM-dd');

  List<Map<String, dynamic>> _suppliers = [];
  List<Map<String, dynamic>> _locations = [];
  int? _supplierId;
  int? _locationId;
  DateTime? _expected;
  final _reference = TextEditingController();
  final _note = TextEditingController();
  final List<_PoLine> _lines = [];
  int _pickerKey = 0;
  bool _loading = true;
  bool _saving = false;

  bool get _isEdit => widget.orderId != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _reference.dispose();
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
      final s = await ApiClient().getSuppliers(token, active: true, size: 100);
      final locs = await ApiClient().getInventoryLocations(token);
      Map<String, dynamic>? order;
      if (_isEdit) order = await ApiClient().getPurchaseOrder(token, widget.orderId!);
      if (!mounted) return;
      setState(() {
        _suppliers = ((s['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
        _locations = locs.where((p) => p['active'] != false && p['active'] != 0).toList();
        if (order != null) {
          _supplierId = (order['supplierId'] as num?)?.toInt();
          _locationId = (order['locationId'] as num?)?.toInt();
          _reference.text = '${order['reference'] ?? ''}';
          _note.text = '${order['note'] ?? ''}';
          final d = order['expectedDate']?.toString();
          if (d != null && d.isNotEmpty) _expected = DateTime.tryParse(d);
          for (final it in ((order['items'] as List?) ?? const []).cast<Map<String, dynamic>>()) {
            _lines.add(_PoLine((it['productId'] as num).toInt(), productNameFromRow(context, it),
                qty: _plain(it['quantity']), cost: _plain(it['unitCost'])));
          }
          // A supplier switched off since the order was drafted must still be shown.
          if (_supplierId != null && !_suppliers.any((x) => (x['id'] as num).toInt() == _supplierId)) {
            _suppliers.add({'id': _supplierId, 'name': order['supplierName'] ?? '#$_supplierId'});
          }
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

  static String _plain(dynamic v) {
    if (v == null) return '';
    final d = (v as num).toDouble();
    return d == d.roundToDouble() ? d.toInt().toString() : d.toString();
  }

  String _placeLabel(Map<String, dynamic> p) =>
      parseLocalizedName(p['display_name'], fallback: p['name']?.toString() ?? '—') +
      (p['kind'] == 'WAREHOUSE' ? '  (${context.l.warehouse})' : '');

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
    final line = _PoLine(id, parseLocalizedName(p['name']));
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

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _expected ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 3),
    );
    if (d != null) setState(() => _expected = d);
  }

  Future<void> _save() async {
    final l = context.l;
    if (_supplierId == null) {
      await showErrorDialog(context, l.poPickSupplier);
      return;
    }
    if (_locationId == null) {
      await showErrorDialog(context, l.pickPlaceFirst);
      return;
    }
    if (_lines.isEmpty) {
      await showErrorDialog(context, l.addOneProduct);
      return;
    }
    for (final x in _lines) {
      final q = x.qty.text.trim();
      final c = x.cost.text.trim();
      if (!_qtyPattern.hasMatch(q) || double.parse(q) <= 0 || !_costPattern.hasMatch(c)) {
        await showErrorDialog(context, l.poBadLines);
        return;
      }
    }
    final token = context.read<AuthState>().token;
    if (token == null) return;
    final body = <String, dynamic>{
      'supplierId': _supplierId,
      'locationId': _locationId,
      if (_reference.text.trim().isNotEmpty || _isEdit) 'reference': _reference.text.trim().isEmpty ? null : _reference.text.trim(),
      if (_expected != null || _isEdit) 'expectedDate': _expected == null ? null : _dateFmt.format(_expected!),
      if (_note.text.trim().isNotEmpty || _isEdit) 'note': _note.text.trim().isEmpty ? null : _note.text.trim(),
      'lines': [
        for (final x in _lines)
          {
            'productId': x.productId,
            'quantity': num.parse(x.qty.text.trim()),
            'unitCost': num.parse(x.cost.text.trim()),
            if (x.unitId != null) 'unitId': x.unitId,
          },
      ],
    };
    setState(() => _saving = true);
    try {
      int id;
      if (_isEdit) {
        await ApiClient().updatePurchaseOrder(token, widget.orderId!, body);
        id = widget.orderId!;
      } else {
        final created = await ApiClient().createPurchaseOrder(token, body);
        id = (created['id'] as num).toInt();
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_isEdit ? l.poUpdated : l.poSaved)));
      Navigator.of(context).pushReplacementNamed(Routes.purchaseOrderView, arguments: id);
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
          const AdminSidebar(currentRoute: Routes.purchaseOrders),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: EdgeInsets.fromLTRB(pagePad(context), 24, pagePad(context), 100),
                    children: [
                      Text(_isEdit ? l.poEdit : l.poNew,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text(l.poEditHint, style: TextStyle(fontSize: 13, color: scheme.outline)),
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
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                SizedBox(
                                  width: 220,
                                  child: TextField(
                                    controller: _reference,
                                    decoration: InputDecoration(labelText: l.reference),
                                  ),
                                ),
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.event_outlined, size: 18),
                                  label: Text(_expected == null
                                      ? '${l.poExpectedDate}: ${l.poPickDate}'
                                      : '${l.poExpectedDate}: ${_dateFmt.format(_expected!)}'),
                                  onPressed: _pickDate,
                                ),
                                if (_expected != null)
                                  IconButton(
                                    tooltip: l.remove,
                                    icon: const Icon(Icons.close, size: 18),
                                    onPressed: () => setState(() => _expected = null),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 12),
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
                            if (_lines.isEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 16),
                                child: Text(l.noLinesYet, style: TextStyle(color: scheme.outline)),
                              )
                            else
                              for (var i = 0; i < _lines.length; i++)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Row(children: [
                                    Expanded(child: Text(_lines[i].name, overflow: TextOverflow.ellipsis)),
                                    const SizedBox(width: 12),
                                    if (_lines[i].units.isNotEmpty) ...[
                                      LineUnitDropdown(
                                        units: _lines[i].units,
                                        value: _lines[i].unitId,
                                        onChanged: (v) => setState(() => _lines[i].unitId = v),
                                      ),
                                      const SizedBox(width: 8),
                                    ],
                                    SizedBox(
                                      width: 110,
                                      child: TextField(
                                        controller: _lines[i].qty,
                                        textDirection: TextDirection.ltr,
                                        onChanged: (_) => setState(() {}),
                                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                        decoration: InputDecoration(labelText: l.quantity, isDense: true),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    SizedBox(
                                      width: 120,
                                      child: TextField(
                                        controller: _lines[i].cost,
                                        textDirection: TextDirection.ltr,
                                        onChanged: (_) => setState(() {}),
                                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                        decoration: InputDecoration(labelText: l.poUnitCost, isDense: true),
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: l.remove,
                                      icon: const Icon(Icons.close, size: 18),
                                      onPressed: () => setState(() => _lines.removeAt(i).dispose()),
                                    ),
                                  ]),
                                ),
                            if (_lines.isNotEmpty) ...[
                              const Divider(),
                              Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: Text('${l.poOrderTotal}: ${fmtMoney(_total())}',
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
                              : Text(l.save),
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
