import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../models/subscription.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/locale_format.dart';
import '../utils/subscription_text.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/error_dialog.dart';
import '../widgets/framed_card.dart';
import '../widgets/subscription_dialogs.dart';
import '../widgets/subscription_widgets.dart';

/// Super admin: every company's subscription, the plans, and the settings.
class SubscriptionsScreen extends StatefulWidget {
  const SubscriptionsScreen({super.key});

  @override
  State<SubscriptionsScreen> createState() => _SubscriptionsScreenState();
}

class _SubscriptionsScreenState extends State<SubscriptionsScreen> {
  bool _loading = true;
  String? _error;
  bool _enforced = false;
  List<SubscriptionSummary> _companies = const [];
  List<SubscriptionPlan> _plans = const [];
  List<Map<String, dynamic>> _history = const [];

  final _trialDays = TextEditingController();
  final _graceDays = TextEditingController();
  int? _trialPlanId;
  Map<String, dynamic> _settings = const {};
  bool _savingSettings = false;

  String get _token => context.read<AuthState>().token ?? '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _trialDays.dispose();
    _graceDays.dispose();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    if (!mounted) return;
    if (!quiet) setState(() { _loading = true; _error = null; });
    try {
      final api = ApiClient();
      final overview = await api.getSubscriptions(_token);
      final plans = await api.getSubscriptionPlans(_token);
      final settings = await api.getSubscriptionSettings(_token);
      final history = await api.getSubscriptionHistory(_token);
      if (!mounted) return;
      setState(() {
        _enforced = overview['enforced'] as bool? ?? false;
        _companies = [
          for (final c in (overview['companies'] as List? ?? const []))
            SubscriptionSummary.fromJson(c as Map<String, dynamic>),
        ];
        _plans = plans;
        _settings = settings;
        _trialDays.text = '${settings['trialDays'] ?? ''}';
        _graceDays.text = '${settings['graceDays'] ?? ''}';
        _trialPlanId = (settings['trialPlanId'] as num?)?.toInt();
        _history = history;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() { _error = '$e'; _loading = false; });
    }
  }

  Future<void> _open(SubscriptionSummary company) async {
    await Navigator.of(context).pushNamed(Routes.subscriptionCompany, arguments: company);
    await _load(quiet: true);
  }

  Future<void> _editPlan([SubscriptionPlan? plan]) async {
    final saved = await showPlanDialog(context, plan: plan, send: (body) async {
      await ApiClient().saveSubscriptionPlan(_token, body, id: plan?.id);
    });
    if (saved) await _load(quiet: true);
  }

