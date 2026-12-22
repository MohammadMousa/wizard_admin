import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../models/courtesy.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/browser_return.dart';
import '../utils/locale_format.dart';
import '../utils/number_format.dart';
import '../utils/subscription_text.dart';
import 'error_dialog.dart';
import 'framed_card.dart';
import 'subscription_dialogs.dart';
import 'subscription_widgets.dart';

/// One request for courtesy days, or one direct grant, with room for actions.
class CourtesyCard extends StatelessWidget {
  final CourtesyRequest request;
  final bool showCompany;
  final List<Widget> actions;
  const CourtesyCard(this.request, {super.key, this.showCompany = false, this.actions = const []});

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final r = request;
    final small = TextStyle(fontSize: 12, color: scheme.onSurfaceVariant);
    final (fill, ink) = switch (r.status) {
      'APPROVED' => (Colors.green.shade100, Colors.green.shade900),
      'REJECTED' => (Colors.red.shade100, Colors.red.shade900),
      'PENDING' => (Colors.orange.shade100, Colors.brown.shade900),
      _ => (scheme.surfaceContainerHighest, scheme.onSurfaceVariant),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SizedBox(
        width: double.infinity,
        child: FramedCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (showCompany)
                Text(r.companyName, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              Text(periodText(context, unit: r.unit, count: r.count, days: r.days),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(6)),
                child: Text(courtesyStatusText(context, r.status),
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ink)),
              ),
              if (r.isGrant) Text(l.crtSourceGrant, style: small),
              if (r.reversed)
                Text(l.crtReversed, style: TextStyle(fontSize: 12, color: scheme.error)),
            ]),
            const SizedBox(height: 8),
            Text(r.reason),
            const SizedBox(height: 8),
            Wrap(spacing: 28, runSpacing: 8, children: [
              if ((r.requestedBy ?? '').isNotEmpty) Fact(l.crtRequestedBy, r.requestedBy!),
              Fact(l.invCreated, momentText(context, r.requestedAt)),
              if (r.decidedBy != null) Fact(l.crtDecidedBy, r.decidedBy!),
              if (r.decidedAt != null) Fact(l.crtDecision, momentText(context, r.decidedAt)),
              if (r.startsOn != null)
                Fact(l.crtTimeAdded,
                    '${l.subFrom} ${isolate(dayText(context, r.startsOn))} ${l.subTo} ${isolate(dayText(context, r.endsOn))}'),
            ]),
            if ((r.decisionNote ?? '').isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('${l.subNote}: ${r.decisionNote}', style: small),
            ],
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: actions),
            ],
          ]),
        ),
      ),
    );
  }
}

// ── Dialogs ────────────────────────────────────────────────────────────────

String _priceLine(BuildContext c, TopUpPrice p) =>
    '${periodText(c, unit: p.unit, count: p.count)} — ${priceText(c, p.amount, p.currency)}';

/// The owner picks one of the short renewals on offer. Nothing is sent when the
/// plan's price is agreed (no amount): the dialog says so instead.
Future<bool> showTopUpDialog(BuildContext context,
    {required List<TopUpPrice> prices,
    required bool replacesOpen,
    required Future<void> Function(String unit, int count) send}) {
  final priced = [for (final p in prices) if (p.amount != null) p];
  var chosen = priced.isEmpty ? null : priced.first;
  return showFormDialog(
    context,
    FormDialog(
      title: context.l.crtShortRenewal,
      action: context.l.invCreate,
      fields: (c, refresh) => priced.isEmpty
          ? [Text(c.l.crtPriceAgreed)]
          : [
              Text(c.l.crtShortRenewalHelp),
              DropdownButtonFormField<TopUpPrice>(
                initialValue: chosen,
                isExpanded: true,
                decoration: InputDecoration(labelText: c.l.crtChoosePeriod),
                items: [
                  for (final p in priced)
                    DropdownMenuItem(value: p, child: Text(_priceLine(c, p))),
                ],
                onChanged: (v) => refresh(() => chosen = v ?? chosen),
              ),
              if (replacesOpen)
                Text(c.l.invReplaces,
                    style: TextStyle(fontSize: 12, color: Theme.of(c).colorScheme.outline)),
            ],
      submit: (c) async {
        final p = chosen;
        if (p == null) return false;
        await send(p.unit, p.count);
        return true;
      },
    ),
  );
}

