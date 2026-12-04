import 'package:flutter/material.dart';
import '../utils/locale_format.dart';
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
import '../widgets/wizard_filter_controls.dart';
import '../widgets/wizard_pagination_bar.dart';

/// What products cost the company, and what the stock on hand is worth at cost.
/// Only for people with the cost permission.
class ProductCostsScreen extends StatefulWidget {
  const ProductCostsScreen({super.key});

  @override
  State<ProductCostsScreen> createState() => _ProductCostsScreenState();
}

class _ProductCostsScreenState extends State<ProductCostsScreen> {
  static const _pageSize = 20;
  static final _costPattern = RegExp(r'^\d+(\.\d{1,4})?$');

  bool _showValue = false;

  // Costs tab
  bool? _costed;
  final _search = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  final Map<int, TextEditingController> _ctrls = {};
  final Map<int, String> _original = {};
  int _totalCount = 0;
  int _page = 0;

  // Value tab
  String? _kind;
  Map<String, dynamic>? _valuation;

  bool _loading = true;
  String? _error;

  bool get _canEdit => context.read<AuthState>().hasPermission('EDIT_PRODUCTS');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _search.dispose();
    for (final c in _ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _redirectLogin() {
    context.read<AuthState>().logout();
    Navigator.of(context).pushReplacementNamed(Routes.login);
  }

  static String _plain(dynamic v) {
    if (v == null) return '';
    final d = (v as num).toDouble();
    return d == d.roundToDouble() ? d.toInt().toString() : d.toString();
  }

  Future<void> _load() async {
    final token = context.read<AuthState>().token;
    if (token == null) {
      _redirectLogin();
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (_showValue) {
        final v = await ApiClient().getStockValuation(token, kind: _kind);
        if (!mounted) return;
        setState(() {
          _valuation = v;
          _loading = false;
        });
      } else {
        final d = await ApiClient()
            .getProductCosts(token, search: _search.text.trim(), costed: _costed, page: _page, size: _pageSize);
        if (!mounted) return;
        setState(() {
          _items = ((d['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
          _totalCount = (d['totalCount'] as num?)?.toInt() ?? _items.length;
          for (final c in _ctrls.values) {
            c.dispose();
          }
          _ctrls.clear();
          _original.clear();
          for (final it in _items) {
            final id = (it['productId'] as num).toInt();
            final t = _plain(it['costPrice']);
            _original[id] = t;
            _ctrls[id] = TextEditingController(text: t);
          }
          _loading = false;
        });
      }
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        _redirectLogin();
        return;
      }
      if (mounted) setState(() { _error = e.message; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  void _refilter(VoidCallback change) {
    setState(() {
      change();
      _page = 0;
    });
    _load();
  }

  Future<void> _saveCost(int productId, {bool clear = false}) async {
    final l = context.l;
    final c = _ctrls[productId];
    if (c == null) return;
    final text = clear ? '' : c.text.trim();
    if (text.isNotEmpty && !_costPattern.hasMatch(text)) {
      await showErrorDialog(context, l.pcBadCost);
      return;
    }
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      await ApiClient().setProductCost(token, productId, text.isEmpty ? null : num.parse(text));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.pcSaved)));
      await _load();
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

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = context.l;
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSidebar(currentRoute: Routes.productCosts),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 20, pagePad(context), 0),
                  child: adaptiveRow(
                    context,
                    children: [
                      Text(l.navCosts,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      IconButton(
                          icon: const Icon(Icons.refresh_outlined), tooltip: l.refresh, onPressed: _load),
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 12, pagePad(context), 0),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SegmentedButton<bool>(
                        segments: [
                          ButtonSegment(value: false, label: Text(l.pcTabCosts)),
                          ButtonSegment(value: true, label: Text(l.pcTabValue)),
                        ],
                        selected: {_showValue},
                        showSelectedIcon: false,
                        onSelectionChanged: (s) {
                          setState(() => _showValue = s.first);
                          _load();
                        },
                      ),
                      if (!_showValue) ...[
                        SizedBox(
                          width: 240,
                          child: TextField(
                            controller: _search,
                            decoration: InputDecoration(
                              hintText: l.pcSearch,
                              isDense: true,
                              prefixIcon: const Icon(Icons.search, size: 18),
                            ),
                            onSubmitted: (_) => _refilter(() {}),
                          ),
                        ),
                        WizardFilterDropdown<bool?>(
                          value: _costed,
                          hint: l.pcAll,
                          items: [
                            DropdownMenuItem(value: null, child: Text(l.pcAll)),
                            DropdownMenuItem(value: true, child: Text(l.pcWithCost)),
                            DropdownMenuItem(value: false, child: Text(l.pcWithoutCost)),
                          ],
                          onChanged: (v) => _refilter(() => _costed = v),
                        ),
                      ] else
                        WizardFilterDropdown<String?>(
                          value: _kind,
                          hint: l.svAllKinds,
                          items: [
                            DropdownMenuItem(value: null, child: Text(l.svAllKinds)),
                            DropdownMenuItem(value: 'STORE', child: Text(l.svBranches)),
                            DropdownMenuItem(value: 'WAREHOUSE', child: Text(l.svWarehouses)),
                          ],
                          onChanged: (v) {
                            setState(() => _kind = v);
                            _load();
                          },
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 8, pagePad(context), 0),
                  child: Text(_showValue ? l.svUncostedNote : l.pcHint,
                      style: TextStyle(fontSize: 12, color: scheme.outline)),
                ),
                Expanded(child: _showValue ? _valueTable(scheme) : _costsTable(scheme)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _frame(ColorScheme scheme, {required Widget body, Widget? footer}) => Container(
        margin: EdgeInsets.fromLTRB(pagePad(context), 12, pagePad(context), 24),
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_loading) const LinearProgressIndicator(),
            Expanded(
              child: _error != null
                  ? Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(_error!, style: TextStyle(color: scheme.error)),
                        const SizedBox(height: 12),
                        FilledButton(onPressed: _load, child: Text(context.l.retry)),
                      ]),
                    )
                  : body,
            ),
            if (footer != null) ...[Divider(height: 1, color: scheme.outlineVariant), footer],
          ],
        ),
      );

