import 'dart:convert';
// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../models/store.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../theme/brand.dart';
import '../utils/chart_ticks.dart';
import '../utils/locale_format.dart';
import '../utils/number_format.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/home_sections.dart';
import '../widgets/wizard_filter_controls.dart';

/// `getReportStores` returns only `{id, name}`, so the display name is resolved
/// through [storesById], built from the stores admin list.
String branchLabel(Map<String, dynamic> s, Map<int, Store> storesById, String language) {
  final id = (s['id'] as num?)?.toInt();
  return nameFor(storesById[id]?.displayName, language) ?? s['name']?.toString() ?? '';
}

/// Home: one sheet that first answers "do I need to do anything?" (a sentence,
/// then what needs attention) and then "how much did we sell?".
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  Map<String, dynamic> _kpis = {};
  List<Map<String, dynamic>> _series = [];
  List<Map<String, dynamic>> _recent = [];
  List<Map<String, dynamic>> _stores = [];
  Map<int, Store> _storesById = {};
  int? _storeId;
  String _period = '1m';

  // Optional parts: null means not allowed or not available, so not shown.
  List<Map<String, dynamic>>? _topProducts;
  Map<String, dynamic>? _deviceStatus;
  Map<String, dynamic>? _terminalSales;
  List<Map<String, dynamic>>? _latePurchaseOrders;
  Map<String, dynamic>? _stockAlerts;
  bool _checkFailed = false;

  bool _loading = true;
  String? _error;
  DateTime _updatedAt = DateTime.now();

  /// Bumped on every reload so a slow answer for an old branch is dropped.
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() { _loading = true; _error = null; });
    final auth = context.read<AuthState>();
    final token = auth.token;
    if (token == null) { _logout(); return; }
    final api = ApiClient();
    try {
      final results = await Future.wait([
        api.getDashboardKpis(token, storeId: _storeId),
        api.getDashboardSeries(token, 'revenue', _period, storeId: _storeId),
        api.getRecentOrders(token, storeId: _storeId),
        if (_stores.isEmpty) api.getReportStores(token),
        if (_stores.isEmpty) api.getStoresForPicker(token),
      ]);
      if (!mounted || generation != _generation) return;
      setState(() {
        _kpis = results[0] as Map<String, dynamic>;
        _series = (results[1] as List).cast<Map<String, dynamic>>();
        _recent = (results[2] as List).cast<Map<String, dynamic>>();
        if (results.length > 3) {
          _stores = (results[3] as List).cast<Map<String, dynamic>>();
          _storesById = {for (final s in (results[4] as List<Store>)) s.id: s};
        }
        _updatedAt = DateTime.now();
        _loading = false;
      });
      _loadExtras(token, auth, generation);
    } on ApiException catch (e) {
      if (!mounted || generation != _generation) return;
      if (e.statusCode == 401) { _logout(); return; }
      setState(() { _error = e.message; _loading = false; });
    } catch (e) {
      if (mounted && generation == _generation) {
        setState(() { _error = e.toString(); _loading = false; });
      }
    }
  }

  /// Parts that must never block the page.
  Future<void> _loadExtras(String token, AuthState auth, int generation) async {
    final api = ApiClient();
    var failed = false;
    Future<T?> quiet<T>(bool wanted, Future<T> Function() call, {bool isCheck = false}) async {
      if (!wanted) return null;
      try {
        return await call();
      } catch (_) {
        if (isCheck) failed = true;
        return null;
      }
    }

    final now = DateTime.now();
    final canDevices = auth.hasPermission('MANAGE_DEVICES');
    final results = await Future.wait<Object?>([
      // The chart report has no branch filter, so it only fits "all branches".
      quiet(
          auth.canViewReports && _storeId == null,
          () => api.getChartData(
              token: token,
              endpoint: 'revenue-by-products',
              from: DateTime(now.year, now.month),
              to: now)),
      quiet(canDevices, () => api.getDeviceStatus(token), isCheck: true),
      // Newer servers only; without it the sales columns are left out.
      quiet(canDevices && auth.canViewReports,
          () => api.getTerminalSales(token, storeId: _storeId)),
      quiet(auth.hasPermission('VIEW_PURCHASING'), () => _lateOrders(api, token), isCheck: true),
      // Newer servers only; without it the stock alerts are left out.
      quiet(auth.canViewInventoryReports || auth.hasPermission('VIEW_INVENTORY'), () => api.getInventoryAlerts(token)),
    ]);
    if (!mounted || generation != _generation) return;
    setState(() {
      _topProducts = results[0] as List<Map<String, dynamic>>?;
      _deviceStatus = results[1] as Map<String, dynamic>?;
      _terminalSales = results[2] as Map<String, dynamic>?;
      _latePurchaseOrders = results[3] as List<Map<String, dynamic>>?;
      _stockAlerts = results[4] as Map<String, dynamic>?;
      _checkFailed = failed;
    });
  }

  /// Ordered or part-received purchase orders whose expected day has passed.
  Future<List<Map<String, dynamic>>> _lateOrders(ApiClient api, String token) async {
    final today = DateFormat('yyyy-MM-dd', 'en').format(DateTime.now());
    final pages = await Future.wait([
      api.getPurchaseOrders(token, status: 'ORDERED', size: 100),
      api.getPurchaseOrders(token, status: 'PARTIALLY_RECEIVED', size: 100),
    ]);
    return [
      for (final page in pages)
        for (final o in (page['items'] as List? ?? []).cast<Map<String, dynamic>>())
          if (o['expectedDate'] != null && o['expectedDate'].toString().compareTo(today) < 0) o,
    ];
  }

  Future<void> _changePeriod(String period) async {
    setState(() => _period = period);
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      final s = await ApiClient().getDashboardSeries(token, 'revenue', period, storeId: _storeId);
      if (mounted && period == _period) setState(() => _series = s);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 401) { _logout(); return; }
      setState(() => _error = e.message);
    }
  }

  void _logout() {
    context.read<AuthState>().logout();
    Navigator.of(context).pushReplacementNamed(Routes.login);
  }

  /// The selected branch's currency, or the one all branches share; blank when
  /// branches use different currencies, so no wrong code is printed.
  String get _currency {
    if (_storeId != null) return _storesById[_storeId]?.currency ?? '';
    final all = {for (final s in _storesById.values) if (s.currency != null) s.currency!};
    if (all.length == 1) return all.first;
    return all.isEmpty && _recent.isNotEmpty ? '${_recent.first['currency'] ?? ''}' : '';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final narrow = MediaQuery.sizeOf(context).width < kNarrowWidth;
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSidebar(currentRoute: Routes.dashboard),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Text(_error!, style: TextStyle(color: scheme.error)),
                          const SizedBox(height: 16),
                          FilledButton(onPressed: _load, child: Text(context.l.retry)),
                        ]),
                      )
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: SingleChildScrollView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: narrow
                              ? const EdgeInsets.all(16)
                              : const EdgeInsetsDirectional.fromSTEB(8, 20, 36, 24),
                          child: _sheet(context),
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _sheet(BuildContext context) {
    final colors = WizardColors.of(context);
    final currency = _currency;
    final language = languageOf(context);
    final fleet = fleetRows(_deviceStatus, _terminalSales, _storeId, _storesById, language);
    final attention = attentionItems(context, fleet, _latePurchaseOrders, _stockAlerts);
    final top = _topProducts;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HomeHeadline(
          kpis: _kpis,
          currency: currency,
          lastSale: _recent.isEmpty ? null : _recent.first,
          attentionCount: attention.length,
          controls: [
            WizardFilterDropdown<int?>(
              value: _storeId,
              hint: context.l.allBranches,
              items: [
                DropdownMenuItem(value: null, child: Text(context.l.allBranches)),
                for (final s in _stores)
                  DropdownMenuItem(
                      value: (s['id'] as num).toInt(), child: Text(branchLabel(s, _storesById, language))),
              ],
              onChanged: (id) {
                setState(() => _storeId = id);
                _load();
              },
            ),
            PeriodSwitch(selected: _period, onChanged: _changePeriod),
            IconButton(
                tooltip: context.l.refresh,
                onPressed: _load,
                icon: const Icon(Icons.refresh_outlined, size: 20)),
          ],
        ),
        const SizedBox(height: 28),
        LedgerBand(kpis: _kpis, currency: currency, fleet: fleet),
        const SizedBox(height: 32),
        // "All clear" takes one line and leaves the width to the chart. It is
        // only said when at least one check ran and none failed.
        if (attention.isEmpty && !_checkFailed) ...[
          if (_deviceStatus != null || _latePurchaseOrders != null || _stockAlerts != null) ...[
            NoticeStrip(context.l.homeAllClear),
            const SizedBox(height: 16),
          ],
          RevenueSection(series: _series, currency: currency),
        ] else
          SplitSections(
            startFlex: 19,
            endFlex: 10,
            start: RevenueSection(series: _series, currency: currency),
            end: AttentionSection(items: attention, checkFailed: _checkFailed),
          ),
        if (fleet != null || (top != null && top.isNotEmpty)) ...[
          const SizedBox(height: 32),
          SplitSections(
            startFlex: 15,
            endFlex: 10,
            start: fleet == null
                ? TopProductsSection(products: top!, currency: currency)
                : FleetSection(rows: fleet, hasSales: _terminalSales != null),
            end: fleet != null && top != null && top.isNotEmpty
                ? TopProductsSection(products: top, currency: currency)
                : null,
          ),
        ],
        if (context.read<AuthState>().hasPermission('VIEW_ALL_ORDERS')) ...[
          const SizedBox(height: 32),
          RecentOrdersSection(
              orders: _recent.take(5).toList(), onExport: () => _export(_recent.take(5).toList())),
        ],
        const SizedBox(height: 28),
        const Divider(),
        const SizedBox(height: 12),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Text(context.l.homeUpdated(isolate(shortDateTime(_updatedAt, language))),
              style: TextStyle(fontSize: 12, color: colors.ink3)),
        ),
      ],
    );
  }

  void _export(List<Map<String, dynamic>> orders) {
    final lines = [
      '#,Branch,Date,Total,Currency,Status',
      for (final o in orders)
        [
          orderNumber(o),
          '"${orderBranch(o, 'en')}"',
          '"${orderDate(o, 'en')}"',
          o['total'] ?? 0,
          o['currency'] ?? '',
          o['status'] ?? '',
        ].join(','),
    ];
    final blob = html.Blob([utf8.encode(lines.join('\n'))], 'text/csv;charset=utf-8;');
    final url = html.Url.createObjectUrlFromBlob(blob);
    html.AnchorElement(href: url)
      ..setAttribute('download', 'recent_orders.csv')
      ..click();
    html.Url.revokeObjectUrl(url);
  }
}

