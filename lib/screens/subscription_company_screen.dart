import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../models/subscription.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/locale_format.dart';
import '../utils/number_format.dart';
import '../utils/subscription_text.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/courtesy_widgets.dart';
import '../widgets/error_dialog.dart';
import '../widgets/framed_card.dart';
import '../widgets/message_dialog.dart';
import '../widgets/subscription_dialogs.dart';
import '../widgets/subscription_widgets.dart';

/// Super admin: one company's subscription and everything that can be done to
/// it. Payments are made outside Wizard; they are only recorded here.
class SubscriptionCompanyScreen extends StatefulWidget {
  /// The row picked in the list. The server's details leave out the name.
  final SubscriptionSummary company;
  const SubscriptionCompanyScreen({super.key, required this.company});

  @override
  State<SubscriptionCompanyScreen> createState() => _SubscriptionCompanyScreenState();
}

class _SubscriptionCompanyScreenState extends State<SubscriptionCompanyScreen> {
  bool _loading = true;
  String? _error;
  SubscriptionDetail? _detail;
  List<SubscriptionPlan> _plans = const [];

  String get _token => context.read<AuthState>().token ?? '';
  int get _org => widget.company.organizationId;
  String get _name => widget.company.companyName;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load({bool quiet = false}) async {
    // Signing out closes pages, which must not then report a missing session.
    if (!mounted || context.read<AuthState>().token == null) return;
    if (!quiet) setState(() { _loading = true; _error = null; });
    try {
      final plans = await ApiClient().getSubscriptionPlans(_token);
      final detail = await ApiClient().getCompanySubscriptionDetail(_token, _org);
      if (!mounted) return;
      setState(() {
        _plans = plans;
        _detail = detail;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted || context.read<AuthState>().token == null) return;
      setState(() { _error = '$e'; _loading = false; });
      showErrorDialogLater(context, '$e');
    }
  }

  Future<void> _after(Future<bool> done) async {
    if (await done) await _load(quiet: true);
  }

  Future<void> _post(String path, [Map<String, dynamic>? body]) =>
      ApiClient().postSubscriptionAction(_token, _org, path, body);

  Future<void> _simple(String title, String message, String action, String path) async {
    if (!await confirmDialog(context, title: title, message: message, action: action)) return;
    try {
      await _post(path);
      await _load(quiet: true);
    } catch (e) {
      if (mounted) await showErrorDialog(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = context.l;
    final detail = _detail;
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSidebar(currentRoute: Routes.subscriptionCompany),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 20, pagePad(context), 8),
                  child: Row(children: [
                    BackButton(onPressed: () => Navigator.of(context).maybePop()),
                    Expanded(
                      child: Text(_name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                    ),
                    if (detail != null && !detail.summary.exempt)
                      IconButton(
                        icon: const Icon(Icons.send_outlined),
                        tooltip: l.msgSend,
                        onPressed: () =>
                            showMessageDialog(context, token: _token, to: widget.company),
                      ),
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
                      : detail == null || _error != null
                          ? Center(
                              child: Column(mainAxisSize: MainAxisSize.min, children: [
                                OutlinedButton(onPressed: _load, child: Text(l.retry)),
                              ]),
                            )
                          : _body(detail),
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

  Widget _body(SubscriptionDetail d) {
    final l = context.l;
    final s = d.summary;
    return ListView(
      padding: EdgeInsets.fromLTRB(pagePad(context), 4, pagePad(context), 32),
      children: [
        if (!d.enforced) ...[const NotEnforcedNotice(), const SizedBox(height: 12)],
        _summaryCard(d),
        const SizedBox(height: 12),
        if (s.charge != null) ...[ChargeCard(s.charge!), const SizedBox(height: 12)],
        if (s.exempt) Text(l.subExemptHelp) else _actions(d),
        if (!s.exempt) ...[
          _title(l.subPeriods),
          _periods(d),
          _title(l.subPayments),
          _payments(d),
          _title(l.subHistory),
          HistoryList(d.history, plans: {for (final p in _plans) p.id: p.name}),
        ],
      ],
    );
  }

  Widget _summaryCard(SubscriptionDetail d) {
    final l = context.l;
    final s = d.summary;
    final current = s.current;
    final next = s.next;
    return SizedBox(
      width: double.infinity,
      child: FramedCard(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 10, runSpacing: 8, children: [
            if (s.exempt) Chip(label: Text(l.subExempt)) else StateChip(s.state),
            if (s.cancelled) Chip(label: Text(l.subCancelledChip)),
          ]),
          if (d.suspendedReason != null) ...[
            const SizedBox(height: 8),
            Text('${l.subSuspendedBecause} ${d.suspendedReason}'),
          ],
          const SizedBox(height: 12),
          Wrap(spacing: 32, runSpacing: 14, children: [
            Fact(l.navBranches, usageText(context, s.branches, current?.branchLimit)),
            Fact(l.subDevices, usageText(context, s.tills, current?.tillLimit)),
            if (current != null) ...[
              Fact(l.subPlan, current.planName),
              Fact(l.subBilling, billingText(context, current.billing)),
              // Trials and free extensions have no price.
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
              Fact(l.subMonthlyPrice, priceText(context, next.monthlyPrice, next.currency)),
              Fact(l.subAnnualPrice, priceText(context, next.annualPrice, next.currency)),
              Fact(l.subBranchLimit, limitText(context, next.branchLimit)),
              Fact(l.subTillLimit, limitText(context, next.tillLimit)),
            ]),
          ],
        ]),
      ),
    );
  }

  Widget _actions(SubscriptionDetail d) {
    final l = context.l;
    final has = d.summary.hasSubscription;
    final name = isolate(_name);
    return Wrap(spacing: 10, runSpacing: 10, children: [
      if (!has)
        FilledButton(
          onPressed: () => _after(showTrialDialog(context,
              plans: _plans, send: (body) => _post('trial', body))),
          child: Text(l.subStartTrial),
        ),
      FilledButton(
        onPressed: () => _after(showPaymentDialog(context,
            detail: d,
            companyName: _name,
            plans: _plans,
            send: (body) => ApiClient().recordSubscriptionPayment(_token, _org, body))),
        child: Text(l.subRecordPayment),
      ),
      if (has) ...[
        OutlinedButton(
          onPressed: () => _after(showTermsDialog(context,
              detail: d,
              plans: _plans,
              send: (body) => ApiClient().changeSubscription(_token, _org, body))),
          child: Text(l.subChangeTerms),
        ),
        if (d.periods.isNotEmpty)
          OutlinedButton(
            onPressed: () => _after(showCourtesyGrantDialog(context,
                send: (body) => _post('courtesy', body))),
            child: Text(l.crtGrantAction),
          ),
        if (d.suspended)
          OutlinedButton(
            onPressed: () => _simple(
                l.subResume, l.subResumeConfirm(name), l.subResume, 'resume'),
            child: Text(l.subResume),
          )
        else
          OutlinedButton(
            onPressed: () => _after(showReasonDialog(context,
                title: l.subSuspend,
                message: l.subSuspendConfirm(name),
                action: l.subSuspend,
                send: (reason) => _post('suspend', {'reason': reason}))),
            child: Text(l.subSuspend),
          ),
        if (d.summary.cancelled)
          OutlinedButton(
            onPressed: () => _simple(l.subUndoCancel, l.subUndoCancelConfirm(name),
                l.confirm, 'cancel?cancelled=false'),
            child: Text(l.subUndoCancel),
          )
        else
          OutlinedButton(
            onPressed: () => _simple(l.subCancelAction, l.subCancelConfirm(name),
                l.confirm, 'cancel?cancelled=true'),
            child: Text(l.subCancelAction),
          ),
      ],
    ]);
  }

  /// Only the last period can be reversed, and never a trial.
  Widget _periods(SubscriptionDetail d) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    if (d.periods.isEmpty) {
      return Text(l.subNoPeriods, style: TextStyle(color: scheme.outline));
    }
    final newestFirst = d.periods.reversed.toList();
    return Column(children: [
      for (var i = 0; i < newestFirst.length; i++)
        _periodCard(newestFirst[i], last: i == 0),
    ]);
  }

  Widget _periodCard(Map<String, dynamic> p, {required bool last}) {
    final l = context.l;
    final source = '${p['source']}';
    final kind = switch (source) {
      'TRIAL' => l.subStateTrial,
      'PAYMENT' => l.subPeriodPaid,
      'EXTENSION' => l.subPeriodExtension,
      _ => source,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: FramedCard(
        child: Row(children: [
          Expanded(
            child: Wrap(spacing: 28, runSpacing: 8, children: [
              Fact(l.subPeriodType, kind),
              Fact(l.subFrom, dayText(context, p['startsOn'])),
              Fact(l.subTo, dayText(context, p['endsOn'])),
              Fact(l.subBranchLimit, limitText(context, (p['branchLimit'] as num?)?.toInt())),
              Fact(l.subTillLimit, limitText(context, (p['tillLimit'] as num?)?.toInt())),
            ]),
          ),
          if (last && source != 'TRIAL')
            TextButton(
              onPressed: () {
                final paymentId = (p['paymentId'] as num?)?.toInt();
                _after(showReasonDialog(context,
                    title: paymentId != null ? l.subReversePayment : l.subReverseExtension,
                    message: l.subReverseConfirm,
                    action: l.subReverse,
                    send: (reason) => _post(
                        paymentId != null
                            ? 'payments/$paymentId/reverse'
                            : 'periods/${(p['id'] as num).toInt()}/reverse',
                        {'reason': reason})));
              },
              child: Text(l.subReverse),
            ),
        ]),
      ),
    );
  }

  Widget _payments(SubscriptionDetail d) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    if (d.payments.isEmpty) {
      return Text(l.subNoPayments, style: TextStyle(color: scheme.outline));
    }
    final small = TextStyle(fontSize: 12, color: scheme.onSurfaceVariant);
    return Column(children: [
      for (final p in d.payments)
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
                Text('${l.subRecordedBy} ${p['recordedBy'] ?? '—'}  ·  '
                    '${momentText(context, p['recordedAt'])}', style: small),
                if ('${p['reference'] ?? ''}'.isNotEmpty)
                  Text('${l.subReference}: ${p['reference']}', style: small),
                if ('${p['note'] ?? ''}'.isNotEmpty) Text('${p['note']}', style: small),
                if (p['reversedAt'] != null)
                  Text('${l.subReversedBy} ${p['reversedBy'] ?? '—'}: '
                      '${p['reversalReason'] ?? ''}',
                      style: TextStyle(fontSize: 12, color: scheme.error)),
              ]),
            ),
          ),
        ),
    ]);
  }
}
