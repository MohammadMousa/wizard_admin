import 'package:flutter/material.dart';
import '../utils/locale_format.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/number_format.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/confirm_delete.dart';
import '../widgets/error_dialog.dart';
import '../widgets/wizard_filter_controls.dart';
import '../widgets/wizard_pagination_bar.dart';

/// Company-level suppliers: who goods are bought from.
class SuppliersScreen extends StatefulWidget {
  const SuppliersScreen({super.key});

  @override
  State<SuppliersScreen> createState() => _SuppliersScreenState();
}

class _SuppliersScreenState extends State<SuppliersScreen> {
  static const _pageSize = 20;

  final _searchCtrl = TextEditingController();
  bool? _active;
  List<Map<String, dynamic>> _items = [];
  int _totalCount = 0;
  int _page = 0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _redirectLogin() {
    context.read<AuthState>().logout();
    Navigator.of(context).pushReplacementNamed(Routes.login);
  }

  Future<void> _load() async {
    final token = context.read<AuthState>().token;
    if (token == null) {
      _redirectLogin();
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ApiClient().getSuppliers(token,
          search: _searchCtrl.text.trim(), active: _active, page: _page, size: _pageSize);
      if (!mounted) return;
      setState(() {
        _items = ((data['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
        _totalCount = (data['totalCount'] as num?)?.toInt() ?? _items.length;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        _redirectLogin();
        return;
      }
      if (mounted) setState(() { _error = e.message; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  void _refilter(VoidCallback change) {
    setState(() {
      change();
      _page = 0;
    });
    _load();
  }

  Future<void> _edit({Map<String, dynamic>? existing}) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _SupplierDialog(existing: existing),
    );
    if (result == null || !mounted) return;
    try {
      if (existing == null) {
        await ApiClient().createSupplier(token, result);
      } else {
        await ApiClient().patchSupplier(token, (existing['id'] as num).toInt(), result);
      }
      if (mounted) _load();
    } on ApiException catch (e) {
      if (mounted) await showErrorDialog(context, e.message);
    } catch (e) {
      if (mounted) await showErrorDialog(context, 'Save failed: $e');
    }
  }

  Future<void> _toggleActive(Map<String, dynamic> s) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      await ApiClient().patchSupplier(token, (s['id'] as num).toInt(), {'active': !(s['active'] == true)});
      if (mounted) _load();
    } on ApiException catch (e) {
      if (mounted) await showErrorDialog(context, e.message);
    }
  }

  Future<void> _delete(Map<String, dynamic> s) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    final done = await confirmAndDelete(
      context,
      title: context.l.deleteSupplierQ,
      message: '${context.l.deleteNameQ('${s['name']}')}\n${context.l.supplierDeleteNote}',
      action: () => ApiClient().deleteSupplier(token, (s['id'] as num).toInt()),
    );
    if (done) _load();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = context.l;
    final canManage = context.watch<AuthState>().hasPermission('MANAGE_SUPPLIERS');
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSidebar(currentRoute: Routes.suppliers),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 20, pagePad(context), 0),
                  child: adaptiveRow(
                    context,
                    children: [
                      Text(l.navSuppliers,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      if (canManage)
                        FilledButton.icon(
                          icon: const Icon(Icons.add, size: 18),
                          label: Text(l.newSupplier),
                          onPressed: () => _edit(),
                        ),
                      IconButton(
                          icon: const Icon(Icons.refresh_outlined),
                          tooltip: l.refresh,
                          onPressed: _load),
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 12, pagePad(context), 0),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 240,
                        height: 40,
                        child: TextField(
                          controller: _searchCtrl,
                          decoration: InputDecoration(
                            hintText: l.searchSuppliers,
                            prefixIcon: const Icon(Icons.search, size: 18),
                            isDense: true,
                          ),
                          onSubmitted: (_) => _refilter(() {}),
                        ),
                      ),
                      WizardFilterDropdown<bool?>(
                        value: _active,
                        hint: l.selectStatus,
                        items: [
                          DropdownMenuItem(value: null, child: Text(l.selectStatus)),
                          DropdownMenuItem(value: true, child: Text(l.active)),
                          DropdownMenuItem(value: false, child: Text(l.inactive)),
                        ],
                        onChanged: (v) => _refilter(() => _active = v),
                      ),
                    ],
                  ),
                ),
                Expanded(child: _table(scheme, canManage)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _table(ColorScheme scheme, bool canManage) {
    final l = context.l;
    final head = const TextStyle(fontWeight: FontWeight.w600);
    final from = _page * _pageSize + 1;
    final to = ((_page + 1) * _pageSize).clamp(0, _totalCount);
    final rows = _items.map((s) {
      final active = s['active'] == true;
      return DataRow(cells: [
        DataCell(Text(isolate('${s['name']}'), style: const TextStyle(fontWeight: FontWeight.w600))),
        DataCell(Text(isolate('${s['contactName'] ?? '—'}'))),
        DataCell(Text(isolate('${s['phone'] ?? '—'}'), textDirection: TextDirection.ltr)),
        DataCell(Text(isolate('${s['email'] ?? '—'}'), textDirection: TextDirection.ltr)),
        DataCell(Text(isolate('${s['taxNumber'] ?? '—'}'), textDirection: TextDirection.ltr)),
        DataCell(Text(s['paymentTermsDays'] == null
            ? '—'
            : l.paymentTermsShort(fmtCount(s['paymentTermsDays'])))),
        DataCell(Text(active ? l.active : l.inactive,
            style: TextStyle(
                fontWeight: FontWeight.w600,
                color: active ? const Color(0xFF2E7D32) : scheme.outline))),
        DataCell(canManage
            ? PopupMenuButton<String>(
                onSelected: (v) {
                  switch (v) {
                    case 'edit':
                      _edit(existing: s);
                    case 'toggle':
                      _toggleActive(s);
                    case 'delete':
                      _delete(s);
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'edit', child: Text(l.edit)),
                  PopupMenuItem(value: 'toggle', child: Text(active ? l.deactivate : l.activate)),
                  PopupMenuItem(value: 'delete', child: Text(l.delete)),
                ],
              )
            : const SizedBox.shrink()),
      ]);
    }).toList();

    return Container(
      margin: EdgeInsets.fromLTRB(pagePad(context), 16, pagePad(context), 24),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: scheme.outlineVariant),
      ),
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
                : (!_loading && rows.isEmpty)
                    ? Center(child: Text(l.noSuppliers))
                    : LayoutBuilder(
                        builder: (_, c) => SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(minWidth: c.maxWidth),
                            child: SingleChildScrollView(
                              child: DataTable(
                                showCheckboxColumn: false,
                                columnSpacing: 22,
                                horizontalMargin: 20,
                                columns: [
                                  DataColumn(label: Text(l.name, style: head)),
                                  DataColumn(label: Text(l.contactName, style: head)),
                                  DataColumn(label: Text(l.phone, style: head)),
                                  DataColumn(label: Text(l.email, style: head)),
                                  DataColumn(label: Text(l.taxNumber, style: head)),
                                  DataColumn(label: Text(l.paymentTermsDays, style: head)),
                                  DataColumn(label: Text(l.status, style: head)),
                                  const DataColumn(label: Text('')),
                                ],
                                rows: rows,
                              ),
                            ),
                          ),
                        ),
                      ),
          ),
          Divider(height: 1, color: scheme.outlineVariant),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: pagePad(context) - 4, vertical: 10),
            child: adaptiveRow(context, children: [
              Text(
                _totalCount == 0
                    ? l.noEntries
                    : l.showingEntries(fmtCount(from), fmtCount(to), fmtCount(_totalCount)),
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              ),
              const Spacer(),
              WizardPaginationBar(
                page: _page,
                totalCount: _totalCount,
                pageSize: _pageSize,
                onPage: (p) {
                  setState(() => _page = p);
                  _load();
                },
              ),
            ]),
          ),
        ],
      ),
    );
  }
}

