import '../l10n/l10n_ext.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/payment_method.dart';
import '../models/store.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/locale_format.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/error_dialog.dart';
import '../widgets/payment_unavailable_note.dart';
import '../widgets/product_image.dart';
import '../utils/localized_name.dart';

class PaymentMethodsScreen extends StatefulWidget {
  /// The store whose own on/off setting is edited. Null = the server-wide
  /// switch (super admin), which applies to every company.
  final Store? store;
  const PaymentMethodsScreen({super.key, this.store});

  @override
  State<PaymentMethodsScreen> createState() => _PaymentMethodsScreenState();
}

class _PaymentMethodsScreenState extends State<PaymentMethodsScreen> {
  bool _loading = false;
  String? _error;
  List<AdminPaymentMethodView> _methods = [];

  bool get _isGlobal => widget.store == null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() { _loading = true; _error = null; });
    final token = context.read<AuthState>().token;
    try {
      final methods = _isGlobal
          ? await ApiClient().getGlobalPaymentMethods(token: token)
          : await ApiClient().getAdminPaymentMethods(storeId: widget.store!.id, token: token);
      if (mounted) setState(() { _methods = methods; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  Future<void> _edit(AdminPaymentMethodView m) async {
    final changed = await Navigator.of(context).pushNamed(Routes.paymentMethodEdit, arguments: m);
    if (changed == true) _load();
  }

  Future<void> _toggle(AdminPaymentMethodView method) async {
    final newActive = !method.effectiveActive;
    final token = context.read<AuthState>().token;
    if (_isGlobal) {
      final name = (method.displayName?[uiLanguage] as String?) ?? (method.displayName?['en'] as String?) ?? method.key;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(newActive ? 'Turn on payment method?' : 'Turn off payment method?'),
          content: Text(newActive ? context.l.methodTurnedOn('$name') : context.l.methodTurnedOff('$name')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(context.l.cancel)),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(context.l.confirm)),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: Center(child: Card(child: Padding(padding: EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text(context.l.saving),
            ])))),
      ),
    );
    try {
      if (_isGlobal) {
        await ApiClient().setPaymentMethodGlobalActive(method.id, active: newActive, token: token);
      } else {
        await ApiClient().setPaymentMethodStoreActive(method.id,
            active: newActive, storeId: widget.store!.id, token: token);
      }
      if (!mounted) return;
      Navigator.of(context).pop();
      await _load();
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      showErrorDialog(context, 'Failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // A branch's switches are reached from Branches; the shared list is the
          // super admin's own menu entry.
          AdminSidebar(currentRoute: _isGlobal ? Routes.paymentMethodsGlobal : Routes.stores),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header
                Container(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 20, pagePad(context), 16),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
                  ),
                  child: adaptiveRow(context,
                    children: [
                      Text(_isGlobal ? context.l.navPaymentDefaults : context.l.navPaymentMethods,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.refresh_outlined),
                        tooltip: context.l.refresh,
                        onPressed: _loading ? null : _load,
                      ),
                    ],
                  ),
                ),
                // Body
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _error != null
                          ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                              Text(_error!, style: TextStyle(color: scheme.error)),
                              const SizedBox(height: 12),
                              OutlinedButton(onPressed: _load, child: Text(context.l.retry)),
                            ]))
                          : _methods.isEmpty
                              ? Center(child: Text(context.l.noPaymentMethods,
                                  style: TextStyle(color: scheme.outline)))
                              : ListView.separated(
                                  padding: const EdgeInsets.symmetric(vertical: 8),
                                  itemCount: _methods.length,
                                  separatorBuilder: (_, __) => const Divider(height: 1, indent: 16),
                                  itemBuilder: (_, i) {
                                    final m = _methods[i];
                                    final name =
                                        nameFor(m.displayName, languageOf(context)) ?? m.key;
                                    return ListTile(
                                      leading: ClipRRect(
                                        borderRadius: BorderRadius.circular(8),
                                        child: SizedBox(
                                          width: 44,
                                          height: 44,
                                          child: m.iconResourceId != null
                                              ? ProductImage(
                                                  imageResourceId: m.iconResourceId,
                                                  fit: BoxFit.cover)
                                              : Container(
                                                  color: scheme.surfaceContainerHighest,
                                                  child: Icon(Icons.payments_outlined,
                                                      color: scheme.onSurfaceVariant)),
                                        ),
                                      ),
                                      title: Text(name,
                                          style: const TextStyle(fontWeight: FontWeight.w500)),
                                      subtitle: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(m.provider,
                                              style:
                                                  TextStyle(fontSize: 12, color: scheme.outline)),
                                          if (!m.available)
                                            PaymentUnavailableNote(m.unavailableReason),
                                        ],
                                      ),
                                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                                        if (_isGlobal)
                                          IconButton(
                                            icon: const Icon(Icons.edit_outlined),
                                            tooltip: context.l.edit,
                                            onPressed: () => _edit(m),
                                          ),
                                        Switch(
                                          value: m.effectiveActive,
                                          onChanged: (_) => _toggle(m),
                                        ),
                                      ]),
                                    );
                                  },
                                ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
