import 'package:flutter/material.dart';
import '../utils/locale_format.dart';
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
import '../widgets/wizard_date_picker.dart';
import '../widgets/wizard_filter_controls.dart';
import '../widgets/wizard_pagination_bar.dart';

/// Goods received from suppliers. Each receipt added stock and set product costs.
class GoodsReceiptsScreen extends StatefulWidget {
  const GoodsReceiptsScreen({super.key});

  @override
  State<GoodsReceiptsScreen> createState() => _GoodsReceiptsScreenState();
}

class _GoodsReceiptsScreenState extends State<GoodsReceiptsScreen> {
  static const _pageSize = 20;
  static final _dateFmt = DateFormat('yyyy-MM-dd');
  static final _dtFmt = DateFormat('yyyy-MM-dd HH:mm');

  int? _supplierId;
  int? _locationId;
  DateTimeRange? _range;
  final _search = TextEditingController();

  List<Map<String, dynamic>> _suppliers = [];
  List<Map<String, dynamic>> _locations = [];
  List<Map<String, dynamic>> _items = [];
  int _totalCount = 0;
  int _page = 0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _search.dispose();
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
      final s = await ApiClient().getSuppliers(token, size: 100);
      if (mounted) setState(() => _suppliers = ((s['items'] as List?) ?? const []).cast<Map<String, dynamic>>());
    } catch (_) {}
    try {
      final locs = await ApiClient().getInventoryLocations(token);
      if (mounted) setState(() => _locations = locs);
    } catch (_) {}
    await _load();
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
      final data = await ApiClient().getGoodsReceipts(
        token,
        supplierId: _supplierId,
        locationId: _locationId,
        search: _search.text.trim(),
        from: _range == null ? null : _dateFmt.format(_range!.start),
        to: _range == null ? null : _dateFmt.format(_range!.end),
        page: _page,
        size: _pageSize,
      );
      if (!mounted) return;
      setState(() {
        _items = ((data['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
        _totalCount = (data['totalCount'] as num?)?.toInt() ?? _items.length;
        _loading = false;
      });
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

  Future<void> _pickRange() async {
    final r = await showWizardDateRangePicker(context, initial: _range);
    if (r != null) _refilter(() => _range = r);
  }

  String _placeLabel(Map<String, dynamic> p) =>
      parseLocalizedName(p['display_name'], fallback: p['name']?.toString() ?? '—') +
      (p['kind'] == 'WAREHOUSE' ? '  (${context.l.warehouse})' : '');

  String _rowPlace(Map<String, dynamic> o) {
    final id = (o['locationId'] as num?)?.toInt();
    for (final p in _locations) {
      if ((p['location_id'] as num?)?.toInt() == id) return _placeLabel(p);
    }
    return '${o['locationName'] ?? '—'}';
  }

  static String _when(dynamic v) {
    try {
      return _dtFmt.format(DateTime.parse('$v').toLocal());
    } catch (_) {
      return '—';
    }
  }

  Future<void> _showDetail(int id) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      final r = await ApiClient().getGoodsReceipt(token, id);
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (_) => _ReceiptDialog(receipt: r, place: _rowPlace(r)));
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
    final canManage = context.watch<AuthState>().hasPermission('MANAGE_PURCHASING');
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSidebar(currentRoute: Routes.goodsReceipts),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 20, pagePad(context), 0),
                  child: adaptiveRow(
                    context,
                    children: [
                      Text(l.navGoodsReceipts,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      if (canManage)
                        FilledButton.icon(
                          icon: const Icon(Icons.add, size: 18),
                          label: Text(l.grNew),
                          onPressed: () => Navigator.of(context)
                              .pushNamed(Routes.goodsReceiptForm)
                              .then((_) => _load()),
                        ),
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
                      SizedBox(
                        width: 220,
                        child: TextField(
                          controller: _search,
                          decoration: InputDecoration(
                            hintText: l.grSearchInvoice,
                            isDense: true,
                            prefixIcon: const Icon(Icons.search, size: 18),
                          ),
                          onSubmitted: (_) => _refilter(() {}),
                        ),
                      ),
                      WizardFilterDropdown<int?>(
                        value: _supplierId,
                        hint: l.poSelectSupplier,
                        items: [
                          DropdownMenuItem(value: null, child: Text(l.poSelectSupplier)),
                          for (final s in _suppliers)
                            DropdownMenuItem(value: (s['id'] as num).toInt(), child: Text('${s['name']}')),
                        ],
                        onChanged: (v) => _refilter(() => _supplierId = v),
                      ),
                      WizardFilterDropdown<int?>(
                        value: _locationId,
                        hint: l.selectPlace,
                        items: [
                          DropdownMenuItem(value: null, child: Text(l.selectPlace)),
                          for (final p in _locations)
                            DropdownMenuItem(value: (p['location_id'] as num).toInt(), child: Text(_placeLabel(p))),
                        ],
                        onChanged: (v) => _refilter(() => _locationId = v),
                      ),
                      WizardFilterDateRange(
                        range: _range,
                        onTap: _pickRange,
                        onClear: () => _refilter(() => _range = null),
                      ),
                    ],
                  ),
                ),
                Expanded(child: _table(scheme)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _table(ColorScheme scheme) {
    final l = context.l;
    final head = const TextStyle(fontWeight: FontWeight.w600);
    final from = _page * _pageSize + 1;
    final to = ((_page + 1) * _pageSize).clamp(0, _totalCount);
    final rows = _items.map((r) {
      final id = (r['id'] as num).toInt();
      final po = (r['purchaseOrderId'] as num?)?.toInt();
      return DataRow(
        onSelectChanged: (_) => _showDetail(id),
        cells: [
          DataCell(Text('#$id')),
          DataCell(Text(_when(r['receivedAt']))),
          DataCell(Text(isolate('${r['supplierName'] ?? '—'}'))),
          DataCell(Text(_rowPlace(r))),
          DataCell(Text(isolate('${r['supplierInvoiceNo'] ?? '—'}'))),
          DataCell(po == null
              ? const Text('—')
              : TextButton(
                  onPressed: () => Navigator.of(context).pushNamed(Routes.purchaseOrderView, arguments: po),
                  child: Text('#$po'),
                )),
          DataCell(Text(fmtCount(r['itemCount']))),
          DataCell(Text(fmtMoney(r['totalCost']))),
          DataCell(Text(isolate('${r['createdBy'] ?? '—'}'))),
        ],
      );
    }).toList();

    return Container(
      margin: EdgeInsets.fromLTRB(pagePad(context), 16, pagePad(context), 24),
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
                      FilledButton(onPressed: _load, child: Text(l.retry)),
                    ]),
                  )
                : (!_loading && rows.isEmpty)
                    ? Center(child: Text(l.grNone))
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
                                  DataColumn(label: Text('#', style: head)),
                                  DataColumn(label: Text(l.grReceivedOn, style: head)),
                                  DataColumn(label: Text(l.poSupplier, style: head)),
                                  DataColumn(label: Text(l.place, style: head)),
                                  DataColumn(label: Text(l.grSupplierInvoice, style: head)),
                                  DataColumn(label: Text(l.grOrder, style: head)),
                                  DataColumn(label: Text(l.poItems, style: head), numeric: true),
                                  DataColumn(label: Text(l.grTotalCost, style: head), numeric: true),
                                  DataColumn(label: Text(l.createdByLabel, style: head)),
                                ],
                                rows: rows,
                              ),
                            ),
                          ),
                        ),
                      ),
          ),
          Divider(height: 1, color: scheme.outlineVariant),
          Padding(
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
        ],
      ),
    );
  }
}

