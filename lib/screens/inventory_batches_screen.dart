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
import '../widgets/wizard_pagination_bar.dart';

/// Stock kept by batch and expiry date: what has expired or is about to.
class InventoryBatchesScreen extends StatefulWidget {
  const InventoryBatchesScreen({super.key});

  @override
  State<InventoryBatchesScreen> createState() => _InventoryBatchesScreenState();
}

/// A stock place's name for a picker.
String placeName(BuildContext context, Map<String, dynamic> p) =>
    parseLocalizedName(p['display_name'], fallback: p['name']?.toString() ?? '—') +
    (p['kind'] == 'WAREHOUSE' ? '  (${context.l.warehouse})' : '');

class _InventoryBatchesScreenState extends State<InventoryBatchesScreen> {
  static const _pageSize = 20;

  List<Map<String, dynamic>> _places = [];
  int? _locationId;
  String _status = 'ALL';
  int _days = 30;
  List<Map<String, dynamic>> _items = [];
  int _totalCount = 0;
  int _page = 0;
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
      final data = await ApiClient().getStockBatches(token, {
        if (_locationId != null) 'locationId': '$_locationId',
        'status': _status,
        'days': '$_days',
        'page': '$_page',
        'size': '$_pageSize',
      });
      if (!mounted) return;
      setState(() {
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

  Future<void> _writeOff(Map<String, dynamic> b) async {
    final l = context.l;
    final token = context.read<AuthState>().token;
    if (token == null) return;
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.writeOffBatchQ),
        content: SizedBox(
          width: 400,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(isolate(nameInUi(b['nameEn'], b['nameAr'])), style: const TextStyle(fontWeight: FontWeight.w600)),
            Text('${l.batchNo}: ${isolate('${b['batchNo'] ?? '—'}')} · ${l.quantity}: ${fmtQty(b['quantity'])}'),
            const SizedBox(height: 4),
            Text(l.writeOffBatchNote, style: TextStyle(fontSize: 12, color: Theme.of(ctx).colorScheme.outline)),
            const SizedBox(height: 12),
            TextField(
              controller: reason,
              maxLength: 300,
              decoration: InputDecoration(labelText: l.voidReason, counterText: ''),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l.writeOff)),
        ],
      ),
    );
    final why = reason.text.trim();
    reason.dispose();
    if (ok != true || !mounted) return;
    try {
      final r = await ApiClient().writeOffBatch(token, (b['id'] as num).toInt(), why);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l.batchWrittenOff(fmtQty(r['writtenOff'])))));
      _load();
    } on ApiException catch (e) {
      if (mounted) await showErrorDialog(context, e.message);
    } catch (e) {
      if (mounted) await showErrorDialog(context, '$e');
    }
  }

  String _state(Object? s) {
    final l = context.l;
    return switch (s) {
      'EXPIRED' => l.batchExpired,
      'EXPIRING' => l.batchExpiring,
      'NO_EXPIRY' => l.batchNoExpiry,
      _ => l.batchOk,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final canManage = context.watch<AuthState>().hasPermission('MANAGE_INVENTORY');
    final head = const TextStyle(fontWeight: FontWeight.w600);
    final from = _page * _pageSize + 1;
    final to = ((_page + 1) * _pageSize).clamp(0, _totalCount);
    final rows = _items.map((b) {
      final state = '${b['state']}';
      final color = state == 'EXPIRED'
          ? scheme.error
          : state == 'EXPIRING'
              ? Colors.amber.shade800
              : null;
      final daysLeft = (b['daysLeft'] as num?)?.toInt();
      return DataRow(cells: [
        DataCell(ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 240),
            child: Text(isolate(nameInUi(b['nameEn'], b['nameAr'])),
                maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)))),
        DataCell(Text(isolate('${b['batchNo'] ?? '—'}'), textDirection: TextDirection.ltr)),
        DataCell(Text(isolate('${b['locationName'] ?? '—'}'))),
        DataCell(Text('${b['expiryDate'] ?? '—'}')),
        DataCell(Text(daysLeft == null ? '—' : fmtCount(daysLeft), style: TextStyle(color: color))),
        DataCell(Text(fmtQty(b['quantity']))),
        DataCell(Text(_state(state), style: TextStyle(fontWeight: FontWeight.w600, color: color))),
        DataCell(canManage && ((b['quantity'] as num?) ?? 0) > 0
            ? TextButton(onPressed: () => _writeOff(b), child: Text(l.writeOff))
            : const SizedBox.shrink()),
      ]);
    }).toList();

    return AccountingPage(
      route: Routes.inventoryBatches,
      title: l.navBatches,
      actions: [IconButton(icon: const Icon(Icons.refresh_outlined), tooltip: l.refresh, onPressed: _load)],
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: EdgeInsets.fromLTRB(pagePad(context), 12, pagePad(context), 0),
          child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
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
            WizardFilterDropdown<String>(
              value: _status,
              hint: l.selectStatus,
              items: [
                DropdownMenuItem(value: 'ALL', child: Text(l.batchAll)),
                DropdownMenuItem(value: 'EXPIRED', child: Text(l.batchExpired)),
                DropdownMenuItem(value: 'EXPIRING', child: Text(l.batchExpiring)),
              ],
              onChanged: (v) => _refilter(() => _status = v ?? _status),
            ),
            if (_status == 'EXPIRING')
              WizardFilterDropdown<int>(
                value: _days,
                hint: l.batchWithinDays,
                items: [
                  for (final d in const [7, 14, 30, 60, 90])
                    DropdownMenuItem(value: d, child: Text(l.batchWithinDaysN(fmtCount(d)))),
                ],
                onChanged: (v) => _refilter(() => _days = v ?? _days),
              ),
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
                        ? Center(child: Text(l.noBatches))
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
                                      DataColumn(label: Text(l.batchNo, style: head)),
                                      DataColumn(label: Text(l.place, style: head)),
                                      DataColumn(label: Text(l.expiryDate, style: head)),
                                      DataColumn(label: Text(l.daysLeft, style: head), numeric: true),
                                      DataColumn(label: Text(l.quantity, style: head), numeric: true),
                                      DataColumn(label: Text(l.status, style: head)),
                                      const DataColumn(label: Text('')),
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
          ),
        ),
      ]),
    );
  }
}
