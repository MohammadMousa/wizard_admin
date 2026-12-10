import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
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
import '../widgets/wizard_date_picker.dart';
import '../widgets/wizard_filter_controls.dart';
import '../widgets/wizard_pagination_bar.dart';
import 'inventory_batches_screen.dart' show placeName;

/// The reasons a stock document can give, per direction.
const stockInReasons = ['PRODUCTION', 'GIFT', 'FOUND', 'CORRECTION', 'OTHER'];
const stockOutReasons = ['DAMAGED', 'EXPIRED', 'SAMPLE', 'INTERNAL_USE', 'LOST', 'CORRECTION', 'OTHER'];

String stockReasonLabel(Object? reason, AppLocalizations l) => switch (reason) {
      'PRODUCTION' => l.reasonProduction,
      'GIFT' => l.reasonGift,
      'FOUND' => l.reasonFound,
      'CORRECTION' => l.reasonCorrection,
      'DAMAGED' => l.reasonDamaged,
      'EXPIRED' => l.reasonExpired,
      'SAMPLE' => l.reasonSample,
      'INTERNAL_USE' => l.reasonInternalUse,
      'LOST' => l.reasonLost,
      _ => l.reasonOther,
    };

/// Numbered documents for stock that comes in or goes out without a purchase or a sale.
class StockDocumentsScreen extends StatefulWidget {
  const StockDocumentsScreen({super.key});

  @override
  State<StockDocumentsScreen> createState() => _StockDocumentsScreenState();
}

class _StockDocumentsScreenState extends State<StockDocumentsScreen> {
  static const _pageSize = 20;
  static final _day = DateFormat('yyyy-MM-dd');
  static final _stamp = DateFormat('yyyy-MM-dd HH:mm');

