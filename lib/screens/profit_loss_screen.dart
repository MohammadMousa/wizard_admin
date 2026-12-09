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

/// What the company earned: this period against the one just before it.
class ProfitLossScreen extends StatefulWidget {
  const ProfitLossScreen({super.key});

  @override
  State<ProfitLossScreen> createState() => _ProfitLossScreenState();
}

class _ProfitLossScreenState extends State<ProfitLossScreen> {
  static final _day = DateFormat('yyyy-MM-dd');

  late DateTimeRange _range = () {
    final today = DateTime.now();
    final end = DateTime(today.year, today.month, today.day);
    return DateTimeRange(start: end.subtract(const Duration(days: 29)), end: end);
  }();
  List<Store> _stores = [];
  int? _storeId;
  Map<String, dynamic>? _data;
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
      final data = await ApiClient().getProfitLoss(token, {
        'from': _day.format(_range.start),
        'to': _day.format(_range.end),
        if (_storeId != null) 'storeId': '$_storeId',
      });
      if (mounted) setState(() => _data = data);
    } on ApiException catch (e) {
      if (e.statusCode == 401) return _redirectLogin();
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _pickRange() async {
    final r = await showWizardDateRangePicker(context, initial: _range);
    if (r == null) return;
    setState(() => _range = r);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final data = _data;
    final current = data?['current'] as Map<String, dynamic>?;
    final previous = data?['previous'] as Map<String, dynamic>?;
    final uncosted = ((current?['uncostedSales'] as num?) ?? 0) > 0;
    final uncostedWaste = ((current?['uncostedWasteLines'] as num?) ?? 0).toInt();
    return AccountingPage(
      route: Routes.profitLoss,
      title: l.navProfitLoss,
      actions: [IconButton(icon: const Icon(Icons.refresh_outlined), tooltip: l.refresh, onPressed: _load)],
      child: ListView(
        padding: EdgeInsets.fromLTRB(pagePad(context), 12, pagePad(context), 32),
        children: [
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            WizardFilterDateRange(range: _range, onTap: _pickRange),
            if (_stores.length > 1)
              WizardFilterDropdown<int?>(
                value: _storeId,
                hint: l.allBranches,
                items: [
                  DropdownMenuItem(value: null, child: Text(l.allBranches)),
                  for (final s in _stores) DropdownMenuItem(value: s.id, child: Text(s.label(uiLanguage))),
                ],
                onChanged: (v) {
                  setState(() => _storeId = v);
                  _load();
                },
              ),
            if (_loading) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          ]),
          const SizedBox(height: 12),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Column(children: [
                Text(_error!, style: TextStyle(color: scheme.error)),
                const SizedBox(height: 12),
                FilledButton(onPressed: _load, child: Text(l.retry)),
              ]),
            )
          else if (current != null && previous != null) ...[
            if (uncosted) _warning(l.plUncostedWarning(riyalText(current['uncostedSales']))),
            if (uncostedWaste > 0) _warning(l.plUncostedWaste(fmtCount(uncostedWaste))),
            _statement(current, previous, scheme),
            const SizedBox(height: 4),
            Text(l.plAmountsNote, style: TextStyle(fontSize: 12, color: scheme.outline)),
            const SizedBox(height: 20),
            _byCategory(((data!['expensesByCategory'] as List?) ?? const []).cast<Map<String, dynamic>>(),
                (current['expenses'] as num?) ?? 0, scheme),
          ],
        ],
      ),
    );
  }

  Widget _warning(String text) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Colors.amber.shade50, borderRadius: BorderRadius.circular(8)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.warning_amber_rounded, color: Colors.amber.shade800, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: TextStyle(color: Colors.amber.shade900, fontSize: 13))),
        ]),
      );

  String _period(Object? from, Object? to) => '$from → $to';

  Widget _statement(Map<String, dynamic> cur, Map<String, dynamic> prev, ColorScheme scheme) {
    final l = context.l;
    final head = const TextStyle(fontWeight: FontWeight.w600);
    // Lines that take away from profit are shown as negative amounts.
    final lines = <(String, String, bool, bool)>[
      (l.plSales, 'sales', false, false),
      (l.plReturns, 'returns', true, false),
      (l.plNetSales, 'netSales', false, true),
      (l.plCostOfSales, 'costOfSales', true, false),
      (l.plGrossProfit, 'grossProfit', false, true),
      (l.plWaste, 'waste', true, false),
      (l.plExpenses, 'expenses', true, false),
      (l.plOtherRevenue, 'otherRevenue', false, false),
      (l.plNetProfit, 'netProfit', false, true),
    ];
    num value(Map<String, dynamic> m, String key, bool minus) {
      final v = (m[key] as num?) ?? 0;
      return minus ? -v : v;
    }

    DataRow row((String, String, bool, bool) line) {
      final (label, key, minus, bold) = line;
      final c = value(cur, key, minus);
      final p = value(prev, key, minus);
      final diff = c - p;
      final pct = p == 0 ? null : (diff / p.abs()) * 100;
      final style = TextStyle(fontWeight: bold ? FontWeight.w700 : FontWeight.w400);
      final isNet = key == 'netProfit';
      return DataRow(
        color: bold ? WidgetStatePropertyAll(scheme.surfaceContainerLow) : null,
        cells: [
          DataCell(Text(label, style: style)),
          DataCell(Text(riyalSignedText(c),
              style: style.copyWith(color: isNet ? (c < 0 ? scheme.error : const Color(0xFF2E7D32)) : null))),
          DataCell(Text(riyalSignedText(p), style: style.copyWith(color: scheme.onSurfaceVariant))),
          DataCell(Text(
              diff == 0 ? '—' : '${riyalSignedText(diff)}${pct == null ? '' : '  (${pct >= 0 ? '+' : ''}${fmtAvg(pct)}%)'}',
              style: TextStyle(color: diff == 0 ? scheme.outline : (diff > 0 ? const Color(0xFF2E7D32) : scheme.error)))),
        ],
      );
    }

    return AccountingBox(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columnSpacing: 32,
          horizontalMargin: 20,
          columns: [
            const DataColumn(label: Text('')),
            DataColumn(
                label: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(l.plCurrent, style: head),
                  Text(_period(_day.format(_range.start), _day.format(_range.end)),
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w400)),
                ]),
                numeric: true),
            DataColumn(
                label: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(l.plPrevious, style: head),
                  Text(_period(prev['from'], prev['to']),
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w400)),
                ]),
                numeric: true),
            DataColumn(label: Text(l.plChange, style: head), numeric: true),
          ],
          rows: [for (final line in lines) row(line)],
        ),
      ),
    );
  }

  Widget _byCategory(List<Map<String, dynamic>> items, num total, ColorScheme scheme) {
    final l = context.l;
    final head = const TextStyle(fontWeight: FontWeight.w600);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(l.plExpensesByCategory, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
      if (items.isEmpty)
        Padding(padding: const EdgeInsets.only(top: 12), child: Text(l.noEntries, style: TextStyle(color: scheme.outline)))
      else
        AccountingBox(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columnSpacing: 32,
              horizontalMargin: 20,
              columns: [
                DataColumn(label: Text(l.category, style: head)),
                DataColumn(label: Text(l.amount, style: head), numeric: true),
                DataColumn(label: Text(l.plShare, style: head), numeric: true),
              ],
              rows: [
                for (final c in items)
                  DataRow(cells: [
                    DataCell(Text(c['categoryId'] == null
                        ? l.plUncategorised
                        : isolate(nameInUi(c['name'], c['nameAr'])))),
                    DataCell(Text(riyalText(c['amount']))),
                    DataCell(Text(total == 0 ? '—' : '${fmtAvg((((c['amount'] as num?) ?? 0) / total) * 100)}%')),
                  ]),
              ],
            ),
          ),
        ),
    ]);
  }
}
