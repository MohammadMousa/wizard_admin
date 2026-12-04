// ignore: avoid_web_libraries_in_flutter
import '../l10n/l10n_ext.dart';
import 'dart:html' as html;

import 'package:flutter/material.dart';
import '../utils/locale_format.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/employee.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/number_format.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/error_dialog.dart';
import '../widgets/product_search_field.dart';
import '../widgets/wizard_date_picker.dart';
import '../widgets/wizard_filter_controls.dart';
import '../widgets/wizard_pagination_bar.dart';
import '../utils/localized_name.dart';
import 'waste_record_screen.dart';

/// Inventory wastes (api level 5): list with summary, filters, export, detail.
class InventoryWastesScreen extends StatefulWidget {
  const InventoryWastesScreen({super.key});

  @override
  State<InventoryWastesScreen> createState() => _InventoryWastesScreenState();
}

class _InventoryWastesScreenState extends State<InventoryWastesScreen> {
  static const _pageSize = 20;
  static final _dateFmt = DateFormat('yyyy-MM-dd');
  static final _dtFmt = DateFormat('yyyy-MM-dd HH:mm');

  // Filters
  int? _locationId;
  String? _reason;
  int? _employeeId;
  int? _productId;
  DateTimeRange? _range;
  final _searchCtrl = TextEditingController();

  // Lookups
  List<Map<String, dynamic>> _reasons = [];
  List<Map<String, dynamic>> _places = [];
  List<Employee> _employees = [];

  // Data
  List<Map<String, dynamic>> _items = [];
  Map<String, dynamic> _summary = {};
  int _total = 0;
  int _page = 0;
  bool _loading = true;
  bool _exporting = false;
  bool _showReport = false;
  String _groupBy = 'place';
  List<Map<String, dynamic>> _reportRows = [];
  String? _error;

  // Local sort over the loaded page.
  int _sortCol = 1;
  bool _sortAsc = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String? get _token => context.read<AuthState>().token;

  Future<void> _init() async {
    final token = _token;
    if (token == null) return _redirectLogin();
    try {
      final r = await Future.wait([
        ApiClient().getWasteReasons(token),
        ApiClient().getInventoryLocations(token),
        ApiClient().getEmployees(token),
      ]);
      if (!mounted) return;
      setState(() {
        _reasons = r[0] as List<Map<String, dynamic>>;
        _places = (r[1] as List).cast<Map<String, dynamic>>();
        _employees = (r[2] as List).cast<Employee>();
      });
      await _load();
    } on ApiException catch (e) {
      if (e.statusCode == 401) return _redirectLogin();
      if (mounted) setState(() { _error = e.message; _loading = false; });
    }
  }

  void _redirectLogin() {
    context.read<AuthState>().logout();
    Navigator.of(context).pushReplacementNamed(Routes.login);
  }

  String? get _from => _range == null ? null : _dateFmt.format(_range!.start);
  String? get _to => _range == null ? null : _dateFmt.format(_range!.end);

