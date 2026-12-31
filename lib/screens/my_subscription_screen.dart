import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../models/invoice.dart';
import '../models/courtesy.dart';
import '../models/subscription.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/browser_return.dart';
import '../utils/locale_format.dart';
import '../utils/number_format.dart';
import '../utils/subscription_text.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/courtesy_widgets.dart';
import '../widgets/error_dialog.dart';
import '../widgets/framed_card.dart';
import '../widgets/invoice_dialogs.dart';
import '../widgets/invoice_widgets.dart';
import '../widgets/subscription_dialogs.dart';
import '../widgets/subscription_widgets.dart';

/// A company's own subscription and its invoices. The owner raises an invoice
/// and pays it online or by hand; the plan and terms are changed by the Wizard
/// administrator.
class MySubscriptionScreen extends StatefulWidget {
  const MySubscriptionScreen({super.key});

  @override
  State<MySubscriptionScreen> createState() => _MySubscriptionScreenState();
}

class _MySubscriptionScreenState extends State<MySubscriptionScreen> {
  bool _loading = true;
  String? _error;
  /// Null when subscriptions do not apply to this company.
  SubscriptionSummary? _summary;
  List<Map<String, dynamic>> _payments = const [];
  List<SubscriptionPlan> _plans = const [];
  List<SubscriptionInvoice> _invoices = const [];
  List<PayMethod> _methods = const [];
  Map<String, dynamic> _card = const {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    final auth = context.read<AuthState>();
    final token = auth.token;
    if (token == null) return;
    setState(() { _loading = true; _error = null; });
    try {
      final api = ApiClient();
      // Back from a payment page: ask the provider before reading anything.
      SubscriptionInvoice? returned;
      final back = takeReturnedInvoice();
      if (back != null) returned = await api.checkInvoice(token, back);
      final data = await api.getOwnSubscription(token);
      final enforced = data['enforced'] == true;
      final invoices = enforced ? await api.getOwnInvoices(token) : <SubscriptionInvoice>[];
      final methods = enforced ? await api.getOwnPayMethods(token) : <PayMethod>[];
      var card = <String, dynamic>{};
      if (enforced) {
        try {
          card = await api.getOwnCard(token);
        } catch (_) {/* the card is optional; the page works without it */}
      }
      if (!mounted) return;
      setState(() {
        _card = card;
        _invoices = invoices;
        _methods = methods;
        _summary = enforced ? SubscriptionSummary.fromJson(data) : null;
        _payments = ((data['payments'] as List?) ?? const []).cast<Map<String, dynamic>>();
        _plans = [
          for (final p in (data['plans'] as List?) ?? const [])
            SubscriptionPlan.fromJson(p as Map<String, dynamic>),
        ];
        _loading = false;
      });
      // The warning above the page should say the same as the page.
      await auth.refreshSubscription();
      if (returned != null && mounted) _tellOutcome(returned);
    } catch (e) {
      if (!mounted) return;
      setState(() { _error = '$e'; _loading = false; });
      showErrorDialogLater(context, '$e');
    }
  }

