import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/locale_format.dart';
import '../widgets/accounting_ui.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/customer_dialogs.dart';
import '../widgets/error_dialog.dart';
import '../widgets/wizard_filter_controls.dart';
import '../widgets/wizard_date_picker.dart';

/// One customer's account: sales on account, payments, returns and
/// adjustments, with a running balance. A positive balance is what they owe.
class CustomerStatementScreen extends StatefulWidget {
  final int customerId;
  const CustomerStatementScreen({super.key, required this.customerId});

  @override
  State<CustomerStatementScreen> createState() => _CustomerStatementScreenState();
}

class _CustomerStatementScreenState extends State<CustomerStatementScreen> {
  static final _day = DateFormat('yyyy-MM-dd');
  static final _stamp = DateFormat('yyyy-MM-dd HH:mm');

  DateTimeRange? _range;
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
    if (token == null) return _redirectLogin();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ApiClient().getCustomerStatement(token, widget.customerId,
          from: _range == null ? null : _day.format(_range!.start),
          to: _range == null ? null : _day.format(_range!.end));
      if (mounted) setState(() => _data = data);
    } on ApiException catch (e) {
      if (e.statusCode == 401) return _redirectLogin();
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _pickRange() async {
    final r = await showWizardDateRangePicker(context, initial: _range);
    if (r == null) return;
    setState(() => _range = r);
    _load();
  }

  Future<void> _voidPayment(Map<String, dynamic> line) async {
    final l = context.l;
    final token = context.read<AuthState>().token;
    if (token == null) return;
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.voidPaymentQ),
        content: SizedBox(
          width: 380,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(riyalText(-((line['amount'] as num?) ?? 0)), style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(l.voidPaymentNote, style: TextStyle(fontSize: 12, color: Theme.of(ctx).colorScheme.outline)),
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
    if (ok != true || !mounted) return;
    try {
      await ApiClient().voidCustomerPayment(token, (line['id'] as num).toInt(), why);
      if (mounted) _load();
    } on ApiException catch (e) {
      if (mounted) await showErrorDialog(context, e.message);
    } catch (e) {
      if (mounted) await showErrorDialog(context, '$e');
    }
  }

  String _kind(Object? kind) {
    final l = context.l;
    return switch (kind) {
      'SALE' => l.custLineSale,
      'PAYMENT' => l.custLinePayment,
      'RETURN' => l.custLineReturn,
      'ADJUSTMENT' => l.custLineAdjustment,
      _ => '$kind',
    };
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final canManage = context.watch<AuthState>().hasPermission('MANAGE_CUSTOMERS');
    final customer = _data?['customer'] as Map<String, dynamic>?;
    final lines = ((_data?['lines'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final head = const TextStyle(fontWeight: FontWeight.w600);
    return AccountingPage(
      route: Routes.customerStatement,
      title: customer == null ? l.custStatement : '${l.custStatement} — ${isolate(customerName(customer))}',
      actions: [
        if (canManage && customer != null) ...[
          FilledButton.icon(
            icon: const Icon(Icons.payments_outlined, size: 18),
            label: Text(l.receivePayment),
            onPressed: () async {
              if (await receiveCustomerPayment(context, customer) && mounted) _load();
            },
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: () async {
              if (await adjustCustomerBalance(context, customer) && mounted) _load();
            },
            child: Text(l.adjustBalance),
          ),
        ],
        IconButton(icon: const Icon(Icons.refresh_outlined), tooltip: l.refresh, onPressed: _load),
      ],
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: EdgeInsets.fromLTRB(pagePad(context), 12, pagePad(context), 0),
          child: Wrap(spacing: 16, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            WizardFilterDateRange(
              range: _range,
              onTap: _pickRange,
              onClear: () {
                setState(() => _range = null);
                _load();
              },
            ),
            if (_data != null) ...[
              Text('${l.custOpeningBalance}: ${riyalSignedText((_data!['openingBalance'] as num?) ?? 0)}'),
              Text('${l.custClosingBalance}: ${riyalSignedText((_data!['closingBalance'] as num?) ?? 0)}',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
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
                    : (!_loading && lines.isEmpty)
                        ? Center(child: Text(l.noEntries))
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
                                      DataColumn(label: Text(l.date, style: head)),
                                      DataColumn(label: Text(l.type, style: head)),
                                      DataColumn(label: Text(l.custOrder, style: head)),
                                      DataColumn(label: Text(l.custDueDate, style: head)),
                                      DataColumn(label: Text(l.amount, style: head), numeric: true),
                                      DataColumn(label: Text(l.balance, style: head), numeric: true),
                                      DataColumn(label: Text(l.note, style: head)),
                                      const DataColumn(label: Text('')),
                                    ],
                                    rows: [for (final line in lines) _row(line, canManage, scheme)],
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

  DataRow _row(Map<String, dynamic> line, bool canManage, ColorScheme scheme) {
    final l = context.l;
    final amount = (line['amount'] as num?) ?? 0;
    String when() {
      try {
        return _stamp.format(DateTime.parse('${line['occurredAt']}').toLocal());
      } catch (_) {
        return '—';
      }
    }

    final detail = [
      if ('${line['note'] ?? ''}'.isNotEmpty) '${line['note']}',
      if ('${line['reference'] ?? ''}'.isNotEmpty) '${line['reference']}',
    ].join(' · ');
    return DataRow(cells: [
      DataCell(Text(when())),
      DataCell(Text(_kind(line['kind']))),
      DataCell(Text(line['orderDisplayId'] == null ? '—' : '#${line['orderDisplayId']}')),
      DataCell(Text('${line['dueDate'] ?? '—'}')),
      DataCell(Text(riyalSignedText(amount),
          style: TextStyle(fontWeight: FontWeight.w600, color: amount > 0 ? scheme.error : const Color(0xFF2E7D32)))),
      DataCell(Text(riyalSignedText((line['balance'] as num?) ?? 0))),
      DataCell(ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 240),
          child: Text(detail.isEmpty ? '—' : isolate(detail), maxLines: 2, overflow: TextOverflow.ellipsis))),
      DataCell(canManage && line['kind'] == 'PAYMENT'
          ? IconButton(
              icon: const Icon(Icons.block_outlined, size: 18),
              tooltip: l.voidEntry,
              onPressed: () => _voidPayment(line),
            )
          : const SizedBox.shrink()),
    ]);
  }
}
