import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../models/payment_method.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import 'error_dialog.dart';

/// Enters or replaces the company's account with one provider. The keys are
/// sent to the server and kept nowhere in the browser. True when saved.
Future<bool> showPaymentAccountDialog(
    BuildContext context, PaymentAccount account, String providerName) async {
  final saved = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _PaymentAccountDialog(account: account, providerName: providerName),
  );
  return saved == true;
}

class _PaymentAccountDialog extends StatefulWidget {
  final PaymentAccount account;
  final String providerName;
  const _PaymentAccountDialog({required this.account, required this.providerName});

  @override
  State<_PaymentAccountDialog> createState() => _PaymentAccountDialogState();
}

class _PaymentAccountDialogState extends State<_PaymentAccountDialog> {
  final _secretKey = TextEditingController();
  final _webhookSecret = TextEditingController();
  late final _baseUrl = TextEditingController(text: widget.account.baseUrl ?? '');
  bool _obscure = true;
  bool _saving = false;

  bool get _isMyFatoorah => widget.account.provider == 'myfatoorah';

  @override
  void dispose() {
    _secretKey.dispose();
    _webhookSecret.dispose();
    _baseUrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final l = context.l;
    final key = _secretKey.text.trim();
    final hook = _webhookSecret.text.trim();
    final url = _baseUrl.text.trim();
    final urlChanged = url.isNotEmpty && url != (widget.account.baseUrl ?? '');
    // Only an account the company saved itself has a key the server can keep.
    if (!widget.account.isCompanyOwn && key.isEmpty) {
      await showErrorDialog(context, l.payKeyRequired);
      return;
    }
    if (key.isEmpty && hook.isEmpty && !urlChanged) {
      await showErrorDialog(context, l.payNothingToSave);
      return;
    }
    if (widget.account.configured && (key.isNotEmpty || urlChanged)) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(ctx.l.payReplaceTitle),
          content: Text(ctx.l.payReplaceBody),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.l.cancel)),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ctx.l.confirm)),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    final token = context.read<AuthState>().token;
    if (token == null) return;
    setState(() => _saving = true);
    try {
      final checked = await ApiClient().savePaymentAccount(widget.account.provider, {
        if (key.isNotEmpty) 'secretKey': key,
        if (hook.isNotEmpty) 'webhookSecret': hook,
        if (_isMyFatoorah && urlChanged) 'baseUrl': url,
      }, token: token);
      if (!mounted) return;
      // A dialog, not a toast: an unchecked key may turn out to be wrong.
      if (!checked) {
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            icon: const Icon(Icons.warning_amber_rounded, size: 32),
            title: Text(ctx.l.payNotCheckedTitle),
            content: Text(ctx.l.payNotCheckedBody),
            actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.l.ok))],
          ),
        );
        if (!mounted) return;
      }
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      // 409 here means the server has no key to encrypt with.
      await showErrorDialog(context,
          e is ApiException && e.statusCode == 409 ? l.paySecretKeyMissing : '$e');
    }
  }

  Widget _field(TextEditingController controller, String label,
          {String? help, bool secret = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextField(
          controller: controller,
          enabled: !_saving,
          obscureText: secret && _obscure,
          autocorrect: false,
          enableSuggestions: false,
          // Keeps the browser from filling in the admin's own password.
          autofillHints: secret ? const [AutofillHints.newPassword] : null,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(
            labelText: label,
            helperText: help,
            helperMaxLines: 4,
            suffixIcon: secret
                ? IconButton(
                    icon: Icon(
                        _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  )
                : null,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final keeps = widget.account.isCompanyOwn ? l.payKeepBlank : null;
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text(widget.providerName),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const SizedBox(height: 4),
              _field(_secretKey, l.paySecretKey, help: keeps, secret: true),
              _field(_webhookSecret, l.payWebhookSecret, help: keeps, secret: true),
              if (_isMyFatoorah) _field(_baseUrl, l.payApiAddress, help: l.payAddressHelp),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: _saving ? null : () => Navigator.pop(context, false),
              child: Text(l.cancel)),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(l.save),
          ),
        ],
      ),
    );
  }
}