  void _tellOutcome(SubscriptionInvoice invoice) {
    final paid = invoice.status == 'PAID';
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(paid ? Icons.check_circle_outline : Icons.hourglass_empty,
            color: paid ? Colors.green.shade700 : Colors.orange.shade800, size: 32),
        title: Text(isolateLtr(invoice.number)),
        content: Text(paid ? ctx.l.invPaidNow : ctx.l.invNotPaidYet),
        actions: [
          FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.l.ok)),
        ],
      ),
    );
  }

  String get _token => context.read<AuthState>().token ?? '';

  /// Runs one server action, shows its error, and reloads.
  Future<void> _act(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) await showErrorDialog(context, '$e');
    }
    if (!mounted) return;
    setState(() => _busy = false);
    await _load();
  }

  Future<void> _newInvoice() async {
    final saved = await showNewInvoiceDialog(context,
        summary: _summary!,
        plans: _plans,
        replacesOpen: _invoices.any((i) => i.isOpen),
        send: (planId, billing) =>
            ApiClient().createInvoice(_token, planId: planId, billing: billing));
    if (saved) await _load();
  }

  Future<void> _renew() async {
    final s = _summary!;
    final next = s.next;
    if (next == null) return;
    final billing = s.renewalBilling ?? s.current?.billing ?? 'MONTHLY';
    final annual = billing == 'ANNUAL';
    final amount = annual ? next.annualPrice : next.monthlyPrice;
    final saved = await showFormDialog(
      context,
      FormDialog(
        title: context.l.subRenewNow,
        action: context.l.invCreate,
        fields: (c, refresh) => [
          Text(c.l.subRenewNowHelp),
          Text('${next.planName} · ${annual ? c.l.subAnnual : c.l.subMonthly}',
              style: const TextStyle(fontWeight: FontWeight.w600)),
          Text('${c.l.invAmount}: ${amount == null ? '—' : priceText(c, amount, next.currency)}',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          if (_invoices.any((i) => i.isOpen))
            Text(c.l.invReplaces,
                style: TextStyle(fontSize: 12, color: Theme.of(c).colorScheme.outline)),
        ],
        submit: (c) async {
          await ApiClient().createInvoice(_token, planId: next.planId, billing: billing);
          return true;
        },
      ),
    );
    if (saved) await _load();
  }

  Future<void> _shortRenewal() async {
    setState(() => _busy = true);
    List<TopUpPrice> prices;
    try {
      prices = await ApiClient().getTopUpPrices(_token);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        await showErrorDialog(context, '$e');
      }
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    final saved = await showTopUpDialog(context,
        prices: prices,
        replacesOpen: _invoices.any((i) => i.isOpen),
        send: (unit, count) => ApiClient().createTopUp(_token, unit: unit, count: count));
    if (saved) await _load();
  }

  Future<void> _payOnline(SubscriptionInvoice invoice) async {
    final key = await choosePayProvider(context, [for (final m in _methods) if (m.isGateway) m]);
    if (key == null || !mounted) return;
    var saveCard = false;
    if (key == 'stripe' && _card['saved'] != true) {
      final answer = await askKeepCard(context);
      if (answer == null || !mounted) return;
      saveCard = answer;
    }
    setState(() => _busy = true);
    try {
      openInThisTab(await ApiClient().payInvoice(_token, invoice.id,
          methodKey: key, returnUrl: appReturnUrl(), saveCard: saveCard));
    } catch (e) {
      if (mounted) await showErrorDialog(context, '$e');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _check(SubscriptionInvoice invoice) => _act(() async {
        final now = await ApiClient().checkInvoice(_token, invoice.id);
        if (mounted) _tellOutcome(now);
      });

  Future<void> _claim(SubscriptionInvoice invoice) async {
    final saved = await showClaimDialog(context,
        invoice: invoice,
        methods: [for (final m in _methods) if (!m.isGateway) m],
        send: (body) => ApiClient().claimInvoice(_token, invoice.id, body));
    if (saved) await _load();
  }

  Future<void> _cancel(SubscriptionInvoice invoice) async {
    final yes = await confirmDialog(context,
        title: context.l.invCancel,
        message: context.l.invCancelConfirm(isolateLtr(invoice.number)),
        action: context.l.invCancel);
    if (yes) await _act(() => ApiClient().cancelOwnInvoice(_token, invoice.id));
  }

  Future<void> _removeCard() async {
    final yes = await confirmDialog(context,
        title: context.l.cardRemove,
        message: context.l.cardRemoveConfirm,
        action: context.l.cardRemove);
    if (yes) await _act(() => ApiClient().removeOwnCard(_token));
  }

  List<Widget> _cardSection() {
    if (_card['saved'] != true) return const [];
    final l = context.l;
    final month = '${_card['expMonth']}'.padLeft(2, '0');
    final brand = '${_card['brand'] ?? ''}';
    return [
      const SizedBox(height: 12),
      SizedBox(
        width: double.infinity,
        child: FramedCard(
          child: Row(children: [
            const Icon(Icons.credit_card_outlined),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                  l.cardSaved(brand.isEmpty ? '' : '${brand[0].toUpperCase()}${brand.substring(1)}',
                      isolateLtr('${_card['last4']}'), isolateLtr('$month/${_card['expYear']}')),
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            TextButton(onPressed: _busy ? null : _removeCard, child: Text(l.cardRemove)),
          ]),
        ),
      ),
    ];
  }

  List<Widget> _invoiceSection() {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final waiting = _invoices.any((i) => i.isAwaiting);
    final online = _methods.any((m) => m.isGateway);
    final byHand = _methods.any((m) => !m.isGateway);
    return [
      _title(l.invTitle),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: FilledButton.icon(
          icon: const Icon(Icons.add, size: 18),
          label: Text(l.invNew),
          onPressed: _busy || waiting ? null : _newInvoice,
        ),
      ),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (_summary?.next != null)
          FilledButton.icon(
            icon: const Icon(Icons.autorenew, size: 18),
            label: Text(l.subRenewNow),
            onPressed: _busy || waiting ? null : _renew,
          ),
        OutlinedButton.icon(
          icon: const Icon(Icons.more_time_outlined, size: 18),
          label: Text(l.crtShortRenewal),
          onPressed: _busy || waiting ? null : _shortRenewal,
        ),
      ]),
      if (waiting)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(l.subRefusedAwaiting,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
        ),
      ..._cardSection(),
      const SizedBox(height: 12),
      if (_invoices.isEmpty) Text(l.invNone, style: TextStyle(color: scheme.outline)),
      for (final i in _invoices)
        InvoiceCard(
          i,
          methodName: _methods
              .where((m) => m.key == i.methodKey)
              .firstOrNull
              ?.name(languageOf(context)),
          actions: [
            if (i.isOpen && online)
              FilledButton(
                  onPressed: _busy ? null : () => _payOnline(i), child: Text(l.invPayOnline)),
            if (i.isOpen && byHand)
              OutlinedButton(
                  onPressed: _busy ? null : () => _claim(i), child: Text(l.invClaim)),
            if (i.isOpen && online)
              TextButton(onPressed: _busy ? null : () => _check(i), child: Text(l.invCheck)),
            if (i.isOpen)
              TextButton(onPressed: _busy ? null : () => _cancel(i), child: Text(l.invCancel)),
            if (i.claim?.hasReceipt == true)
              TextButton.icon(
                icon: const Icon(Icons.receipt_long_outlined, size: 16),
                label: Text(l.invReceipt),
                onPressed: () => showReceipt(
                    context, i.number, () => ApiClient().getOwnReceipt(_token, i.id)),
              ),
          ],
        ),
      if (_invoices.any((i) => i.isOpen) && _methods.isEmpty)
        Text(l.invNoMethods, style: TextStyle(fontSize: 12, color: scheme.error)),
    ];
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
          const AdminSidebar(currentRoute: Routes.mySubscription),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 24, pagePad(context), 8),
                  child: adaptiveRow(context, children: [
                    Text(l.navMySubscription,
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
                              child: Column(mainAxisSize: MainAxisSize.min, children: [
                                OutlinedButton(onPressed: _load, child: Text(l.retry)),
                              ]),
                            )
                          : _summary == null
                              ? Center(child: Text(l.subNothingHere))
                              : _body(_summary!),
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

  Widget _planCard(SubscriptionPlan p, SubscriptionSummary s) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    // What the company may use now; null means everything.
    final mine = context.watch<AuthState>().subscriptionNotice?.features;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SizedBox(
        width: double.infinity,
        child: FramedCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 28, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text(p.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              if (p.id == s.current?.planId) Chip(label: Text(l.subYourPlan)),
              Fact(l.subMonthlyPrice, priceText(context, p.monthlyPrice, p.currency)),
              Fact(l.subAnnualPrice, priceText(context, p.annualPrice, p.currency)),
              Fact(l.subBranchLimit, limitText(context, p.branchLimit)),
              Fact(l.subTillLimit, limitText(context, p.tillLimit)),
            ]),
            const SizedBox(height: 8),
            Wrap(spacing: 14, runSpacing: 6, children: [
              for (final f in p.features)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  if (mine != null && !mine.contains(f))
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 4),
                      child: Tooltip(
                        message: l.subUpgradeHint,
                        child: Icon(Icons.lock_outline, size: 14, color: scheme.outline),
                      ),
                    ),
                  Text(featureText(context, f), style: const TextStyle(fontSize: 12)),
                ]),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _body(SubscriptionSummary s) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final current = s.current;
    final next = s.next;
    final small = TextStyle(fontSize: 12, color: scheme.onSurfaceVariant);
    return ListView(
      padding: EdgeInsets.fromLTRB(pagePad(context), 4, pagePad(context), 32),
      children: [
        SizedBox(
          width: double.infinity,
          child: FramedCard(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 10, runSpacing: 8, children: [
                StateChip(s.state),
                if (s.cancelled) Chip(label: Text(l.subCancelledChip)),
              ]),
              const SizedBox(height: 12),
              Wrap(spacing: 32, runSpacing: 14, children: [
                Fact(l.navBranches, usageText(context, s.branches, current?.branchLimit)),
                Fact(l.subDevices, usageText(context, s.tills, current?.tillLimit)),
                if (current != null) ...[
                  Fact(l.subPlan, current.planName),
                  Fact(l.subBilling, billingText(context, current.billing)),
                  Fact(
                      l.subPrice,
                      current.price == null
                          ? '—'
                          : priceText(context, current.price, current.currency)),
                  Fact(l.subEnds, dayText(context, s.endsOn)),
                  if (s.state == 'GRACE' || s.state == 'RESTRICTED')
                  Fact(l.subGraceEnds, dayText(context, s.graceEndsOn)),
                  if (s.daysLeft != null) Fact(l.subDaysLeft, fmtCount(s.daysLeft)),
                ],
                if (s.renewalMode != null)
                  Fact(l.subRenewal, renewalText(context, s.renewalMode, s.renewalBilling)),
              ]),
              if (next != null) ...[
                const SizedBox(height: 18),
                Text(l.subNextTerms, style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Wrap(spacing: 32, runSpacing: 14, children: [
                  Fact(l.subPlan, next.planName),
                  Fact(l.subMonthlyPrice,
                      priceText(context, next.monthlyPrice, next.currency)),
                  Fact(l.subAnnualPrice, priceText(context, next.annualPrice, next.currency)),
                  Fact(l.subBranchLimit, limitText(context, next.branchLimit)),
                  Fact(l.subTillLimit, limitText(context, next.tillLimit)),
                ]),
              ],
            ]),
          ),
        ),
        const SizedBox(height: 10),
        Text(l.subContactAdmin, style: small),
        if (s.charge != null) ...[const SizedBox(height: 12), ChargeCard(s.charge!)],
        ..._invoiceSection(),
        const OwnCourtesySection(),
        if (_plans.isNotEmpty) ...[
          _title(l.subAvailablePlans),
          for (final p in _plans) _planCard(p, s),
        ],
        _title(l.subPayments),
        if (_payments.isEmpty)
          Text(l.subNoPayments, style: TextStyle(color: scheme.outline)),
        for (final p in _payments)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: SizedBox(
              width: double.infinity,
              child: FramedCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    '${priceText(context, p['amount'], '${p['currency']}')}  ·  '
                    '${paymentMethodText(context, '${p['method']}')}  ·  '
                    '${dayText(context, p['paidOn'])}',
                    style: TextStyle(
                        fontWeight: FontWeight.w600,
                        decoration:
                            p['reversedAt'] == null ? null : TextDecoration.lineThrough),
                  ),
                  if ('${p['reference'] ?? ''}'.isNotEmpty)
                    Text('${l.subReference}: ${p['reference']}', style: small),
                  if (p['reversedAt'] != null)
                    Text('${l.subReversed}: ${p['reversalReason'] ?? ''}',
                        style: TextStyle(fontSize: 12, color: scheme.error)),
                ]),
              ),
            ),
          ),
      ],
    );
  }
}
