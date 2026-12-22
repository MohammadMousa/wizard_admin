import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../models/subscription.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../theme/brand.dart';
import '../utils/chart_ticks.dart';
import '../utils/locale_format.dart';
import '../utils/number_format.dart';
import '../utils/subscription_text.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/error_dialog.dart';
import '../widgets/framed_card.dart';
import '../widgets/subscription_widgets.dart';

/// The super admin's home: what subscriptions bring in and what needs
/// attention. Amounts of different currencies are never added together.
class PlatformScreen extends StatefulWidget {
  const PlatformScreen({super.key});

  @override
  State<PlatformScreen> createState() => _PlatformScreenState();
}

class _PlatformScreenState extends State<PlatformScreen> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _data = const {};
  List<SubscriptionSummary> _companies = const [];
  bool _allActivity = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load({bool quiet = false}) async {
    // Signing out closes pages, which must not then report a missing session.
    if (!mounted) return;
    final token = context.read<AuthState>().token;
    if (token == null) return;
    if (!quiet) setState(() { _loading = true; _error = null; });
    try {
      final data = await ApiClient().getPlatformDashboard(token);
      final overview = await ApiClient().getSubscriptions(token);
      if (!mounted) return;
      setState(() {
        _data = data;
        _companies = [
          for (final c in (overview['companies'] as List? ?? const []))
            SubscriptionSummary.fromJson(c as Map<String, dynamic>),
        ];
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted || context.read<AuthState>().token == null) return;
      setState(() { _error = '$e'; _loading = false; });
      showErrorDialogLater(context, '$e');
    }
  }

  Future<void> _open(int organizationId) async {
    final company =
        _companies.where((c) => c.organizationId == organizationId).firstOrNull;
    if (company == null) return;
    await Navigator.of(context).pushNamed(Routes.subscriptionCompany, arguments: company);
    await _load(quiet: true);
  }

  List<Map<String, dynamic>> _list(String key) =>
      (_data[key] as List? ?? const []).cast<Map<String, dynamic>>();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = context.l;
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSidebar(currentRoute: Routes.platform),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 24, pagePad(context), 8),
                  child: adaptiveRow(context, children: [
                    Text(l.navPlatform,
                        style: Theme.of(context)
                            .textTheme
                            .headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w700)),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.refresh_outlined),
                      tooltip: l.refresh,
                      onPressed: _loading ? null : _load,
                    ),
                  ]),
                ),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _error != null
                          ? Center(
                              child: OutlinedButton(onPressed: _load, child: Text(l.retry)))
                          : _body(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _title(String text) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 10),
        child: Text(text,
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.w700)),
      );

  Widget _body() {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final faint = TextStyle(color: scheme.outline);
    final language = languageOf(context);
    final mrr = _list('mrr');
    final revenue = _list('revenue');
    final currencies = {for (final r in revenue) '${r['currency']}'}.toList()..sort();
    final states = (_data['states'] as Map? ?? const {}).cast<String, dynamic>();
    // A suspended company is not waiting to renew; the count above shows it.
    final due = _list('renewalsDue').where((d) => d['state'] != 'SUSPENDED').toList();
    final all = _list('activity');
    final activity = _allActivity ? all : all.take(8).toList();

    return ListView(
      padding: EdgeInsets.fromLTRB(pagePad(context), 4, pagePad(context), 32),
      children: [
        if (_data['enforced'] != true) ...[const NotEnforcedNotice(), const SizedBox(height: 12)],
        Wrap(spacing: 12, runSpacing: 12, children: [
          if (mrr.isEmpty)
            _figure(l.pfMrr, '—', l.pfNoMrr)
          else
            for (final m in mrr)
              _figure(l.pfMrr, moneyText(m['amount'], '${m['currency']}', language),
                  l.pfPaying(fmtCount(m['companies']))),
          for (final s in states.entries)
            if ((s.value as num) > 0)
              _figure(subscriptionState(context, s.key), fmtCount(s.value), l.pfCompanies),
        ]),
        _title(l.pfRevenue),
        if (currencies.isEmpty) Text(l.pfNoRevenue, style: faint),
        for (final currency in currencies) _chart(currency, revenue),
        _title(l.pfDue),
        if (due.isEmpty) Text(l.pfNoDue, style: faint),
        for (final d in due)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: FramedCard(
              onTap: () => _open((d['organizationId'] as num).toInt()),
              // Fixed columns, so every row lines up with the one above.
              child: Wrap(
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final cell in [
                    (220.0, Text('${d['companyName']}',
                        style: const TextStyle(fontWeight: FontWeight.w700))),
                    (130.0, Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: StateChip('${d['state']}'))),
                    (150.0, Fact(l.subEnds, dayText(context, d['endsOn']))),
                    (170.0, Fact(l.rptDaysLeft, daysLeftText(context, d['daysLeft'] as num))),
                    (130.0, Fact(l.subRenewal,
                        d['renewalMode'] == 'AUTO' ? l.subRenewalAuto : l.subRenewalManual)),
                    (170.0, Fact(l.subPrice,
                        priceText(context, d['amount'], '${d['currency']}'))),
                  ])
                    SizedBox(width: cell.$1, child: cell.$2),
                ],
              ),
            ),
          ),
        _title(l.pfActivity),
        if (activity.isEmpty) Text(l.subNoHistory, style: faint),
        for (final e in activity)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            onTap: () => _open((e['organizationId'] as num).toInt()),
            title: Text(
                '${isolate('${e['companyName']}')}  ·  ${historyAction(context, '${e['type']}')}',
                style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text([
              momentText(context, e['at']),
              '${e['actor'] ?? '—'}',
              if (historyDetails(context, '${e['type']}', e['details']).isNotEmpty)
                isolate(historyDetails(context, '${e['type']}', e['details'])),
            ].join('  ·  ')),
          ),
        if (all.length > 8)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () => setState(() => _allActivity = !_allActivity),
              child: Text(_allActivity ? l.pfShowLess : l.pfShowAll),
            ),
          ),
      ],
    );
  }

  Widget _figure(String label, String value, String note) {
    final scheme = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 180),
      child: FramedCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(fontSize: 12, color: scheme.outline)),
          const SizedBox(height: 4),
          Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          Text(note, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
        ]),
      ),
    );
  }

  /// The last twelve months of one currency; months without payments are zero.
  Widget _chart(String currency, List<Map<String, dynamic>> revenue) {
    final scheme = Theme.of(context).colorScheme;
    final language = languageOf(context);
    final now = DateTime.now();
    final key = DateFormat('yyyy-MM', 'en_US');
    final month = DateFormat.MMM(language)..useNativeDigits = false;
    var months = [for (var i = 11; i >= 0; i--) DateTime(now.year, now.month - i)];
    // Time runs right to left in Arabic.
    if (Directionality.of(context) == TextDirection.rtl) months = months.reversed.toList();
    final values = [
      for (final m in months)
        revenue
            .where((r) => r['month'] == key.format(m) && r['currency'] == currency)
            .fold(0.0, (sum, r) => sum + (r['amount'] as num).toDouble()),
    ];
    final total = values.fold(0.0, (a, b) => a + b);
    final ticks = niceAxisTicks(values.fold(0.0, (a, b) => a > b ? a : b));
    const small = TextStyle(fontSize: 10, color: Colors.grey);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: FramedCard(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(moneyText(total, currency, language),
              style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          SizedBox(
            height: 220,
            child: BarChart(BarChartData(
              maxY: ticks.maxY,
              barTouchData: BarTouchData(
                touchTooltipData: BarTouchTooltipData(
                  getTooltipColor: (_) => scheme.inverseSurface,
                  getTooltipItem: (group, _, rod, _) => BarTooltipItem(
                    moneyText(rod.toY, currency, language),
                    TextStyle(fontSize: 12, color: scheme.onInverseSurface),
                  ),
                ),
              ),
              gridData: FlGridData(drawVerticalLine: false, horizontalInterval: ticks.step),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(),
                rightTitles: const AxisTitles(),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 56,
                    interval: ticks.step,
                    getTitlesWidget: (v, _) =>
                        Text(fmtAvg(v), textDirection: TextDirection.ltr, style: small),
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 28,
                    getTitlesWidget: (v, _) => Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(month.format(months[v.toInt()]), style: small),
                    ),
                  ),
                ),
              ),
              barGroups: [
                for (var i = 0; i < values.length; i++)
                  BarChartGroupData(x: i, barRods: [
                    BarChartRodData(
                        toY: values[i],
                        color: Brand.chart,
                        width: 18,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(4))),
                  ]),
              ],
            )),
          ),
        ]),
      ),
    );
  }
}
