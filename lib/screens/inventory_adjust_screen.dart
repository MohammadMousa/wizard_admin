import '../widgets/line_batch_fields.dart';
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
import '../widgets/product_search_field.dart';
import '../widgets/wizard_filter_controls.dart';

/// Manual stock entry for one stock place: opening stock (adds quantities) or
/// an adjustment (signed change). The server validates everything again and
/// applies the whole entry or nothing.
class InventoryAdjustScreen extends StatefulWidget {
  const InventoryAdjustScreen({super.key});

  @override
  State<InventoryAdjustScreen> createState() => _InventoryAdjustScreenState();
}

class _Line {
  final int productId;
  final String name;
  final TextEditingController qty = TextEditingController();
  // Only for stock coming in (a positive quantity).
  final TextEditingController batch = TextEditingController();
  final TextEditingController expiry = TextEditingController();
  _Line(this.productId, this.name);
  bool get incoming => (double.tryParse(qty.text.trim()) ?? 0) > 0;
}

class _InventoryAdjustScreenState extends State<InventoryAdjustScreen> {
  static const _maxLines = 500;
  static final _qtyPattern = RegExp(r'^-?\d+(\.\d{1,3})?$');

  List<Map<String, dynamic>> _locations = [];
  int? _locationId;
  String _type = 'OPENING';
  final _note = TextEditingController();
  final List<_Line> _lines = [];
  int _pickerKey = 0;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _note.dispose();
    for (final l in _lines) {
      l.qty.dispose();
      l.batch.dispose();
      l.expiry.dispose();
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
      final locations = await ApiClient().getInventoryLocations(token);
      if (mounted) setState(() => _locations = locations);
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        _redirectLogin();
        return;
      }
      if (mounted) await showErrorDialog(context, e.message);
    } catch (e) {
      if (mounted) await showErrorDialog(context, e.toString());
    }
  }

  String _placeLabel(Map<String, dynamic> p) =>
      parseLocalizedName(p['display_name'], fallback: p['name']?.toString() ?? '—') +
      (p['kind'] == 'WAREHOUSE' ? '  (${context.l.warehouse})' : '');

  void _addProduct(Map<String, dynamic>? p) {
    if (p == null) return;
    final id = (p['id'] as num).toInt();
    if (_lines.any((l) => l.productId == id)) {
      showErrorDialog(context, context.l.alreadyAdded);
      return;
    }
    if (_lines.length >= _maxLines) {
      showErrorDialog(context, context.l.tooManyLines);
      return;
    }
    setState(() {
      _lines.add(_Line(id, parseLocalizedName(p['name'])));
      _pickerKey++; // clears the search box
    });
  }

  bool _validQuantity(String text) {
    final t = text.trim();
    if (!_qtyPattern.hasMatch(t)) return false;
    final v = double.parse(t);
    return _type == 'OPENING' ? v > 0 : v != 0;
  }

  Future<void> _save() async {
    final l = context.l;
    if (_locationId == null) {
      await showErrorDialog(context, l.pickPlaceFirst);
      return;
    }
    if (_lines.isEmpty) {
      await showErrorDialog(context, l.addOneProduct);
      return;
    }
    if (_lines.any((x) => !_validQuantity(x.qty.text))) {
      await showErrorDialog(context, l.badQuantity);
      return;
    }
    final token = context.read<AuthState>().token;
    if (token == null) return;
    setState(() => _saving = true);
    try {
      await ApiClient().postInventoryAdjustment(token, {
        'locationId': _locationId,
        'type': _type,
        if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
        'lines': [
          for (final x in _lines)
            {
              'productId': x.productId,
              'quantity': num.parse(x.qty.text.trim()),
              if (x.incoming && x.batch.text.trim().isNotEmpty) 'batchNo': x.batch.text.trim(),
              if (x.incoming && x.expiry.text.trim().isNotEmpty) 'expiryDate': x.expiry.text.trim(),
            },
        ],
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.entrySaved)));
      Navigator.of(context).pushReplacementNamed(Routes.inventoryMovements);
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
          const AdminSidebar(currentRoute: Routes.inventoryAdjust),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(pagePad(context), 24, pagePad(context), 100),
              children: [
                Text(l.stockEntry,
                    style: Theme.of(context)
                        .textTheme
                        .headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w700)),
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
                            value: _locationId,
                            hint: l.selectPlace,
                            items: [
                              DropdownMenuItem(value: null, child: Text(l.selectPlace)),
                              ..._locations.map((p) => DropdownMenuItem(
                                    value: (p['location_id'] as num).toInt(),
                                    child: Text(_placeLabel(p)),
                                  )),
                            ],
                            onChanged: (v) => setState(() => _locationId = v),
                          ),
                          SegmentedButton<String>(
                            segments: [
                              ButtonSegment(value: 'OPENING', label: Text(l.moveOpening)),
                              ButtonSegment(value: 'ADJUSTMENT', label: Text(l.moveAdjustment)),
                            ],
                            selected: {_type},
                            showSelectedIcon: false,
                            onSelectionChanged: (s) => setState(() => _type = s.first),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(_type == 'OPENING' ? l.openingHelp : l.adjustmentHelp,
                          style: TextStyle(fontSize: 12, color: scheme.outline)),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: 420,
                        child: TextField(
                          controller: _note,
                          decoration: InputDecoration(labelText: l.note),
                        ),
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
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(_lines[i].name, overflow: TextOverflow.ellipsis),
                                ),
                                const SizedBox(width: 12),
                                SizedBox(
                                  width: 130,
                                  child: TextField(
                                    controller: _lines[i].qty,
                                    textDirection: TextDirection.ltr,
                                    keyboardType: const TextInputType.numberWithOptions(
                                        decimal: true, signed: true),
                                    onChanged: (_) => setState(() {}),
                                    decoration: InputDecoration(
                                      labelText: l.quantity,
                                      isDense: true,
                                    ),
                                  ),
                                ),
                                if (_lines[i].incoming)
                                  LineBatchFields(batch: _lines[i].batch, expiry: _lines[i].expiry),
                                IconButton(
                                  tooltip: l.remove,
                                  icon: const Icon(Icons.close, size: 18),
                                  onPressed: () => setState(() {
                                    final gone = _lines.removeAt(i);
                                    gone.qty.dispose();
                                    gone.batch.dispose();
                                    gone.expiry.dispose();
                                  }),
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
                    onPressed: _saving ? null : _save,
                    child: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : Text(l.saveEntry),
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