  Future<void> _load() async {
    final token = _token;
    if (token == null) return _redirectLogin();
    setState(() { _loading = true; _error = null; });
    try {
      final d = await ApiClient().getWastes(token,
          locationId: _locationId, reason: _reason, employeeId: _employeeId, productId: _productId,
          search: _searchCtrl.text.trim(), from: _from, to: _to, page: _page, size: _pageSize);
      if (!mounted) return;
      if (_showReport) {
        final rep = await ApiClient().getWasteReport(token, _groupBy,
            locationId: _locationId, reason: _reason, employeeId: _employeeId, productId: _productId,
            from: _from, to: _to);
        if (!mounted) return;
        _reportRows = (rep['rows'] as List? ?? []).cast<Map<String, dynamic>>();
      }
      setState(() {
        _items = (d['items'] as List? ?? []).cast<Map<String, dynamic>>();
        _summary = (d['summary'] as Map?)?.cast<String, dynamic>() ?? {};
        _total = (d['totalCount'] as num?)?.toInt() ?? 0;
        _applySort();
        _loading = false;
      });
    } on ApiException catch (e) {
      if (e.statusCode == 401) return _redirectLogin();
      if (mounted) setState(() { _error = e.message; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  void _refilter(VoidCallback change) {
    setState(() { change(); _page = 0; });
    _load();
  }

  // ---- labels ----
  String _reasonLabel(String? code) {
    for (final r in _reasons) {
      if (r['code'] == code) return (r['nameEn'] ?? code ?? '').toString();
    }
    return code ?? '—';
  }

  String _placeLabel(Map<String, dynamic> p) =>
      parseLocalizedName(p['display_name'], fallback: p['name']?.toString() ?? '') +
      (p['kind'] == 'WAREHOUSE' ? '  (${context.l.warehouse})' : '');

  /// The place of a waste row: the display name when known, else the raw name.
  String _rowPlace(Map<String, dynamic> r) {
    final id = (r['locationId'] as num?)?.toInt();
    for (final p in _places) {
      if ((p['location_id'] as num?)?.toInt() == id) return _placeLabel(p);
    }
    return '${r['locationName'] ?? r['branchName'] ?? '—'}';
  }

  String _employeeLabel(Employee e) {
    final full = [e.firstName, e.lastName].where((s) => s != null && s.isNotEmpty).join(' ');
    return full.isEmpty ? e.username : full;
  }

  String _dateOf(dynamic v) {
    if (v == null) return '—';
    final d = DateTime.tryParse(v.toString());
    return d == null ? v.toString() : _dtFmt.format(d.toLocal());
  }

  // ---- sorting ----
  static const _sortKeys = [
    'id', 'occurredAt', 'branchName', 'reason', 'employeeName', 'createdByName', 'itemCount', 'quantity',
  ];

  void _applySort() {
    final key = _sortKeys[_sortCol];
    _items.sort((a, b) {
      final va = a[key], vb = b[key];
      final c = (va is num && vb is num) ? va.compareTo(vb) : '${va ?? ''}'.compareTo('${vb ?? ''}');
      return _sortAsc ? c : -c;
    });
  }

  void _sort(int col) {
    setState(() {
      if (_sortCol == col) {
        _sortAsc = !_sortAsc;
      } else {
        _sortCol = col;
        _sortAsc = true;
      }
      _applySort();
    });
  }

  // ---- actions ----
  Future<void> _pickRange() async {
    final r = await showWizardDateRangePicker(context, initial: _range);
    if (r != null) _refilter(() => _range = r);
  }

  Future<void> _export(String format) async {
    final token = _token;
    if (token == null) return;
    setState(() => _exporting = true);
    try {
      final bytes = await ApiClient().exportWastes(token, format,
          locationId: _locationId, reason: _reason, employeeId: _employeeId, productId: _productId,
          search: _searchCtrl.text.trim(), from: _from, to: _to);
      final mime = format == 'xlsx'
          ? 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
          : 'text/csv;charset=utf-8';
      final url = html.Url.createObjectUrlFromBlob(html.Blob([bytes], mime));
      html.AnchorElement(href: url)
        ..setAttribute('download', 'inventory_wastes.$format')
        ..click();
      html.Url.revokeObjectUrl(url);
    } on ApiException catch (e) {
      if (mounted) showErrorDialog(context, e.message);
    } catch (e) {
      if (mounted) showErrorDialog(context, e.toString());
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _record() async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => WasteRecordScreen(
        places: [for (final p in _places.where((p) => p['active'] != false && p['active'] != 0)) WasteChoice((p['location_id'] as num).toInt(), _placeLabel(p))],
        reasons: [for (final r in _reasons) WasteChoice(r['code'].toString(), (r['nameEn'] ?? r['code']).toString())],
        employees: [for (final e in _employees) WasteChoice(e.id, _employeeLabel(e))],
      ),
    ));
    if (saved == true && mounted) {
      _page = 0;
      _load();
    }
  }

  Future<void> _openDetail(Map<String, dynamic> row) async {
    final token = _token;
    if (token == null) return;
    try {
      final d = await ApiClient().getWaste(token, (row['id'] as num).toInt());
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (_) => _WasteDetailDialog(
        waste: d, reason: _reasonLabel(d['reason']?.toString()), dateText: _dateOf(d['occurredAt']),
        createdText: _dateOf(d['createdAt']),
      ));
    } on ApiException catch (e) {
      if (mounted) showErrorDialog(context, e.message);
    }
  }

  // ---- build ----
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSidebar(currentRoute: Routes.inventoryWastes),
          Expanded(
            child: _loading && _items.isEmpty && _error == null
                ? const Center(child: CircularProgressIndicator())
                : _error != null && _items.isEmpty
                    ? Center(
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(_error!, style: TextStyle(color: scheme.error)),
                        const SizedBox(height: 16),
                        FilledButton(onPressed: _load, child: Text(context.l.retry)),
                      ]))
                    : LayoutBuilder(builder: (context, c) {
                        final narrow = MediaQuery.sizeOf(context).width < kNarrowWidth;
                        final head = [_header(scheme), _summaryCards(scheme), _filters(scheme), _viewBar(scheme)];
                        return narrow
                            ? ListView(children: [...head, SizedBox(height: 560, child: _showReport ? _reportTable(scheme) : _table(scheme))])
                            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                ...head,
                                Expanded(child: _showReport ? _reportTable(scheme) : _table(scheme)),
                              ]);
                      }),
          ),
        ],
      ),
    );
  }

  Widget _header(ColorScheme scheme) {
    final auth = context.watch<AuthState>();
    return Padding(
      padding: EdgeInsets.fromLTRB(pagePad(context), 20, pagePad(context), 0),
      child: adaptiveRow(context, children: [
        Text(context.l.inventoryWastes,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
        const Spacer(),
        if (_loading)
          const Padding(
            padding: EdgeInsets.only(right: 12),
            child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
          ),
        MenuAnchor(
          menuChildren: [
            MenuItemButton(onPressed: () => _export('csv'), child: Text(context.l.csv)),
            MenuItemButton(onPressed: () => _export('xlsx'), child: Text(context.l.excelXlsx)),
          ],
          builder: (_, ctrl, __) => OutlinedButton.icon(
            icon: _exporting
                ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.download_outlined, size: 16),
            label: Text(context.l.export_),
            onPressed: _exporting ? null : () => ctrl.isOpen ? ctrl.close() : ctrl.open(),
          ),
        ),
        const SizedBox(width: 8),
        if (auth.canCreateWastes) ...[
          FilledButton.icon(
            icon: const Icon(Icons.add, size: 16),
            label: Text(context.l.recordWaste),
            onPressed: _record,
          ),
          const SizedBox(width: 8),
        ],
        IconButton(icon: const Icon(Icons.refresh_outlined), tooltip: context.l.refresh, onPressed: _load),
      ]),
    );
  }

  Widget _summaryCards(ColorScheme scheme) {
    final byReason = ((_summary['byReason'] as List?) ?? []).cast<Map<String, dynamic>>();
    Widget card(String title, String value, {String? sub}) => Container(
          width: 170,
          height: 92,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            const SizedBox(height: 2),
            Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            if (sub != null) Text(sub, style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
          ]),
        );
    return Padding(
      padding: EdgeInsets.fromLTRB(pagePad(context), 14, pagePad(context), 0),
      child: Wrap(spacing: 10, runSpacing: 10, children: [
        card('Total quantity', fmtQty(_summary['totalQuantity']), sub: 'All reasons'),
        if (_summary['totalCost'] != null) card(context.l.wasteTotalCost, fmtMoney(_summary['totalCost']), sub: 'All reasons'),
        for (final r in byReason)
          card(_reasonLabel(r['reason']?.toString()), fmtQty(r['quantity']),
              sub: '${fmtCount(r['wastes'])} ${((r['wastes'] as num?) ?? 0) == 1 ? 'waste' : 'wastes'}'),
      ]),
    );
  }

  Widget _viewBar(ColorScheme scheme) {
    final l = context.l;
    return Padding(
      padding: EdgeInsets.fromLTRB(pagePad(context), 0, pagePad(context), 12),
      child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SegmentedButton<bool>(
          segments: [
            ButtonSegment(value: false, label: Text(l.wasteViewList)),
            ButtonSegment(value: true, label: Text(l.wasteViewReport)),
          ],
          selected: {_showReport},
          showSelectedIcon: false,
          onSelectionChanged: (s) {
            setState(() => _showReport = s.first);
            _load();
          },
        ),
        if (_showReport)
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'place', label: Text(l.wasteGroupPlace)),
              ButtonSegment(value: 'reason', label: Text(l.wasteGroupReason)),
              ButtonSegment(value: 'product', label: Text(l.wasteGroupProduct)),
              ButtonSegment(value: 'day', label: Text(l.wasteGroupDay)),
            ],
            selected: {_groupBy},
            showSelectedIcon: false,
            onSelectionChanged: (s) {
              setState(() => _groupBy = s.first);
              _load();
            },
          ),
      ]),
    );
  }

  String _groupLabel(Map<String, dynamic> r) {
    switch (_groupBy) {
      case 'place':
        final id = int.tryParse('${r['key']}');
        for (final p in _places) {
          if ((p['location_id'] as num?)?.toInt() == id) return _placeLabel(p);
        }
        return '${r['label'] ?? '—'}' + (r['kind'] == 'WAREHOUSE' ? '  (${context.l.warehouse})' : '');
      case 'reason':
        return _reasonLabel(r['key']?.toString());
      default:
        return '${r['label'] ?? r['key'] ?? '—'}';
    }
  }

  Widget _reportTable(ColorScheme scheme) {
    final l = context.l;
    final head = const TextStyle(fontWeight: FontWeight.w600);
    final hasCost = _reportRows.any((r) => r['cost'] != null);
    // Share of the loss: by money when costs are visible, else by quantity.
    double metric(Map<String, dynamic> r) =>
        ((hasCost ? r['cost'] : r['quantity']) as num?)?.toDouble() ?? 0;
    final total = _reportRows.fold<double>(0, (a, r) => a + metric(r));
    final uncosted = _reportRows.fold<int>(0, (a, r) => a + (((r['uncostedLines'] as num?) ?? 0).toInt()));
    final groupHead = switch (_groupBy) {
      'place' => l.place,
      'reason' => l.crReason,
      'product' => l.product,
      _ => l.date,
    };
    return Container(
      margin: EdgeInsets.fromLTRB(pagePad(context), 0, pagePad(context), 24),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_loading) const LinearProgressIndicator(),
        Expanded(
          child: _reportRows.isEmpty && !_loading
              ? Center(child: Text(l.wasteNoReport))
              : LayoutBuilder(
                  builder: (_, c) => SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minWidth: c.maxWidth),
                      child: SingleChildScrollView(
                        child: DataTable(
                          columnSpacing: 24,
                          horizontalMargin: 20,
                          columns: [
                            DataColumn(label: Text(groupHead, style: head)),
                            DataColumn(label: Text(l.wasteWastes, style: head), numeric: true),
                            DataColumn(label: Text(l.quantity, style: head), numeric: true),
                            if (hasCost) DataColumn(label: Text(l.wasteTotalCost, style: head), numeric: true),
                            DataColumn(label: Text(l.wasteShare, style: head)),
                          ],
                          rows: [
                            for (final r in _reportRows)
                              DataRow(cells: [
                                DataCell(Text(_groupLabel(r))),
                                DataCell(Text(fmtCount(r['wastes']))),
                                DataCell(Text(fmtQty(r['quantity']))),
                                if (hasCost) DataCell(Text(fmtMoney(r['cost']))),
                                DataCell(SizedBox(
                                  width: 140,
                                  child: Row(children: [
                                    Expanded(
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(4),
                                        child: LinearProgressIndicator(
                                          value: total <= 0 ? 0 : metric(r) / total,
                                          minHeight: 8,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(total <= 0 ? '0%' : '${(metric(r) / total * 100).toStringAsFixed(0)}%',
                                        style: const TextStyle(fontSize: 12)),
                                  ]),
                                )),
                              ]),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
        ),
        if (hasCost && uncosted > 0) ...[
          Divider(height: 1, color: scheme.outlineVariant),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text('${l.wasteUncosted}: ${fmtCount(uncosted)}',
                style: TextStyle(fontSize: 12, color: scheme.outline)),
          ),
        ],
      ]),
    );
  }

  Widget _filters(ColorScheme scheme) {
    return Padding(
      padding: EdgeInsets.fromLTRB(pagePad(context), 14, pagePad(context), 12),
      child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        WizardFilterDropdown<int?>(
          value: _locationId,
          hint: context.l.selectPlace,
          items: [
            DropdownMenuItem(value: null, child: Text(context.l.selectPlace)),
            for (final p in _places)
              DropdownMenuItem(value: (p['location_id'] as num).toInt(), child: Text(_placeLabel(p))),
          ],
          onChanged: (v) => _refilter(() => _locationId = v),
        ),
        WizardFilterDropdown<String?>(
          value: _reason,
          hint: context.l.allReasons,
          items: [
            DropdownMenuItem(value: null, child: Text(context.l.allReasons)),
            for (final r in _reasons)
              DropdownMenuItem(value: r['code'].toString(), child: Text((r['nameEn'] ?? r['code']).toString())),
          ],
          onChanged: (v) => _refilter(() => _reason = v),
        ),
        WizardFilterDropdown<int?>(
          value: _employeeId,
          hint: context.l.allCashiers,
          items: [
            DropdownMenuItem(value: null, child: Text(context.l.allCashiers)),
            for (final e in _employees) DropdownMenuItem(value: e.id, child: Text(_employeeLabel(e))),
          ],
          onChanged: (v) => _refilter(() => _employeeId = v),
        ),
        WizardFilterDateRange(
          range: _range,
          onTap: _pickRange,
          onClear: () => _refilter(() => _range = null),
        ),
        ProductSearchField(
          hintText: context.l.searchProduct,
          onSearch: (q) async {
            final t = _token;
            return t == null ? [] : ApiClient().getAdminProducts(t, search: q);
          },
          labelBuilder: (p) => parseLocalizedName(p['name']),
          onSelected: (p) => _refilter(() => _productId = p == null ? null : (p['id'] as num).toInt()),
        ),
        WizardSearchField(
          controller: _searchCtrl,
          hintText: context.l.wasteSearchHint,
          width: 200,
          onSubmitted: () { _page = 0; _load(); },
          onClear: () { _page = 0; _load(); },
        ),
      ]),
    );
  }

  DataColumn _col(ColorScheme scheme, String label, int i) {
    final active = _sortCol == i;
    return DataColumn(
      headingRowAlignment: MainAxisAlignment.center,
      label: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(width: 3),
        Icon(active ? (_sortAsc ? Icons.arrow_upward : Icons.arrow_downward) : Icons.unfold_more,
            size: 13, color: active ? scheme.primary : scheme.outline.withValues(alpha: 0.5)),
      ]),
      onSort: (c, _) => _sort(c),
    );
  }

  Widget _table(ColorScheme scheme) {
    final from = _page * _pageSize + 1;
    final to = ((_page + 1) * _pageSize).clamp(0, _total);
    final labels = ['ID', 'Date', 'Place', 'Reason', 'Employee', 'Created by', 'Lines', 'Quantity'];
    return Container(
      margin: EdgeInsets.fromLTRB(pagePad(context), 0, pagePad(context), 24),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_loading) const LinearProgressIndicator(),
        Expanded(
          child: _items.isEmpty && !_loading
              ? Center(child: Text(context.l.noWastes))
              : LayoutBuilder(
                  builder: (_, c) => SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minWidth: c.maxWidth),
                      child: SingleChildScrollView(
                        child: DataTable(
                          showCheckboxColumn: false,
                          columnSpacing: 18,
                          horizontalMargin: 20,
                          headingRowColor: WidgetStatePropertyAll(scheme.surfaceContainerHighest),
                          dataRowMinHeight: 40,
                          dataRowMaxHeight: 48,
                          columns: [
                            for (var i = 0; i < labels.length; i++) _col(scheme, labels[i], i),
                            const DataColumn(label: Center(child: Text('')), headingRowAlignment: MainAxisAlignment.center),
                          ],
                          rows: [
                            for (final r in _items)
                              DataRow(onSelectChanged: (_) => _openDetail(r), cells: [
                                DataCell(Center(child: Text('#${r['id']}'))),
                                DataCell(Center(child: Text(_dateOf(r['occurredAt'])))),
                                DataCell(Center(child: Text(_rowPlace(r)))),
                                DataCell(Center(child: Text(_reasonLabel(r['reason']?.toString())))),
                                DataCell(Center(child: Text(isolate('${r['employeeName'] ?? '—'}')))),
                                DataCell(Center(child: Text(isolate('${r['createdByName'] ?? '—'}')))),
                                DataCell(Center(child: Text(fmtCount(r['itemCount'])))),
                                DataCell(Center(child: Text(fmtQty(r['quantity'])))),
                                DataCell(TextButton.icon(
                                  icon: const Icon(Icons.visibility_outlined, size: 16),
                                  label: Text(context.l.view),
                                  onPressed: () => _openDetail(r),
                                )),
                              ]),
                          ],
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
              _total == 0 ? context.l.noEntries : context.l.showingEntries(fmtCount(from), fmtCount(to), fmtCount(_total)),
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
            const Spacer(),
            WizardPaginationBar(
              page: _page,
              totalCount: _total,
              pageSize: _pageSize,
              onPage: (p) { setState(() => _page = p); _load(); },
            ),
          ]),
        ),
      ]),
    );
  }
}

