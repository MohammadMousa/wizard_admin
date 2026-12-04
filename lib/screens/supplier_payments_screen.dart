import 'package:flutter/material.dart';
import '../utils/locale_format.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/number_format.dart';
import '../utils/purchasing_ui.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/error_dialog.dart';
import '../widgets/wizard_date_picker.dart';
import '../widgets/wizard_filter_controls.dart';
import '../widgets/wizard_pagination_bar.dart';

/// Payments made to suppliers. A payment settles invoices (goods receipts);
/// what it does not settle stays as credit on the supplier's account.
class SupplierPaymentsScreen extends StatefulWidget {
  const SupplierPaymentsScreen({super.key});

  @override
  State<SupplierPaymentsScreen> createState() => _SupplierPaymentsScreenState();
}

class _SupplierPaymentsScreenState extends State<SupplierPaymentsScreen> {
  static const _pageSize = 20;
  static final _dateFmt = DateFormat('yyyy-MM-dd');
  static final _dtFmt = DateFormat('yyyy-MM-dd HH:mm');

  int? _supplierId;
  String? _method;
  String? _status;
  DateTimeRange? _range;
  final _search = TextEditingController();

  List<Map<String, dynamic>> _suppliers = [];
  List<Map<String, dynamic>> _items = [];
  dynamic _totalPaid;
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
      final s = await ApiClient().getSuppliers(token, size: 100);
      if (mounted) setState(() => _suppliers = ((s['items'] as List?) ?? const []).cast<Map<String, dynamic>>());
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
      final data = await ApiClient().getSupplierPayments(
        token,
        supplierId: _supplierId,
        method: _method,
        status: _status,
        search: _search.text.trim(),
        from: _range == null ? null : _dateFmt.format(_range!.start),
        to: _range == null ? null : _dateFmt.format(_range!.end),
        page: _page,
        size: _pageSize,
      );
      if (!mounted) return;
      setState(() {
        _items = ((data['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
        _totalPaid = data['totalPaid'];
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

  Future<void> _showDetail(int id) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      final p = await ApiClient().getSupplierPayment(token, id);
      if (!mounted) return;
      final changed = await showDialog<bool>(context: context, builder: (_) => _PaymentDialog(payment: p));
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
    final canPay = context.watch<AuthState>().hasPermission('MANAGE_PAYABLES');
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSidebar(currentRoute: Routes.supplierPayments),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 20, pagePad(context), 0),
                  child: adaptiveRow(
                    context,
                    children: [
                      Text(l.navSupplierPayments,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      if (canPay)
                        FilledButton.icon(
                          icon: const Icon(Icons.add, size: 18),
                          label: Text(l.payRecord),
                          onPressed: () => Navigator.of(context)
                              .pushNamed(Routes.supplierPaymentForm)
                              .then((_) => _load()),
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
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 210,
                        child: TextField(
                          controller: _search,
                          decoration: InputDecoration(
                            hintText: l.paySearch,
                            isDense: true,
                            prefixIcon: const Icon(Icons.search, size: 18),
                          ),
                          onSubmitted: (_) => _refilter(() {}),
                        ),
                      ),
                      WizardFilterDropdown<int?>(
                        value: _supplierId,
                        hint: l.poSelectSupplier,
                        items: [
                          DropdownMenuItem(value: null, child: Text(l.poSelectSupplier)),
                          for (final s in _suppliers)
                            DropdownMenuItem(value: (s['id'] as num).toInt(), child: Text('${s['name']}')),
                        ],
                        onChanged: (v) => _refilter(() => _supplierId = v),
                      ),
                      WizardFilterDropdown<String?>(
                        value: _method,
                        hint: l.payMethod,
                        items: [
                          DropdownMenuItem(value: null, child: Text(l.payMethod)),
                          for (final m in kPaymentMethods)
                            DropdownMenuItem(value: m, child: Text(paymentMethodLabel(context, m))),
                        ],
                        onChanged: (v) => _refilter(() => _method = v),
                      ),
                      WizardFilterDropdown<String?>(
                        value: _status,
                        hint: l.payStatusAll,
                        items: [
                          DropdownMenuItem(value: null, child: Text(l.payStatusAll)),
                          DropdownMenuItem(value: 'PAID', child: Text(l.payStatusPaid)),
                          DropdownMenuItem(value: 'VOIDED', child: Text(l.payStatusVoided)),
                        ],
                        onChanged: (v) => _refilter(() => _status = v),
                      ),
                      WizardFilterDateRange(
                        range: _range,
                        onTap: _pickRange,
                        onClear: () => _refilter(() => _range = null),
                      ),
                    ],
                  ),
                ),
                if (_totalPaid != null)
                  Padding(
                    padding: EdgeInsets.fromLTRB(pagePad(context), 12, pagePad(context), 0),
                    child: Text('${l.payTotalPaid}: ${fmtMoney(_totalPaid)}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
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
    final voided = status == 'VOIDED';
    final c = voided ? const Color(0xFFC62828) : const Color(0xFF2E7D32);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
      child: Text(voided ? context.l.payStatusVoided : context.l.payStatusPaid,
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c)),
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
        onSelectChanged: (_) => _showDetail(id),
        cells: [
          DataCell(Text('#$id')),
          DataCell(Text(_when(r['paidAt']))),
          DataCell(Text(isolate('${r['supplierName'] ?? '—'}'))),
          DataCell(Text(paymentMethodLabel(context, r['method']?.toString()))),
          DataCell(Text(isolate('${r['reference'] ?? '—'}'))),
          DataCell(Text(fmtMoney(r['amount']))),
          DataCell(_statusChip(r['status']?.toString())),
          DataCell(Text(isolate('${r['createdBy'] ?? '—'}'))),
        ],
      );
    }).toList();

    return Container(
      margin: EdgeInsets.fromLTRB(pagePad(context), 12, pagePad(context), 24),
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
                    ? Center(child: Text(l.payNoPayments))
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
                                  DataColumn(label: Text(l.payPaidOn, style: head)),
                                  DataColumn(label: Text(l.poSupplier, style: head)),
                                  DataColumn(label: Text(l.payMethod, style: head)),
                                  DataColumn(label: Text(l.payReference, style: head)),
                                  DataColumn(label: Text(l.payAmount, style: head), numeric: true),
                                  DataColumn(label: Text(l.status, style: head)),
                                  DataColumn(label: Text(l.createdByLabel, style: head)),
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

class _PaymentDialog extends StatefulWidget {
  final Map<String, dynamic> payment;
  const _PaymentDialog({required this.payment});

  @override
  State<_PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends State<_PaymentDialog> {
  static final _dtFmt = DateFormat('yyyy-MM-dd HH:mm');
  late Map<String, dynamic> _p = widget.payment;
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

  Future<void> _void() async {
    final l = context.l;
    final reason = TextEditingController();
    String? err;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          title: Text(l.payVoidQ),
          content: SizedBox(
            width: 400,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.payVoidBody),
              const SizedBox(height: 12),
              TextField(
                controller: reason,
                autofocus: true,
                maxLength: 300,
                decoration: InputDecoration(labelText: l.payVoidReason, errorText: err),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l.cancel)),
            FilledButton(
              onPressed: () {
                if (reason.text.trim().isEmpty) {
                  setSt(() => err = l.payVoidNeedsReason);
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: Text(l.payVoid),
            ),
          ],
        ),
      ),
    );
    final reasonText = reason.text.trim(); // not disposed: the closing dialog still animates with it
    if (ok != true || !mounted) return;
    final token = context.read<AuthState>().token;
    if (token == null) return;
    setState(() => _busy = true);
    try {
      final r = await ApiClient().voidSupplierPayment(token, (_p['id'] as num).toInt(), reasonText);
      if (!mounted) return;
      setState(() {
        _p = r;
        _changed = true;
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.payVoided)));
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
    final head = const TextStyle(fontWeight: FontWeight.w600);
    final allocations = ((_p['allocations'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final voided = _p['status'] == 'VOIDED';
    final fromDrawer = _p['shiftId'] != null;
    final canVoid = !voided && !fromDrawer && context.read<AuthState>().hasPermission('MANAGE_PAYABLES');
    final credit = _p['creditOnAccount'] as num?;
    return AlertDialog(
      title: Text('${l.navSupplierPayments} #${_p['id']}'),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${l.poSupplier}: ${_p['supplierName'] ?? '—'}'),
            Text('${l.payAmount}: ${fmtMoney(_p['amount'])}   ·   ${paymentMethodLabel(context, _p['method']?.toString())}'),
            Text('${l.payPaidOn}: ${_when(_p['paidAt'])}  ·  ${_p['createdBy'] ?? ''}'),
            if ((_p['reference'] ?? '').toString().isNotEmpty) Text('${l.payReference}: ${_p['reference']}'),
            if ((_p['note'] ?? '').toString().isNotEmpty) Text('${l.note}: ${_p['note']}'),
            if (voided) ...[
              const SizedBox(height: 6),
              Text('${l.payStatusVoided}: ${_p['voidReason'] ?? ''}  ·  ${l.payVoidedBy}: ${_p['voidedBy'] ?? ''}  ·  ${_when(_p['voidedAt'])}',
                  style: const TextStyle(color: Color(0xFFC62828))),
            ],
            if (fromDrawer) ...[
              const SizedBox(height: 6),
              Text(l.payFromDrawer, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.outline)),
            ],
            const SizedBox(height: 12),
            if (allocations.isNotEmpty)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columnSpacing: 20,
                  columns: [
                    DataColumn(label: Text(l.payInvoice, style: head)),
                    DataColumn(label: Text(l.payReceivedOn, style: head)),
                    DataColumn(label: Text(l.payInvoiceTotal, style: head), numeric: true),
                    DataColumn(label: Text(l.payAllocated, style: head), numeric: true),
                  ],
                  rows: [
                    for (final a in allocations)
                      DataRow(cells: [
                        DataCell(Text(isolate('${a['supplierInvoiceNo'] ?? '#${a['goodsReceiptId']}'}'))),
                        DataCell(Text(_when(a['receivedAt']))),
                        DataCell(Text(fmtMoney(a['invoiceTotal']))),
                        DataCell(Text(fmtMoney(a['amount']))),
                      ]),
                  ],
                ),
              ),
            if (credit != null && credit > 0 && !voided) ...[
              const SizedBox(height: 8),
              Text('${l.payCreditOnAccount}: ${fmtMoney(credit)}', style: const TextStyle(fontWeight: FontWeight.w600)),
            ],
          ]),
        ),
      ),
      actions: [
        if (canVoid)
          TextButton.icon(
            icon: const Icon(Icons.block, size: 18),
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            label: Text(l.payVoid),
            onPressed: _busy ? null : _void,
          ),
        TextButton(onPressed: () => Navigator.of(context).pop(_changed), child: Text(l.close)),
      ],
    );
  }
}
