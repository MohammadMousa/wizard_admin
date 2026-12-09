import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/locale_format.dart';
import '../widgets/accounting_ui.dart';
import '../widgets/error_dialog.dart';

/// Where the company keeps money: cash boxes and bank accounts, with balances.
class TreasuryAccountsScreen extends StatefulWidget {
  const TreasuryAccountsScreen({super.key});

  @override
  State<TreasuryAccountsScreen> createState() => _TreasuryAccountsScreenState();
}

class _TreasuryAccountsScreenState extends State<TreasuryAccountsScreen> {
  List<Map<String, dynamic>> _items = [];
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
      final items = await ApiClient().getTreasuryAccounts(token);
      if (mounted) setState(() => _items = items);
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
      builder: (_) => _AccountDialog(existing: existing),
    );
    if (body == null || !mounted) return;
    await _call((token) => existing == null
        ? ApiClient().createTreasuryAccount(token, body)
        : ApiClient().updateTreasuryAccount(token, (existing['id'] as num).toInt(), body));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final canManage = context.watch<AuthState>().hasPermission('MANAGE_ACCOUNTING');
    final head = const TextStyle(fontWeight: FontWeight.w600);
    return AccountingPage(
      route: Routes.treasuryAccounts,
      title: l.navTreasuryAccounts,
      actions: [
        if (canManage)
          FilledButton.icon(
            icon: const Icon(Icons.add, size: 18),
            label: Text(l.newTreasuryAccount),
            onPressed: () => _edit(),
          ),
        IconButton(icon: const Icon(Icons.refresh_outlined), tooltip: l.refresh, onPressed: _load),
      ],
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
                  : (!_loading && _items.isEmpty)
                      ? Center(child: Text(l.noTreasuryAccounts))
                      : LayoutBuilder(
                          builder: (_, c) => SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(minWidth: c.maxWidth),
                              child: SingleChildScrollView(
                                child: DataTable(
                                  showCheckboxColumn: false,
                                  columnSpacing: 28,
                                  horizontalMargin: 20,
                                  columns: [
                                    DataColumn(label: Text(l.name, style: head)),
                                    DataColumn(label: Text(l.accountKind, style: head)),
                                    DataColumn(label: Text(l.openingBalance, style: head), numeric: true),
                                    DataColumn(label: Text(l.balance, style: head), numeric: true),
                                    DataColumn(label: Text(l.status, style: head)),
                                    const DataColumn(label: Text('')),
                                  ],
                                  rows: [for (final a in _items) _row(a, canManage, scheme)],
                                ),
                              ),
                            ),
                          ),
                        ),
            ),
          ],
        ),
      ),
    );
  }

  DataRow _row(Map<String, dynamic> a, bool canManage, ColorScheme scheme) {
    final l = context.l;
    final active = a['active'] == true;
    final balance = (a['balance'] as num?) ?? 0;
    return DataRow(cells: [
      DataCell(Text(isolate(treasuryName(a)), style: const TextStyle(fontWeight: FontWeight.w600))),
      DataCell(Text(accountKindLabel(a['kind'], l))),
      DataCell(Text(riyalText(a['openingBalance']))),
      DataCell(Text(riyalSignedText(balance),
          style: TextStyle(fontWeight: FontWeight.w700, color: balance < 0 ? scheme.error : null))),
      DataCell(Text(active ? l.active : l.inactive,
          style: TextStyle(
              fontWeight: FontWeight.w600, color: active ? const Color(0xFF2E7D32) : scheme.outline))),
      DataCell(canManage
          ? PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'edit') {
                  _edit(existing: a);
                } else {
                  _call((token) => ApiClient()
                      .updateTreasuryAccount(token, (a['id'] as num).toInt(), {'active': !active}));
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'edit', child: Text(l.edit)),
                PopupMenuItem(value: 'toggle', child: Text(active ? l.deactivate : l.activate)),
              ],
            )
          : const SizedBox.shrink()),
    ]);
  }
}

class _AccountDialog extends StatefulWidget {
  final Map<String, dynamic>? existing;
  const _AccountDialog({this.existing});

  @override
  State<_AccountDialog> createState() => _AccountDialogState();
}

class _AccountDialogState extends State<_AccountDialog> {
  late final _name = TextEditingController(text: '${widget.existing?['name'] ?? ''}');
  late final _nameAr = TextEditingController(text: '${widget.existing?['nameAr'] ?? ''}');
  late final _opening = TextEditingController();
  late String _kind = '${widget.existing?['kind'] ?? 'CASH'}';
  String? _nameError;
  String? _openingError;

  @override
  void dispose() {
    _name.dispose();
    _nameAr.dispose();
    _opening.dispose();
    super.dispose();
  }

  void _submit() {
    final l = context.l;
    final name = _name.text.trim();
    final opening = _opening.text.trim().isEmpty ? 0.0 : parseAmount(_opening.text);
    setState(() {
      _nameError = name.isEmpty ? l.nameRequired : null;
      _openingError = opening == null ? l.amountInvalid : null;
    });
    if (_nameError != null || _openingError != null) return;
    final creating = widget.existing == null;
    Navigator.pop(context, {
      'name': name,
      // An emptied Arabic name is sent as empty so the server clears it.
      'nameAr': _nameAr.text.trim(),
      'kind': _kind,
      if (creating) 'openingBalance': opening,
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final creating = widget.existing == null;
    return AlertDialog(
      title: Text(creating ? l.newTreasuryAccount : l.editTreasuryAccount),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: _name,
              maxLength: 100,
              autofocus: true,
              decoration: InputDecoration(labelText: l.accountName, errorText: _nameError, counterText: ''),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameAr,
              maxLength: 100,
              textDirection: TextDirection.rtl,
              decoration: InputDecoration(labelText: l.nameArOptional, counterText: ''),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _kind,
              decoration: InputDecoration(labelText: l.accountKind),
              items: [
                for (final k in const ['CASH', 'BANK', 'OTHER'])
                  DropdownMenuItem(value: k, child: Text(accountKindLabel(k, l))),
              ],
              onChanged: (v) => setState(() => _kind = v ?? _kind),
            ),
            const SizedBox(height: 12),
            if (creating)
              TextField(
                controller: _opening,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(labelText: l.openingBalance, errorText: _openingError),
              )
            else
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(l.openingBalanceFixed,
                    style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.outline)),
              ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.cancel)),
        FilledButton(onPressed: _submit, child: Text(l.save)),
      ],
    );
  }
}
