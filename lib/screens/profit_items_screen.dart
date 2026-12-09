import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../models/store.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/localized_name.dart';
import '../utils/locale_format.dart';
import '../utils/number_format.dart';
import '../widgets/accounting_ui.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/wizard_date_picker.dart';
import '../widgets/wizard_filter_controls.dart';
import '../widgets/wizard_pagination_bar.dart';

/// Revenue, cost and profit for each product sold, after returns.
class ProfitItemsScreen extends StatefulWidget {
  const ProfitItemsScreen({super.key});

  @override
  State<ProfitItemsScreen> createState() => _ProfitItemsScreenState();
}

class _ProfitItemsScreenState extends State<ProfitItemsScreen> {
  static const _pageSize = 20;
  static final _day = DateFormat('yyyy-MM-dd');

  late DateTimeRange _range = () {
    final today = DateTime.now();
    final end = DateTime(today.year, today.month, today.day);
    return DateTimeRange(start: end.subtract(const Duration(days: 29)), end: end);
  }();
  List<Store> _stores = [];
  int? _storeId;
  String _sort = 'profit';
  int _page = 0;
  Map<String, dynamic>? _summary;
  List<Map<String, dynamic>> _items = [];
  int _totalCount = 0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final token = context.read<AuthState>().token;
      if (token != null) {
        try {
          final stores = await ApiClient().getStoresForPicker(token);
          if (mounted) setState(() => _stores = stores);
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
      final data = await ApiClient().getProfitItems(token, {
        'from': _day.format(_range.start),
        'to': _day.format(_range.end),
        if (_storeId != null) 'storeId': '$_storeId',
        'sort': _sort,
        'page': '$_page',
        'size': '$_pageSize',
      });
      if (!mounted) return;
      setState(() {
        _summary = data['summary'] as Map<String, dynamic>?;
        _items = ((data['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
        _totalCount = (data['totalCount'] as num?)?.toInt() ?? _items.length;
      });
    } on ApiException catch (e) {
      if (e.statusCode == 401) return _redirectLogin();
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
    if (mounted) setState(() => _loading = false);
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

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final uncosted = ((_summary?['uncostedRevenue'] as num?) ?? 0) > 0;
    return AccountingPage(
      route: Routes.profitItems,
      title: l.navProfitItems,
      actions: [IconButton(icon: const Icon(Icons.refresh_outlined), tooltip: l.refresh, onPressed: _load)],
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: EdgeInsets.fromLTRB(pagePad(context), 12, pagePad(context), 0),
          child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            WizardFilterDateRange(range: _range, onTap: _pickRange),
            if (_stores.length > 1)
              WizardFilterDropdown<int?>(
                value: _storeId,
                hint: l.allBranches,
                items: [
                  DropdownMenuItem(value: null, child: Text(l.allBranches)),
                  for (final s in _stores) DropdownMenuItem(value: s.id, child: Text(s.label(uiLanguage))),
                ],
                onChanged: (v) => _refilter(() => _storeId = v),
              ),
            WizardFilterDropdown<String>(
              value: _sort,
              hint: l.piSort,
              items: [
                DropdownMenuItem(value: 'profit', child: Text(l.piSortProfit)),
                DropdownMenuItem(value: 'margin', child: Text(l.piSortMargin)),
                DropdownMenuItem(value: 'revenue', child: Text(l.piSortRevenue)),
                DropdownMenuItem(value: 'qty', child: Text(l.piSortQty)),
                DropdownMenuItem(value: 'loss', child: Text(l.piSortLoss)),
              ],
              onChanged: (v) => _refilter(() => _sort = v ?? _sort),
            ),
          ]),
        ),
        if (_summary != null)
          Padding(
            padding: EdgeInsets.fromLTRB(pagePad(context), 12, pagePad(context), 0),
            child: Wrap(spacing: 24, runSpacing: 4, children: [
              Text('${l.revenue}: ${riyalText(_summary!['revenue'])}'),
              Text('${l.piCost}: ${riyalText(_summary!['cost'])}'),
              Text('${l.piProfit}: ${riyalSignedText((_summary!['profit'] as num?) ?? 0)}',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
          ),
        if (uncosted)
          Container(
            margin: EdgeInsets.fromLTRB(pagePad(context), 12, pagePad(context), 0),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.amber.shade50, borderRadius: BorderRadius.circular(8)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.warning_amber_rounded, color: Colors.amber.shade800, size: 20),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(l.piUncostedWarning(riyalText(_summary!['uncostedRevenue'])),
                      style: TextStyle(color: Colors.amber.shade900, fontSize: 13))),
            ]),
          ),
        Expanded(child: _table(scheme, uncosted)),
      ]),
    );
  }

  Widget _table(ColorScheme scheme, bool showUncosted) {
    final l = context.l;
    final head = const TextStyle(fontWeight: FontWeight.w600);
    final from = _page * _pageSize + 1;
    final to = ((_page + 1) * _pageSize).clamp(0, _totalCount);
    final rows = _items.map((p) {
      final profit = (p['profit'] as num?) ?? 0;
      final margin = p['margin'] as num?;
      final uncostedRevenue = (p['uncosted_revenue'] as num?) ?? 0;
      return DataRow(cells: [
        DataCell(ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 260),
            child: Text(isolate(parseLocalizedName(p['product_name'], fallback: '${p['product_name'] ?? ''}')),
                maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)))),
        DataCell(Text(p['category_name'] == null ? '—' : isolate('${p['category_name']}'))),
        DataCell(Text(fmtQty(p['net_qty']))),
        DataCell(Text(riyalText(p['revenue']))),
        DataCell(Text(riyalText(p['cost']))),
        DataCell(Text(riyalSignedText(profit),
            style: TextStyle(fontWeight: FontWeight.w700, color: profit < 0 ? scheme.error : null))),
        DataCell(Text(margin == null ? '—' : '${fmtAvg(margin)}%')),
        if (showUncosted)
          DataCell(Text(uncostedRevenue > 0 ? riyalText(uncostedRevenue) : '—',
              style: TextStyle(color: uncostedRevenue > 0 ? Colors.amber.shade900 : scheme.outline))),
      ]);
    }).toList();

    return AccountingBox(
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
                  ? Center(child: Text(l.noEntries))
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
                                DataColumn(label: Text(l.category, style: head)),
                                DataColumn(label: Text(l.piQty, style: head), numeric: true),
                                DataColumn(label: Text(l.revenue, style: head), numeric: true),
                                DataColumn(label: Text(l.piCost, style: head), numeric: true),
                                DataColumn(label: Text(l.piProfit, style: head), numeric: true),
                                DataColumn(label: Text(l.piMargin, style: head), numeric: true),
                                if (showUncosted) DataColumn(label: Text(l.piUncosted, style: head), numeric: true),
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
      ]),
    );
  }
}
