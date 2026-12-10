import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import 'accounting_ui.dart' show parseAmount;

/// A product's minimum stock and reorder quantity, one level for the whole
/// company. Save changes only the fields that are filled in, Clear removes both.
class ProductStockLevels extends StatefulWidget {
  final int productId;
  const ProductStockLevels({super.key, required this.productId});

  @override
  State<ProductStockLevels> createState() => _ProductStockLevelsState();
}

class _ProductStockLevelsState extends State<ProductStockLevels> {
  final _min = TextEditingController();
  final _reorder = TextEditingController();
  String? _error;
  String? _done;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _prefill());
  }

  /// Shows the levels the product has now; an older server just leaves them empty.
  Future<void> _prefill() async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      final levels = await ApiClient().getStockLevels(token, widget.productId);
      if (!mounted) return;
      String text(Object? v) => v is num ? NumberFormat('0.###', 'en').format(v) : '';
      _min.text = text(levels['minStock']);
      _reorder.text = text(levels['reorderQuantity']);
    } catch (_) {}
  }

  @override
  void dispose() {
    _min.dispose();
    _reorder.dispose();
    super.dispose();
  }

  /// Not typed: null. A valid quantity: the number. Anything else: NaN.
  double? _read(String text) {
    if (text.trim().isEmpty) return null;
    final v = parseAmount(text);
    final decimals = text.contains(RegExp(r'[.٫]')) ? text.split(RegExp(r'[.٫]')).last.trim().length : 0;
    return (v == null || v < 0 || decimals > 3) ? double.nan : v;
  }

  Future<void> _send(Map<String, dynamic> body, {required bool clear}) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _done = null;
    });
    try {
      await ApiClient().setStockLevels(token, widget.productId, body);
      if (!mounted) return;
      setState(() => _done = clear ? context.l.stockLevelsCleared : context.l.stockLevelsSaved);
      if (clear) {
        _min.clear();
        _reorder.clear();
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
    if (mounted) setState(() => _busy = false);
  }

  void _save() {
    final min = _read(_min.text);
    final reorder = _read(_reorder.text);
    if ((min?.isNaN ?? false) || (reorder?.isNaN ?? false)) {
      setState(() => _error = context.l.quantityInvalid);
      return;
    }
    if (min == null && reorder == null) {
      setState(() => _error = context.l.stockLevelsTypeOne);
      return;
    }
    _send({if (min != null) 'minStock': min, if (reorder != null) 'reorderQuantity': reorder}, clear: false);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(l.stockLevels, style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 4),
      Text(l.stockLevelsProductHint, style: TextStyle(fontSize: 12, color: scheme.outline)),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: TextField(
            controller: _min,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: l.minStock, isDense: true),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: TextField(
            controller: _reorder,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: l.reorderQuantity, isDense: true),
          ),
        ),
      ]),
      const SizedBox(height: 8),
      Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        FilledButton.tonal(onPressed: _busy ? null : _save, child: Text(l.save)),
        TextButton(
          onPressed: _busy ? null : () => _send({'minStock': null, 'reorderQuantity': null}, clear: true),
          child: Text(l.stockLevelsClear),
        ),
        if (_done != null) Text(_done!, style: const TextStyle(color: Color(0xFF2E7D32), fontSize: 13)),
        if (_error != null) Text(_error!, style: TextStyle(color: scheme.error, fontSize: 13)),
      ]),
    ]);
  }
}
