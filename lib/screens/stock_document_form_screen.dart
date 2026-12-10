import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/localized_name.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/error_dialog.dart';
import '../widgets/framed_card.dart';
import '../widgets/line_batch_fields.dart';
import '../widgets/product_search_field.dart';
import '../widgets/wizard_filter_controls.dart';
import 'inventory_batches_screen.dart' show placeName;
import 'stock_documents_screen.dart' show stockInReasons, stockOutReasons, stockReasonLabel;

class _DocLine {
  final int productId;
  final String name;
  final qty = TextEditingController();
  final cost = TextEditingController();
  final batch = TextEditingController();
  final expiry = TextEditingController();
  _DocLine(this.productId, this.name);
  void dispose() {
    qty.dispose();
    cost.dispose();
    batch.dispose();
    expiry.dispose();
  }
}

/// A new stock-in or stock-out document.
class StockDocumentFormScreen extends StatefulWidget {
  const StockDocumentFormScreen({super.key});

  @override
  State<StockDocumentFormScreen> createState() => _StockDocumentFormScreenState();
}

class _StockDocumentFormScreenState extends State<StockDocumentFormScreen> {
  static const _maxLines = 500;
  static final _qtyPattern = RegExp(r'^\d+(\.\d{1,3})?$');
  static final _costPattern = RegExp(r'^\d+(\.\d{1,4})?$');

  // One reference per form, so pressing Save twice records the document once.
  final _clientRef = 'portal-${DateTime.now().microsecondsSinceEpoch}';
  List<Map<String, dynamic>> _places = [];
  int? _locationId;
  String _kind = 'IN';
  String? _reason;
  final _note = TextEditingController();
  final List<_DocLine> _lines = [];
  int _pickerKey = 0;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final token = context.read<AuthState>().token;
      if (token == null) return;
      try {
        final places = await ApiClient().getInventoryLocations(token);
        if (mounted) setState(() => _places = places.where((p) => p['active'] != false && p['active'] != 0).toList());
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    _note.dispose();
    for (final x in _lines) {
      x.dispose();
    }
    super.dispose();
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
    setState(() {
      _lines.add(_DocLine(id, parseLocalizedName(p['name'])));
      _pickerKey++;
    });
  }

  Future<void> _save() async {
    final l = context.l;
    if (_locationId == null) return showErrorDialog(context, l.pickPlaceFirst);
    if (_reason == null) return showErrorDialog(context, l.stockPickReason);
    if (_lines.isEmpty) return showErrorDialog(context, l.addOneProduct);
    for (final x in _lines) {
      final q = x.qty.text.trim();
      final c = x.cost.text.trim();
      if (!_qtyPattern.hasMatch(q) || double.parse(q) <= 0 || (c.isNotEmpty && !_costPattern.hasMatch(c))) {
        return showErrorDialog(context, l.stockBadLines);
      }
    }
    final token = context.read<AuthState>().token;
    if (token == null) return;
    setState(() => _saving = true);
    try {
      await ApiClient().createStockDocument(token, {
        'kind': _kind,
        'locationId': _locationId,
        'reason': _reason,
        if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
        'clientRef': _clientRef,
        'lines': [
          for (final x in _lines)
            {
              'productId': x.productId,
              'quantity': num.parse(x.qty.text.trim()),
              if (x.cost.text.trim().isNotEmpty) 'unitCost': num.parse(x.cost.text.trim()),
              // A batch can only start with stock coming in.
              if (_kind == 'IN' && x.batch.text.trim().isNotEmpty) 'batchNo': x.batch.text.trim(),
              if (_kind == 'IN' && x.expiry.text.trim().isNotEmpty) 'expiryDate': x.expiry.text.trim(),
            },
        ],
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.saved)));
      Navigator.of(context).pop();
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        context.read<AuthState>().logout();
        if (mounted) Navigator.of(context).pushReplacementNamed(Routes.login);
        return;
      }
      if (mounted) await showErrorDialog(context, e.message);
    } catch (e) {
      if (mounted) await showErrorDialog(context, '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final reasons = _kind == 'IN' ? stockInReasons : stockOutReasons;
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const AdminSidebar(currentRoute: Routes.stockDocuments),
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(pagePad(context), 24, pagePad(context), 100),
            children: [
              Text(l.newStockDocument,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 16),
              FramedCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SegmentedButton<String>(
                    segments: [
                      ButtonSegment(value: 'IN', label: Text(l.stockIn)),
                      ButtonSegment(value: 'OUT', label: Text(l.stockOut)),
                    ],
                    selected: {_kind},
                    onSelectionChanged: (s) => setState(() {
                      _kind = s.first;
                      _reason = null; // each direction has its own reasons
                    }),
                  ),
                  const SizedBox(height: 12),
                  Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    WizardFilterDropdown<int?>(
                      value: _locationId,
                      hint: l.pickPlace,
                      items: [
                        DropdownMenuItem(value: null, child: Text(l.pickPlace)),
                        for (final p in _places)
                          DropdownMenuItem(value: (p['location_id'] as num).toInt(), child: Text(placeName(context, p))),
                      ],
                      onChanged: (v) => setState(() => _locationId = v),
                    ),
                    WizardFilterDropdown<String?>(
                      value: _reason,
                      hint: l.stockReason,
                      items: [
                        DropdownMenuItem(value: null, child: Text(l.stockReason)),
                        for (final r in reasons) DropdownMenuItem(value: r, child: Text(stockReasonLabel(r, l))),
                      ],
                      onChanged: (v) => setState(() => _reason = v),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: 420,
                    child: TextField(controller: _note, maxLength: 500, decoration: InputDecoration(labelText: l.note, counterText: '')),
                  ),
                ]),
              ),
              const SizedBox(height: 16),
              FramedCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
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
                  const SizedBox(height: 4),
                  Text(l.stockQuantityBaseHint, style: TextStyle(fontSize: 12, color: scheme.outline)),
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
                          SizedBox(
                            width: 110,
                            child: TextField(
                              controller: _lines[i].qty,
                              textDirection: TextDirection.ltr,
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
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: InputDecoration(labelText: l.stockUnitCostOptional, isDense: true),
                            ),
                          ),
                          if (_kind == 'IN') LineBatchFields(batch: _lines[i].batch, expiry: _lines[i].expiry),
                          IconButton(
                            tooltip: l.remove,
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () => setState(() => _lines.removeAt(i).dispose()),
                          ),
                        ]),
                      ),
                ]),
              ),
              const SizedBox(height: 16),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(
                          width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : Text(l.save),
                ),
              ),
            ],
          ),
        ),
      ]),
    );
  }
}
