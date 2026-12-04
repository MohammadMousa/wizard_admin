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
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/wizard_date_picker.dart';
import '../widgets/wizard_filter_controls.dart';
import '../widgets/wizard_pagination_bar.dart';

/// Issued invoices (one per paid order), numbered per branch.
class InvoicesScreen extends StatefulWidget {
  const InvoicesScreen({super.key});

  @override
  State<InvoicesScreen> createState() => _InvoicesScreenState();
}

class _InvoicesScreenState extends State<InvoicesScreen> {
  static const _pageSize = 20;
  static final _dateFmt = DateFormat('yyyy-MM-dd');
  static final _dtFmt = DateFormat('yyyy-MM-dd HH:mm');

  int? _storeId;
  int? _terminalId;
  int? _cashierId;
  DateTimeRange? _range;
  final _numberCtrl = TextEditingController();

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
    _numberCtrl.dispose();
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
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ApiClient().getInvoices(
        token,
        storeId: _storeId,
        number: _numberCtrl.text.trim(),
        from: _range == null ? null : _dateFmt.format(_range!.start),
        to: _range == null ? null : _dateFmt.format(_range!.end),
        terminalId: _terminalId,
        cashierId: _cashierId,
        page: _page,
        size: _pageSize,
      );
      if (!mounted) return;
      setState(() {
        _items = ((data['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
        _summary = data['summary'] as Map<String, dynamic>?;
        _totalCount = (data['totalCount'] as num?)?.toInt() ?? 0;
        _loading = false;
      });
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

  void _open(String? url) {
    if (url == null || url.isEmpty) return;
    html.window.open(url.startsWith('http') ? url : '${AppConfig.apiBaseUrl}$url', '_blank');
  }

  Widget _dropdown(int? value, String hint, List<Map<String, dynamic>> opts, void Function(int?) onChanged) =>
      WizardFilterDropdown<int?>(
        value: value,
        hint: hint,
        items: [
          DropdownMenuItem(value: null, child: Text(hint)),
          ...opts.map((o) => DropdownMenuItem(value: (o['id'] as num).toInt(), child: Text('${o['name']}'))),
        ],
        onChanged: onChanged,
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = context.l;
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSidebar(currentRoute: Routes.invoices),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 20, pagePad(context), 0),
                  child: adaptiveRow(
                    context,
                    children: [
                      Text(l.navInvoices,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      IconButton(
                          icon: const Icon(Icons.refresh_outlined),
                          tooltip: l.refresh,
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
                      SizedBox(
                        width: 180,
                        height: 40,
                        child: TextField(
                          controller: _numberCtrl,
                          textDirection: TextDirection.ltr,
                          decoration: InputDecoration(
                            hintText: l.searchInvoiceNumber,
                            prefixIcon: const Icon(Icons.search, size: 18),
                            isDense: true,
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
                      Text('${l.invoicesCount}: ${fmtCount(_summary!['invoices'])}'),
                      Text('${l.subTotal}: ${fmtMoney(_summary!['sub_total'])}'),
                      if (context.watch<AuthState>().vatEnabled) Text('${l.vat}: ${fmtMoney(_summary!['vat'])}'),
                      Text('${l.total}: ${fmtMoney(_summary!['total'])}',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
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

  Widget _table(ColorScheme scheme) {
    final l = context.l;
    final head = const TextStyle(fontWeight: FontWeight.w600);
    final from = _page * _pageSize + 1;
    final to = ((_page + 1) * _pageSize).clamp(0, _totalCount);
    final rows = _items.map((r) {
      DateTime? when;
      try {
        when = DateTime.parse('${r['issuedAt']}').toLocal();
      } catch (_) {}
      final branch = parseLocalizedName(r['storeDisplayName'], fallback: '${r['storeName'] ?? '—'}');
      final cur = '${r['currency'] ?? ''}';
      return DataRow(cells: [
        DataCell(Text(isolate('${r['invoiceNumber'] ?? '—'}'),
            textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w600))),
        DataCell(Text(when == null ? '—' : _dtFmt.format(when))),
        DataCell(Text(isolate('${r['orderNumber'] ?? r['orderId'] ?? '—'}'))),
        DataCell(Text(branch)),
        DataCell(Text(isolate('${r['terminalName'] ?? '—'}'))),
        DataCell(Text(isolate('${r['cashierName'] ?? '—'}'))),
        DataCell(Text(paymentProviderLabel(r['paymentMethod'], l))),
        DataCell(Text(moneyText(r['subtotal'], cur, languageOf(context)))),
        if (context.watch<AuthState>().vatEnabled) DataCell(Text(moneyText(r['tax'], cur, languageOf(context)))),
        DataCell(Text(moneyText(r['total'], cur, languageOf(context)))),
        DataCell(Text(((r['refunded'] as num?) ?? 0) > 0 ? moneyText(r['refunded'], cur, languageOf(context)) : '—')),
        DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(
              tooltip: l.openHtml,
              icon: const Icon(Icons.open_in_new, size: 18),
              onPressed: () => _open(r['htmlUrl']?.toString())),
          IconButton(
              tooltip: l.openPdf,
              icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
              onPressed: () => _open(r['pdfUrl']?.toString())),
        ])),
      ]);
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
                    ? Center(child: Text(l.noInvoices))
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
                                  DataColumn(label: Text(l.invoiceNumber, style: head)),
                                  DataColumn(label: Text(l.issuedAt, style: head)),
                                  DataColumn(label: Text(l.orderNo, style: head)),
                                  DataColumn(label: Text(l.branch, style: head)),
                                  DataColumn(label: Text(l.terminal, style: head)),
                                  DataColumn(label: Text(l.cashier, style: head)),
                                  DataColumn(label: Text(l.paymentType, style: head)),
                                  DataColumn(label: Text(l.subTotal, style: head), numeric: true),
                                  if (context.watch<AuthState>().vatEnabled) DataColumn(label: Text(l.vat, style: head), numeric: true),
                                  DataColumn(label: Text(l.total, style: head), numeric: true),
                                  DataColumn(label: Text(l.refundedAmount, style: head), numeric: true),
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
        ],
      ),
    );
  }
}
