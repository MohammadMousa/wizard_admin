import 'package:flutter/material.dart';
import '../utils/locale_format.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/confirm_delete.dart';
import '../widgets/error_dialog.dart';
import '../widgets/framed_card.dart';

/// Company-level warehouses. A warehouse belongs to the organization, never to
/// a branch; branches and warehouses are both stock places.
class WarehousesScreen extends StatefulWidget {
  const WarehousesScreen({super.key});

  @override
  State<WarehousesScreen> createState() => _WarehousesScreenState();
}

class _WarehousesScreenState extends State<WarehousesScreen> {
  List<Map<String, dynamic>>? _items;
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
    if (token == null) {
      _redirectLogin();
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await ApiClient().getWarehouses(token);
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        _redirectLogin();
        return;
      }
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  Future<void> _edit({Map<String, dynamic>? existing}) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _WarehouseDialog(existing: existing),
    );
    if (result == null || !mounted) return;
    try {
      if (existing == null) {
        await ApiClient().createWarehouse(token, result);
      } else {
        await ApiClient().patchWarehouse(token, existing['id'] as int, result);
      }
      if (mounted) _load();
    } on ApiException catch (e) {
      if (mounted) await showErrorDialog(context, e.message);
    } catch (e) {
      if (mounted) await showErrorDialog(context, 'Save failed: $e');
    }
  }

  Future<void> _toggleActive(Map<String, dynamic> w) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      await ApiClient().patchWarehouse(token, w['id'] as int, {'active': !(w['active'] == true)});
      if (mounted) _load();
    } on ApiException catch (e) {
      if (mounted) await showErrorDialog(context, e.message);
    } catch (e) {
      if (mounted) await showErrorDialog(context, 'Save failed: $e');
    }
  }

  Future<void> _delete(Map<String, dynamic> w) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    final done = await confirmAndDelete(
      context,
      title: context.l.deleteWarehouseQ,
      message: '${context.l.deleteNameQ('${w['name']}')}\n${context.l.warehouseDeleteNote}',
      action: () => ApiClient().deleteWarehouse(token, w['id'] as int),
    );
    if (done) _load();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final auth = context.watch<AuthState>();
    final canManage = auth.hasPermission('MANAGE_WAREHOUSES');
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSidebar(currentRoute: Routes.warehouses),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 24, pagePad(context), 4),
                  child: adaptiveRow(
                    context,
                    children: [
                      Text(context.l.navWarehouses,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      if (canManage)
                        FilledButton.icon(
                          icon: const Icon(Icons.add, size: 18),
                          label: Text(context.l.newWarehouse),
                          onPressed: () => _edit(),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 0, pagePad(context), 8),
                  child: Text(context.l.warehousesNote,
                      style: TextStyle(fontSize: 13, color: scheme.outline)),
                ),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _error != null
                          ? Center(
                              child: Column(mainAxisSize: MainAxisSize.min, children: [
                                Text(_error!, style: TextStyle(color: scheme.error)),
                                const SizedBox(height: 16),
                                FilledButton(onPressed: _load, child: Text(context.l.retry)),
                              ]),
                            )
                          : (_items == null || _items!.isEmpty)
                              ? Center(child: Text(context.l.noWarehouses))
                              : RefreshIndicator(
                                  onRefresh: _load,
                                  child: CardGrid(
                                    itemCount: _items!.length,
                                    itemBuilder: (_, i) => _card(_items![i], scheme, canManage),
                                  ),
                                ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(Map<String, dynamic> w, ColorScheme scheme, bool canManage) {
    final active = w['active'] == true;
    final display = w['displayName'] as Map<String, dynamic>?;
    final en = (display?['en'] ?? '').toString();
    final ar = (display?['ar'] ?? '').toString();
    final sub = [if (en.isNotEmpty) en, if (ar.isNotEmpty) ar].join('  ·  ');
    return FramedCard(
      child: Row(
        children: [
          Icon(Icons.warehouse_outlined, color: active ? scheme.primary : scheme.outline),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(isolate('${w['name']}'),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                if (sub.isNotEmpty)
                  Text(sub, style: TextStyle(fontSize: 12, color: scheme.outline)),
                const SizedBox(height: 4),
                Text(active ? context.l.active : context.l.inactive,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: active ? const Color(0xFF2E7D32) : scheme.outline)),
              ],
            ),
          ),
          if (canManage)
            PopupMenuButton<String>(
              onSelected: (v) {
                switch (v) {
                  case 'edit':
                    _edit(existing: w);
                  case 'toggle':
                    _toggleActive(w);
                  case 'delete':
                    _delete(w);
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'edit', child: Text(context.l.edit)),
                PopupMenuItem(
                    value: 'toggle',
                    child: Text(active ? context.l.deactivate : context.l.activate)),
                PopupMenuItem(value: 'delete', child: Text(context.l.delete)),
              ],
            ),
        ],
      ),
    );
  }
}

class _WarehouseDialog extends StatefulWidget {
  final Map<String, dynamic>? existing;
  const _WarehouseDialog({this.existing});

  @override
  State<_WarehouseDialog> createState() => _WarehouseDialogState();
}

class _WarehouseDialogState extends State<_WarehouseDialog> {
  late final TextEditingController _name;
  late final TextEditingController _en;
  late final TextEditingController _ar;
  String? _error;

  @override
  void initState() {
    super.initState();
    final w = widget.existing;
    final d = w?['displayName'] as Map<String, dynamic>?;
    _name = TextEditingController(text: '${w?['name'] ?? ''}');
    _en = TextEditingController(text: '${d?['en'] ?? ''}');
    _ar = TextEditingController(text: '${d?['ar'] ?? ''}');
  }

  @override
  void dispose() {
    _name.dispose();
    _en.dispose();
    _ar.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = context.l.nameRequired);
      return;
    }
    final en = _en.text.trim();
    final ar = _ar.text.trim();
    Navigator.pop(context, <String, dynamic>{
      'name': name,
      if (en.isNotEmpty || ar.isNotEmpty) 'displayName': {'en': en, 'ar': ar},
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return AlertDialog(
      title: Text(widget.existing == null ? l.newWarehouse : l.editWarehouse),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              decoration: InputDecoration(labelText: l.warehouseName, errorText: _error),
            ),
            const SizedBox(height: 12),
            TextField(controller: _en, decoration: InputDecoration(labelText: l.nameEnglish)),
            const SizedBox(height: 12),
            TextField(
              controller: _ar,
              textDirection: TextDirection.rtl,
              decoration: InputDecoration(labelText: l.nameArabic),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.cancel)),
        FilledButton(onPressed: _submit, child: Text(l.save)),
      ],
    );
  }
}
