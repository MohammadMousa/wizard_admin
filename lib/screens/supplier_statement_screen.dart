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
import '../widgets/wizard_date_picker.dart';
import '../widgets/wizard_filter_controls.dart';

/// A supplier's account: goods received, returns and payments with a running
/// balance. A positive balance means the company owes the supplier.
class SupplierStatementScreen extends StatefulWidget {
  final int supplierId;
  const SupplierStatementScreen({super.key, required this.supplierId});

  @override
  State<SupplierStatementScreen> createState() => _SupplierStatementScreenState();
}

class _SupplierStatementScreenState extends State<SupplierStatementScreen> {
  static final _dateFmt = DateFormat('yyyy-MM-dd');
  static final _dtFmt = DateFormat('yyyy-MM-dd HH:mm');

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
    if (token == null) {
      _redirectLogin();
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await ApiClient().getSupplierStatement(
        token,
        widget.supplierId,
        from: _range == null ? null : _dateFmt.format(_range!.start),
        to: _range == null ? null : _dateFmt.format(_range!.end),
      );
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

  Future<void> _pickRange() async {
    final r = await showWizardDateRangePicker(context, initial: _range);
    if (r != null) {
      setState(() => _range = r);
      _load();
    }
  }

  static String _when(dynamic v) {
    try {
      return _dtFmt.format(DateTime.parse('$v').toLocal());
    } catch (_) {
      return '$v';
    }
  }

  String _typeLabel(String? t) {
    final l = context.l;
    return switch (t) {
      'GOODS_RECEIPT' => l.payEntryReceipt,
      'SUPPLIER_RETURN' => l.payEntryReturn,
      'PAYMENT' => l.payEntryPayment,
      _ => t ?? '—',
    };
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = context.l;
    final d = _data;
    final entries = ((d?['entries'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final head = const TextStyle(fontWeight: FontWeight.w600);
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
                  child: Row(children: [
                    IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => Navigator.of(context).pop()),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text('${l.payStatementTitle}${d == null ? '' : ' · ${d['supplierName'] ?? ''}'}',
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                    ),
                    IconButton(icon: const Icon(Icons.refresh_outlined), tooltip: l.refresh, onPressed: _load),
                  ]),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 8, pagePad(context), 0),
                  child: Wrap(spacing: 16, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    WizardFilterDateRange(
                      range: _range,
                      onTap: _pickRange,
                      onClear: () {
                        setState(() => _range = null);
                        _load();
                      },
                    ),
                    if (d != null) ...[
                      Text('${l.payOpening}: ${fmtMoney(d['openingBalance'])}'),
                      Text('${l.payClosing}: ${fmtMoney(d['closingBalance'])}',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                    ],
                  ]),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 6, pagePad(context), 0),
                  child: Text(l.payWeOwe, style: TextStyle(fontSize: 12, color: scheme.outline)),
                ),
                Expanded(
                  child: Container(
                    margin: EdgeInsets.fromLTRB(pagePad(context), 12, pagePad(context), 24),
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
                            : (!_loading && entries.isEmpty)
                                ? Center(child: Text(l.payNoEntries))
                                : LayoutBuilder(
                                    builder: (_, c) => SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      child: ConstrainedBox(
                                        constraints: BoxConstraints(minWidth: c.maxWidth),
                                        child: SingleChildScrollView(
                                          child: DataTable(
                                            columnSpacing: 24,
                                            horizontalMargin: 20,
                                            columns: [
                                              DataColumn(label: Text(l.payDate, style: head)),
                                              DataColumn(label: Text(l.payType, style: head)),
                                              DataColumn(label: Text(l.payReference, style: head)),
                                              DataColumn(label: Text(l.payAmount, style: head), numeric: true),
                                              DataColumn(label: Text(l.payEffect, style: head), numeric: true),
                                              DataColumn(label: Text(l.payBalance, style: head), numeric: true),
                                            ],
                                            rows: [
                                              for (final e in entries)
                                                DataRow(cells: [
                                                  DataCell(Text(_when(e['date']))),
                                                  DataCell(Text(
                                                    _typeLabel(e['type']?.toString()) +
                                                        (e['status'] == 'VOIDED' ? ' (${l.payStatusVoided})' : ''),
                                                    style: TextStyle(
                                                      decoration: e['status'] == 'VOIDED' ? TextDecoration.lineThrough : null,
                                                    ),
                                                  )),
                                                  DataCell(Text(isolate('${e['reference'] ?? '#${e['id']}'}'))),
                                                  DataCell(Text(fmtMoney(e['amount']))),
                                                  DataCell(Text(
                                                    (((e['effect'] as num?) ?? 0) > 0 ? '+' : '') + fmtMoney(e['effect']),
                                                    style: TextStyle(
                                                      color: ((e['effect'] as num?) ?? 0) < 0
                                                          ? const Color(0xFF2E7D32)
                                                          : null,
                                                    ),
                                                  )),
                                                  DataCell(Text(fmtMoney(e['balance']),
                                                      style: const TextStyle(fontWeight: FontWeight.w600))),
                                                ]),
                                            ],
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
