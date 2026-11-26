import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../models/payment_method.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/locale_format.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/company_payment_method_dialog.dart';
import '../widgets/error_dialog.dart';
import '../widgets/framed_card.dart';
import '../widgets/payment_account_dialog.dart';
import '../widgets/payment_unavailable_note.dart';
import '../widgets/product_image.dart';

const _providerNames = {'stripe': 'Stripe', 'myfatoorah': 'MyFatoorah'};

/// The current company's payment methods and online payment accounts. Nothing
/// here reaches another company.
class CompanyPaymentsScreen extends StatefulWidget {
  const CompanyPaymentsScreen({super.key});

  @override
  State<CompanyPaymentsScreen> createState() => _CompanyPaymentsScreenState();
}

class _CompanyPaymentsScreenState extends State<CompanyPaymentsScreen> {
  bool _loading = true;
  String? _error;
  List<PaymentAccount> _accounts = const [];
  List<AdminPaymentMethodView> _methods = const [];
  final _busy = <int>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  /// [quiet] keeps the page in place while it is read again after a change.
  Future<void> _load({bool quiet = false}) async {
    if (!mounted) return;
    final token = context.read<AuthState>().token;
    if (token == null) return;
    if (!quiet) setState(() { _loading = true; _error = null; });
    try {
      final (accounts, methods) = await (
        ApiClient().getPaymentAccounts(token),
        ApiClient().getCompanyPaymentMethods(token),
      ).wait;
      if (!mounted) return;
      setState(() {
        _accounts = accounts;
        _methods = methods;
        _loading = false;
        _error = null;
      });
    } on ParallelWaitError catch (e) {
      final (a, b) = e.errors as (AsyncError?, AsyncError?);
      if (mounted) setState(() { _error = '${(a ?? b)?.error}'; _loading = false; });
    }
  }