  Widget _scroll(List<DataColumn> cols, List<DataRow> rows, String empty) {
    if (!_loading && rows.isEmpty) return Center(child: Text(empty));
    return LayoutBuilder(
      builder: (_, c) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: c.maxWidth),
          child: SingleChildScrollView(
            child: DataTable(
              showCheckboxColumn: false,
              columnSpacing: 22,
              horizontalMargin: 20,
              columns: cols,
              rows: rows,
            ),
          ),
        ),
      ),
    );
  }

  Widget _costsTable(ColorScheme scheme) {
    final l = context.l;
    final head = const TextStyle(fontWeight: FontWeight.w600);
    final canEdit = _canEdit;
    final from = _page * _pageSize + 1;
    final to = ((_page + 1) * _pageSize).clamp(0, _totalCount);
    final rows = _items.map((it) {
      final id = (it['productId'] as num).toInt();
      final price = (it['price'] as num?)?.toDouble();
      final cost = (it['costPrice'] as num?)?.toDouble();
      String margin = '—';
      if (price != null && cost != null && price > 0) {
        margin = '${((price - cost) / price * 100).toStringAsFixed(1)}%';
      }
      final dirty = (_ctrls[id]?.text.trim() ?? '') != (_original[id] ?? '');
      return DataRow(cells: [
        DataCell(Text(productNameFromRow(context, it))),
        DataCell(Text(isolate('${it['barcode'] ?? ''}'))),
        DataCell(Text(fmtMoney(it['price']))),
        DataCell(canEdit
            ? SizedBox(
                width: 110,
                child: TextField(
                  controller: _ctrls[id],
                  textDirection: TextDirection.ltr,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(isDense: true),
                ),
              )
            : Text(cost == null ? '—' : fmtQty(cost))),
        DataCell(Text(margin)),
        DataCell(canEdit
            ? Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  tooltip: l.pcSave,
                  icon: const Icon(Icons.save_outlined, size: 18),
                  onPressed: dirty ? () => _saveCost(id) : null,
                ),
                IconButton(
                  tooltip: l.pcClear,
                  icon: const Icon(Icons.backspace_outlined, size: 18),
                  onPressed: cost == null ? null : () => _saveCost(id, clear: true),
                ),
              ])
            : const SizedBox.shrink()),
      ]);
    }).toList();
    return _frame(
      scheme,
      body: _scroll([
        DataColumn(label: Text(l.product, style: head)),
        DataColumn(label: Text(l.barcode, style: head)),
        DataColumn(label: Text(l.pcPrice, style: head), numeric: true),
        DataColumn(label: Text(l.pcCost, style: head)),
        DataColumn(label: Text(l.pcMargin, style: head), numeric: true),
        const DataColumn(label: Text('')),
      ], rows, l.pcNone),
      footer: Padding(
        padding: EdgeInsets.symmetric(horizontal: pagePad(context) - 4, vertical: 10),
        child: adaptiveRow(context, children: [
          Text(
            _totalCount == 0
                ? l.noEntries
                : l.showingEntries(fmtCount(from), fmtCount(to), fmtCount(_totalCount)),
            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
          ),
          const Spacer(),
          WizardPaginationBar(
            page: _page,
            totalCount: _totalCount,
            pageSize: _pageSize,
            onPage: (p) {
              setState(() => _page = p);
              _load();
            },
          ),
        ]),
      ),
    );
  }

  Widget _valueTable(ColorScheme scheme) {
    final l = context.l;
    final head = const TextStyle(fontWeight: FontWeight.w600);
    final items = ((_valuation?['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final rows = items.map((r) {
      final name = parseLocalizedName(r['name'], fallback: '${r['name'] ?? '—'}') +
          (r['kind'] == 'WAREHOUSE' ? '  (${l.warehouse})' : '');
      return DataRow(cells: [
        DataCell(Text(name)),
        DataCell(Text(fmtCount(r['products']))),
        DataCell(Text(fmtQty(r['units']))),
        DataCell(Text(fmtMoney(r['value']))),
        DataCell(Text(fmtCount(r['uncostedProducts']))),
        DataCell(Text(fmtCount(r['negativeProducts']))),
      ]);
    }).toList();
    return _frame(
      scheme,
      body: _scroll([
        DataColumn(label: Text(l.svPlace, style: head)),
        DataColumn(label: Text(l.svProducts, style: head), numeric: true),
        DataColumn(label: Text(l.svUnits, style: head), numeric: true),
        DataColumn(label: Text(l.svValue, style: head), numeric: true),
        DataColumn(label: Text(l.svUncosted, style: head), numeric: true),
        DataColumn(label: Text(l.svNegative, style: head), numeric: true),
      ], rows, l.svNone),
      footer: Padding(
        padding: EdgeInsets.symmetric(horizontal: pagePad(context), vertical: 12),
        child: Text('${l.svTotal}: ${fmtMoney(_valuation?['totalValue'])}'
            '   ·   ${l.svUncosted}: ${fmtCount(_valuation?['uncostedProducts'])}',
            style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
    );
  }
}
