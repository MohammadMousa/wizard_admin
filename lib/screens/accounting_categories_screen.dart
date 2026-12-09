import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/locale_format.dart';
import '../widgets/accounting_ui.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/error_dialog.dart';

/// The headings expenses and other revenue are filed under.
class AccountingCategoriesScreen extends StatefulWidget {
  const AccountingCategoriesScreen({super.key});

  @override
  State<AccountingCategoriesScreen> createState() => _AccountingCategoriesScreenState();
}

class _AccountingCategoriesScreenState extends State<AccountingCategoriesScreen> {
  String _kind = 'EXPENSE';
  List<Map<String, dynamic>> _all = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  void _redirectLogin() {
    context.read<AuthState>().logout();
    Navigator.of(context).pushReplacementNamed(Routes.login);
  }

  Future<void> _load() async {
    final token = context.read<AuthState>().token;
    if (token == null) return _redirectLogin();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await ApiClient().getAccountingCategories(token);
      if (mounted) setState(() => _all = items);
    } on ApiException catch (e) {
      if (e.statusCode == 401) return _redirectLogin();
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _call(Future<void> Function(String token) action) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      await action(token);
      if (mounted) _load();
    } on ApiException catch (e) {
      if (mounted) await showErrorDialog(context, e.message);
    } catch (e) {
      if (mounted) await showErrorDialog(context, '$e');
    }
  }

  Future<void> _edit({Map<String, dynamic>? existing}) async {
    final body = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _CategoryDialog(existing: existing),
    );
    if (body == null || !mounted) return;
    await _call((token) => existing == null
        ? ApiClient().createAccountingCategory(token, {'kind': _kind, ...body})
        : ApiClient().updateAccountingCategory(token, (existing['id'] as num).toInt(), body));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final canManage = context.watch<AuthState>().hasPermission('MANAGE_ACCOUNTING');
    final items = _all.where((c) => c['kind'] == _kind).toList();
    return AccountingPage(
      route: Routes.accountingCategories,
      title: l.navAccountingCategories,
      actions: [
        if (canManage)
          FilledButton.icon(
            icon: const Icon(Icons.add, size: 18),
            label: Text(l.newAccountingCategory),
            onPressed: () => _edit(),
          ),
        IconButton(icon: const Icon(Icons.refresh_outlined), tooltip: l.refresh, onPressed: _load),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(pagePad(context), 12, pagePad(context), 0),
            child: SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'EXPENSE', label: Text(l.categoriesExpense)),
                ButtonSegment(value: 'REVENUE', label: Text(l.categoriesRevenue)),
              ],
              selected: {_kind},
              onSelectionChanged: (s) => setState(() => _kind = s.first),
            ),
          ),
          Expanded(
            child: AccountingBox(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_loading) const LinearProgressIndicator(),
                  Expanded(
                    child: _error != null
                        ? Center(
                            child: Column(mainAxisSize: MainAxisSize.min, children: [
                              Text(_error!, style: TextStyle(color: scheme.error)),
                              const SizedBox(height: 12),
                              FilledButton(onPressed: _load, child: Text(l.retry)),
                            ]),
                          )
                        : (!_loading && items.isEmpty)
                            ? Center(child: Text(l.noAccountingCategories))
                            : ListView(children: [
                                for (final c in items) _tile(c, canManage, scheme),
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

  Widget _tile(Map<String, dynamic> c, bool canManage, ColorScheme scheme) {
    final l = context.l;
    final active = c['active'] == true;
    return ListTile(
      title: Text(isolate(treasuryName(c)),
          style: TextStyle(fontWeight: FontWeight.w600, color: active ? null : scheme.outline)),
      subtitle: active ? null : Text(l.inactive),
      trailing: canManage
          ? PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'edit') {
                  _edit(existing: c);
                } else {
                  _call((token) => ApiClient()
                      .updateAccountingCategory(token, (c['id'] as num).toInt(), {'active': !active}));
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'edit', child: Text(l.edit)),
                PopupMenuItem(value: 'toggle', child: Text(active ? l.deactivate : l.activate)),
              ],
            )
          : null,
    );
  }
}

class _CategoryDialog extends StatefulWidget {
  final Map<String, dynamic>? existing;
  const _CategoryDialog({this.existing});

  @override
  State<_CategoryDialog> createState() => _CategoryDialogState();
}

class _CategoryDialogState extends State<_CategoryDialog> {
  late final _name = TextEditingController(text: '${widget.existing?['name'] ?? ''}');
  late final _nameAr = TextEditingController(text: '${widget.existing?['nameAr'] ?? ''}');
  String? _nameError;

  @override
  void dispose() {
    _name.dispose();
    _nameAr.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return AlertDialog(
      title: Text(widget.existing == null ? l.newAccountingCategory : l.editAccountingCategory),
      content: SizedBox(
        width: 380,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: _name,
            maxLength: 100,
            autofocus: true,
            decoration: InputDecoration(labelText: l.name, errorText: _nameError, counterText: ''),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _nameAr,
            maxLength: 100,
            textDirection: TextDirection.rtl,
            decoration: InputDecoration(labelText: l.nameArOptional, counterText: ''),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.cancel)),
        FilledButton(
          onPressed: () {
            final name = _name.text.trim();
            if (name.isEmpty) {
              setState(() => _nameError = l.nameRequired);
              return;
            }
            Navigator.pop(context, {'name': name, 'nameAr': _nameAr.text.trim()});
          },
          child: Text(l.save),
        ),
      ],
    );
  }
}
