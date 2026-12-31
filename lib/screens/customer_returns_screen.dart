import 'dart:html' as html;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:provider/provider.dart';

import '../config/app_config.dart';
import '../l10n/l10n_ext.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/localized_name.dart';
import '../utils/number_format.dart';
import '../utils/locale_format.dart';
import '../utils/purchasing_ui.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/error_dialog.dart';
import '../widgets/subscription_dialogs.dart' show confirmDialog;
import '../widgets/wizard_date_picker.dart';
import '../widgets/wizard_filter_controls.dart';
import '../widgets/wizard_pagination_bar.dart';
import '../utils/branch_names.dart';

/// Returns taken from customers: credit notes, refund status, and the refunds
/// still waiting to be made on the card terminal or online provider.
class CustomerReturnsScreen extends StatefulWidget {
  const CustomerReturnsScreen({super.key});

  @override
  State<CustomerReturnsScreen> createState() => _CustomerReturnsScreenState();
}

class _CustomerReturnsScreenState extends State<CustomerReturnsScreen> {
  static const _pageSize = 20;
  static final _dateFmt = DateFormat('yyyy-MM-dd');
  static final _dtFmt = DateFormat('yyyy-MM-dd HH:mm');

  int? _storeId;
  int? _terminalId;
  int? _cashierId;
  String? _reason;
  bool _pendingOnly = false;
  DateTimeRange? _range;
  final _search = TextEditingController();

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

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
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
      final data = await ApiClient().getCustomerReturns(
        token,
        storeId: _storeId,
        terminalId: _terminalId,
        cashierId: _cashierId,
        reason: _reason,
        refundStatus: _pendingOnly ? 'PENDING_PROVIDER' : null,
        search: _search.text.trim(),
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
      final r = await ApiClient().getCustomerReturn(token, id);
      if (!mounted) return;
      final changed = await showDialog<bool>(context: context, builder: (_) => _ReturnDetailDialog(ret: r));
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
          const AdminSidebar(currentRoute: Routes.customerReturns),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 20, pagePad(context), 0),
                  child: adaptiveRow(
                    context,
                    children: [
                      Text(l.navCustomerReturns,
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
                      SegmentedButton<bool>(
                        segments: [
                          ButtonSegment(value: false, label: Text(l.all)),
                          ButtonSegment(value: true, label: Text(l.crPendingOnly)),
                        ],
                        selected: {_pendingOnly},
                        showSelectedIcon: false,
                        onSelectionChanged: (s) => _refilter(() => _pendingOnly = s.first),
                      ),
                      SizedBox(
                        width: 200,
                        child: TextField(
                          controller: _search,
                          decoration: InputDecoration(
                            hintText: l.crSearch,
                            isDense: true,
                            prefixIcon: const Icon(Icons.search, size: 18),
                          ),
                          onSubmitted: (_) => _refilter(() {}),
                        ),
                      ),
                      _dropdown(_storeId, l.selectBranch, [
                        for (final s in _stores)
                          {'id': s['id'], 'name': parseLocalizedName(s['display_name'], fallback: '${s['name']}')}
                      ], (v) => _refilter(() => _storeId = v)),
                      if (_terminals.isNotEmpty)
                        _dropdown(_terminalId, l.selectTerminal, _terminals, (v) => _refilter(() => _terminalId = v)),
                      if (_cashiers.isNotEmpty)
                        _dropdown(_cashierId, l.selectCashier, _cashiers, (v) => _refilter(() => _cashierId = v)),
                      WizardFilterDropdown<String?>(
                        value: _reason,
                        hint: l.crSelectReason,
                        items: [
                          DropdownMenuItem(value: null, child: Text(l.crSelectReason)),
                          for (final r in kCustomerReturnReasons)
                            DropdownMenuItem(value: r, child: Text(customerReturnReasonLabel(context, r))),
                        ],
                        onChanged: (v) => _refilter(() => _reason = v),
                      ),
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
                      Text('${l.crSummaryReturns}: ${fmtCount(_summary!['returns'])}'),
                      Text('${l.crSummaryTotal}: ${riyalText(_summary!['total'])}',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text('${l.crSummaryPending}: ${fmtCount(_summary!['pendingProviderRefunds'])}'
                          ' (${riyalText(_summary!['pendingProviderTotal'])})'),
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
    final pending = status == 'PENDING_PROVIDER';
    final c = pending ? const Color(0xFFF57C00) : const Color(0xFF2E7D32);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
      constraints: const BoxConstraints(maxWidth: 130),
      child: Text(pending ? context.l.crPendingProvider : context.l.crRefunded,
          softWrap: true,
          style: TextStyle(fontSize: 12, height: 1.25, fontWeight: FontWeight.w600, color: c)),
    );
  }

  /// Date over time, so the date column stays narrow.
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
      final cur = (r['currency'] ?? '').toString().toUpperCase();
      return DataRow(
        onSelectChanged: (_) => _showDetail(id),
        cells: [
          DataCell(Text(isolate('${r['creditNoteNumber'] ?? '#$id'}'))),
          DataCell(_whenCell(r['createdAt'])),
          DataCell(Text(isolate('${r['invoiceNumber'] ?? r['orderNumber'] ?? '—'}'))),
          DataCell(Text(branchName(r['storeName'], id: r['storeId']))),
          DataCell(Text(isolate('${r['terminalName'] ?? '—'}'))),
          DataCell(Text(isolate('${r['cashierName'] ?? r['createdBy'] ?? '—'}'))),
          DataCell(ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 150),
              child: Text(customerReturnReasonLabel(context, r['reason']?.toString()),
                  maxLines: 2, overflow: TextOverflow.ellipsis))),
          DataCell(ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 120),
              child: Text(r['refundMethod'] == 'CASH' ? l.crRefundCash : l.crRefundOriginal,
                  maxLines: 2, overflow: TextOverflow.ellipsis))),
          DataCell(_statusChip(r['refundStatus']?.toString())),
          DataCell(Text(moneyText(r['total'], cur, languageOf(context)))),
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
                    ? Center(child: Text(l.crNone))
                    : LayoutBuilder(
                        builder: (_, c) => SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(minWidth: c.maxWidth),
                            child: SingleChildScrollView(
                              child: DataTable(
                                showCheckboxColumn: false,
                                columnSpacing: 16,
                                horizontalMargin: 16,
                                dataRowMinHeight: 48,
                                dataRowMaxHeight: 60,
                                columns: [
                                  DataColumn(label: Text(l.crCreditNote, style: head)),
                                  DataColumn(label: Text(l.date, style: head)),
                                  DataColumn(label: Text(l.crInvoice, style: head)),
                                  DataColumn(label: Text(l.branch, style: head)),
                                  DataColumn(label: Text(l.terminal, style: head)),
                                  DataColumn(label: Text(l.cashier, style: head)),
                                  DataColumn(label: Text(l.crReason, style: head)),
                                  DataColumn(label: Text(l.crRefund, style: head)),
                                  DataColumn(label: Text(l.status, style: head)),
                                  DataColumn(label: Text(l.crRefundTotal, style: head), numeric: true),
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

class _ReturnDetailDialog extends StatefulWidget {
  final Map<String, dynamic> ret;
  const _ReturnDetailDialog({required this.ret});

  @override
  State<_ReturnDetailDialog> createState() => _ReturnDetailDialogState();
}

class _ReturnDetailDialogState extends State<_ReturnDetailDialog> {
  late Map<String, dynamic> _ret = widget.ret;
  bool _changed = false;
  bool _busy = false;

  Future<void> _refundToCard() async {
    final l = context.l;
    final yes = await confirmDialog(context,
        title: l.crRefundCardQ, message: l.crRefundCardBody, action: l.crRefundCard);
    if (!yes || !mounted) return;
    final token = context.read<AuthState>().token;
    if (token == null) return;
    setState(() => _busy = true);
    try {
      final r = await ApiClient().refundReturnToCard(token, (_ret['id'] as num).toInt());
      if (!mounted) return;
      setState(() {
        _ret = r;
        _changed = true;
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.crMarked)));
    } on ApiException catch (e) {
      // 409: the message says why; for MyFatoorah the manual button remains.
      if (mounted) await showErrorDialog(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _markRefunded() async {
    final l = context.l;
    final ref = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.crMarkQ),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l.crMarkBody),
          const SizedBox(height: 12),
          TextField(controller: ref, maxLength: 100, decoration: InputDecoration(labelText: l.crReference)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l.crMarkRefunded)),
        ],
      ),
    );
    final reference = ref.text.trim(); // not disposed: the closing dialog still animates with it
    if (ok != true || !mounted) return;
    final token = context.read<AuthState>().token;
    if (token == null) return;
    setState(() => _busy = true);
    try {
      final r = await ApiClient().markReturnRefunded(token, (_ret['id'] as num).toInt(), reference: reference);
      if (!mounted) return;
      setState(() {
        _ret = r;
        _changed = true;
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.crMarked)));
    } on ApiException catch (e) {
      if (mounted) await showErrorDialog(context, e.message);
    } catch (e) {
      if (mounted) await showErrorDialog(context, e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Opens a credit note link on the same server the admin talks to, even when
  /// the server returned an absolute link built for another port.
  void _openNote(String? url, {String? lang}) {
    if (url == null || url.isEmpty) return;
    final u = Uri.parse(url);
    var path = u.hasAuthority ? u.path : url;
    final query = u.hasAuthority ? u.query : '';
    if (u.hasAuthority && query.isNotEmpty) path = '$path?$query';
    if (lang != null) path += path.contains('?') ? '&lang=$lang' : '?lang=$lang';
    html.window.open('${AppConfig.apiBaseUrl}$path', '_blank');
  }

  void _openCreditNote() => _openNote(_ret['creditNoteUrl']?.toString());

  void _openCreditNotePdf() =>
      _openNote(_ret['creditNotePdfUrl']?.toString(), lang: Localizations.localeOf(context).languageCode == 'ar' ? 'ar' : 'en');

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final items = ((_ret['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final head = const TextStyle(fontWeight: FontWeight.w600);
    final cur = (_ret['currency'] ?? '').toString().toUpperCase();
    final pending = _ret['refundStatus'] == 'PENDING_PROVIDER';
    final canMark = context.read<AuthState>().hasPermission('CREATE_RETURNS');
    String when(dynamic v) {
      try {
        return DateFormat('yyyy-MM-dd HH:mm').format(DateTime.parse('$v').toLocal());
      } catch (_) {
        return '—';
      }
    }

    return AlertDialog(
      title: Text('${l.crCreditNote} ${_ret['creditNoteNumber'] ?? '#${_ret['id']}'}'),
      content: SizedBox(
        width: 680,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${l.crInvoice}: ${_ret['invoiceNumber'] ?? _ret['orderNumber'] ?? '—'}   ·   ${l.branch}: ${branchName(_ret['storeName'], id: _ret['storeId'])}'),
              Text('${l.date}: ${when(_ret['createdAt'])}'),
              if (_ret['terminalName'] != null || _ret['cashierName'] != null)
                Text('${l.crTerminal}: ${_ret['terminalName'] ?? '—'}   ·   ${l.crCashier}: ${_ret['cashierName'] ?? '—'}'),
              Text('${l.crReason}: ${customerReturnReasonLabel(context, _ret['reason']?.toString())}'),
              Text('${l.crRefund}: ${_ret['refundMethod'] == 'CASH' ? l.crRefundCash : l.crRefundOriginal}'
                  '  —  ${pending ? l.crPendingProvider : l.crRefunded}'),
              if (_ret['refundedAt'] != null) Text('${l.crRefundedOn}: ${when(_ret['refundedAt'])}'),
              if ((_ret['refundReference'] ?? '').toString().isNotEmpty) Text('${l.crReference}: ${_ret['refundReference']}'),
              if ((_ret['note'] ?? '').toString().isNotEmpty) Text('${l.crNoteLabel}: ${_ret['note']}'),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columnSpacing: 22,
                  columns: [
                    DataColumn(label: Text(l.product, style: head)),
                    DataColumn(label: Text(l.quantity, style: head), numeric: true),
                    DataColumn(label: Text(l.crNet, style: head), numeric: true),
                    if (context.watch<AuthState>().vatEnabled) DataColumn(label: Text(l.crTax, style: head), numeric: true),
                    DataColumn(label: Text(l.total, style: head), numeric: true),
                    DataColumn(label: Text(l.crRestock, style: head)),
                  ],
                  rows: [
                    for (final it in items)
                      DataRow(cells: [
                        DataCell(Text(productNameFromRow(context, it))),
                        DataCell(Text(fmtQty(it['quantity']))),
                        DataCell(Text(moneyText(it['net'], cur, languageOf(context)))),
                        if (context.watch<AuthState>().vatEnabled) DataCell(Text(moneyText(it['tax'], cur, languageOf(context)))),
                        DataCell(Text(moneyText(it['total'], cur, languageOf(context)))),
                        DataCell(Icon(it['restocked'] == true ? Icons.check : Icons.remove, size: 16)),
                      ]),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Text('${l.crRefundTotal}: ${moneyText(_ret['total'], cur, languageOf(context))}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (pending && canMark && _ret['refundMethod'] != 'CASH')
          FilledButton.icon(
            icon: const Icon(Icons.credit_card_outlined, size: 18),
            label: Text(l.crRefundCard),
            onPressed: _busy ? null : _refundToCard,
          ),
        if (pending && canMark)
          OutlinedButton.icon(
            icon: const Icon(Icons.check_circle_outline, size: 18),
            label: Text(l.crMarkRefunded),
            onPressed: _busy ? null : _markRefunded,
          ),
        TextButton.icon(
          icon: const Icon(Icons.open_in_new, size: 18),
          label: Text(l.crOpenCreditNote),
          onPressed: _openCreditNote,
        ),
        if ((_ret['creditNotePdfUrl']?.toString() ?? '').isNotEmpty)
          TextButton.icon(
            icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
            label: Text(l.crOpenCreditNotePdf),
            onPressed: _openCreditNotePdf,
          ),
        TextButton(onPressed: () => Navigator.of(context).pop(_changed), child: Text(l.close)),
      ],
    );
  }
}
