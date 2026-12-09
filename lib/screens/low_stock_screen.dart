import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/locale_format.dart';
import '../utils/localized_name.dart';
import '../utils/number_format.dart';
import '../widgets/accounting_ui.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/error_dialog.dart';
import '../widgets/wizard_filter_controls.dart';
import 'inventory_batches_screen.dart' show placeName;

/// Products at or under their minimum stock, biggest shortfall first.
class LowStockScreen extends StatefulWidget {
  const LowStockScreen({super.key});

  @override
  State<LowStockScreen> createState() => _LowStockScreenState();
}

class _LowStockScreenState extends State<LowStockScreen> {
  List<Map<String, dynamic>> _places = [];
  int? _locationId;
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final token = context.read<AuthState>().token;
      if (token != null) {
        try {
          final places = await ApiClient().getInventoryLocations(token);
          if (mounted) setState(() => _places = places.where((p) => p['active'] != false && p['active'] != 0).toList());
        } catch (_) {}
      }
      _load();
    });
  }

  void _redirectLogin() {
    context.read<AuthState>().logout();
    Navigator.of(context).pushReplacementNamed(Routes.login);
  }

  Future<void> _load() async {
    final token = context.read<AuthState>().token;
    if (token == null) return _redirectLogin();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await ApiClient().getLowStock(token, locationId: _locationId);
      if (mounted) setState(() => _items = items);
    } on ApiException catch (e) {
      if (e.statusCode == 401) return _redirectLogin();
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _levels(Map<String, dynamic> p) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    final body = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => StockLevelsDialog(
        productName: nameInUi(p['nameEn'], p['nameAr']),
        minStock: p['minStock'] as num?,
        reorderQuantity: p['reorderQuantity'] as num?,
      ),
    );
    if (body == null || !mounted) return;
    try {
      await ApiClient().setStockLevels(token, (p['productId'] as num).toInt(), body);
      if (mounted) _load();
    } on ApiException catch (e) {
      if (mounted) await showErrorDialog(context, e.message);
    } catch (e) {
      if (mounted) await showErrorDialog(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final canManage = context.watch<AuthState>().hasPermission('MANAGE_INVENTORY');
    final head = const TextStyle(fontWeight: FontWeight.w600);
    final rows = _items.map((p) {
      final reorder = p['reorderQuantity'] as num?;
      return DataRow(cells: [
        DataCell(ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 260),
            child: Text(isolate(nameInUi(p['nameEn'], p['nameAr'])),
                maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)))),
        DataCell(Text(isolate('${p['barcode'] ?? '—'}'), textDirection: TextDirection.ltr)),
        DataCell(Text(fmtQty(p['quantity']), style: TextStyle(color: scheme.error, fontWeight: FontWeight.w700))),
        DataCell(Text(fmtQty(p['minStock']))),
        DataCell(Text(fmtQty(p['shortfall']))),
        DataCell(Text(reorder == null ? '—' : fmtQty(reorder))),
        DataCell(canManage
            ? TextButton(onPressed: () => _levels(p), child: Text(l.setStockLevels))
            : const SizedBox.shrink()),
      ]);
    }).toList();

    return AccountingPage(
      route: Routes.lowStock,
      title: l.navLowStock,
      actions: [IconButton(icon: const Icon(Icons.refresh_outlined), tooltip: l.refresh, onPressed: _load)],
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: EdgeInsets.fromLTRB(pagePad(context), 12, pagePad(context), 0),
          child: Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            WizardFilterDropdown<int?>(
              value: _locationId,
              hint: l.allPlaces,
              items: [
                DropdownMenuItem(value: null, child: Text(l.allPlaces)),
                for (final p in _places)
                  DropdownMenuItem(value: (p['location_id'] as num).toInt(), child: Text(placeName(context, p))),
              ],
              onChanged: (v) {
                setState(() => _locationId = v);
                _load();
              },
            ),
            Text(l.lowStockHint, style: TextStyle(fontSize: 12, color: scheme.outline)),
          ]),
        ),
        Expanded(
          child: AccountingBox(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_loading) const LinearProgressIndicator(),
              Expanded(
                child: _error != null
                    ? Center(
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Text(_error!, style: TextStyle(color: scheme.error)),
                          const SizedBox(height: 12),
                          FilledButton(onPressed: _load, child: Text(l.retry)),
                        ]),
                      )
                    : (!_loading && rows.isEmpty)
                        ? Center(child: Text(l.noLowStock))
                        : LayoutBuilder(
                            builder: (_, c) => SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: ConstrainedBox(
                                constraints: BoxConstraints(minWidth: c.maxWidth),
                                child: SingleChildScrollView(
                                  child: DataTable(
                                    showCheckboxColumn: false,
                                    columnSpacing: 22,
                                    horizontalMargin: 20,
                                    columns: [
                                      DataColumn(label: Text(l.product, style: head)),
                                      DataColumn(label: Text(l.barcode, style: head)),
                                      DataColumn(label: Text(l.inStock, style: head), numeric: true),
                                      DataColumn(label: Text(l.minStock, style: head), numeric: true),
                                      DataColumn(label: Text(l.shortfall, style: head), numeric: true),
                                      DataColumn(label: Text(l.reorderQuantity, style: head), numeric: true),
                                      const DataColumn(label: Text('')),
                                    ],
                                    rows: rows,
                                  ),
                                ),
                              ),
                            ),
                          ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// Asks for a product's minimum stock and reorder quantity. Returns the request
/// body: a level left empty is sent as null, which clears it.
class StockLevelsDialog extends StatefulWidget {
  final String productName;
  final num? minStock;
  final num? reorderQuantity;
  const StockLevelsDialog({super.key, required this.productName, this.minStock, this.reorderQuantity});

  @override
  State<StockLevelsDialog> createState() => _StockLevelsDialogState();
}

class _StockLevelsDialogState extends State<StockLevelsDialog> {
  late final _min = TextEditingController(text: widget.minStock == null ? '' : fmtQty(widget.minStock).replaceAll(',', ''));
  late final _reorder =
      TextEditingController(text: widget.reorderQuantity == null ? '' : fmtQty(widget.reorderQuantity).replaceAll(',', ''));
  String? _minError;
  String? _reorderError;

  @override
  void dispose() {
    _min.dispose();
    _reorder.dispose();
    super.dispose();
  }

  /// null when empty, a number when valid, NaN when it is not a quantity.
  double? _read(String text) {
    if (text.trim().isEmpty) return null;
    final v = parseAmount(text);
    final decimals = text.contains(RegExp(r'[.٫]')) ? text.split(RegExp(r'[.٫]')).last.trim().length : 0;
    return (v == null || v < 0 || decimals > 3) ? double.nan : v;
  }

  void _submit() {
    final l = context.l;
    final min = _read(_min.text);
    final reorder = _read(_reorder.text);
    setState(() {
      _minError = (min != null && min.isNaN) ? l.quantityInvalid : null;
      _reorderError = (reorder != null && reorder.isNaN) ? l.quantityInvalid : null;
    });
    if (_minError != null || _reorderError != null) return;
    Navigator.pop(context, {'minStock': min, 'reorderQuantity': reorder});
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return AlertDialog(
      title: Text(l.setStockLevels),
      content: SizedBox(
        width: 380,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(isolate(widget.productName), style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(l.stockLevelsHint, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.outline)),
          const SizedBox(height: 12),
          TextField(
            controller: _min,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: l.minStock, errorText: _minError),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reorder,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: l.reorderQuantity, errorText: _reorderError),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.cancel)),
        FilledButton(onPressed: _submit, child: Text(l.save)),
      ],
    );
  }
}
