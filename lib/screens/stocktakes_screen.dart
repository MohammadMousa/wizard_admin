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
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/error_dialog.dart';
import '../widgets/wizard_filter_controls.dart';
import '../widgets/wizard_pagination_bar.dart';

const kStocktakeStatuses = ['OPEN', 'APPLIED', 'CANCELLED'];

String stocktakeStatusLabel(BuildContext context, String? s) {
  final l = context.l;
  return switch (s) {
    'OPEN' => l.stStatusOpen,
    'APPLIED' => l.stStatusApplied,
    'CANCELLED' => l.stStatusCancelled,
    _ => s ?? '—',
  };
}

class StocktakeStatusChip extends StatelessWidget {
  final String? status;
  const StocktakeStatusChip(this.status, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = switch (status) {
      'OPEN' => const Color(0xFF1565C0),
      'APPLIED' => const Color(0xFF2E7D32),
      _ => const Color(0xFF607D8B),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
      child: Text(stocktakeStatusLabel(context, status),
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c)),
    );
  }
}

/// Counting what is really on the shelf and correcting the system to match.
class StocktakesScreen extends StatefulWidget {
  const StocktakesScreen({super.key});

  @override
  State<StocktakesScreen> createState() => _StocktakesScreenState();
}

class _StocktakesScreenState extends State<StocktakesScreen> {
  static const _pageSize = 20;
  static final _dtFmt = DateFormat('yyyy-MM-dd HH:mm');

  String? _status;
  int? _locationId;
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
      final data = await ApiClient()
          .getStocktakes(token, status: _status, locationId: _locationId, page: _page, size: _pageSize);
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

  Future<void> _start() async {
    final l = context.l;
    int? place;
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          title: Text(l.stStartTitle),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.stStartHelp, style: TextStyle(fontSize: 13, color: Theme.of(ctx).colorScheme.outline)),
              const SizedBox(height: 12),
              WizardFilterDropdown<int?>(
                value: place,
                hint: l.selectPlace,
                items: [
                  DropdownMenuItem(value: null, child: Text(l.selectPlace)),
                  for (final p in _locations.where((p) => p['active'] != false && p['active'] != 0))
                    DropdownMenuItem(value: (p['location_id'] as num).toInt(), child: Text(_placeLabel(p))),
                ],
                onChanged: (v) => setSt(() => place = v),
              ),
              const SizedBox(height: 12),
              TextField(controller: note, maxLength: 255, decoration: InputDecoration(labelText: l.note)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l.cancel)),
            FilledButton(
              onPressed: place == null ? null : () => Navigator.pop(ctx, true),
              child: Text(l.stStart),
            ),
          ],
        ),
      ),
    );
    final noteText = note.text.trim(); // not disposed: the closing dialog still animates with it
    if (ok != true || place == null || !mounted) return;
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      final created = await ApiClient()
          .startStocktake(token, {'locationId': place, if (noteText.isNotEmpty) 'note': noteText});
      if (!mounted) return;
      final id = (created['id'] as num).toInt();
      await Navigator.of(context).pushNamed(Routes.stocktakeView, arguments: id);
      if (mounted) _load();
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

  Future<void> _open(int id) async {
    await Navigator.of(context).pushNamed(Routes.stocktakeView, arguments: id);
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = context.l;
    final canManage = context.watch<AuthState>().hasPermission('MANAGE_INVENTORY');
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSidebar(currentRoute: Routes.stocktakes),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 20, pagePad(context), 0),
                  child: adaptiveRow(
                    context,
                    children: [
                      Text(l.navStocktakes,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      if (canManage)
                        FilledButton.icon(
                          icon: const Icon(Icons.add, size: 18),
                          label: Text(l.stNew),
                          onPressed: _start,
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
                    children: [
                      WizardFilterDropdown<String?>(
                        value: _status,
                        hint: l.selectStatus,
                        items: [
                          DropdownMenuItem(value: null, child: Text(l.selectStatus)),
                          for (final s in kStocktakeStatuses)
                            DropdownMenuItem(value: s, child: Text(stocktakeStatusLabel(context, s))),
                        ],
                        onChanged: (v) => _refilter(() => _status = v),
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
      return DataRow(
        onSelectChanged: (_) => _open(id),
        cells: [
          DataCell(Text('#$id')),
          DataCell(Text(_rowPlace(r))),
          DataCell(StocktakeStatusChip(r['status']?.toString())),
          DataCell(Text('${fmtCount(r['countedCount'])} / ${fmtCount(r['itemCount'])}')),
          DataCell(Text(_when(r['createdAt']))),
          DataCell(Text(isolate('${r['createdBy'] ?? '—'}'))),
          DataCell(Text(isolate('${r['note'] ?? ''}'))),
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
                    ? Center(child: Text(l.stNone))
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
                                  DataColumn(label: Text(l.place, style: head)),
                                  DataColumn(label: Text(l.status, style: head)),
                                  DataColumn(label: Text(l.stCountedLines, style: head)),
                                  DataColumn(label: Text(l.createdAtLabel, style: head)),
                                  DataColumn(label: Text(l.createdByLabel, style: head)),
                                  DataColumn(label: Text(l.note, style: head)),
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
