import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/locale_format.dart';
import 'error_dialog.dart';

/// Super admin: adds a company with its owner account and first branch, then
/// shows the company code its users will sign in with.
Future<void> showNewCompanyDialog(BuildContext context) async {
  final created = await showDialog<Map<String, dynamic>>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _NewCompanyDialog(),
  );
  if (created == null || !context.mounted) return;
  await context.read<AuthState>().refreshOrganizations();
  if (!context.mounted) return;
  // A dialog, not a toast: the code has to be noted down.
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(ctx.l.companyCreatedTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(ctx.l.companyCreatedBody(isolate('${created['companyName']}'))),
          const SizedBox(height: 12),
          SelectableText('${created['companyCode']}',
              textDirection: TextDirection.ltr,
              style: Theme.of(ctx).textTheme.titleLarge),
        ],
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.l.ok))],
    ),
  );
}

class _NewCompanyDialog extends StatefulWidget {
  const _NewCompanyDialog();

  @override
  State<_NewCompanyDialog> createState() => _NewCompanyDialogState();
}

class _NewCompanyDialogState extends State<_NewCompanyDialog> {
  final _name = TextEditingController();
  final _code = TextEditingController();
  final _currency = TextEditingController(text: 'SAR');
  final _vat = TextEditingController(text: '15');
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _passwordAgain = TextEditingController();
  final _branchEn = TextEditingController();
  final _branchAr = TextEditingController();
  bool _obscure = true;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [
      _name, _code, _currency, _vat, _username, _password, _passwordAgain, _branchEn, _branchAr,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _problem(double? vat) {
    final l = context.l;
    if (_name.text.trim().isEmpty) return l.errCompanyName;
    if (!RegExp(r'^[A-Za-z]{3}$').hasMatch(_currency.text.trim())) return l.errCompanyCurrency;
    if (vat == null || vat < 0 || vat > 100) return l.errCompanyVat;
    if (_username.text.trim().length < 3) return l.errCompanyOwnerUsername;
    if (_password.text.length < 8) return l.errCompanyPassword;
    if (_password.text != _passwordAgain.text) return l.errCompanyPasswordMatch;
    return null;
  }

  Future<void> _save() async {
    final vat = double.tryParse(_vat.text.trim());
    final problem = _problem(vat);
    if (problem != null) {
      await showErrorDialog(context, problem);
      return;
    }
    final token = context.read<AuthState>().token;
    if (token == null) return;
    final code = _code.text.trim().toLowerCase();
    final en = _branchEn.text.trim();
    final ar = _branchAr.text.trim();
    setState(() => _saving = true);
    try {
      final created = await ApiClient().createCompany({
        'companyName': _name.text.trim(),
        if (code.isNotEmpty) 'companyCode': code,
        'currency': _currency.text.trim().toUpperCase(),
        'vatRate': vat! / 100, // the server takes a fraction
        'owner': {'username': _username.text.trim(), 'password': _password.text},
        if (en.isNotEmpty || ar.isNotEmpty)
          'branch': {
            'name': en.isNotEmpty ? en : ar,
            'displayName': {if (en.isNotEmpty) 'en': en, if (ar.isNotEmpty) 'ar': ar},
          },
      }, token: token);
      if (mounted) Navigator.pop(context, created);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      await showErrorDialog(context, '$e');
    }
  }

  Widget _field(TextEditingController controller, String label,
          {String? help, bool secret = false, bool ltr = false, TextInputType? keyboard}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: controller,
          enabled: !_saving,
          obscureText: secret && _obscure,
          autocorrect: false,
          enableSuggestions: !secret,
          // Keeps the browser from filling in the signed-in admin's own details.
          autofillHints: secret ? const [AutofillHints.newPassword] : null,
          keyboardType: keyboard,
          textDirection: ltr ? TextDirection.ltr : null,
          decoration: InputDecoration(
            labelText: label,
            helperText: help,
            helperMaxLines: 3,
            suffixIcon: secret
                ? IconButton(
                    icon: Icon(_obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  )
                : null,
          ),
        ),
      );

  Widget _section(String text) => Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 8),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700)),
      );

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text(l.newCompany),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _section(l.companySection),
                _field(_name, l.companyNameField),
                _field(_code, l.companyCodeField, help: l.companyCodeHelp, ltr: true),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: _field(_currency, l.companyCurrency, ltr: true)),
                  const SizedBox(width: 12),
                  Expanded(
                      child: _field(_vat, l.companyVatPercent,
                          ltr: true,
                          keyboard: const TextInputType.numberWithOptions(decimal: true))),
                ]),
                _section(l.companyOwnerSection),
                _field(_username, l.companyOwnerUsername, ltr: true),
                _field(_password, l.companyOwnerPassword, secret: true, ltr: true),
                _field(_passwordAgain, l.companyOwnerPasswordAgain, secret: true, ltr: true),
                _section(l.companyBranchSection),
                _field(_branchEn, l.companyBranchEn, ltr: true),
                _field(_branchAr, l.companyBranchAr),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: _saving ? null : () => Navigator.pop(context), child: Text(l.cancel)),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(l.companyCreate),
          ),
        ],
      ),
    );
  }
}
