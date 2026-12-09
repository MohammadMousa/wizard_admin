import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/locale_format.dart';
import '../utils/number_format.dart';
import 'accounting_ui.dart' show parseAmount;
import 'line_unit_picker.dart';

/// The larger units a product is sold and bought in (a box of 6, a carton of 12).
class ProductUnitsSection extends StatefulWidget {
  final int productId;
  const ProductUnitsSection({super.key, required this.productId});

  @override
  State<ProductUnitsSection> createState() => _ProductUnitsSectionState();
}

class _ProductUnitsSectionState extends State<ProductUnitsSection> {
  List<Map<String, dynamic>> _units = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      final units = await ApiClient().getProductUnits(widget.productId, token);
      if (mounted) setState(() { _units = units; _error = null; });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _edit([Map<String, dynamic>? existing]) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    final api = ApiClient();
    // The dialog saves itself, so the server's refusals (a taken name or
    // barcode, a price that doesn't divide into whole cents) show in the form.
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _UnitDialog(
        existing: existing,
        save: (body) => existing == null
            ? api.createProductUnit(widget.productId, body, token)
            : api.updateProductUnit(widget.productId, (existing['id'] as num).toInt(), body, token),
      ),
    );
    if (saved == true) _load();
  }

  Future<void> _remove(Map<String, dynamic> u) async {
    final l = context.l;
    final token = context.read<AuthState>().token;
    if (token == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.removeUnitQ),
        content: Text('${isolate(unitLabel(u))}\n${l.removeUnitNote}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l.remove)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ApiClient().deleteProductUnit(widget.productId, (u['id'] as num).toInt(), token);
      _load();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(l.productUnits, style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 4),
      Text(l.productUnitsHint, style: TextStyle(fontSize: 12, color: scheme.outline)),
      const SizedBox(height: 8),
      if (_loading)
        const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator())
      else ...[
        if (_error != null) Text(_error!, style: TextStyle(color: scheme.error)),
        if (_units.isEmpty && _error == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(l.noProductUnits, style: TextStyle(color: scheme.outline)),
          ),
        for (final u in _units)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(isolate(unitLabel(u)),
                style: TextStyle(fontWeight: FontWeight.w600, color: u['active'] == false ? scheme.outline : null)),
            subtitle: Text([
              if (u['price'] != null) '${l.unitPrice}: ${riyalText(u['price'])}',
              if ('${u['barcode'] ?? ''}'.isNotEmpty) '${l.barcode}: ${u['barcode']}',
              if (u['active'] == false) l.inactive,
            ].join(' · ')),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(icon: const Icon(Icons.edit_outlined, size: 18), tooltip: l.edit, onPressed: () => _edit(u)),
              IconButton(icon: const Icon(Icons.delete_outline, size: 18), tooltip: l.remove, onPressed: () => _remove(u)),
            ]),
          ),
        TextButton.icon(
          onPressed: () => _edit(),
          icon: const Icon(Icons.add, size: 18),
          label: Text(l.addUnit),
        ),
      ],
    ]);
  }
}

class _UnitDialog extends StatefulWidget {
  final Map<String, dynamic>? existing;
  final Future<void> Function(Map<String, dynamic> body) save;
  const _UnitDialog({this.existing, required this.save});

  @override
  State<_UnitDialog> createState() => _UnitDialogState();
}

class _UnitDialogState extends State<_UnitDialog> {
  late final _name = TextEditingController(text: '${widget.existing?['name'] ?? ''}');
  late final _nameAr = TextEditingController(text: '${widget.existing?['nameAr'] ?? ''}');
  late final _factor = TextEditingController(text: widget.existing == null ? '' : fmtQty(widget.existing!['factor']).replaceAll(',', ''));
  late final _barcode = TextEditingController(text: '${widget.existing?['barcode'] ?? ''}');
  late final _price = TextEditingController(
      text: widget.existing?['price'] == null ? '' : (widget.existing!['price'] as num).toString());
  late bool _active = widget.existing == null ? true : widget.existing!['active'] != false;
  String? _nameError;
  String? _factorError;
  String? _serverError;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _nameAr.dispose();
    _factor.dispose();
    _barcode.dispose();
    _price.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l = context.l;
    final factor = parseAmount(_factor.text);
    final priceText = _price.text.trim();
    final price = priceText.isEmpty ? null : parseAmount(priceText);
    final decimals = _factor.text.contains(RegExp(r'[.٫]')) ? _factor.text.split(RegExp(r'[.٫]')).last.trim().length : 0;
    setState(() {
      _nameError = _name.text.trim().isEmpty ? l.nameRequired : null;
      _factorError = (factor == null || factor <= 1 || decimals > 3) ? l.unitFactorInvalid : null;
      _serverError = (priceText.isNotEmpty && (price == null || price < 0)) ? l.amountInvalid : null;
    });
    if (_nameError != null || _factorError != null || _serverError != null) return;
    setState(() => _saving = true);
    try {
      await widget.save({
        'name': _name.text.trim(),
        'nameAr': _nameAr.text.trim(),
        'factor': factor,
        'barcode': _barcode.text.trim(),
        'price': price, // empty = the product price times the factor
        if (widget.existing != null) 'active': _active,
      });
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) setState(() { _serverError = e.message; _saving = false; });
    } catch (e) {
      if (mounted) setState(() { _serverError = '$e'; _saving = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return AlertDialog(
      title: Text(widget.existing == null ? l.addUnit : l.editUnit),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: _name,
              maxLength: 100,
              autofocus: true,
              decoration: InputDecoration(labelText: l.unitName, errorText: _nameError, counterText: ''),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameAr,
              maxLength: 100,
              textDirection: TextDirection.rtl,
              decoration: InputDecoration(labelText: l.nameArOptional, counterText: ''),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _factor,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(
                  labelText: l.unitFactor, helperText: l.unitFactorHint, helperMaxLines: 2, errorText: _factorError),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _price,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: l.unitPriceOptional, helperText: l.unitPriceHint, helperMaxLines: 3),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _barcode,
              maxLength: 64,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: l.unitBarcodeOptional, counterText: ''),
            ),
            if (widget.existing != null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l.active),
                value: _active,
                onChanged: (v) => setState(() => _active = v),
              ),
            if (_serverError != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(_serverError!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 13)),
              ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: Text(l.cancel)),
        FilledButton(onPressed: _saving ? null : _submit, child: Text(l.save)),
      ],
    );
  }
}