  List<Map<String, dynamic>> _places = [];
  int? _locationId;
  String? _kind;
  String? _status;
  DateTimeRange? _range;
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
          if (mounted) setState(() => _places = places);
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
      final data = await ApiClient().getStockDocuments(token, {
        if (_locationId != null) 'locationId': '$_locationId',
        if (_kind != null) 'kind': _kind!,
        if (_status != null) 'status': _status!,
        if (_range != null) 'from': _day.format(_range!.start),
        if (_range != null) 'to': _day.format(_range!.end),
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

  String _place(Object? id) {
    final p = _places.where((p) => (p['location_id'] as num?)?.toInt() == (id as num?)?.toInt()).firstOrNull;
    return p == null ? '—' : placeName(context, p);
  }

  String _when(Object? v) {
    try {
      return _stamp.format(DateTime.parse('$v').toLocal());
    } catch (_) {
      return '—';
    }
  }

  Future<void> _open(Map<String, dynamic> doc) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      final full = await ApiClient().getStockDocument(token, (doc['id'] as num).toInt());
      if (!mounted) return;
      final voided = await showDialog<bool>(
        context: context,
        builder: (_) => _DocumentDialog(
          doc: full,
          place: _place(full['locationId']),
          canVoid: context.read<AuthState>().hasPermission('MANAGE_INVENTORY'),
          when: _when(full['createdAt']),
        ),
      );
      if (voided == true && mounted) _load();
    } on ApiException catch (e) {
      if (mounted) await showErrorDialog(context, e.message);
    } catch (e) {
      if (mounted) await showErrorDialog(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final canManage = context.watch<AuthState>().hasPermission('MANAGE_INVENTORY');
    final head = const TextStyle(fontWeight: FontWeight.w600);
    final from = _page * _pageSize + 1;
    final to = ((_page + 1) * _pageSize).clamp(0, _totalCount);
    final rows = _items.map((d) {
      final voided = d['status'] == 'VOIDED';
      final dim = voided ? TextStyle(color: scheme.outline, decoration: TextDecoration.lineThrough) : null;
      return DataRow(
        onSelectChanged: (_) => _open(d),
        cells: [
          DataCell(Text('${d['number']}', style: (dim ?? const TextStyle()).copyWith(fontWeight: FontWeight.w600))),
          DataCell(Text(_when(d['createdAt']), style: dim)),
          DataCell(Text(d['kind'] == 'IN' ? l.stockIn : l.stockOut, style: dim)),
          DataCell(Text(stockReasonLabel(d['reason'], l), style: dim)),
          DataCell(Text(isolate(_place(d['locationId'])), style: dim)),
          DataCell(Text(fmtCount(d['lineCount']), style: dim)),
          DataCell(Text(voided ? l.entryVoided : l.active,
              style: TextStyle(fontWeight: FontWeight.w600, color: voided ? scheme.outline : const Color(0xFF2E7D32)))),
        ],
      );
    }).toList();

    return AccountingPage(
      route: Routes.stockDocuments,
      title: l.navStockDocuments,
      actions: [
        if (canManage)
          FilledButton.icon(
            icon: const Icon(Icons.add, size: 18),
            label: Text(l.newStockDocument),
            onPressed: () => Navigator.of(context).pushNamed(Routes.stockDocumentNew).then((_) => _load()),
          ),
        IconButton(icon: const Icon(Icons.refresh_outlined), tooltip: l.refresh, onPressed: _load),
      ],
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
            WizardFilterDropdown<String?>(
              value: _kind,
              hint: l.allTypes,
              items: [
                DropdownMenuItem(value: null, child: Text(l.allTypes)),
                DropdownMenuItem(value: 'IN', child: Text(l.stockIn)),
                DropdownMenuItem(value: 'OUT', child: Text(l.stockOut)),
              ],
              onChanged: (v) => _refilter(() => _kind = v),
            ),
            WizardFilterDropdown<String?>(
              value: _status,
              hint: l.selectStatus,
              items: [
                DropdownMenuItem(value: null, child: Text(l.selectStatus)),
                DropdownMenuItem(value: 'ACTIVE', child: Text(l.active)),
                DropdownMenuItem(value: 'VOIDED', child: Text(l.entryVoided)),
              ],
              onChanged: (v) => _refilter(() => _status = v),
            ),
            WizardFilterDateRange(
              range: _range,
              onTap: () async {
                final r = await showWizardDateRangePicker(context, initial: _range);
                if (r != null) _refilter(() => _range = r);
              },
              onClear: () => _refilter(() => _range = null),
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
                        ? Center(child: Text(l.noStockDocuments))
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
                                      DataColumn(label: Text(l.number, style: head)),
                                      DataColumn(label: Text(l.date, style: head)),
                                      DataColumn(label: Text(l.type, style: head)),
                                      DataColumn(label: Text(l.stockReason, style: head)),
                                      DataColumn(label: Text(l.place, style: head)),
                                      DataColumn(label: Text(l.stockLines, style: head), numeric: true),
                                      DataColumn(label: Text(l.status, style: head)),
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

class _DocumentDialog extends StatelessWidget {
  final Map<String, dynamic> doc;
  final String place;
  final String when;
  final bool canVoid;
  const _DocumentDialog({required this.doc, required this.place, required this.when, required this.canVoid});

  Future<void> _void(BuildContext context) async {
    final l = context.l;
    final token = context.read<AuthState>().token;
    if (token == null) return;
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.voidDocumentQ),
        content: SizedBox(
          width: 380,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(l.voidDocumentNote, style: TextStyle(fontSize: 12, color: Theme.of(ctx).colorScheme.outline)),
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
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l.voidEntry)),
        ],
      ),
    );
    final why = reason.text.trim();
    reason.dispose();
    if (ok != true || !context.mounted) return;
    try {
      await ApiClient().voidStockDocument(token, (doc['id'] as num).toInt(), why);
      if (context.mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (context.mounted) await showErrorDialog(context, e.message);
    } catch (e) {
      if (context.mounted) await showErrorDialog(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final voided = doc['status'] == 'VOIDED';
    final items = ((doc['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
    return AlertDialog(
      title: Text('${doc['number']} · ${doc['kind'] == 'IN' ? l.stockIn : l.stockOut}'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${l.place}: ${isolate(place)}'),
            Text('${l.stockReason}: ${stockReasonLabel(doc['reason'], l)}'),
            Text('${l.date}: $when · ${isolate('${doc['createdBy'] ?? ''}')}'),
            if ('${doc['note'] ?? ''}'.isNotEmpty) Text('${l.note}: ${isolate('${doc['note']}')}'),
            if (voided)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                    '${l.entryVoided}: ${isolate('${doc['voidedBy'] ?? ''}')}'
                    '${'${doc['voidReason'] ?? ''}'.isEmpty ? '' : ' · ${isolate('${doc['voidReason']}')}'}',
                    style: TextStyle(color: scheme.error)),
              ),
            const Divider(height: 24),
            for (final it in items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  Expanded(child: Text(isolate(nameInUi(it['nameEn'], it['nameAr'])), overflow: TextOverflow.ellipsis)),
                  const SizedBox(width: 12),
                  Text(fmtQty(it['quantity']), style: const TextStyle(fontWeight: FontWeight.w600)),
                  if (it['unitCost'] != null) ...[
                    const SizedBox(width: 12),
                    Text(riyalText(it['unitCost']), style: TextStyle(color: scheme.outline)),
                  ],
                ]),
              ),
          ]),
        ),
      ),
      actions: [
        if (canVoid && !voided)
          TextButton(onPressed: () => _void(context), child: Text(l.voidEntry, style: TextStyle(color: scheme.error))),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.close)),
      ],
    );
  }
}
