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
import '../utils/stock_transfer_ui.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/wizard_filter_controls.dart';
import '../widgets/wizard_pagination_bar.dart';

/// Transfers of stock between places (branches and warehouses), plus a view of
/// what is still in transit.
class StockTransfersScreen extends StatefulWidget {
  const StockTransfersScreen({super.key});

  @override
  State<StockTransfersScreen> createState() => _StockTransfersScreenState();
}

class _StockTransfersScreenState extends State<StockTransfersScreen> {
  static const _pageSize = 20;
  static final _dtFmt = DateFormat('yyyy-MM-dd HH:mm');

  bool _showInTransit = false;
  String? _status;
  int? _locationId;

  List<Map<String, dynamic>> _locations = [];
  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _inTransit = [];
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
      final locations = await ApiClient().getInventoryLocations(token);
      if (mounted) setState(() => _locations = locations);
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        _redirectLogin();
        return;
      }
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
      if (_showInTransit) {
        final rows = await ApiClient().getStockInTransit(token);
        if (!mounted) return;
        setState(() {
          _inTransit = rows;
          _loading = false;
        });
      } else {
        final data = await ApiClient().getStockTransfers(
          token,
          status: _status,
          locationId: _locationId,
          page: _page,
          size: _pageSize,
        );
        if (!mounted) return;
        setState(() {
          _items = ((data['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
          _totalCount = (data['totalCount'] as num?)?.toInt() ?? 0;
          _loading = false;
        });
      }
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        _redirectLogin();
        return;
      }
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  String _placeLabel(Map<String, dynamic> p) =>
      parseLocalizedName(p['display_name'], fallback: p['name']?.toString() ?? '—') +
      (p['kind'] == 'WAREHOUSE' ? '  (${context.l.warehouse})' : '');

  Future<void> _open(int id) async {
    await Navigator.of(context).pushNamed(Routes.stockTransferView, arguments: id);
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final canManage = context.watch<AuthState>().hasPermission('MANAGE_INVENTORY');
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSidebar(currentRoute: Routes.stockTransfers),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 20, pagePad(context), 0),
                  child: adaptiveRow(
                    context,
                    children: [
                      Text(context.l.stockTransfers,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      if (canManage)
                        FilledButton.icon(
                          icon: const Icon(Icons.add, size: 18),
                          label: Text(context.l.newTransfer),
                          onPressed: () => Navigator.of(context)
                              .pushNamed(Routes.stockTransferNew)
                              .then((_) => _load()),
                        ),
                      IconButton(
                          icon: const Icon(Icons.refresh_outlined),
                          tooltip: context.l.refresh,
                          onPressed: _load),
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
                          ButtonSegment(value: false, label: Text(context.l.transfersTab)),
                          ButtonSegment(value: true, label: Text(context.l.inTransitTab)),
                        ],
                        selected: {_showInTransit},
                        showSelectedIcon: false,
                        onSelectionChanged: (s) {
                          setState(() {
                            _showInTransit = s.first;
                            _page = 0;
                          });
                          _load();
                        },
                      ),
                      if (!_showInTransit) ...[
                        WizardFilterDropdown<String?>(
                          value: _status,
                          hint: context.l.selectStatus,
                          items: [
                            DropdownMenuItem(value: null, child: Text(context.l.selectStatus)),
                            ...kTransferStatuses.map((s) =>
                                DropdownMenuItem(value: s, child: Text(transferStatusLabel(context, s)))),
                          ],
                          onChanged: (v) {
                            setState(() {
                              _status = v;
                              _page = 0;
                            });
                            _load();
                          },
                        ),
                        WizardFilterDropdown<int?>(
                          value: _locationId,
                          hint: context.l.selectPlace,
                          items: [
                            DropdownMenuItem(value: null, child: Text(context.l.selectPlace)),
                            ..._locations.map((p) => DropdownMenuItem(
                                  value: (p['location_id'] as num).toInt(),
                                  child: Text(_placeLabel(p)),
                                )),
                          ],
                          onChanged: (v) {
                            setState(() {
                              _locationId = v;
                              _page = 0;
                            });
                            _load();
                          },
                        ),
                      ],
                    ],
                  ),
                ),
                Expanded(child: _showInTransit ? _inTransitTable(scheme) : _transfersTable(scheme)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _frame(ColorScheme scheme, {required Widget body, Widget? footer}) => Container(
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
                        FilledButton(onPressed: _load, child: Text(context.l.retry)),
                      ]),
                    )
                  : body,
            ),
            if (footer != null) ...[Divider(height: 1, color: scheme.outlineVariant), footer],
          ],
        ),
      );

  Widget _scrollTable(List<DataColumn> columns, List<DataRow> rows, String emptyText) {
    if (!_loading && rows.isEmpty) return Center(child: Text(emptyText));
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
              columns: columns,
              rows: rows,
            ),
          ),
        ),
      ),
    );
  }

  Widget _transfersTable(ColorScheme scheme) {
    final head = const TextStyle(fontWeight: FontWeight.w600);
    final from = _page * _pageSize + 1;
    final to = ((_page + 1) * _pageSize).clamp(0, _totalCount);
    final rows = _items.map((t) {
      DateTime? when;
      try {
        when = DateTime.parse('${t['createdAt']}').toLocal();
      } catch (_) {}
      final id = (t['id'] as num).toInt();
      return DataRow(
        onSelectChanged: (_) => _open(id),
        cells: [
          DataCell(Text('#$id')),
          DataCell(Text(transferPlaceName(context, t['fromLocation'] as Map<String, dynamic>?))),
          DataCell(Text(transferPlaceName(context, t['toLocation'] as Map<String, dynamic>?))),
          DataCell(TransferStatusChip(t['status']?.toString())),
          DataCell(Text(fmtCount(t['lineCount']))),
          DataCell(Text(when == null ? '—' : _dtFmt.format(when))),
          DataCell(Text(isolate('${t['createdBy'] ?? '—'}'))),
        ],
      );
    }).toList();
    return _frame(
      scheme,
      body: _scrollTable([
        DataColumn(label: Text('#', style: head)),
        DataColumn(label: Text(context.l.fromPlace, style: head)),
        DataColumn(label: Text(context.l.toPlace, style: head)),
        DataColumn(label: Text(context.l.status, style: head)),
        DataColumn(label: Text(context.l.transferLines, style: head), numeric: true),
        DataColumn(label: Text(context.l.createdAtLabel, style: head)),
        DataColumn(label: Text(context.l.createdByLabel, style: head)),
      ], rows, context.l.noTransfers),
      footer: Padding(
        padding: EdgeInsets.symmetric(horizontal: pagePad(context) - 4, vertical: 10),
        child: adaptiveRow(
          context,
          children: [
            Text(
              _totalCount == 0
                  ? context.l.noEntries
                  : context.l.showingEntries(fmtCount(from), fmtCount(to), fmtCount(_totalCount)),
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
          ],
        ),
      ),
    );
  }

  Widget _inTransitTable(ColorScheme scheme) {
    final head = const TextStyle(fontWeight: FontWeight.w600);
    final rows = _inTransit.map((r) {
      final place = parseLocalizedName(r['to_display_name'], fallback: '${r['to_name'] ?? '—'}') +
          (r['to_kind'] == 'WAREHOUSE' ? '  (${context.l.warehouse})' : '');
      return DataRow(cells: [
        DataCell(Text(place)),
        DataCell(Text(isolate(parseLocalizedName(r['product_name'], fallback: '—')))),
        DataCell(Text(fmtQty(r['quantity']))),
        DataCell(Text(fmtCount(r['transfers']))),
      ]);
    }).toList();
    return _frame(
      scheme,
      body: _scrollTable([
        DataColumn(label: Text(context.l.toPlace, style: head)),
        DataColumn(label: Text(context.l.product, style: head)),
        DataColumn(label: Text(context.l.quantity, style: head), numeric: true),
        DataColumn(label: Text(context.l.transfersCount, style: head), numeric: true),
      ], rows, context.l.noInTransit),
    );
  }
}
