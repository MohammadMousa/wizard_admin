import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_ext.dart';
import '../models/store.dart';
import '../router/routes.dart';
import '../state/auth_state.dart';
import '../theme/brand.dart';
import '../utils/locale_format.dart';
import '../utils/number_format.dart';

/// Building blocks of the home sheet: sections separated by rules and space,
/// not boxed cards.

TextStyle _figure(BuildContext context, double size) => TextStyle(
    fontFamily: Brand.fontDisplay,
    fontFamilyFallback: const [Brand.fontArabic, Brand.fontRiyal],
    fontSize: size,
    fontWeight: FontWeight.w700,
    height: 1.15,
    fontFeatures: const [FontFeature.tabularFigures()],
    color: WizardColors.of(context).ink);

DateTime? _time(Object? raw) => raw == null ? null : DateTime.tryParse('$raw')?.toLocal();

String orderNumber(Map<String, dynamic> o) {
  final d = o['display_id'];
  if (d != null) return '#$d';
  final id = '${o['id'] ?? ''}';
  return '#${id.length > 8 ? '${id.substring(0, 8)}…' : id}';
}

String orderBranch(Map<String, dynamic> o, String language) =>
    nameFor(o['store_display_name'], language) ?? '${o['store_name'] ?? '—'}';

String orderDate(Map<String, dynamic> o, String language) {
  final t = _time(o['created_at']);
  return t == null ? '—' : shortDateTime(t, language);
}

/// One terminal on the home page. [online] is null when the server cannot say
/// (heartbeat monitoring off, or never seen).
class FleetRow {
  final int id;
  final String name;
  final String branch;
  final bool? online;
  final int? offlineMinutes;
  final double? today;
  final List<double>? week;

  /// The terminal's number, which tells apart terminals with the same name.
  final int? number;
  final DateTime? lastSeen;

  /// False when the company has heartbeat monitoring turned off.
  final bool monitoring;
  const FleetRow(this.id, this.name, this.branch, this.online, this.offlineMinutes, this.today,
      this.week, {this.number, this.lastSeen, this.monitoring = true});
}

/// Enabled terminals from the status report, joined with their sales if the
/// server provides them. Null when the status report is not available.
List<FleetRow>? fleetRows(Map<String, dynamic>? status, Map<String, dynamic>? sales, int? storeId,
    Map<int, Store> storesById, String language) {
  if (status == null) return null;
  final byId = {
    for (final s in (sales?['items'] as List? ?? []).cast<Map<String, dynamic>>())
      (s['deviceId'] as num).toInt(): s,
  };
  return [
    for (final d in (status['items'] as List? ?? []).cast<Map<String, dynamic>>())
      if (d['enabled'] != false && (storeId == null || d['storeId'] == storeId))
        () {
          final id = (d['id'] as num).toInt();
          var s = byId[id];
          // Online kiosk sales are not linked to the kiosk on the server, so a
          // non-POS row of zeros means "unknown", not "no sales".
          if (s != null &&
              s['deviceType'] != 'POS' &&
              (s['daily'] as List? ?? []).every((v) => v == 0)) {
            s = null;
          }
          final name = '${d['name'] ?? ''}'.trim();
          final number = (d['deviceNo'] as num?)?.toInt() ?? 0;
          return FleetRow(
            id,
            name.isEmpty ? '${d['username']}' : name,
            // The status report only has the branch's internal code.
            nameFor(storesById[(d['storeId'] as num?)?.toInt()]?.displayName, language) ??
                '${d['storeName'] ?? ''}',
            d['online'] as bool?,
            (d['offlineMinutes'] as num?)?.toInt(),
            (s?['todayRevenue'] as num?)?.toDouble(),
            (s?['daily'] as List?)?.map((v) => (v as num).toDouble()).toList(),
            number: number > 0 ? number : null,
            lastSeen: _time(d['lastSeenAt']),
            monitoring: status['monitoring'] != false,
          );
        }(),
  ];
}

class AttentionItem {
  final Color color;
  final String title;
  final String detail;
  final String action;
  final String route;
  const AttentionItem(this.color, this.title, this.detail, this.action, this.route);
}