/// Daily revenue bars. One series, so no legend; hover shows the exact value.
class RevenueSection extends StatelessWidget {
  final List<Map<String, dynamic>> series;
  final String currency;
  const RevenueSection({super.key, required this.series, required this.currency});

  static const double _height = 260, _scaleWidth = 52, _daysHeight = 26;

  AxisTitles _scale(double step, TextStyle style) => AxisTitles(
          sideTitles: SideTitles(
        showTitles: true,
        reservedSize: _scaleWidth,
        interval: step,
        getTitlesWidget: (v, meta) => SideTitleWidget(
            meta: meta, child: Text(NumberFormat.compact(locale: 'en').format(v), style: style)),
      ));

  @override
  Widget build(BuildContext context) {
    final colors = WizardColors.of(context);
    // Right-to-left reads the days from the right, with the scale on that side.
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final days = rtl ? series.reversed.toList() : series;
    final values = [for (final p in days) (p['value'] as num?)?.toDouble() ?? 0.0];
    final peak = values.fold<double>(0, (a, b) => b > a ? b : a);
    // Round steps (0, 50, 100...), with room above the tallest bar.
    final ticks = niceAxisTicks(peak, targetTicks: 3);
    final top = ticks.maxY;
    final peakIndex = peak > 0 ? values.lastIndexOf(peak) : -1;
    final language = languageOf(context);
    String dayLabel(int i) => chartDayLabel('${days[i]['label']}', language);
    final every = values.length <= 7 ? 1 : (values.length / 6).ceil();
    final axis = TextStyle(fontSize: 12, color: colors.ink3);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHead(context.l.homeDailyRevenue,
          trailing: Text(context.l.homePeak(moneyText(peak, currency, language)),
              style: TextStyle(fontSize: 13, color: colors.ink3))),
      SizedBox(
        height: _height,
        child: LayoutBuilder(builder: (_, box) {
          final slot = (box.maxWidth - _scaleWidth) / (values.isEmpty ? 1 : values.length);
          final width = (slot * 0.62).clamp(2.0, 26.0);
          final chart = BarChart(BarChartData(
            maxY: top,
            alignment: BarChartAlignment.spaceAround,
            borderData: FlBorderData(show: false),
            gridData: FlGridData(
              drawVerticalLine: false,
              horizontalInterval: ticks.step,
              getDrawingHorizontalLine: (_) => FlLine(color: colors.rule, strokeWidth: 1),
            ),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(),
              leftTitles: rtl ? const AxisTitles() : _scale(ticks.step, axis),
              rightTitles: rtl ? _scale(ticks.step, axis) : const AxisTitles(),
              bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                showTitles: true,
                reservedSize: _daysHeight,
                getTitlesWidget: (v, meta) {
                  final i = v.toInt();
                  // Count from the newest day, so today is always labelled.
                  final age = rtl ? i : days.length - 1 - i;
                  if (i < 0 || i >= days.length || age % every != 0) {
                    return const SizedBox.shrink();
                  }
                  return SideTitleWidget(meta: meta, child: Text(dayLabel(i), style: axis));
                },
              )),
            ),
            barTouchData: BarTouchData(
              touchTooltipData: BarTouchTooltipData(
                getTooltipColor: (_) => colors.ink,
                fitInsideHorizontally: true,
                fitInsideVertically: true,
                getTooltipItem: (group, _, rod, _) => BarTooltipItem(
                  '${dayLabel(group.x)}\n${moneyText(values[group.x], currency, language)}',
                  TextStyle(color: colors.sheet, fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ),
            barGroups: [
              for (var i = 0; i < values.length; i++)
                BarChartGroupData(x: i, barRods: [
                  BarChartRodData(
                    // A day without sales keeps a faint stub so the gap reads as zero.
                    toY: values[i] > 0 ? values[i] : top * 0.008,
                    width: width,
                    color: values[i] > 0 ? colors.bar : colors.barDim,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                  ),
                ]),
            ],
          ));
          if (peakIndex < 0) return chart;
          // The tallest bar carries its value. Bars sit at the middle of equal
          // slots in the plot area; the label is behind the hover tooltip.
          const labelWidth = 120.0;
          final centre = (rtl ? 0.0 : _scaleWidth) + slot * (peakIndex + 0.5);
          final barTop = (_height - _daysHeight) * (1 - peak / top);
          return Stack(clipBehavior: Clip.none, children: [
            Positioned(
              left: (centre - labelWidth / 2).clamp(0.0, box.maxWidth - labelWidth),
              top: barTop - 19,
              width: labelWidth,
              child: Text(fmtMoney(peak),
                  textAlign: TextAlign.center,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(
                      fontFamily: Brand.fontDisplay,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: colors.ink)),
            ),
            Positioned.fill(child: chart),
          ]);
        }),
      ),
    ]);
  }
}
