import 'package:flutter/material.dart';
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
import '../widgets/wizard_date_picker.dart';
import '../widgets/wizard_filter_controls.dart';
import '../widgets/wizard_pagination_bar.dart';
import '../utils/locale_format.dart';
import '../utils/branch_names.dart';

/// Cashier shifts: the cash drawer from opening float to the closing count.
class ShiftsScreen extends StatefulWidget {
  const ShiftsScreen({super.key});

  @override
  State<ShiftsScreen> createState() => _ShiftsScreenState();
}

class _ShiftsScreenState extends State<ShiftsScreen> {
  static const _pageSize = 20;
  static final _dateFmt = DateFormat('yyyy-MM-dd');
  static final _dtFmt = DateFormat('yyyy-MM-dd HH:mm');

  String? _status;
  int? _storeId;
  int? _terminalId;
  int? _cashierId;
  DateTimeRange? _range;

  List<Map<String, dynamic>> _stores = [];
  List<Map<String, dynamic>> _terminals = [];
  List<Map<String, dynamic>> _cashiers = [];
  List<Map<String, dynamic>> _items = [];
  Map<String, dynamic>? _summary;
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
      final stores = await ApiClient().getReportStores(token);
      if (mounted) setState(() => _stores = stores);
    } catch (_) {}
    try {
      final devs = await ApiClient().getDevices(token);
      if (mounted) {
        setState(() => _terminals = [
              for (final d in devs)
                if (d.deviceType == 'POS') {'id': d.id, 'name': d.name ?? d.username}
            ]);
      }
    } catch (_) {}
    try {
      final emps = await ApiClient().getEmployees(token);
      if (mounted) {
        setState(() => _cashiers = [
              for (final e in emps)
                {
                  'id': e.id,
                  'name': '${e.firstName ?? ''} ${e.lastName ?? ''}'.trim().isEmpty
                      ? e.username
                      : '${e.firstName ?? ''} ${e.lastName ?? ''}'.trim()
                }
            ]);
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
    await ApiClient().ensureBranchNames(token);
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ApiClient().getShifts(
        token,
        storeId: _storeId,
        terminalId: _terminalId,
        cashierId: _cashierId,
        status: _status,
        from: _range == null ? null : _dateFmt.format(_range!.start),
        to: _range == null ? null : _dateFmt.format(_range!.end),
        page: _page,
        size: _pageSize,
      );
      if (!mounted) return;
      setState(() {
        _items = ((data['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
        _summary = data['summary'] as Map<String, dynamic>?;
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

  static String _when(dynamic v) {
    if (v == null) return '—';
    try {
      return _dtFmt.format(DateTime.parse('$v').toLocal());
    } catch (_) {
      return '—';
    }
  }

  Widget _dropdown(int? value, String hint, List<Map<String, dynamic>> opts, ValueChanged<int?> onChanged) =>
      WizardFilterDropdown<int?>(
        value: value,
        hint: hint,
        items: [
          DropdownMenuItem(value: null, child: Text(hint)),
          for (final o in opts) DropdownMenuItem(value: (o['id'] as num).toInt(), child: Text('${o['name']}')),
        ],
        onChanged: onChanged,
      );

  Future<void> _showDetail(int id) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      final r = await ApiClient().getShift(token, id);
      if (!mounted) return;
      final changed = await showDialog<bool>(context: context, builder: (_) => _ShiftDialog(shift: r));
      if (changed == true && mounted) _load();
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
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSidebar(currentRoute: Routes.shifts),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 20, pagePad(context), 0),
                  child: adaptiveRow(
                    context,
                    children: [
                      Text(l.navShifts,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const Spacer(),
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
                        hint: l.shStatusAll,
                        items: [
                          DropdownMenuItem(value: null, child: Text(l.shStatusAll)),
                          DropdownMenuItem(value: 'OPEN', child: Text(l.shOpen)),
                          DropdownMenuItem(value: 'CLOSED', child: Text(l.shClosed)),
                        ],
                        onChanged: (v) => _refilter(() => _status = v),
                      ),
                      _dropdown(_storeId, l.selectBranch, [
                        for (final s in _stores)
                          {'id': s['id'], 'name': parseLocalizedName(s['display_name'], fallback: '${s['name']}')}
                      ], (v) => _refilter(() => _storeId = v)),
                      if (_terminals.isNotEmpty)
                        _dropdown(_terminalId, l.selectTerminal, _terminals, (v) => _refilter(() => _terminalId = v)),
                      if (_cashiers.isNotEmpty)
                        _dropdown(_cashierId, l.selectCashier, _cashiers, (v) => _refilter(() => _cashierId = v)),
                      WizardFilterDateRange(
                        range: _range,
                        onTap: _pickRange,
                        onClear: () => _refilter(() => _range = null),
                      ),
                    ],
                  ),
                ),
                if (_summary != null)
                  Padding(
                    padding: EdgeInsets.fromLTRB(pagePad(context), 12, pagePad(context), 0),
                    child: Wrap(spacing: 24, runSpacing: 4, children: [
                      Text('${l.shSummaryShifts}: ${fmtCount(_summary!['shifts'])}'),
                      Text('${l.shSummaryOpen}: ${fmtCount(_summary!['openShifts'])}'),
                      Text('${l.shSummaryDiff}: ${riyalSignedText((_summary!['variance'] as num?) ?? 0)}',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text('${l.shSummaryShort}: ${fmtCount(_summary!['shortShifts'])} (${riyalText(_summary!['shortAmount'])})'),
                      Text('${l.shSummaryOver}: ${fmtCount(_summary!['overShifts'])} (${riyalText(_summary!['overAmount'])})'),
                    ]),
                  ),
                Expanded(child: _table(scheme)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusChip(String? status) {
    final open = status == 'OPEN';
    final c = open ? const Color(0xFF1565C0) : const Color(0xFF607D8B);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
      child: Text(open ? context.l.shOpen : context.l.shClosed,
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c)),
    );
  }

  /// Date over time, so the two date columns stay narrow.
  Widget _whenCell(dynamic v) {
    final t = _when(v);
    final i = t.indexOf(' ');
    if (i < 0) return Text(t);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(isolateLtr(t.substring(0, i))),
        Text(isolateLtr(t.substring(i + 1)),
            style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ],
    );
  }

  Widget _table(ColorScheme scheme) {
    final l = context.l;
    final head = const TextStyle(fontWeight: FontWeight.w600);
    final from = _page * _pageSize + 1;
    final to = ((_page + 1) * _pageSize).clamp(0, _totalCount);
    final rows = _items.map((r) {
      final id = (r['id'] as num).toInt();
      final variance = r['variance'] as num?;
      return DataRow(
        onSelectChanged: (_) => _showDetail(id),
        cells: [
          DataCell(Text('#$id')),
          DataCell(Text(branchName(r['storeName'], id: r['storeId']))),
          DataCell(Text(isolate('${r['terminalName'] ?? '—'}'))),
          DataCell(Text(isolate('${r['cashierName'] ?? '—'}'))),
          DataCell(_statusChip(r['status']?.toString())),
          DataCell(_whenCell(r['openedAt'])),
          DataCell(_whenCell(r['closedAt'])),
          DataCell(Text(riyalText(r['openingFloat']))),
          DataCell(Text(riyalText(r['cashSales']))),
          DataCell(Text(riyalText(r['expectedCash']))),
          DataCell(Text(r['countedCash'] == null ? '—' : riyalText(r['countedCash']))),
          DataCell(Text(
            variance == null ? '—' : riyalSignedText(variance),
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: variance == null || variance == 0
                  ? null
                  : (variance < 0 ? const Color(0xFFC62828) : const Color(0xFF2E7D32)),
            ),
          )),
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
                    ? Center(child: Text(l.shNone))
                    : LayoutBuilder(
                        builder: (_, c) => SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(minWidth: c.maxWidth),
                            child: SingleChildScrollView(
                              child: DataTable(
                                showCheckboxColumn: false,
                                columnSpacing: 14,
                                horizontalMargin: 16,
                                dataRowMinHeight: 48,
                                dataRowMaxHeight: 56,
                                columns: [
                                  DataColumn(label: Text('#', style: head)),
                                  DataColumn(label: Text(l.branch, style: head)),
                                  DataColumn(label: Text(l.terminal, style: head)),
                                  DataColumn(label: Text(l.cashier, style: head)),
                                  DataColumn(label: Text(l.status, style: head)),
                                  DataColumn(label: Text(l.shOpenedAt, style: head)),
                                  DataColumn(label: Text(l.shClosedAt, style: head)),
                                  DataColumn(label: Text(l.shFloat, style: head), numeric: true),
                                  DataColumn(label: Text(l.shCashSales, style: head), numeric: true),
                                  DataColumn(label: Text(l.shExpected, style: head), numeric: true),
                                  DataColumn(label: Text(l.shCounted, style: head), numeric: true),
                                  DataColumn(label: Text(l.shVariance, style: head), numeric: true),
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

class _ShiftDialog extends StatefulWidget {
  final Map<String, dynamic> shift;
  const _ShiftDialog({required this.shift});

  @override
  State<_ShiftDialog> createState() => _ShiftDialogState();
}

class _ShiftDialogState extends State<_ShiftDialog> {
  static final _amountPattern = RegExp(r'^\d+(\.\d{1,2})?$');
  static final _dtFmt = DateFormat('yyyy-MM-dd HH:mm');

  late Map<String, dynamic> _s = widget.shift;
  bool _changed = false;
  bool _busy = false;

  static String _when(dynamic v) {
    if (v == null) return '—';
    try {
      return _dtFmt.format(DateTime.parse('$v').toLocal());
    } catch (_) {
      return '—';
    }
  }

  Future<void> _close() async {
    final l = context.l;
    final counted = TextEditingController();
    final note = TextEditingController();
    String? err;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          title: Text(l.shCloseTitle),
          content: SizedBox(
            width: 400,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.shCloseHelp, style: TextStyle(fontSize: 13, color: Theme.of(ctx).colorScheme.outline)),
              const SizedBox(height: 4),
              Text('${l.shExpected}: ${riyalText(_s['expectedCash'])}',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 12),
              TextField(
                controller: counted,
                autofocus: true,
                textDirection: TextDirection.ltr,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: l.shCountedHint, errorText: err),
              ),
              const SizedBox(height: 8),
              TextField(controller: note, maxLength: 255, decoration: InputDecoration(labelText: l.shCloseNote)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l.cancel)),
            FilledButton(
              onPressed: () {
                if (!_amountPattern.hasMatch(counted.text.trim())) {
                  setSt(() => err = l.shBadAmount);
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: Text(l.shCloseShift),
            ),
          ],
        ),
      ),
    );
    final countedText = counted.text.trim(); // controllers are not disposed: the closing dialog still animates with them
    final noteText = note.text.trim();
    if (ok != true || !mounted) return;
    final token = context.read<AuthState>().token;
    if (token == null) return;
    setState(() => _busy = true);
    try {
      final r = await ApiClient().closeShift(token, (_s['id'] as num).toInt(), num.parse(countedText), note: noteText);
      if (!mounted) return;
      setState(() {
        _s = r;
        _changed = true;
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.shClosedOk)));
    } on ApiException catch (e) {
      if (mounted) await showErrorDialog(context, e.message);
    } catch (e) {
      if (mounted) await showErrorDialog(context, e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final open = _s['status'] == 'OPEN';
    final canClose = open && context.read<AuthState>().hasPermission('MANAGE_SHIFTS');
    final movements = ((_s['movements'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final variance = _s['variance'] as num?;
    Widget row(String k, String v, {bool bold = false, Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Expanded(child: Text(k, style: TextStyle(color: scheme.onSurfaceVariant))),
            Text(v, style: TextStyle(fontWeight: bold ? FontWeight.w700 : null, color: color)),
          ]),
        );
    return AlertDialog(
      title: Text('${l.navShifts} #${_s['id']}'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${_s['cashierName'] ?? '—'}  ·  ${_s['terminalName'] ?? '—'}  ·  ${branchName(_s['storeName'], id: _s['storeId'])}'),
            Text('${l.shOpenedAt}: ${_when(_s['openedAt'])}'),
            if (_s['closedAt'] != null)
              Text('${l.shClosedAt}: ${_when(_s['closedAt'])}  ·  ${l.shClosedBy}: ${_s['closedBy'] ?? '—'}'),
            const Divider(height: 24),
            row(l.shOpeningFloat, riyalText(_s['openingFloat'])),
            row(l.shCashSales, riyalText(_s['cashSales'])),
            row(l.shCashRefunds, riyalText(_s['cashRefunds'])),
            row(l.shPaidIn, riyalText(_s['paidIn'])),
            row(l.shPaidOut, riyalText(_s['paidOut'])),
            row(l.shExpected, riyalText(_s['expectedCash']), bold: true),
            if (_s['countedCash'] != null) row(l.shCounted, riyalText(_s['countedCash']), bold: true),
            if (variance != null)
              row(
                l.shVariance,
                '${riyalSignedText(variance)}  (${variance == 0 ? l.shBalanced : (variance < 0 ? l.shShort : l.shOver)})',
                bold: true,
                color: variance == 0 ? null : (variance < 0 ? const Color(0xFFC62828) : const Color(0xFF2E7D32)),
              ),
            if ((_s['closeNote'] ?? '').toString().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('${l.shCloseNote}: ${_s['closeNote']}'),
            ],
            const Divider(height: 24),
            Text(l.shMovements, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            if (movements.isEmpty)
              Text(l.shNoMovements, style: TextStyle(color: scheme.outline))
            else
              for (final m in movements)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text('${m['type'] == 'PAID_IN' ? l.shPaidInLabel : l.shPaidOutLabel}  '
                      '${riyalText(m['amount'])}  ·  ${m['reason'] ?? ''}  ·  ${m['by'] ?? ''}  ·  ${_when(m['at'])}'),
                ),
          ]),
        ),
      ),
      actions: [
        if (canClose)
          FilledButton.icon(
            icon: const Icon(Icons.lock_outline, size: 18),
            label: Text(l.shCloseShift),
            onPressed: _busy ? null : _close,
          ),
        TextButton(onPressed: () => Navigator.of(context).pop(_changed), child: Text(l.close)),
      ],
    );
  }
}