  Future<void> _toggle(AdminPaymentMethodView method) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    setState(() => _busy.add(method.id));
    try {
      await ApiClient().updateCompanyPaymentMethod(
          method.id, {'active': !method.effectiveActive}, token: token);
      await _load(quiet: true);
    } catch (e) {
      if (mounted) await showErrorDialog(context, '$e');
    } finally {
      if (mounted) setState(() => _busy.remove(method.id));
    }
  }

  Future<void> _edit(AdminPaymentMethodView method) async {
    if (await showCompanyPaymentMethodDialog(context, method)) await _load(quiet: true);
  }

  Future<void> _setUp(PaymentAccount account) async {
    final name = _providerNames[account.provider] ?? account.provider;
    // Saving an account can make a method usable, so both lists are re-read.
    if (await showPaymentAccountDialog(context, account, name)) await _load(quiet: true);
  }

  Future<void> _remove(PaymentAccount account) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.l.payRemoveTitle),
        content: Text('${_providerNames[account.provider] ?? account.provider}\n'
            '${ctx.l.payRemoveBody}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.l.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ctx.l.payRemove)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      await ApiClient().deletePaymentAccount(account.provider, token: token);
      await _load(quiet: true);
    } on PaymentsPendingException catch (e) {
      if (mounted) await _removeAnyway(account, token, e.pending);
    } catch (e) {
      if (mounted) await showErrorDialog(context, '$e');
    }
  }

  /// A second, separate yes: the waiting payments can never be checked after.
  Future<void> _removeAnyway(PaymentAccount account, String token, int pending) async {
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: Icon(Icons.warning_amber_rounded,
            size: 32, color: Theme.of(ctx).colorScheme.error),
        title: Text(ctx.l.payPendingTitle),
        content: Text(ctx.l.payPendingBody(pending)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.l.cancel)),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ctx.l.payRemoveAnyway),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ApiClient().deletePaymentAccount(account.provider, token: token, force: true);
      await _load(quiet: true);
    } catch (e) {
      if (mounted) await showErrorDialog(context, '$e');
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
          const AdminSidebar(currentRoute: Routes.companyPayments),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 24, pagePad(context), 8),
                  child: adaptiveRow(context, children: [
                    Text(l.navPaymentMethods,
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
                Expanded(child: _body(scheme)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(ColorScheme scheme) {
    final l = context.l;
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_error!, style: TextStyle(color: scheme.error)),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: _load, child: Text(l.retry)),
        ]),
      );
    }
    return ListView(
      padding: EdgeInsets.fromLTRB(pagePad(context), 8, pagePad(context), 32),
      children: [
        _sectionTitle(l.payAccountsSection, l.payAccountsHelp),
        LayoutBuilder(builder: (_, box) {
          final wide = box.maxWidth >= 760;
          final width = wide ? (box.maxWidth - 12) / 2 : box.maxWidth;
          return Wrap(spacing: 12, runSpacing: 12, children: [
            for (final a in _accounts) SizedBox(width: width, child: _accountCard(a, scheme)),
          ]);
        }),
        const SizedBox(height: 28),
        _sectionTitle(l.payMethodsSection, l.payMethodsHelp),
        if (_methods.isEmpty) Text(l.noPaymentMethods, style: TextStyle(color: scheme.outline)),
        for (final m in _methods)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: _methodCard(m, scheme)),
      ],
    );
  }

  Widget _sectionTitle(String title, String help) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700)),
          Text(help,
              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.outline)),
        ]),
      );

  Widget _accountCard(PaymentAccount a, ColorScheme scheme) {
    final l = context.l;
    final small = TextStyle(fontSize: 12, color: scheme.onSurfaceVariant);
    final status = !a.configured
        ? l.payNotSetUp
        : (a.isCompanyOwn ? l.paySavedByCompany : l.payFromServer);
    return FramedCard(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(_providerNames[a.provider] ?? a.provider,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          const SizedBox(width: 10),
          Icon(a.configured ? Icons.check_circle_outline : Icons.remove_circle_outline,
              size: 16, color: a.configured ? scheme.primary : scheme.outline),
          const SizedBox(width: 5),
          Flexible(child: Text(status, style: small)),
        ]),
        const SizedBox(height: 8),
        if (a.secretKeyLast4 != null)
          Text(l.payKeyEnds(isolateLtr(a.secretKeyLast4!)), style: small),
        if (a.configured)
          Text(a.hasWebhookSecret ? l.payWebhookSecretSaved : l.payWebhookSecretNone,
              style: small),
        if (a.baseUrl != null) Text('${l.payApiAddress}: ${isolateLtr(a.baseUrl!)}', style: small),
        if (a.webhookUrl.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(l.payWebhookUrl, style: small),
          Row(children: [
            Expanded(
              child: SelectableText(a.webhookUrl,
                  textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 12)),
            ),
            IconButton(
              icon: const Icon(Icons.copy_outlined, size: 17),
              tooltip: l.payCopy,
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: a.webhookUrl));
                if (!mounted) return;
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text(context.l.payCopied)));
              },
            ),
          ]),
        ],
        const SizedBox(height: 10),
        Wrap(spacing: 8, children: [
          FilledButton(
              onPressed: () => _setUp(a), child: Text(a.configured ? l.edit : l.paySetUp)),
          // Keys from the server settings are not the portal's to remove.
          if (a.isCompanyOwn)
            TextButton(onPressed: () => _remove(a), child: Text(l.payRemove)),
        ]),
      ]),
    );
  }

  Widget _methodCard(AdminPaymentMethodView m, ColorScheme scheme) {
    final name = nameFor(m.displayName, languageOf(context)) ?? m.key;
    return FramedCard(
      child: Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: 40,
            height: 40,
            child: m.iconResourceId != null
                ? ProductImage(imageResourceId: m.iconResourceId, fit: BoxFit.cover)
                : ColoredBox(
                    color: scheme.surfaceContainerHighest,
                    child: Icon(Icons.payments_outlined, color: scheme.onSurfaceVariant)),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(
              [m.provider, if (m.customised.isNotEmpty) context.l.payYourSettings].join('  ·  '),
              style: TextStyle(fontSize: 12, color: scheme.outline),
            ),
            if (!m.available) PaymentUnavailableNote(m.unavailableReason),
          ]),
        ),
        IconButton(
          icon: const Icon(Icons.edit_outlined),
          tooltip: context.l.edit,
          onPressed: () => _edit(m),
        ),
        Switch(
          value: m.effectiveActive,
          onChanged: _busy.contains(m.id) ? null : (_) => _toggle(m),
        ),
      ]),
    );
  }
}