class _ReceiptDialog extends StatelessWidget {
  final Map<String, dynamic> receipt;
  final String place;
  const _ReceiptDialog({required this.receipt, required this.place});

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final items = ((receipt['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final head = const TextStyle(fontWeight: FontWeight.w600);
    String when = '—';
    try {
      when = DateFormat('yyyy-MM-dd HH:mm').format(DateTime.parse('${receipt['receivedAt']}').toLocal());
    } catch (_) {}
    return AlertDialog(
      title: Text('${l.navGoodsReceipts} #${receipt['id']}'),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${l.poSupplier}: ${receipt['supplierName'] ?? '—'}'),
              Text('${l.place}: $place'),
              Text('${l.grReceivedOn}: $when'),
              if (receipt['supplierInvoiceNo'] != null)
                Text('${l.grSupplierInvoice}: ${receipt['supplierInvoiceNo']}'),
              if (receipt['purchaseOrderId'] != null) Text('${l.grOrder}: #${receipt['purchaseOrderId']}'),
              if ((receipt['note'] ?? '').toString().isNotEmpty) Text('${l.note}: ${receipt['note']}'),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columnSpacing: 22,
                  columns: [
                    DataColumn(label: Text(l.product, style: head)),
                    DataColumn(label: Text(l.quantity, style: head), numeric: true),
                    DataColumn(label: Text(l.poUnitCost, style: head), numeric: true),
                    DataColumn(label: Text(l.poLineCost, style: head), numeric: true),
                  ],
                  rows: [
                    for (final it in items)
                      DataRow(cells: [
                        DataCell(Text(productNameFromRow(context, it))),
                        DataCell(Text(fmtQty(it['quantity']))),
                        DataCell(Text(fmtMoney(it['unitCost']))),
                        DataCell(Text(fmtMoney(it['lineCost']))),
                      ]),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Text('${l.grTotalCost}: ${fmtMoney(receipt['totalCost'])}',
                    style: TextStyle(fontWeight: FontWeight.w700, color: scheme.onSurface)),
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (context.read<AuthState>().hasPermission('MANAGE_PURCHASING'))
          TextButton.icon(
            icon: const Icon(Icons.assignment_return_outlined, size: 18),
            label: Text(l.srNew),
            onPressed: () {
              final nav = Navigator.of(context);
              nav.pop();
              nav.pushNamed(Routes.supplierReturnForm, arguments: (receipt['id'] as num).toInt());
            },
          ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l.close)),
      ],
    );
  }
}