class _SupplierDialog extends StatefulWidget {
  final Map<String, dynamic>? existing;
  const _SupplierDialog({this.existing});

  @override
  State<_SupplierDialog> createState() => _SupplierDialogState();
}

class _SupplierDialogState extends State<_SupplierDialog> {
  late final Map<String, TextEditingController> _c;
  late bool _active;
  String? _nameError;
  String? _termsError;

  static const _fields = ['name', 'contactName', 'phone', 'email', 'taxNumber', 'address', 'paymentTermsDays', 'notes'];

  @override
  void initState() {
    super.initState();
    final s = widget.existing;
    _c = {for (final f in _fields) f: TextEditingController(text: s?[f] == null ? '' : '${s![f]}')};
    _active = s == null ? true : s['active'] == true;
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _submit() {
    final l = context.l;
    final name = _c['name']!.text.trim();
    final termsText = _c['paymentTermsDays']!.text.trim();
    final terms = termsText.isEmpty ? null : int.tryParse(termsText);
    setState(() {
      _nameError = name.isEmpty ? l.nameRequired : null;
      _termsError = (termsText.isNotEmpty && (terms == null || terms < 0 || terms > 365)) ? l.termsRange : null;
    });
    if (_nameError != null || _termsError != null) return;
    final editing = widget.existing != null;
    final body = <String, dynamic>{'name': name, 'active': _active};
    for (final f in ['contactName', 'phone', 'email', 'taxNumber', 'address', 'notes']) {
      final v = _c[f]!.text.trim();
      // On edit an emptied field is sent as null so the server clears it.
      if (v.isNotEmpty) {
        body[f] = v;
      } else if (editing) {
        body[f] = null;
      }
    }
    if (terms != null) {
      body['paymentTermsDays'] = terms;
    } else if (editing) {
      body['paymentTermsDays'] = null;
    }
    Navigator.pop(context, body);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    Widget field(String key, String label, {String? error, TextInputType? type, int lines = 1, bool ltr = false}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: ContentDirection(
            controller: _c[key]!,
            builder: (_, dir) => TextField(
              controller: _c[key],
              keyboardType: type,
              maxLines: lines,
              textDirection: ltr ? TextDirection.ltr : dir,
              decoration: InputDecoration(labelText: label, errorText: error),
            ),
          ),
        );
    return AlertDialog(
      title: Text(widget.existing == null ? l.newSupplier : l.editSupplier),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              field('name', l.supplierName, error: _nameError),
              field('contactName', l.contactName),
              field('phone', l.phone, type: TextInputType.phone, ltr: true),
              field('email', l.email, type: TextInputType.emailAddress, ltr: true),
              field('taxNumber', l.taxNumber, ltr: true),
              field('address', l.address),
              field('paymentTermsDays', l.paymentTermsDays, error: _termsError, type: TextInputType.number, ltr: true),
              field('notes', l.notes, lines: 2),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l.active),
                value: _active,
                onChanged: (v) => setState(() => _active = v),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.cancel)),
        FilledButton(onPressed: _submit, child: Text(l.save)),
      ],
    );
  }
}
