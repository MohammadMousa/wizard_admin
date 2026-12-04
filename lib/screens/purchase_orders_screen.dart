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
import '../widgets/wizard_date_picker.dart';
import '../widgets/wizard_filter_controls.dart';
import '../widgets/wizard_pagination_bar.dart';

/// Orders placed with suppliers. Nothing reaches stock until goods are received.
class PurchaseOrdersScreen extends StatefulWidget {
  const PurchaseOrdersScreen({super.key});

  @override
  State<PurchaseOrdersScreen> createState() => _PurchaseOrdersScreenState();
}

class _PurchaseOrdersScreenState extends State<PurchaseOrdersScreen> {
  static const _pageSize = 20;
  static final _dateFmt = DateFormat('yyyy-MM-dd');

  String? _status;
  int? _supplierId;
  int? _locationId;
  DateTimeRange? _range;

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
      final data = await ApiClient().getPurchaseOrders(
        token,
        status: _status,
        supplierId: _supplierId,
        locationId: _locationId,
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

  /// The order row carries the raw place name; swap in the display name when known.
  String _orderPlace(Map<String, dynamic> o) {
    final id = (o['locationId'] as num?)?.toInt();
    for (final p in _locations) {
      if ((p['location_id'] as num?)?.toInt() == id) return _placeLabel(p);
    }
    return '${o['locationName'] ?? '—'}';
  }

  Future<void> _open(int id) async {
    await Navigator.of(context).pushNamed(Routes.purchaseOrderView, arguments: id);
    if (mounted) _load();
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
          const AdminSidebar(currentRoute: Routes.purchaseOrders),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 20, pagePad(context), 0),
                  child: adaptiveRow(
                    context,
                    children: [
                      Text(l.navPurchaseOrders,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      if (canManage)
                        FilledButton.icon(
                          icon: const Icon(Icons.add, size: 18),
                          label: Text(l.poNew),
                          onPressed: () => Navigator.of(context)
                              .pushNamed(Routes.purchaseOrderForm)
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
                      WizardFilterDropdown<String?>(
                        value: _status,
                        hint: l.selectStatus,
                        items: [
                          DropdownMenuItem(value: null, child: Text(l.selectStatus)),
                          for (final s in kPoStatuses)
                            DropdownMenuItem(value: s, child: Text(poStatusLabel(context, s))),
                        ],
                        onChanged: (v) => _refilter(() => _status = v),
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
    final rows = _items.map((o) {
      final id = (o['id'] as num).toInt();
      String created = '';
      try {
        created = DateFormat('yyyy-MM-dd').format(DateTime.parse('${o['createdAt']}').toLocal());
      } catch (_) {}
      return DataRow(
        onSelectChanged: (_) => _open(id),
        cells: [
          DataCell(Text('#$id')),
          DataCell(Text(isolate('${o['supplierName'] ?? '—'}'))),
          DataCell(Text(_orderPlace(o))),
          DataCell(Text(isolate('${o['reference'] ?? '—'}'))),
          DataCell(PoStatusChip(o['status']?.toString())),
          DataCell(Text(fmtCount(o['itemCount']))),
          DataCell(Text(fmtMoney(o['total']))),
          DataCell(Text(isolate('${o['expectedDate'] ?? '—'}'))),
          DataCell(Text(created)),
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
                    ? Center(child: Text(l.poNone))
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
                                  DataColumn(label: Text(l.poSupplier, style: head)),
                                  DataColumn(label: Text(l.poDeliverTo, style: head)),
                                  DataColumn(label: Text(l.reference, style: head)),
                                  DataColumn(label: Text(l.status, style: head)),
                                  DataColumn(label: Text(l.poItems, style: head), numeric: true),
                                  DataColumn(label: Text(l.total, style: head), numeric: true),
                                  DataColumn(label: Text(l.poExpectedDate, style: head)),
                                  DataColumn(label: Text(l.createdAtLabel, style: head)),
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