/// What needs doing: offline terminals and late purchase orders.
List<AttentionItem> attentionItems(
    BuildContext context, List<FleetRow>? fleet, List<Map<String, dynamic>>? lateOrders,
    [Map<String, dynamic>? stockAlerts]) {
  final colors = WizardColors.of(context);
  final l = context.l;
  final language = languageOf(context);
  return [
    for (final t in fleet ?? const <FleetRow>[])
      if (t.online == false)
        AttentionItem(
            colors.bad,
            l.homeTerminalOffline(isolate(t.name)),
            [
              if (t.number != null) isolate('#${t.number}'),
              t.offlineMinutes == null
                  ? isolate(t.branch)
                  : l.homeOfflineFor(isolate(durationText(t.offlineMinutes!, l))),
            ].join(' · '),
            l.open,
            Routes.deviceStatus),
    if (((stockAlerts?['expired'] as num?) ?? 0) > 0)
      AttentionItem(colors.bad, l.homeExpiredBatches((stockAlerts!['expired'] as num).toInt()), l.homeExpiredBatchesHint,
          l.open, Routes.inventoryBatches),
    if (((stockAlerts?['expiringSoon'] as num?) ?? 0) > 0)
      AttentionItem(
          Brand.saffron,
          l.homeExpiringBatches((stockAlerts!['expiringSoon'] as num).toInt()),
          l.homeExpiringBatchesHint((stockAlerts['days'] as num?)?.toInt() ?? 30),
          l.open,
          Routes.inventoryBatches),
    if (((stockAlerts?['lowStock'] as num?) ?? 0) > 0)
      AttentionItem(Brand.saffron, l.homeLowStock((stockAlerts!['lowStock'] as num).toInt()), l.homeLowStockHint,
          l.open, Routes.lowStock),
    if (lateOrders != null && lateOrders.isNotEmpty)
      AttentionItem(
          Brand.saffron,
          l.homeLateOrders(lateOrders.length),
          [
            for (final o in lateOrders.take(3))
              isolate('${o['reference'] ?? o['supplierName'] ?? '#${o['id']}'}')
          ].join(language == 'ar' ? '، ' : ', '),
          l.open,
          Routes.purchaseOrders),
  ];
}

class SectionHead extends StatelessWidget {
  final String title;
  final Widget? trailing;
  const SectionHead(this.title, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(children: [
          Expanded(
            child: Text(title,
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontSize: 18, fontWeight: FontWeight.w700)),
          ),
          ?trailing,
        ]),
      );
}

Widget _link(BuildContext context, String label, VoidCallback onTap) => TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
          foregroundColor: WizardColors.of(context).link,
          visualDensity: VisualDensity.compact,
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      child: Text(label),
    );

/// Two sections with a rule between them; stacked when there is no room.
class SplitSections extends StatelessWidget {
  final int startFlex;
  final int endFlex;
  final Widget start;
  final Widget? end;
  const SplitSections(
      {super.key, required this.startFlex, required this.endFlex, required this.start, this.end});

  @override
  Widget build(BuildContext context) {
    final second = end;
    if (second == null) return start;
    final rule = WizardColors.of(context).rule;
    return LayoutBuilder(builder: (_, box) {
      if (box.maxWidth < 900) {
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          start,
          const SizedBox(height: 24),
          const Divider(),
          const SizedBox(height: 24),
          second,
        ]);
      }
      // The rule is drawn as a border: the chart cannot report an intrinsic height.
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
            flex: startFlex,
            child: Padding(padding: const EdgeInsetsDirectional.only(end: 32), child: start)),
        Expanded(
          flex: endFlex,
          child: Container(
            padding: const EdgeInsetsDirectional.only(start: 32),
            decoration: BoxDecoration(border: BorderDirectional(start: BorderSide(color: rule))),
            child: second,
          ),
        ),
      ]);
    });
  }
}

/// The plain-language opening: how today is going, the last sale, and how many
/// things need the reader.
class HomeHeadline extends StatelessWidget {
  final Map<String, dynamic> kpis;
  final String currency;
  final Map<String, dynamic>? lastSale;
  final int attentionCount;
  final List<Widget> controls;
  const HomeHeadline(
      {super.key,
      required this.kpis,
      required this.currency,
      required this.lastSale,
      required this.attentionCount,
      required this.controls});

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final orders = (kpis['todayOrders'] as num?)?.toInt() ?? 0;
    final language = languageOf(context);
    final amount = moneyText(kpis['todayRevenue'], currency, language);
    final headline = orders == 0 ? l.homeQuietDay : l.homeSalesToday(orders, amount);
    final last = lastSale;
    final detail = [
      if (last != null)
        l.homeLastSale(
            isolate(orderDate(last, language)), isolate(orderBranch(last, language))),
      if (attentionCount > 0) l.homeThingsNeedYou(attentionCount),
    ].join(' ');
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.end,
      spacing: 24,
      runSpacing: 16,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(headline,
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontSize: MediaQuery.sizeOf(context).width < 700 ? 26 : 34,
                    fontWeight: FontWeight.w700,
                    height: 1.15)),
            if (detail.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(detail, style: TextStyle(color: WizardColors.of(context).ink2)),
            ],
          ]),
        ),
        Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: controls),
      ],
    );
  }
}