/// Days, or 1 to 3 weeks or months, with the reason that is kept for the report.
Future<bool> _showCourtesyForm(BuildContext context,
    {required String title,
    required String action,
    required String help,
    required Future<void> Function(Map<String, dynamic> body) send}) {
  var unit = 'DAYS';
  final count = TextEditingController(text: '3');
  final reason = TextEditingController();
  return showFormDialog(
    context,
    FormDialog(
      title: title,
      action: action,
      fields: (c, refresh) => [
        Text(help),
        DropdownButtonFormField<String>(
          initialValue: unit,
          isExpanded: true,
          decoration: InputDecoration(labelText: c.l.crtLength),
          items: [
            DropdownMenuItem(value: 'DAYS', child: Text(c.l.subDays)),
            DropdownMenuItem(value: 'WEEKS', child: Text(c.l.subWeeks)),
            DropdownMenuItem(value: 'MONTHS', child: Text(c.l.subMonths)),
          ],
          onChanged: (v) => refresh(() => unit = v ?? unit),
        ),
        TextField(
          controller: count,
          keyboardType: TextInputType.number,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(labelText: c.l.crtCount),
        ),
        TextField(
          controller: reason,
          minLines: 2,
          maxLines: 4,
          decoration: InputDecoration(labelText: c.l.subReason, helperText: c.l.crtReasonHelp),
        ),
      ],
      submit: (c) async {
        final n = int.tryParse(count.text.trim());
        final bad = n == null || n < 1 || (unit != 'DAYS' && n > 3);
        if (bad) {
          await showErrorDialog(c, c.l.crtErrCount);
          return false;
        }
        if (reason.text.trim().isEmpty) {
          await showErrorDialog(c, c.l.subErrReason);
          return false;
        }
        await send({
          if (unit == 'DAYS') 'days': n else ...{'unit': unit, 'count': n},
          'reason': reason.text.trim(),
        });
        return true;
      },
    ),
  );
}

Future<bool> showCourtesyRequestDialog(BuildContext context,
        {required Future<void> Function(Map<String, dynamic> body) send}) =>
    _showCourtesyForm(context,
        title: context.l.crtRequestTitle,
        action: context.l.crtRequestButton,
        help: context.l.crtRequestHelp,
        send: send);

/// The super admin grants courtesy days to a company at once.
Future<bool> showCourtesyGrantDialog(BuildContext context,
        {required Future<void> Function(Map<String, dynamic> body) send}) =>
    _showCourtesyForm(context,
        title: context.l.crtGrantAction,
        action: context.l.crtGrantAction,
        help: context.l.crtGrantHelp,
        send: send);

Future<bool> _showDecisionDialog(BuildContext context,
    {required String title,
    required String label,
    required bool required,
    required Future<void> Function(String text) send}) {
  final text = TextEditingController();
  return showFormDialog(
    context,
    FormDialog(
      title: title,
      action: title,
      fields: (c, refresh) => [
        TextField(
            controller: text,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(labelText: label)),
      ],
      submit: (c) async {
        if (required && text.text.trim().isEmpty) {
          await showErrorDialog(c, c.l.subErrReason);
          return false;
        }
        await send(text.text.trim());
        return true;
      },
    ),
  );
}

// ── The owner's own requests ────────────────────────────────────────────────

/// On the Subscription page: ask for courtesy days and see the answers.
class OwnCourtesySection extends StatefulWidget {
  const OwnCourtesySection({super.key});

  @override
  State<OwnCourtesySection> createState() => _OwnCourtesySectionState();
}

class _OwnCourtesySectionState extends State<OwnCourtesySection> {
  List<CourtesyRequest> _requests = const [];
  bool _loaded = false;
  bool _busy = false;

  String get _token => context.read<AuthState>().token ?? '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final list = await ApiClient().getOwnCourtesy(_token);
      if (mounted) setState(() { _requests = list; _loaded = true; });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loaded = true);
      showErrorDialogLater(context, '$e');
    }
  }

  Future<void> _ask() async {
    final sent = await showCourtesyRequestDialog(context,
        send: (body) => ApiClient().requestCourtesy(_token, body));
    if (!sent || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.l.crtSent)));
    await _load();
  }

  Future<void> _withdraw(CourtesyRequest r) async {
    final yes = await confirmDialog(context,
        title: context.l.crtWithdraw,
        message: context.l.crtWithdrawConfirm,
        action: context.l.crtWithdraw);
    if (!yes || !mounted) return;
    setState(() => _busy = true);
    try {
      await ApiClient().cancelCourtesy(_token, r.id);
    } catch (e) {
      if (mounted) await showErrorDialog(context, '$e');
    }
    if (!mounted) return;
    setState(() => _busy = false);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final waiting = _requests.any((r) => r.isPending);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 10),
        child: Text(l.crtRequestTitle,
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.w700)),
      ),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton.icon(
          icon: const Icon(Icons.volunteer_activism_outlined, size: 18),
          label: Text(l.crtRequestButton),
          onPressed: _busy || waiting ? null : _ask,
        ),
      ),
      if (waiting)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(l.subRefusedPending,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
        ),
      const SizedBox(height: 12),
      if (_loaded && _requests.isEmpty) Text(l.crtNone, style: TextStyle(color: scheme.outline)),
      for (final r in _requests)
        CourtesyCard(r, actions: [
          if (r.isPending)
            TextButton(onPressed: _busy ? null : () => _withdraw(r), child: Text(l.crtWithdraw)),
        ]),
    ]);
  }
}

