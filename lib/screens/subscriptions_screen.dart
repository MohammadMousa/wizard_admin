import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../models/invoice.dart';
import '../models/subscription.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/locale_format.dart';
import '../utils/subscription_text.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/courtesy_widgets.dart';
import '../widgets/error_dialog.dart';
import '../widgets/framed_card.dart';
import '../widgets/invoice_dialogs.dart';
import '../widgets/invoice_widgets.dart';
import '../widgets/subscriber_report.dart';
import '../widgets/subscription_dialogs.dart';
import '../widgets/subscription_widgets.dart';
import '../widgets/written_text.dart';

/// Super admin: every company's subscription, the invoices, the plans, the ways
/// to pay, and the settings.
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
  List<SubscriptionInvoice> _invoices = const [];
  List<PayMethod> _methods = const [];
  /// Null = every status.
  String? _invoiceStatus;

  final _trialDays = TextEditingController();
  final _graceDays = TextEditingController();
  int? _trialPlanId;
  String _currency = 'EGP';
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
    // Signing out closes pages, which must not then report a missing session.
    if (!mounted || context.read<AuthState>().token == null) return;
    if (!quiet) setState(() { _loading = true; _error = null; });
    try {
      final api = ApiClient();
      final overview = await api.getSubscriptions(_token);
      final plans = await api.getSubscriptionPlans(_token);
      final settings = await api.getSubscriptionSettings(_token);
      final history = await api.getSubscriptionHistory(_token);
      final invoices = await api.getSubscriptionInvoices(_token);
      final methods = await api.getSubscriptionPayMethods(_token);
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
        _currency = '${settings['currency'] ?? 'EGP'}';
        _history = history;
        _invoices = invoices;
        _methods = methods;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted || context.read<AuthState>().token == null) return;
      setState(() { _error = '$e'; _loading = false; });
      showErrorDialogLater(context, '$e');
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

  /// Runs one server action, shows its error, and reloads.
  Future<void> _act(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (mounted) await showErrorDialog(context, '$e');
    }
    if (mounted) await _load(quiet: true);
  }

  Future<void> _approve(SubscriptionInvoice invoice) async {
    Future<void> send(Map<String, dynamic>? body) =>
        ApiClient().postInvoiceAction(_token, invoice.id, 'approve', body);
    // Without a waiting claim (none yet, or rejected) the method and reference
    // have to be given.
    if (!invoice.isAwaiting) {
      final saved =
          await showApproveDialog(context, invoice: invoice, methods: _methods, send: send);
      if (saved) await _load(quiet: true);
      return;
    }
    final yes = await confirmDialog(context,
        title: context.l.invApprove,
        message: context.l.invApproveConfirm(
            isolateLtr(invoice.number),
            priceText(context, invoice.amount, invoice.currency),
            isolate(invoice.companyName)),
        action: context.l.invApprove);
    if (yes) await _act(() => send(null));
  }

  Future<void> _reject(SubscriptionInvoice invoice) async {
    final saved = await showReasonDialog(context,
        title: context.l.invReject,
        message: context.l.invRejectHelp,
        action: context.l.invReject,
        send: (reason) => ApiClient()
            .postInvoiceAction(_token, invoice.id, 'reject', {'reason': reason}));
    if (saved) await _load(quiet: true);
  }

  Future<void> _cancelInvoice(SubscriptionInvoice invoice) async {
    final yes = await confirmDialog(context,
        title: context.l.invCancel,
        message: context.l.invCancelConfirm(isolateLtr(invoice.number)),
        action: context.l.invCancel);
    if (yes) await _act(() => ApiClient().postInvoiceAction(_token, invoice.id, 'cancel'));
  }

  Future<void> _editMethod([PayMethod? method]) async {
    final saved = await showPayMethodDialog(context,
        method: method,
        send: (body) =>
            ApiClient().saveSubscriptionPayMethod(_token, body, key: method?.key));
    if (saved) await _load(quiet: true);
  }

  Future<void> _saveSettings() async {
    final trial = parseWhole(_trialDays.text);
    final grace = parseWhole(_graceDays.text);
    if (trial is! int || trial < 1 || trial > 365 || grace is! int || grace > 90) {
      await showErrorDialog(context, context.l.subErrSettings);
      return;
    }
    final changed = _currency != '${_settings['currency'] ?? 'EGP'}';
    // Every price is cleared by a currency change, so it is asked first.
    if (changed &&
        !await confirmDialog(context,
            title: context.l.subPlatformCurrency,
            message: context.l.subCurrencyConfirm(_currency),
            action: context.l.confirm)) {
      return;
    }
    if (!mounted) return;
    setState(() => _savingSettings = true);
    try {
      await ApiClient().saveSubscriptionSettings(_token, {
        'trialDays': trial,
        'graceDays': grace,
        if (_trialPlanId != null) 'trialPlanId': _trialPlanId,
        if (changed) 'currency': _currency,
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
              length: 7,
              // A notification about a payment opens on the invoices.
              initialIndex:
                  switch (ModalRoute.of(context)?.settings.arguments) {
                'invoices' => 2,
                'courtesy' => 6,
                _ => 0,
              },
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
                      Tab(text: l.subTabSubscribers),
                      Tab(text: l.invTitle),
                      Tab(text: l.subTabPlans),
                      Tab(text: l.invTabMethods),
                      Tab(text: l.subTabSettings),
                      Tab(text: l.crtTab),
                    ],
                  ),
                  Expanded(
                    child: _loading
                        ? const Center(child: CircularProgressIndicator())
                        : _error != null
                            ? Center(
                                child: Column(mainAxisSize: MainAxisSize.min, children: [
                                  OutlinedButton(onPressed: _load, child: Text(l.retry)),
                                ]),
                              )
                            : TabBarView(children: [
                                _companiesTab(),
                                SubscriberReport(
                                    companies: _companies, plans: _plans, onOpen: _open),
                                _invoicesTab(),
                                _plansTab(),
                                _methodsTab(),
                                _settingsTab(),
                                CourtesyTab(padding: _listPadding, onDecided: () => _load(quiet: true)),
                              ]),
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

  Widget _invoicesTab() {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final shown = [
      for (final i in _invoices)
        if (_invoiceStatus == null || i.status == _invoiceStatus) i,
    ];
    return ListView(padding: _listPadding, children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final status in const [
          null, 'AWAITING_CONFIRMATION', 'OPEN', 'PAID', 'CANCELLED', 'REVERSED',
        ])
          ChoiceChip(
            label: Text(status == null ? l.invAll : invoiceStatusText(context, status)),
            selected: _invoiceStatus == status,
            onSelected: (_) => setState(() => _invoiceStatus = status),
          ),
      ]),
      const SizedBox(height: 12),
      if (shown.isEmpty) Text(l.invNone, style: TextStyle(color: scheme.outline)),
      for (final i in shown)
        InvoiceCard(
          i,
          showCompany: true,
          methodName: _methods
              .where((m) => m.key == i.methodKey)
              .firstOrNull
              ?.name(languageOf(context)),
          actions: [
            if (i.isOpen || i.isAwaiting)
              FilledButton(onPressed: () => _approve(i), child: Text(l.invApprove)),
            if (i.isAwaiting)
              OutlinedButton(onPressed: () => _reject(i), child: Text(l.invReject)),
            if (i.isOpen || i.isAwaiting)
              TextButton(onPressed: () => _cancelInvoice(i), child: Text(l.invCancel)),
            if (i.claim?.hasReceipt == true)
              TextButton.icon(
                icon: const Icon(Icons.receipt_long_outlined, size: 16),
                label: Text(l.invReceipt),
                onPressed: () => showReceipt(context, i.number,
                    () => ApiClient().getSubscriptionReceipt(_token, i.id)),
              ),
          ],
        ),
    ]);
  }

  Widget _methodsTab() {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final small = TextStyle(fontSize: 12, color: scheme.onSurfaceVariant);
    final language = languageOf(context);
    return ListView(padding: _listPadding, children: [
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: FilledButton.icon(
          icon: const Icon(Icons.add, size: 18),
          label: Text(l.invAddMethod),
          onPressed: _editMethod,
        ),
      ),
      const SizedBox(height: 12),
      for (final m in _methods)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: FramedCard(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(m.name(language),
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  Text(
                      '${m.isGateway ? l.invOnline : l.invByHand}  ·  '
                      '${m.currencies.isEmpty ? l.invAnyCurrency : isolateLtr(m.currencies.join(', '))}',
                      style: small),
                  if (!m.available)
                    Text(l.invNoKeys, style: TextStyle(fontSize: 12, color: scheme.error)),
                  if (m.instructions(language).isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: WrittenText(m.instructions(language), style: small),
                    ),
                ]),
              ),
              IconButton(
                icon: const Icon(Icons.edit_outlined),
                tooltip: l.edit,
                onPressed: () => _editMethod(m),
              ),
              Switch(
                value: m.enabled,
                onChanged: (v) => _act(() => ApiClient()
                    .saveSubscriptionPayMethod(_token, {'enabled': v}, key: m.key)),
              ),
            ]),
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
                    SizedBox(
                      width: double.infinity,
                      child: Text(
                        p.features.isEmpty
                            ? l.subNoFeatures
                            : p.features.map((f) => featureText(context, f)).join(' · '),
                        style: TextStyle(
                            fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                    ),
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
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: ValueKey('currency-${_settings['currency']}'),
              initialValue: _currency,
              isExpanded: true,
              decoration: InputDecoration(
                  labelText: l.subPlatformCurrency,
                  helperText: l.subPlatformCurrencyHelp,
                  helperMaxLines: 3),
              items: [
                for (final code in {'EGP', 'SAR', 'USD', _currency})
                  DropdownMenuItem(value: code, child: Text(code)),
              ],
              onChanged: (v) => _currency = v ?? _currency,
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
      HistoryList(_history, plans: {for (final p in _plans) p.id: p.name}),
    ]);
  }
}