class PeriodSwitch extends StatelessWidget {
  final String selected;
  final ValueChanged<String> onChanged;
  const PeriodSwitch({super.key, required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final colors = WizardColors.of(context);
    final l = context.l;
    final labels = {
      '7d': l.homePeriod7d,
      '15d': l.homePeriod15d,
      '1m': l.homePeriod1m,
      '3m': l.homePeriod3m,
    };
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
          border: Border.all(color: colors.rule), borderRadius: BorderRadius.circular(10)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final p in labels.keys)
          Material(
            color: p == selected ? colors.ink : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
            child: InkWell(
              borderRadius: BorderRadius.circular(7),
              onTap: () => onChanged(p),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                child: Text(labels[p]!,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: p == selected ? colors.sheet : colors.ink2)),
              ),
            ),
          ),
      ]),
    );
  }
}

/// The numbers, separated by rules.
class LedgerBand extends StatelessWidget {
  final Map<String, dynamic> kpis;
  final String currency;
  final List<FleetRow>? fleet;
  const LedgerBand({super.key, required this.kpis, required this.currency, required this.fleet});

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final colors = WizardColors.of(context);
    final language = languageOf(context);
    final unit = currencyLabel(currency, language);
    final orders = (kpis['totalOrders'] as num?)?.toDouble() ?? 0;
    final revenue = (kpis['totalRevenue'] as num?)?.toDouble() ?? 0;
    final known = fleet?.where((t) => t.online != null).toList() ?? const <FleetRow>[];
    final online = known.where((t) => t.online!).length;
    final cells = <(String, String, String, String)>[
      (
        l.homeToday,
        fmtMoney(kpis['todayRevenue']),
        unit,
        kpis['todayRefunds'] == null
            ? l.homeOrdersCount(fmtCount(kpis['todayOrders']))
            : l.homeOrdersRefunds(fmtCount(kpis['todayOrders']), fmtMoney(kpis['todayRefunds'])),
      ),
      (l.homeTotalRevenue, fmtMoney(revenue), unit, l.homeAllTime),
      (l.navOrders, fmtCount(orders), '',
          l.homeAverage(moneyText(orders > 0 ? revenue / orders : 0, currency, language))),
      (l.navTerminals, fmtCount(kpis['totalKiosks']), '',
          known.isNotEmpty
              ? l.homeOnlineOffline(online, known.length - online)
              : (fleet?.isNotEmpty ?? false) ? l.homeNoStatus : ''),
      (l.homePerTerminal, fmtMoney(kpis['avgRevenuePerKiosk']), unit,
          l.homeOrdersEach(fmtAvg(kpis['avgOrdersPerKiosk']))),
      // Older servers do not report refunds, so there is no net to show.
      if (kpis['todayNetRevenue'] != null)
        (l.homeNetToday, fmtMoney(kpis['todayNetRevenue']), unit, l.homeAfterRefunds),
    ];
    return Container(
      decoration: BoxDecoration(
          border: Border.symmetric(horizontal: BorderSide(color: colors.rule))),
      child: LayoutBuilder(builder: (_, box) {
        final perRow = box.maxWidth >= 940 ? cells.length : (box.maxWidth >= 520 ? 3 : 2);
        final width = box.maxWidth / perRow;
        return Wrap(children: [
          for (var i = 0; i < cells.length; i++)
            Container(
              width: width,
              padding: EdgeInsetsDirectional.fromSTEB(i % perRow == 0 ? 0 : 18, 16, 12, 16),
              decoration: BoxDecoration(
                border: BorderDirectional(
                  start: i % perRow == 0 ? BorderSide.none : BorderSide(color: colors.rule),
                  top: i < perRow ? BorderSide.none : BorderSide(color: colors.rule),
                ),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(cells[i].$1, style: TextStyle(fontSize: 13, color: colors.ink2)),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text.rich(TextSpan(children: [
                    TextSpan(text: cells[i].$2, style: _figure(context, 26)),
                    if (cells[i].$3.isNotEmpty)
                      TextSpan(
                          text: ' ${cells[i].$3}',
                          style: TextStyle(fontSize: 13, color: colors.ink3)),
                  ])),
                ),
                const SizedBox(height: 4),
                Text(cells[i].$4,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: colors.ink3)),
              ]),
            ),
        ]);
      }),
    );
  }
}

