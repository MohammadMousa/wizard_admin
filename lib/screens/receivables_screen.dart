import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/localized_name.dart';
import '../utils/locale_format.dart';
import '../widgets/accounting_ui.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/customer_dialogs.dart';

/// Who owes the company money, and who is late.
class ReceivablesScreen extends StatefulWidget {
  const ReceivablesScreen({super.key});

  @override
  State<ReceivablesScreen> createState() => _ReceivablesScreenState();
}

class _ReceivablesScreenState extends State<ReceivablesScreen> {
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
      final data = await ApiClient().getReceivables(token);
      if (mounted) setState(() => _data = data);
    } on ApiException catch (e) {
      if (e.statusCode == 401) return _redirectLogin();
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final canManage = context.watch<AuthState>().hasPermission('MANAGE_CUSTOMERS');
    final data = _data;
    final customers = ((data?['customers'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final head = const TextStyle(fontWeight: FontWeight.w600);
    return AccountingPage(
      route: Routes.receivables,
      title: l.navReceivables,
      actions: [IconButton(icon: const Icon(Icons.refresh_outlined), tooltip: l.refresh, onPressed: _load)],
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (data != null)
          Padding(
            padding: EdgeInsets.fromLTRB(pagePad(context), 12, pagePad(context), 0),
            child: Wrap(spacing: 28, runSpacing: 6, children: [
              Text('${l.recTotalOwed}: ${riyalText(data['totalOwed'])}',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              Text('${l.recTotalOverdue}: ${riyalText(data['totalOverdue'])}',
                  style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: ((data['totalOverdue'] as num?) ?? 0) > 0 ? scheme.error : null)),
              Text('${l.recCreditOnAccount}: ${riyalText(data['totalCreditOnAccount'])}'),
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
                    : (!_loading && customers.isEmpty)
                        ? Center(child: Text(l.recNone))
                        : LayoutBuilder(
                            builder: (_, c) => SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: ConstrainedBox(
                                constraints: BoxConstraints(minWidth: c.maxWidth),
                                child: SingleChildScrollView(
                                  child: DataTable(
                                    showCheckboxColumn: false,
                                    columnSpacing: 24,
                                    horizontalMargin: 20,
                                    columns: [
                                      DataColumn(label: Text(l.name, style: head)),
                                      DataColumn(label: Text(l.phone, style: head)),
                                      DataColumn(label: Text(l.custCreditLimit, style: head), numeric: true),
                                      DataColumn(label: Text(l.custOwed, style: head), numeric: true),
                                      DataColumn(label: Text(l.recOverdue, style: head), numeric: true),
                                      DataColumn(label: Text(l.recFirstDue, style: head)),
                                      const DataColumn(label: Text('')),
                                    ],
                                    rows: [for (final c in customers) _row(c, canManage, scheme)],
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

  DataRow _row(Map<String, dynamic> c, bool canManage, ColorScheme scheme) {
    final l = context.l;
    final overdue = (c['overdue'] as num?) ?? 0;
    final limit = c['creditLimit'] as num?;
    // The receivables rows use customerId; the dialogs expect the customer's id.
    final customer = {...c, 'id': c['customerId']};
    return DataRow(cells: [
      DataCell(Text(isolate(nameInUi(c['name'], c['nameAr'])), style: const TextStyle(fontWeight: FontWeight.w600))),
      DataCell(Text(isolate('${c['phone'] ?? '—'}'), textDirection: TextDirection.ltr)),
      DataCell(Text(limit == null ? l.custNoCredit : riyalText(limit))),
      DataCell(Text(riyalSignedText((c['owed'] as num?) ?? 0), style: const TextStyle(fontWeight: FontWeight.w700))),
      DataCell(Text(overdue > 0 ? riyalText(overdue) : '—',
          style: TextStyle(fontWeight: FontWeight.w700, color: overdue > 0 ? scheme.error : null))),
      DataCell(Text('${c['firstDueDate'] ?? '—'}')),
      DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
        TextButton(
          onPressed: () => Navigator.of(context)
              .pushNamed(Routes.customerStatement, arguments: (c['customerId'] as num).toInt())
              .then((_) => _load()),
          child: Text(l.custStatement),
        ),
        if (canManage)
          TextButton(
            onPressed: () async {
              if (await receiveCustomerPayment(context, customer) && mounted) _load();
            },
            child: Text(l.receivePayment),
          ),
      ])),
    ]);
  }
}
