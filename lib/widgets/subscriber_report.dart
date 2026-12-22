import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../models/subscription.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/browser_return.dart';
import '../utils/locale_format.dart';
import '../utils/subscription_text.dart';
import 'adaptive_shell.dart';
import 'error_dialog.dart';
import 'message_dialog.dart';
import 'subscription_widgets.dart';

/// Super admin: the subscriber report, its spreadsheet, and messages.
class SubscriberReport extends StatefulWidget {
  final List<SubscriptionSummary> companies;
  final List<SubscriptionPlan> plans;
  final ValueChanged<SubscriptionSummary> onOpen;
  const SubscriberReport(
      {super.key, required this.companies, required this.plans, required this.onOpen});

  @override
  State<SubscriberReport> createState() => _SubscriberReportState();
}

class _SubscriberReportState extends State<SubscriberReport> {
  String? _state;
  int? _planId;
  String? _currency;
  String? _renewal;
  final _search = TextEditingController();
  Timer? _typing;
  List<Map<String, dynamic>>? _rows;
  bool _loading = true;
  bool _exporting = false;
  /// Only the newest request's answer is shown.
  int _asked = 0;

  String get _token => context.read<AuthState>().token ?? '';

  Map<String, String> get _filters => {
        if (_state != null) 'state': _state!,
        if (_planId != null) 'planId': '$_planId',
        if (_currency != null) 'currency': _currency!,
        if (_renewal != null) 'renewalMode': _renewal!,
        if (_search.text.trim().isNotEmpty) 'q': _search.text.trim(),
      };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(SubscriberReport old) {
    super.didUpdateWidget(old);
    // The page reloaded, so the figures may have changed.
    if (!identical(old.companies, widget.companies)) _load();
  }