/// One quiet line, such as "all clear" or "some checks could not run".
class NoticeStrip extends StatelessWidget {
  final String text;
  const NoticeStrip(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    final colors = WizardColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(color: colors.sheet2, borderRadius: BorderRadius.circular(12)),
      child: Text(text, style: TextStyle(fontSize: 13, color: colors.ink2)),
    );
  }
}

class AttentionSection extends StatelessWidget {
  final List<AttentionItem> items;
  final bool checkFailed;
  const AttentionSection({super.key, required this.items, required this.checkFailed});

  @override
  Widget build(BuildContext context) {
    final colors = WizardColors.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHead(context.l.homeNeedsAttention),
      if (checkFailed) NoticeStrip(context.l.homeCheckFailed),
      for (var i = 0; i < items.length && i < 6; i++) ...[
        if (i > 0) const Divider(),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: CircleAvatar(radius: 5, backgroundColor: items[i].color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(items[i].title, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(items[i].detail, style: TextStyle(fontSize: 13, color: colors.ink2)),
              ]),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: () => Navigator.of(context).pushReplacementNamed(items[i].route),
              child: Text(items[i].action),
            ),
          ]),
        ),
      ],
      if (items.length > 6)
        Text(context.l.homeMore(items.length - 6), style: TextStyle(fontSize: 13, color: colors.ink3)),
    ]);
  }
}

class _StatusPill extends StatelessWidget {
  final String label;
  final Color color;
  final Color background;
  const _StatusPill(this.label, this.color, this.background);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(99)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          CircleAvatar(radius: 3, backgroundColor: color),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color)),
        ]),
      );
}

/// Seven daily bars, the last one (today) in the strong color.
class _Spark extends StatelessWidget {
  final List<double> values;
  const _Spark(this.values);

  @override
  Widget build(BuildContext context) {
    final colors = WizardColors.of(context);
    final max = values.fold<double>(1, (a, b) => b > a ? b : a);
    // Oldest to newest reads the same way in both languages as the chart.
    return Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
      for (var i = 0; i < values.length; i++)
        Container(
          width: 7,
          height: (values[i] / max * 22).clamp(2.0, 22.0),
          margin: const EdgeInsetsDirectional.only(end: 3),
          decoration: BoxDecoration(
              color: i == values.length - 1 ? colors.bar : colors.barDim,
              borderRadius: BorderRadius.circular(2)),
        ),
    ]);
  }
}

class FleetSection extends StatelessWidget {
  final List<FleetRow> rows;
  final bool hasSales;
  const FleetSection({super.key, required this.rows, required this.hasSales});

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final colors = WizardColors.of(context);
    final head = TextStyle(fontSize: 12, color: colors.ink3);
    return LayoutBuilder(builder: (_, box) {
      final spark = hasSales && box.maxWidth >= 460;
      Widget line(Widget name, Widget status, Widget week, Widget today) => Row(children: [
            Expanded(flex: 5, child: name),
            Expanded(flex: 3, child: Align(alignment: AlignmentDirectional.centerStart, child: status)),
            if (spark) Expanded(flex: 3, child: Align(alignment: AlignmentDirectional.centerStart, child: week)),
            if (hasSales) Expanded(flex: 2, child: Align(alignment: AlignmentDirectional.centerEnd, child: today)),
          ]);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SectionHead(l.navTerminals,
            trailing: _link(context, l.homeManage,
                () => Navigator.of(context).pushReplacementNamed(Routes.devices))),
        if (rows.isEmpty)
          Text(l.noTerminals, style: TextStyle(color: colors.ink2))
        else ...[
          line(Text(l.terminal, style: head), Text(l.status, style: head),
              Text(l.homeLast7Days, style: head), Text(l.homeToday, style: head)),
          const SizedBox(height: 8),
          for (final t in rows.take(8)) ...[
            const Divider(),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: line(
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(
                      [
                        isolate(t.branch),
                        if (t.number != null) isolate('#${t.number}'),
                      ].join(' · '),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: head),
                  if (t.lastSeen != null)
                    Text(l.homeLastSeen(isolate(shortDateTime(t.lastSeen!, languageOf(context)))),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: head),
                ]),
                switch (t.online) {
                  true => _StatusPill(l.online, colors.good, colors.goodBg),
                  false => _StatusPill(l.offline, colors.bad, colors.badBg),
                  // Say why there is no status.
                  null => Text(t.monitoring ? l.homeNoSignal : l.homeMonitoringOff, style: head),
                },
                t.week == null ? const SizedBox.shrink() : _Spark(t.week!),
                Text(t.today == null ? '—' : fmtMoney(t.today), style: _figure(context, 14)),
              ),
            ),
          ],
          if (rows.length > 8) Text(l.homeMore(rows.length - 8), style: head),
        ],
      ]);
    });
  }
}

