import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../widgets/language_button.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/deployment_state.dart';
import '../widgets/error_dialog.dart';

/// First-run setup for a single-company install: creates the company and its
/// owner while none exists. After that this page is never shown again.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final _company = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _token = TextEditingController();
  bool _needsToken = false;
  bool _busy = false;
  bool _obscure = true;

  @override
  void dispose() {
    _company.dispose();
    _username.dispose();
    _password.dispose();
    _confirm.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l = context.l;
    if (_company.text.trim().isEmpty || _username.text.trim().isEmpty) {
      showErrorDialog(context, l.setupFieldsRequired);
      return;
    }
    if (_password.text.length < 8) {
      showErrorDialog(context, l.setupPasswordShort);
      return;
    }
    if (_password.text != _confirm.text) {
      showErrorDialog(context, l.setupPasswordMismatch);
      return;
    }
    setState(() => _busy = true);
    try {
      await ApiClient().firstRunSetup(_company.text.trim(), _username.text.trim(), _password.text,
          setupToken: _token.text.trim());
      await DeploymentState.current.load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.setupDone)));
      Navigator.of(context).pushReplacementNamed(Routes.login);
    } on ApiException catch (e) {
      if (e.statusCode == 401) setState(() => _needsToken = true);
      if (e.statusCode == 409) await DeploymentState.current.load();
      if (mounted) await showErrorDialog(context, e.message);
      // Someone else finished setup first: nothing left to do here.
      if (mounted && e.statusCode == 409 && !DeploymentState.current.setupRequired) {
        Navigator.of(context).pushReplacementNamed(Routes.login);
      }
    } catch (e) {
      if (mounted) await showErrorDialog(context, e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    context.watch<DeploymentState>();
    final scheme = Theme.of(context).colorScheme;
    final l = context.l;
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      appBar: AppBar(
          backgroundColor: Colors.transparent, elevation: 0, actions: const [LanguageButton()]),
      body: Center(
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Card(
              margin: const EdgeInsets.all(24),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(l.setupTitle,
                        style: Theme.of(context)
                            .textTheme
                            .headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    Text(l.setupIntro, style: TextStyle(color: scheme.onSurfaceVariant)),
                    const SizedBox(height: 24),
                    TextField(
                      controller: _company,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                          labelText: l.setupCompanyName,
                          prefixIcon: const Icon(Icons.business_outlined)),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _username,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                          labelText: l.setupAdminUsername,
                          prefixIcon: const Icon(Icons.person_outline)),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _password,
                      obscureText: _obscure,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: l.setupPassword,
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _confirm,
                      obscureText: _obscure,
                      textInputAction: _needsToken ? TextInputAction.next : TextInputAction.done,
                      onSubmitted: (_) => _needsToken ? null : _submit(),
                      decoration: InputDecoration(
                          labelText: l.setupConfirmPassword,
                          prefixIcon: const Icon(Icons.lock_outline)),
                    ),
                    if (_needsToken) ...[
                      const SizedBox(height: 16),
                      TextField(
                        controller: _token,
                        onSubmitted: (_) => _submit(),
                        decoration: InputDecoration(
                            labelText: l.setupToken, prefixIcon: const Icon(Icons.key_outlined)),
                      ),
                    ],
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(l.setupCreate),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
