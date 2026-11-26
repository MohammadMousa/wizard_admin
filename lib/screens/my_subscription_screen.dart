import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../models/subscription.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/number_format.dart';
import '../utils/subscription_text.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/framed_card.dart';
import '../widgets/subscription_widgets.dart';

/// A company's own subscription, to read only. Changes and payments are made
/// by the Wizard administrator.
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
      final data = await ApiClient().getOwnSubscription(token);
      if (!mounted) return;
      setState(() {
        final enforced = data['enforced'] == true;
        _summary = enforced ? SubscriptionSummary.fromJson(data) : null;
        _payments = ((data['payments'] as List?) ?? const []).cast<Map<String, dynamic>>();
        _loading = false;
      });
      // The warning above the page should say the same as the page.
      await auth.refreshSubscription();
    } catch (e) {
      if (mounted) setState(() { _error = '$e'; _loading = false; });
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
                                Text(_error!, style: TextStyle(color: scheme.error)),
                                const SizedBox(height: 12),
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
                  Fact(l.subGraceEnds, dayText(context, s.graceEndsOn)),
                  if (s.daysLeft != null) Fact(l.subDaysLeft, fmtCount(s.daysLeft)),
                ],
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