class TopProductsSection extends StatelessWidget {
  final List<Map<String, dynamic>> products;
  final String currency;
  const TopProductsSection({super.key, required this.products, required this.currency});

  @override
  Widget build(BuildContext context) {
    final colors = WizardColors.of(context);
    final shown = products.take(5).toList();
    final best = shown.fold<double>(0, (a, p) {
      final v = (p['value'] as num?)?.toDouble() ?? 0;
      return v > a ? v : a;
    });
    // Capped, so each value stays close to its name on a wide page.
    return Align(
      alignment: AlignmentDirectional.topStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHead(context.l.homeTopProducts,
          trailing: Text(context.l.homeThisMonth,
              style: TextStyle(fontSize: 13, color: colors.ink3))),
      for (final p in shown)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(
                  // Older servers send only "label".
                  nameFor(p['names'], languageOf(context)) ?? '${p['label']}',
                  maxLines: 1, overflow: TextOverflow.ellipsis)),
              const SizedBox(width: 12),
              Text(moneyText(p['value'], currency, languageOf(context)), style: _figure(context, 14)),
            ]),
            const SizedBox(height: 5),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: best > 0 ? ((p['value'] as num?)?.toDouble() ?? 0) / best : 0,
                minHeight: 6,
                color: colors.bar,
                backgroundColor: colors.sheet2,
              ),
            ),
          ]),
        ),
        ]),
      ),
    );
  }
}

String _orderStatus(AppLocalizations l, String status) => switch (status) {
      'CREATED' => l.homeStatusCreated,
      'PENDING' => l.homeStatusPending,
      'CANCELLED' => l.homeStatusCancelled,
      _ => status,
    };

class RecentOrdersSection extends StatelessWidget {
  final List<Map<String, dynamic>> orders;
  final VoidCallback onExport;
  const RecentOrdersSection({super.key, required this.orders, required this.onExport});

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final colors = WizardColors.of(context);
    final head = TextStyle(fontSize: 12, color: colors.ink3);
    final canExport = context.read<AuthState>().canExportReports;
    final language = languageOf(context);
    return LayoutBuilder(builder: (_, box) {
      final wide = box.maxWidth >= 560;
      Widget line(Widget number, Widget branch, Widget date, Widget total, Widget status) =>
          Row(children: [
            Expanded(flex: 2, child: number),
            if (wide) Expanded(flex: 4, child: branch),
            Expanded(flex: 4, child: date),
            Expanded(flex: 3, child: Align(alignment: AlignmentDirectional.centerEnd, child: total)),
            if (wide) Expanded(flex: 2, child: Align(alignment: AlignmentDirectional.centerEnd, child: status)),
          ]);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SectionHead(l.homeRecentOrders,
            trailing: canExport && orders.isNotEmpty ? _link(context, l.homeExport, onExport) : null),
        if (orders.isEmpty)
          Text(l.homeNoOrders, style: TextStyle(color: colors.ink2))
        else ...[
          line(Text('#', style: head), Text(l.branch, style: head), Text(l.date, style: head),
              Text(l.total, style: head), Text(l.status, style: head)),
          const SizedBox(height: 8),
          for (final o in orders) ...[
            const Divider(),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: line(
                Text(orderNumber(o), style: _figure(context, 14)),
                Text(orderBranch(o, language), maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(orderDate(o, language), maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(moneyText(o['total'], '${o['currency'] ?? ''}', language),
                    style: _figure(context, 14)),
                o['status'] == 'PAID'
                    ? _StatusPill(l.homePaid, colors.good, colors.goodBg)
                    : _StatusPill(_orderStatus(l, '${o['status']}'), colors.warn, colors.warnBg),
              ),
            ),
          ],
        ],
      ]);
    });
  }
}
