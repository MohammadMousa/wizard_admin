import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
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
import '../widgets/wizard_date_picker.dart';
import '../widgets/wizard_filter_controls.dart';
import 'inventory_batches_screen.dart' show placeName;

/// What was bought and what went back to suppliers, grouped four ways.
class PurchaseSummaryScreen extends StatefulWidget {
  const PurchaseSummaryScreen({super.key});

  @override
  State<PurchaseSummaryScreen> createState() => _PurchaseSummaryScreenState();
}

class _PurchaseSummaryScreenState extends State<PurchaseSummaryScreen> {
  static final _day = DateFormat('yyyy-MM-dd');

  late DateTimeRange _range = () {
    final today = DateTime.now();
    final end = DateTime(today.year, today.month, today.day);
    return DateTimeRange(start: end.subtract(const Duration(days: 29)), end: end);
  }();
  List<Map<String, dynamic>> _suppliers = [];
  List<Map<String, dynamic>> _places = [];
  int? _supplierId;
  int? _locationId;
  String _groupBy = 'supplier';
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
          final s = await ApiClient().getSuppliers(token, size: 100);
          _suppliers = ((s['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
        } catch (_) {}
        try {
          _places = await ApiClient().getInventoryLocations(token);
        } catch (_) {}
        if (mounted) setState(() {});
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
      final data = await ApiClient().getPurchaseSummary(token, {
        'from': _day.format(_range.start),
        'to': _day.format(_range.end),
        if (_supplierId != null) 'supplierId': '$_supplierId',
        if (_locationId != null) 'locationId': '$_locationId',
        'groupBy': _groupBy,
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

  void _refilter(VoidCallback change) {
    setState(change);
    _load();
  }

  /// A row's heading: a day or month as it is, a name in the interface language.
  String _keyLabel(Map<String, dynamic> r) =>
      (_groupBy == 'day' || _groupBy == 'month') ? '${r['key']}' : nameInUi(r['name'], r['nameAr'], fallback: '${r['key']}');

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final data = _data;
    final rows = ((data?['rows'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final head = const TextStyle(fontWeight: FontWeight.w600);
    final byProduct = _groupBy == 'product';
    final heading = switch (_groupBy) {
      'product' => l.product,
      'day' => l.date,
      'month' => l.month,
      _ => l.supplier,
    };
    return AccountingPage(
      route: Routes.purchaseSummary,
      title: l.navPurchaseSummary,
      actions: [IconButton(icon: const Icon(Icons.refresh_outlined), tooltip: l.refresh, onPressed: _load)],
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: EdgeInsets.fromLTRB(pagePad(context), 12, pagePad(context), 0),
          child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            WizardFilterDateRange(
              range: _range,
              onTap: () async {
                final r = await showWizardDateRangePicker(context, initial: _range);
                if (r != null) _refilter(() => _range = r);
              },
            ),
            WizardFilterDropdown<String>(
              value: _groupBy,
              hint: l.groupBy,
              items: [
                DropdownMenuItem(value: 'supplier', child: Text(l.groupBySupplier)),
                DropdownMenuItem(value: 'product', child: Text(l.groupByProduct)),
                DropdownMenuItem(value: 'day', child: Text(l.groupByDay)),
                DropdownMenuItem(value: 'month', child: Text(l.groupByMonth)),
              ],
              onChanged: (v) => _refilter(() => _groupBy = v ?? _groupBy),
            ),
            WizardFilterDropdown<int?>(
              value: _supplierId,
              hint: l.allSuppliers,
              items: [
                DropdownMenuItem(value: null, child: Text(l.allSuppliers)),
                for (final s in _suppliers) DropdownMenuItem(value: (s['id'] as num).toInt(), child: Text('${s['name']}')),
              ],
              onChanged: (v) => _refilter(() => _supplierId = v),
            ),
            WizardFilterDropdown<int?>(
              value: _locationId,
              hint: l.allPlaces,
              items: [
                DropdownMenuItem(value: null, child: Text(l.allPlaces)),
                for (final p in _places)
                  DropdownMenuItem(value: (p['location_id'] as num).toInt(), child: Text(placeName(context, p))),
              ],
              onChanged: (v) => _refilter(() => _locationId = v),
            ),
          ]),
        ),
        if (data != null)
          Padding(
            padding: EdgeInsets.fromLTRB(pagePad(context), 12, pagePad(context), 0),
            child: Wrap(spacing: 28, runSpacing: 6, children: [
              Text('${l.totalPurchased}: ${riyalText(data['totalPurchased'])}'),
              Text('${l.totalReturned}: ${riyalText(data['totalReturned'])}'),
              Text('${l.netPurchases}: ${riyalText(data['netPurchases'])}',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(l.plAmountsNote, style: TextStyle(fontSize: 12, color: scheme.outline)),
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
                        ? Center(child: Text(l.noEntries))
                        : LayoutBuilder(
                            builder: (_, c) => SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: ConstrainedBox(
                                constraints: BoxConstraints(minWidth: c.maxWidth),
                                child: SingleChildScrollView(
                                  child: DataTable(
                                    showCheckboxColumn: false,
                                    columnSpacing: 24,
                                    horizontalMargin: 20,
                                    columns: [
                                      DataColumn(label: Text(heading, style: head)),
                                      if (byProduct) DataColumn(label: Text(l.barcode, style: head)),
                                      DataColumn(label: Text(l.totalPurchased, style: head), numeric: true),
                                      DataColumn(label: Text(l.totalReturned, style: head), numeric: true),
                                      DataColumn(label: Text(l.netPurchases, style: head), numeric: true),
                                      DataColumn(label: Text(l.quantityReceived, style: head), numeric: true),
                                      DataColumn(label: Text(l.quantityReturned, style: head), numeric: true),
                                    ],
                                    rows: [
                                      for (final r in rows)
                                        DataRow(cells: [
                                          DataCell(ConstrainedBox(
                                              constraints: const BoxConstraints(maxWidth: 260),
                                              child: Text(isolate(_keyLabel(r)),
                                                  maxLines: 2,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(fontWeight: FontWeight.w600)))),
                                          if (byProduct)
                                            DataCell(Text(isolate('${r['barcode'] ?? '—'}'), textDirection: TextDirection.ltr)),
                                          DataCell(Text(riyalText(r['purchased']))),
                                          DataCell(Text(riyalText(r['returned']))),
                                          DataCell(Text(riyalText(r['net']), style: const TextStyle(fontWeight: FontWeight.w700))),
                                          DataCell(Text(fmtQty(r['quantityReceived']))),
                                          DataCell(Text(fmtQty(r['quantityReturned']))),
                                        ]),
                                    ],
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
