import 'package:flutter/material.dart';
import '../utils/locale_format.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/number_format.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/error_dialog.dart';

/// What the company owes each supplier, aged by how late it is.
class PayablesScreen extends StatefulWidget {
  const PayablesScreen({super.key});

  @override
  State<PayablesScreen> createState() => _PayablesScreenState();
}

class _PayablesScreenState extends State<PayablesScreen> {

  bool _includeSettled = false;
  Map<String, dynamic>? _data;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  void _redirectLogin() {
    context.read<AuthState>().logout();
    Navigator.of(context).pushReplacementNamed(Routes.login);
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
      final d = await ApiClient().getPayables(token, includeSettled: _includeSettled);
      if (!mounted) return;
      setState(() {
        _data = d;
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

  Future<void> _showInvoices(Map<String, dynamic> row) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      final d = await ApiClient().getPayables(token, supplierId: (row['supplierId'] as num).toInt(), includeSettled: true);
      final sup = ((d['suppliers'] as List?) ?? const []).cast<Map<String, dynamic>>();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => _InvoicesDialog(supplier: sup.isEmpty ? row : sup.first),
      );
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
    final d = _data;
    final suppliers = ((d?['suppliers'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final canPay = context.watch<AuthState>().hasPermission('MANAGE_PAYABLES');
    final head = const TextStyle(fontWeight: FontWeight.w600);
    final rows = suppliers.map((r) {
      final id = (r['supplierId'] as num).toInt();
      final overdue = (r['overdue'] as num?) ?? 0;
      Widget money(dynamic v, {Color? color, bool bold = false}) => Text(
            ((v as num?) ?? 0) == 0 ? '—' : fmtMoney(v),
            style: TextStyle(color: color, fontWeight: bold ? FontWeight.w700 : null),
          );
      const red = Color(0xFFC62828);
      return DataRow(
        onSelectChanged: (_) => _showInvoices(r),
        cells: [
          DataCell(Text(isolate('${r['supplierName'] ?? '#$id'}'))),
          DataCell(money(r['owed'], bold: true)),
          DataCell(money(r['overdue'], color: overdue > 0 ? red : null, bold: overdue > 0)),
          DataCell(money(r['notYetDue'])),
          DataCell(money(r['overdue1to30'])),
          DataCell(money(r['overdue31to60'])),
          DataCell(money(r['overdue61to90'], color: red)),
          DataCell(money(r['overdueOver90'], color: red)),
          DataCell(money(r['creditOnAccount'], color: const Color(0xFF2E7D32))),
          DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
            if (canPay)
              TextButton(
                onPressed: () => Navigator.of(context)
                    .pushNamed(Routes.supplierPaymentForm, arguments: id)
                    .then((_) => _load()),
                child: Text(l.payPay),
              ),
            TextButton(
              onPressed: () => Navigator.of(context).pushNamed(Routes.supplierStatement, arguments: id),
              child: Text(l.payStatement),
            ),
          ])),
        ],
      );
    }).toList();

    Widget tile(String label, dynamic value, {Color? color}) => Container(
          width: 190,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            const SizedBox(height: 2),
            Text(fmtMoney(value), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: color)),
          ]),
        );

    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSidebar(currentRoute: Routes.payables),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 20, pagePad(context), 0),
                  child: adaptiveRow(
                    context,
                    children: [
                      Text(l.navPayables,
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
                if (d != null)
                  Padding(
                    padding: EdgeInsets.fromLTRB(pagePad(context), 12, pagePad(context), 0),
                    child: Wrap(spacing: 12, runSpacing: 8, children: [
                      tile(l.payTotalOwed, d['totalOwed']),
                      tile(l.payTotalOverdue, d['totalOverdue'],
                          color: ((d['totalOverdue'] as num?) ?? 0) > 0 ? const Color(0xFFC62828) : null),
                      tile(l.payCredit, d['totalCreditOnAccount']),
                    ]),
                  ),
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context) - 8, 4, pagePad(context), 0),
                  child: CheckboxListTile(
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    title: Text(l.payIncludeSettled, style: const TextStyle(fontSize: 13)),
                    value: _includeSettled,
                    onChanged: (v) {
                      setState(() => _includeSettled = v ?? false);
                      _load();
                    },
                  ),
                ),
                Expanded(
                  child: Container(
                    margin: EdgeInsets.fromLTRB(pagePad(context), 4, pagePad(context), 24),
                    decoration: BoxDecoration(
                      color: scheme.surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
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
                                ? Center(child: Text(l.payNone))
                                : LayoutBuilder(
                                    builder: (_, c) => SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      child: ConstrainedBox(
                                        constraints: BoxConstraints(minWidth: c.maxWidth),
                                        child: SingleChildScrollView(
                                          child: DataTable(
                                            showCheckboxColumn: false,
                                            columnSpacing: 20,
                                            horizontalMargin: 20,
                                            columns: [
                                              DataColumn(label: Text(l.poSupplier, style: head)),
                                              DataColumn(label: Text(l.payOwed, style: head), numeric: true),
                                              DataColumn(label: Text(l.payTotalOverdue, style: head), numeric: true),
                                              DataColumn(label: Text(l.payNotDue, style: head), numeric: true),
                                              DataColumn(label: Text(l.pay1to30, style: head), numeric: true),
                                              DataColumn(label: Text(l.pay31to60, style: head), numeric: true),
                                              DataColumn(label: Text(l.pay61to90, style: head), numeric: true),
                                              DataColumn(label: Text(l.payOver90, style: head), numeric: true),
                                              DataColumn(label: Text(l.payCredit, style: head), numeric: true),
                                              const DataColumn(label: Text('')),
                                            ],
                                            rows: rows,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                      ),
                    ]),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InvoicesDialog extends StatelessWidget {
  final Map<String, dynamic> supplier;
  const _InvoicesDialog({required this.supplier});

  static String _day(dynamic v) {
    if (v == null) return '—';
    try {
      return DateFormat('yyyy-MM-dd').format(DateTime.parse('$v').toLocal());
    } catch (_) {
      return '$v';
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final head = const TextStyle(fontWeight: FontWeight.w600);
    final invoices = ((supplier['invoices'] as List?) ?? const []).cast<Map<String, dynamic>>();
    return AlertDialog(
      title: Text('${supplier['supplierName'] ?? ''} · ${l.payInvoices}'),
      content: SizedBox(
        width: 760,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${l.payOwed}: ${fmtMoney(supplier['owed'])}   ·   ${l.payCredit}: ${fmtMoney(supplier['creditOnAccount'])}'),
            const SizedBox(height: 12),
            if (invoices.isEmpty)
              Text(l.payNoInvoices)
            else
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columnSpacing: 20,
                  columns: [
                    DataColumn(label: Text(l.payInvoice, style: head)),
                    DataColumn(label: Text(l.payReceivedOn, style: head)),
                    DataColumn(label: Text(l.payDue, style: head)),
                    DataColumn(label: Text(l.payDaysOverdue, style: head), numeric: true),
                    DataColumn(label: Text(l.payInvoiceTotal, style: head), numeric: true),
                    DataColumn(label: Text(l.payUnpaid, style: head), numeric: true),
                    DataColumn(label: Text(l.payUnpaidAfterCredit, style: head), numeric: true),
                  ],
                  rows: [
                    for (final i in invoices)
                      DataRow(cells: [
                        DataCell(Text(isolate('${i['supplierInvoiceNo'] ?? '#${i['goodsReceiptId']}'}'))),
                        DataCell(Text(_day(i['receivedAt']))),
                        DataCell(Text(_day(i['dueDate']))),
                        DataCell(Text(
                          fmtCount(i['daysOverdue']),
                          style: TextStyle(
                            color: ((i['daysOverdue'] as num?) ?? 0) > 0 ? const Color(0xFFC62828) : null,
                          ),
                        )),
                        DataCell(Text(fmtMoney(i['invoiceTotal']))),
                        DataCell(Text(fmtMoney(i['unpaid']))),
                        DataCell(Text(fmtMoney(i['unpaidAfterCredit']))),
                      ]),
                  ],
                ),
              ),
          ]),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l.close))],
    );
  }
}