// ── The portal's queue and report ───────────────────────────────────────────

/// Super admin: requests waiting for a decision, and the report of everything.
class CourtesyTab extends StatefulWidget {
  final EdgeInsetsGeometry padding;
  /// Called after a decision, so the page's own numbers can be reloaded.
  final VoidCallback? onDecided;
  const CourtesyTab({super.key, required this.padding, this.onDecided});

  @override
  State<CourtesyTab> createState() => _CourtesyTabState();
}

class _CourtesyTabState extends State<CourtesyTab> {
  List<CourtesyRequest> _all = const [];
  bool _loading = true;
  bool _exporting = false;
  /// Null = any state.
  String? _status;
  int? _company;

  String get _token => context.read<AuthState>().token ?? '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Map<String, String> get _filters => {
        if (_status != null) 'status': _status!,
        if (_company != null) 'organizationId': '$_company',
      };

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final list = await ApiClient().getCourtesyReport(_token, const {});
      if (mounted) setState(() { _all = list; _loading = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showErrorDialogLater(context, '$e');
    }
  }

  Future<void> _decide(CourtesyRequest r, {required bool approve}) async {
    final l = context.l;
    final done = await _showDecisionDialog(context,
        title: approve ? l.crtApprove : l.crtReject,
        label: approve ? l.crtApproveNote : l.crtRejectReason,
        required: !approve,
        send: (text) => ApiClient().decideCourtesy(_token, r.id, approve ? 'approve' : 'reject',
            approve ? {if (text.isNotEmpty) 'note': text} : {'reason': text}));
    if (!done || !mounted) return;
    widget.onDecided?.call();
    await _load();
  }

  Future<void> _export() async {
    setState(() => _exporting = true);
    try {
      final file = await ApiClient().exportCourtesyReport(_token, _filters, languageOf(context));
      saveFile(file.bytes, file.contentType, 'courtesy-days.xlsx');
    } catch (e) {
      if (mounted) await showErrorDialog(context, '$e');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final waiting = [for (final r in _all) if (r.isPending) r];
    final companies = <int, String>{for (final r in _all) r.organizationId: r.companyName};
    final shown = [
      for (final r in _all)
        if ((_status == null || r.status == _status) &&
            (_company == null || r.organizationId == _company))
          r,
    ];
    Widget title(String text) => Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 10),
          child: Text(text,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700)),
        );
    return ListView(padding: widget.padding, children: [
      title('${l.crtQueue} (${fmtCount(waiting.length)})'),
      if (waiting.isEmpty) Text(l.crtQueueNone, style: TextStyle(color: scheme.outline)),
      for (final r in waiting)
        CourtesyCard(r, showCompany: true, actions: [
          FilledButton(onPressed: () => _decide(r, approve: true), child: Text(l.crtApprove)),
          OutlinedButton(onPressed: () => _decide(r, approve: false), child: Text(l.crtReject)),
        ]),
      const SizedBox(height: 16),
      title(l.crtReport),
      Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SizedBox(
          width: 200,
          child: DropdownButtonFormField<String?>(
            initialValue: _status,
            isExpanded: true,
            decoration: const InputDecoration(isDense: true),
            items: [
              DropdownMenuItem(value: null, child: Text(l.crtAllStatuses)),
              for (final s in const ['PENDING', 'APPROVED', 'REJECTED', 'CANCELLED'])
                DropdownMenuItem(value: s, child: Text(courtesyStatusText(context, s))),
            ],
            onChanged: (v) => setState(() => _status = v),
          ),
        ),
        SizedBox(
          width: 240,
          child: DropdownButtonFormField<int?>(
            initialValue: _company,
            isExpanded: true,
            decoration: const InputDecoration(isDense: true),
            items: [
              DropdownMenuItem(value: null, child: Text(l.crtAllCompanies)),
              for (final e in companies.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (v) => setState(() => _company = v),
          ),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.download_outlined, size: 18),
          label: Text(l.crtExport),
          onPressed: _exporting || shown.isEmpty ? null : _export,
        ),
      ]),
      const SizedBox(height: 12),
      if (shown.isEmpty) Text(l.crtNone, style: TextStyle(color: scheme.outline)),
      for (final r in shown) CourtesyCard(r, showCompany: true),
    ]);
  }
}