  Future<void> _saveSettings() async {
    final trial = parseWhole(_trialDays.text);
    final grace = parseWhole(_graceDays.text);
    if (trial is! int || trial < 1 || trial > 365 || grace is! int || grace > 90) {
      await showErrorDialog(context, context.l.subErrSettings);
      return;
    }
    setState(() => _savingSettings = true);
    try {
      await ApiClient().saveSubscriptionSettings(_token, {
        'trialDays': trial,
        'graceDays': grace,
        if (_trialPlanId != null) 'trialPlanId': _trialPlanId,
      });
      await _load(quiet: true);
    } catch (e) {
      if (mounted) await showErrorDialog(context, '$e');
    } finally {
      if (mounted) setState(() => _savingSettings = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = context.l;
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSidebar(currentRoute: Routes.subscriptions),
          Expanded(
            child: DefaultTabController(
              length: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(pagePad(context), 24, pagePad(context), 4),
                    child: adaptiveRow(context, children: [
                      Text(l.navSubscriptions,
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
                  if (!_loading && _error == null && !_enforced)
                    Padding(
                      padding: EdgeInsets.fromLTRB(pagePad(context), 4, pagePad(context), 4),
                      child: const NotEnforcedNotice(),
                    ),
                  TabBar(
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    tabs: [
                      Tab(text: l.subTabCompanies),
                      Tab(text: l.subTabPlans),
                      Tab(text: l.subTabSettings),
                    ],
                  ),
                  Expanded(
                    child: _loading
                        ? const Center(child: CircularProgressIndicator())
                        : _error != null
                            ? Center(
                                child: Column(mainAxisSize: MainAxisSize.min, children: [
                                  Text(_error!, style: TextStyle(color: scheme.error)),
                                  const SizedBox(height: 12),
                                  OutlinedButton(onPressed: _load, child: Text(l.retry)),
                                ]),
                              )
                            : TabBarView(
                                children: [_companiesTab(), _plansTab(), _settingsTab()]),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  EdgeInsets get _listPadding =>
      EdgeInsets.fromLTRB(pagePad(context), 16, pagePad(context), 32);

  Widget _companiesTab() {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    return ListView(padding: _listPadding, children: [
      for (final c in _companies)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: FramedCard(
            onTap: () => _open(c),
            child: Wrap(
              spacing: 28,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 230,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(c.companyName,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    Text(isolateLtr('${c.companyCode}  ·  #${c.organizationId}'),
                        style: TextStyle(fontSize: 12, color: scheme.outline)),
                  ]),
                ),
                if (c.exempt)
                  Chip(label: Text(l.subExempt))
                else ...[
                  StateChip(c.state),
                  Fact(l.subPlan, c.current?.planName ?? c.next?.planName ?? '—'),
                  Fact(l.subEnds, dayText(context, c.endsOn)),
                  if (c.cancelled) Chip(label: Text(l.subCancelledChip)),
                ],
                Fact(l.navBranches,
                    usageText(context, c.branches, c.current?.branchLimit)),
                Fact(l.subDevices, usageText(context, c.tills, c.current?.tillLimit)),
              ],
            ),
          ),
        ),
    ]);
  }

  Widget _plansTab() {
    final l = context.l;
    return ListView(padding: _listPadding, children: [
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: FilledButton.icon(
          icon: const Icon(Icons.add, size: 18),
          label: Text(l.subNewPlan),
          onPressed: _editPlan,
        ),
      ),
      const SizedBox(height: 12),
      for (final p in _plans)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: FramedCard(
            child: Row(children: [
              Expanded(
                child: Wrap(
                  spacing: 28,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 190,
                      child: Text(p.name,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    ),
                    Fact(l.subMonthlyPrice, priceText(context, p.monthlyPrice, p.currency)),
                    Fact(l.subAnnualPrice, priceText(context, p.annualPrice, p.currency)),
                    Fact(l.subBranchLimit, limitText(context, p.branchLimit)),
                    Fact(l.subTillLimit, limitText(context, p.tillLimit)),
                    if (!p.offered) Chip(label: Text(l.subNotOffered)),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.edit_outlined),
                tooltip: l.edit,
                onPressed: () => _editPlan(p),
              ),
            ]),
          ),
        ),
    ]);
  }

  Widget _settingsTab() {
    final l = context.l;
    final planIds = {for (final p in _plans) p.id};
    final saved = (_settings['trialPlanId'] as num?)?.toInt();
    return ListView(padding: _listPadding, children: [
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
              controller: _trialDays,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: l.subTrialLength),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _graceDays,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: l.subGraceLength),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              key: ValueKey(saved),
              initialValue: planIds.contains(_trialPlanId) ? _trialPlanId : null,
              isExpanded: true,
              decoration: InputDecoration(labelText: l.subDefaultTrialPlan),
              items: [
                for (final p in _plans)
                  if (p.offered || p.id == saved)
                    DropdownMenuItem(value: p.id, child: Text(p.name)),
              ],
              onChanged: (v) => _trialPlanId = v,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _savingSettings ? null : _saveSettings,
              child: Text(l.save),
            ),
          ]),
        ),
      ),
      const SizedBox(height: 28),
      Text(l.subHistoryPlans,
          style: Theme.of(context)
              .textTheme
              .titleMedium
              ?.copyWith(fontWeight: FontWeight.w700)),
      const SizedBox(height: 10),
      HistoryList(_history),
    ]);
  }
}