  @override
  void dispose() {
    _typing?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted || context.read<AuthState>().token == null) return;
    final asked = ++_asked;
    setState(() => _loading = true);
    try {
      final rows = await ApiClient().getSubscriberReport(_token, _filters);
      if (!mounted || asked != _asked) return;
      setState(() { _rows = rows; _loading = false; });
    } catch (e) {
      if (!mounted || asked != _asked || context.read<AuthState>().token == null) return;
      setState(() { _rows = null; _loading = false; });
      showErrorDialogLater(context, '$e');
    }
  }

  Future<void> _export() async {
    setState(() => _exporting = true);
    try {
      final file = await ApiClient()
          .exportSubscriberReport(_token, _filters, languageOf(context));
      saveFile(file.bytes, file.contentType, 'subscribers.xlsx');
    } catch (e) {
      if (mounted) await showErrorDialog(context, '$e');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Widget _filter<T>(T? value, String all, Map<T, String> options, ValueChanged<T?> changed) =>
      SizedBox(
        width: 170,
        child: DropdownButtonFormField<T?>(
          initialValue: value,
          isExpanded: true,
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
          items: [
            DropdownMenuItem<T?>(value: null, child: Text(all)),
            for (final o in options.entries)
              DropdownMenuItem<T?>(value: o.key, child: Text(o.value)),
          ],
          onChanged: (v) {
            changed(v);
            _load();
          },
        ),
      );

  /// The server leaves the days out once a period has ended; count them here.
  String _daysLeft(Map<String, dynamic> r) {
    final days = r['daysLeft'] as num?;
    if (days != null) return daysLeftText(context, days);
    final ends = DateTime.tryParse('${r['endsOn']}');
    if (ends == null) return '—';
    final today = DateTime.now();
    return daysLeftText(context,
        DateTime(ends.year, ends.month, ends.day).difference(DateTime(today.year, today.month, today.day)).inDays);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final rows = _rows;
    return ListView(
      padding: EdgeInsets.fromLTRB(pagePad(context), 16, pagePad(context), 32),
      children: [
        Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(
            width: 220,
            child: TextField(
              controller: _search,
              decoration: InputDecoration(
                  isDense: true,
                  hintText: l.search,
                  prefixIcon: const Icon(Icons.search, size: 18),
                  border: const OutlineInputBorder()),
              onChanged: (_) {
                _typing?.cancel();
                _typing = Timer(const Duration(milliseconds: 400), _load);
              },
            ),
          ),
          _filter<String>(_state, l.rptAllStates, {
            for (final s in const [
              'TRIAL', 'ACTIVE', 'GRACE', 'RESTRICTED', 'SUSPENDED', 'UNLIMITED',
            ])
              s: subscriptionState(context, s),
          }, (v) => _state = v),
          _filter<int>(_planId, l.rptAllPlans,
              {for (final p in widget.plans) p.id: p.name}, (v) => _planId = v),
          _filter<String>(_currency, l.rptAllCurrencies,
              const {'EGP': 'EGP', 'SAR': 'SAR', 'USD': 'USD'}, (v) => _currency = v),
          _filter<String>(_renewal, l.rptAllRenewals,
              {'MANUAL': l.subRenewalManual, 'AUTO': l.subRenewalAuto}, (v) => _renewal = v),
          OutlinedButton.icon(
            icon: const Icon(Icons.download_outlined, size: 18),
            label: Text(l.rptExport),
            onPressed: _exporting || (rows?.isEmpty ?? true) ? null : _export,
          ),
          FilledButton.icon(
            icon: const Icon(Icons.send_outlined, size: 18),
            label: Text(l.msgSend),
            onPressed: () => showMessageDialog(context,
                token: _token,
                companies: [for (final c in widget.companies) if (!c.exempt) c]),
          ),
        ]),
        const SizedBox(height: 14),
        if (_loading)
          const Center(child: CircularProgressIndicator())
        else if (rows == null)
          Center(child: OutlinedButton(onPressed: _load, child: Text(l.retry)))
        else if (rows.isEmpty)
          Text(l.rptNone, style: TextStyle(color: scheme.outline))
        else
          _table(rows),
      ],
    );
  }

  Widget _table(List<Map<String, dynamic>> rows) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    String money(Object? amount, Object? currency) =>
        moneyText(amount, '$currency', languageOf(context));
    String usage(Map<String, dynamic> r, String used, String limit) => usageText(
        context, (r[used] as num?)?.toInt() ?? 0, (r[limit] as num?)?.toInt());
    return LayoutBuilder(
      builder: (context, constraints) => Scrollbar(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: DataTable(
              showCheckboxColumn: false,
              columnSpacing: 20,
              dataRowMaxHeight: 64,
              headingRowColor: WidgetStatePropertyAll(scheme.surfaceContainerHighest),
              columns: [
                for (final label in [
                  l.rptCompany, l.rptState, l.subPlan, l.subPrice, l.subEnds, l.rptDaysLeft,
                  l.subRenewal, l.rptLastPayment, l.rptTotalPaid, l.navBranches, l.subDevices,
                ])
                  DataColumn(label: Text(label)),
              ],
              rows: [
                for (final r in rows)
                  DataRow(
                    onSelectChanged: (_) {
                      final company = widget.companies
                          .where((c) => c.organizationId == r['organizationId'])
                          .firstOrNull;
                      if (company != null) widget.onOpen(company);
                    },
                    cells: [
                      Text('${r['companyName']}',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      StateChip('${r['state']}'),
                      Text(r['planName'] == null
                          ? '—'
                          : r['billing'] == null
                              ? '${r['planName']}'
                              : '${r['planName']} · ${billingText(context, '${r['billing']}')}'),
                      // Trials and free extensions have no price.
                      Text(r['price'] == null ? '—' : money(r['price'], r['currency'])),
                      Text(dayText(context, r['endsOn'])),
                      Text(_daysLeft(r)),
                      Text(renewalMode(context, r['renewalMode'])),
                      Text(r['lastPaidOn'] == null
                          ? '—'
                          : '${dayText(context, r['lastPaidOn'])}\n'
                              '${money(r['lastPaidAmount'], _lastCurrency(r))}'),
                      Text((r['totalPaid'] as List? ?? const []).isEmpty
                          ? '—'
                          : [
                              for (final t in r['totalPaid'] as List)
                                money((t as Map)['amount'], t['currency']),
                            ].join('\n')),
                      Text(usage(r, 'branches', 'branchLimit')),
                      Text(usage(r, 'tills', 'tillLimit')),
                    ].map(DataCell.new).toList(),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The report gives no currency with the last payment. Payments are in the
  /// totals' currencies, so it is certain only when there is one.
  Object? _lastCurrency(Map<String, dynamic> r) {
    final totals = r['totalPaid'] as List? ?? const [];
    return totals.length == 1 ? (totals.first as Map)['currency'] : r['currency'];
  }

  String renewalMode(BuildContext context, Object? mode) => switch (mode) {
        'AUTO' => context.l.subRenewalAuto,
        'MANUAL' => context.l.subRenewalManual,
        _ => '—',
      };
}