class _WasteDetailDialog extends StatelessWidget {
  final Map<String, dynamic> waste;
  final String reason;
  final String dateText;
  final String createdText;
  const _WasteDetailDialog({
    required this.waste, required this.reason, required this.dateText, required this.createdText,
  });

  @override
  Widget build(BuildContext context) {
    final items = ((waste['items'] as List?) ?? []).cast<Map<String, dynamic>>();
    Widget kv(String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 110, child: Text(k, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))),
            Expanded(child: Text(v)),
          ]),
        );
    final notes = waste['notes']?.toString() ?? '';
    final hasCost = waste['totalCost'] != null;
    return AlertDialog(
      title: Text('Waste #${waste['id']}'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            kv('Date', dateText),
            kv('Place', '${waste['locationName'] ?? waste['branchName'] ?? '—'}'),
            kv('Reason', reason),
            kv('Employee', '${waste['employeeName'] ?? '—'}'),
            kv('Created by', '${waste['createdByName'] ?? '—'}'),
            kv('Created at', createdText),
            if (notes.isNotEmpty) kv('Notes', notes),
            if (hasCost) kv(context.l.wasteTotalCost, fmtMoney(waste['totalCost'])),
            const SizedBox(height: 12),
            DataTable(
              columnSpacing: 16,
              horizontalMargin: 0,
              columns: [
                DataColumn(label: Text(context.l.barcode)),
                DataColumn(label: Text(context.l.product)),
                DataColumn(label: Text(context.l.qty), numeric: true),
                if (hasCost) DataColumn(label: Text(context.l.poUnitCost), numeric: true),
                if (hasCost) DataColumn(label: Text(context.l.poLineCost), numeric: true),
              ],
              rows: [
                for (final i in items)
                  DataRow(cells: [
                    DataCell(Text(isolate('${i['barcode'] ?? '—'}'))),
                    DataCell(Text(isolate('${i['nameEn'] ?? i['nameAr'] ?? '—'}'))),
                    DataCell(Text(fmtQty(i['quantity']))),
                    if (hasCost) DataCell(Text(i['unitCost'] == null ? '—' : fmtMoney(i['unitCost']))),
                    if (hasCost) DataCell(Text(i['lineCost'] == null ? '—' : fmtMoney(i['lineCost']))),
                  ]),
              ],
            ),
          ]),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(context.l.close))],
    );
  }
}
