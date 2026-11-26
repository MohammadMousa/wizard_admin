import '../l10n/l10n_ext.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/store.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../utils/number_format.dart';
import '../widgets/error_dialog.dart';
import '../widgets/wizard_filter_controls.dart';
import '../utils/locale_format.dart';

class OdooAdminScreen extends StatefulWidget {
  const OdooAdminScreen({super.key});

  @override
  State<OdooAdminScreen> createState() => _OdooAdminScreenState();
}

class _OdooAdminScreenState extends State<OdooAdminScreen> {
  final _formKey      = GlobalKey<FormState>();
  final _urlCtrl      = TextEditingController();
  final _keyCtrl      = TextEditingController();
  final _userCtrl     = TextEditingController();
  final _overrideCtrl = TextEditingController();

  bool _loading       = false;
  bool _repairing     = false;
  bool _configured    = false;
  // The connection belongs to the company; the calls name one of its branches.
  List<Store> _stores = const [];
  int? _storeId;
  bool _noBranch      = false;
  String? _baseUrl;
  String? _username;
  String? _customerOverride;
  String? _lastCatSync;
  String? _lastProdSync;
  Map<String, dynamic>? _queue;
  List<Map<String, dynamic>> _history = [];
  String? _error;
  String? _successMsg;

  String _pushTarget = 'SALES';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try { await _loadBranches(); }
      catch (e) { if (mounted) setState(() => _error = e.toString()); }
    });
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _keyCtrl.dispose();
    _userCtrl.dispose();
    _overrideCtrl.dispose();
    super.dispose();
  }

  String? get _token => context.read<AuthState>().token;

  Future<void> _loadBranches() async {
    final token = _token;
    if (token == null) return;
    setState(() => _loading = true);
    final stores = await ApiClient().getStoresForPicker(token).whenComplete(() {
      if (mounted) setState(() => _loading = false);
    });
    if (!mounted) return;
    setState(() {
      _stores = stores;
      if (!stores.any((s) => s.id == _storeId)) _storeId = stores.firstOrNull?.id;
      _noBranch = _storeId == null;
    });
    if (!_noBranch) await _loadStatus();
  }

  Future<void> _selectBranch(int? id) async {
    if (id == null || id == _storeId) return;
    // Nothing typed or loaded for one branch may be saved under another.
    _keyCtrl.clear();
    setState(() {
      _storeId = id;
      _configured = false;
      _baseUrl = null;
      _queue = null;
      _history = [];
    });
    try {
      await _loadStatus();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  /// True when the typed address differs from the saved one: the server then
  /// wants the key again, so a saved key never goes to a new address.
  bool get _addressChanged =>
      _configured &&
      _urlCtrl.text.trim().toLowerCase() != (_baseUrl ?? '').toLowerCase();

  Future<void> _loadStatus() async {
    final token = _token;
    if (token == null) return;
    setState(() => _loading = true);
    try {
      final status = await ApiClient().odooStatus(token, storeId: _storeId);
      setState(() {
        _configured       = status['configured']    as bool?   ?? false;
        _baseUrl          = status['baseUrl']           as String?;
        _username         = status['username']          as String?;
        _customerOverride = status['customerOverride']  as String?;
        _lastCatSync      = status['lastCategorySyncAt'] as String?;
        _lastProdSync     = status['lastProductSyncAt']  as String?;
        _queue            = status['queue']  as Map<String, dynamic>?;
        _pushTarget       = status['pushTarget'] as String? ?? 'SALES';
        _urlCtrl.text      = _baseUrl ?? '';
        _userCtrl.text     = _username ?? '';
        _overrideCtrl.text = _customerOverride ?? '';
      });
      final logs = await ApiClient().getIntegrationLogs(
          token, entityType: 'CATALOG_PULL', page: 0, size: 20);
      if (mounted) {
        setState(() => _history =
            (logs['items'] as List? ?? []).cast<Map<String, dynamic>>().map(_toHistory).toList());
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _setPushTarget(String target) async {
    if (target == _pushTarget) return;
    final token = _token;
    if (token == null) return;
    final previous = _pushTarget;
    setState(() { _pushTarget = target; _loading = true; _error = null; _successMsg = null; });
    try {
      await ApiClient().oodooConfigure(
        token, _baseUrl ?? '', '', '',
        storeId: _storeId, pushTarget: target,
      );
      setState(() => _successMsg = target == 'POS'
          ? 'Orders will now be sent to Odoo Point of Sale.'
          : 'Orders will now be sent to Odoo Sales.');
    } catch (e) {
      setState(() { _pushTarget = previous; _error = e.toString(); });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final token = _token;
    if (token == null) return;
    setState(() { _loading = true; _error = null; _successMsg = null; });
    try {
      await ApiClient().oodooConfigure(
        token,
        _urlCtrl.text.trim(),
        _keyCtrl.text.trim(),
        _userCtrl.text.trim(),
        customerOverride: _overrideCtrl.text.trim(),
        storeId: _storeId,
      );
      _keyCtrl.clear();
      _userCtrl.clear();
      await _loadStatus();
      setState(() => _successMsg = 'Connection saved.');
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pullCategories() async {
    final token = _token;
    if (token == null) return;
    setState(() { _loading = true; _error = null; _successMsg = null; });
    try {
      final count = await ApiClient().oodooPullCategories(token, storeId: _storeId);
      await _loadStatus();
      setState(() => _successMsg = count > 0
          ? 'Pulled $count categories from Odoo.'
          : 'Categories already up to date.');
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pullProducts() async {
    final token = _token;
    if (token == null) return;
    setState(() { _loading = true; _error = null; _successMsg = null; });
    try {
      final (pulled, visible) = await ApiClient().oodooPullProducts(token, storeId: _storeId);
      await _loadStatus();
      if (pulled > 0) {
        setState(() => _successMsg = 'Pulled $pulled products from Odoo.');
      } else if (visible > 0) {
        setState(() => _successMsg = 'Already up to date. $visible products available.');
      } else {
        setState(() => _successMsg = 'Already up to date. No products in scope.');
      }
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _forcePullProducts() async {
    final token = _token;
    if (token == null) return;
    setState(() { _loading = true; _error = null; _successMsg = null; });
    try {
      final result = await ApiClient().oodooForceFullPullProducts(token);
      await _loadStatus();
      final added = result['added'] ?? 0;
      final updated = result['updated'] ?? 0;
      final skipped = result['skipped'] ?? 0;
      setState(() => _successMsg = '${fmtCount(added)} added, ${fmtCount(updated)} updated, ${fmtCount(skipped)} skipped.');
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _repairMappings() async {
    final token = _token;
    if (token == null) return;
    setState(() { _loading = true; _repairing = true; _error = null; _successMsg = null; });
    try {
      final result = await ApiClient().oodooRepairMappings(token);
      await _loadStatus();
      final remapped = (result['remapped'] as num?)?.toInt() ?? 0;
      final deadDeleted = (result['deadDeleted'] as num?)?.toInt() ?? 0;
      final conflicts = (result['conflicts'] as num?)?.toInt() ?? 0;
      final orphaned = ((result['orphanedProductIds'] as List?) ?? const [])
          .map((e) => (e as num).toInt()).toList();
      if (orphaned.isNotEmpty && mounted) {
        await _showOrphanedProductsDialog(remapped, deadDeleted, conflicts, orphaned);
      } else {
        setState(() => _successMsg = '${fmtCount(remapped)} remapped, ${fmtCount(deadDeleted)} dead mappings deleted'
            '${conflicts > 0 ? ', ${fmtCount(conflicts)} conflicts' : ''}.');
      }
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() { _loading = false; _repairing = false; });
    }
  }

  // Repair result when orphans exist: states exactly what the backend did
  // (remapped / dead mappings deleted / orphan count), then a real Yes/No —
  // deleting here is a soft delete (active=false, public=false), order
  // history preserved, per backendx's DELETE /api/products/{id} contract.
  Future<void> _showOrphanedProductsDialog(int remapped, int deadDeleted, int conflicts, List<int> orphanedIds) async {
    bool deleting = false;
    String? resultMsg;
    String? errorMsg;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) {
          final done = resultMsg != null || errorMsg != null;
          return AlertDialog(
            icon: Icon(Icons.warning_amber_rounded, color: Colors.orange.shade700, size: 32),
            title: Text(context.l.repairMappings),
            content: SelectableText(
              resultMsg ??
              errorMsg ??
              '${fmtCount(remapped)} remapped, ${fmtCount(deadDeleted)} dead mappings deleted'
              '${conflicts > 0 ? ', ${fmtCount(conflicts)} conflicts' : ''}.\n\n'
              '${fmtCount(orphanedIds.length)} product(s) have no Odoo link and could not be remapped. '
              'Delete them from Wizard? This deactivates them (hidden from customers) and preserves order history — it does not permanently erase them.',
            ),
            actions: done
                ? [FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(context.l.ok))]
                : [
                    TextButton(
                      onPressed: deleting ? null : () => Navigator.pop(ctx),
                      child: Text(context.l.no),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
                      onPressed: deleting ? null : () async {
                        setSt(() => deleting = true);
                        final token = _token;
                        var okCount = 0;
                        final failed = <String>[];
                        for (final id in orphanedIds) {
                          try {
                            await ApiClient().deleteProduct(id, token!);
                            okCount++;
                          } catch (e) {
                            failed.add('#$id: $e');
                          }
                        }
                        setSt(() {
                          deleting = false;
                          if (failed.isEmpty) {
                            resultMsg = '${fmtCount(okCount)} product(s) deactivated in Wizard.';
                          } else {
                            errorMsg = '${fmtCount(okCount)} deactivated, ${fmtCount(failed.length)} failed:\n${failed.join('\n')}';
                          }
                        });
                      },
                      child: deleting
                          ? const SizedBox(width: 18, height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : Text(context.l.yesDelete),
                    ),
                  ],
          );
        },
      ),
    );
  }

  Future<void> _pushOrders() async {
    final token = _token;
    if (token == null) return;
    setState(() { _loading = true; _error = null; _successMsg = null; });
    try {
      final count = await ApiClient().oodooPushOrders(token, storeId: _storeId);
      await _loadStatus();
      setState(() => _successMsg = count > 0
          ? 'Pushed $count order(s) to Odoo.'
          : 'No pending orders to push.');
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  static const _refusalReasons = {
    'STILL_PENDING': 'still waiting to be processed',
    'ORDER_SENT_TO_ODOO': 'an order already sent to Odoo — kept for reporting',
    'NOT_FOUND': 'no longer exists',
  };

  Future<void> _deleteHistoryRows(List<int> ids) async {
    final token = _token;
    if (token == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.l.deleteSyncHistory),
        content: Text(context.l.deleteSelectedRecordsQ(fmtCount(ids.length))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(context.l.cancel)),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(context.l.delete),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() { _loading = true; _error = null; _successMsg = null; });
    try {
      final result = await ApiClient().deleteIntegrationLogs(token, ids);
      await _loadStatus();
      final deleted = (result['deleted'] as num?)?.toInt() ?? 0;
      final refused = ((result['refused'] as List?) ?? const []).cast<Map<String, dynamic>>();
      if (refused.isEmpty) {
        setState(() => _successMsg = '${fmtCount(deleted)} deleted.');
      } else if (mounted) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            icon: const Icon(Icons.info_outline, size: 32),
            title: Text(context.l.deleteSyncHistory),
            content: SelectableText(
              '${fmtCount(deleted)} deleted, ${fmtCount(refused.length)} kept:\n\n'
              '${refused.map((r) => '#${r['id']}: ${_refusalReasons[r['reason']] ?? r['reason']}').join('\n')}',
            ),
            actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(context.l.ok))],
          ),
        );
      }
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      showErrorDialogLater(context, _error!);
      _error = null;
    }
    if (_successMsg != null) {
      final msg = _successMsg!;
      _successMsg = null;
      // A toast anchored to the Scaffold, not a banner buried wherever this
      // section happens to scroll to — was appearing off-screen from the
      // button (e.g. Push Now, far down the page) that triggered it.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
        }
      });
    }
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSidebar(currentRoute: Routes.odooAdmin),
          Expanded(
            child: Column(
              children: [
                Container(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 20, pagePad(context), 12),
                  child: adaptiveRow(context,
                    children: [
                      Text(context.l.odooIntegration,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.refresh_outlined),
                        tooltip: context.l.refresh,
                        onPressed: _loading ? null : (_noBranch ? _loadBranches : _loadStatus),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _loading && !_configured
                      ? const Center(child: CircularProgressIndicator())
                      : _noBranch
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(context.l.odooNeedsBranch, textAlign: TextAlign.center),
                              ),
                            )
                          : RefreshIndicator(
                          onRefresh: _loadStatus,
                          child: ListView(
                            padding: EdgeInsets.fromLTRB(pagePad(context), 0, pagePad(context), 24),
                            children: [
                  if (_stores.length > 1) ...[
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: WizardFilterDropdown<int?>(
                        value: _storeId,
                        hint: context.l.selectBranch,
                        items: [
                          for (final s in _stores)
                            DropdownMenuItem(
                                value: s.id, child: Text(s.label(languageOf(context)))),
                        ],
                        onChanged: _loading ? (_) {} : _selectBranch,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(context.l.odooBranchHelp,
                        style: TextStyle(fontSize: 12, color: scheme.outline)),
                    const SizedBox(height: 12),
                  ],
                  _StatusCard(configured: _configured, baseUrl: _baseUrl),
                  const SizedBox(height: 20),



                  ...[
                    Text(context.l.connection, style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    Form(
                      key: _formKey,
                      child: Column(
                        children: [
                          TextFormField(
                            controller: _urlCtrl,
                            decoration: InputDecoration(
                              labelText: context.l.odooBaseUrl,
                              hintText: 'https://mycompany.odoo.com',
                              prefixIcon: Icon(Icons.link),
                              helperText: context.l.odooAddressHelp,
                              helperMaxLines: 3,
                            ),
                            // The key field's label depends on this one.
                            onChanged: (_) => setState(() {}),
                            keyboardType: TextInputType.url,
                            validator: (v) =>
                                (v == null || v.trim().isEmpty) ? 'Required' : null,
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _userCtrl,
                            decoration: InputDecoration(
                              labelText: _configured
                                  ? 'Odoo Username (leave blank to keep current)'
                                  : 'Odoo Username',
                              hintText: 'admin@mycompany.com',
                              prefixIcon: const Icon(Icons.person_outline),
                            ),
                            keyboardType: TextInputType.emailAddress,
                            validator: (v) {
                              if (!_configured && (v == null || v.trim().isEmpty)) return 'Required';
                              return null;
                            },
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _keyCtrl,
                            decoration: InputDecoration(
                              labelText: _addressChanged
                                  ? context.l.odooKeyAgain
                                  : (_configured
                                      ? 'API Key (leave blank to keep current)'
                                      : 'API Key'),
                              prefixIcon: const Icon(Icons.key),
                            ),
                            obscureText: true,
                            autocorrect: false,
                            enableSuggestions: false,
                            // Keeps the browser from filling in the admin's own password.
                            autofillHints: const [AutofillHints.newPassword],
                            validator: (v) {
                              if (_addressChanged && (v == null || v.trim().isEmpty)) {
                                return context.l.odooKeyAgain;
                              }
                              if (!_configured && (v == null || v.trim().isEmpty)) return 'Required';
                              return null;
                            },
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _overrideCtrl,
                            decoration: InputDecoration(
                              labelText: context.l.customerNameOverride,
                              hintText: 'e.g. oasis.kiosks',
                              prefixIcon: Icon(Icons.person_pin_outlined),
                              helperText: 'All orders use this Odoo customer instead of device/user identity.',
                            ),
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              icon: _loading
                                  ? const SizedBox(width: 16, height: 16,
                                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                  : const Icon(Icons.save_outlined),
                              label: Text(context.l.saveConnection),
                              onPressed: _loading ? null : _save,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    const Divider(),
                    const SizedBox(height: 16),
                    Text(context.l.catalogSync, style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(context.l.pullNote,
                        style: TextStyle(color: scheme.outline, fontSize: 13)),
                    const SizedBox(height: 12),
                    _SyncRow(
                      label: context.l.navCategories,
                      icon: Icons.category_outlined,
                      lastSync: _lastCatSync,
                      enabled: _configured && !_loading,
                      onPull: _pullCategories,
                    ),
                    const SizedBox(height: 10),
                    _SyncRow(
                      label: context.l.navProducts,
                      icon: Icons.inventory_2_outlined,
                      lastSync: _lastProdSync,
                      enabled: _configured && !_loading,
                      onPull: _pullProducts,
                      onForcePull: _forcePullProducts,
                    ),
                    const SizedBox(height: 10),
                    Card(
                      elevation: 0,
                      color: scheme.surfaceContainerHighest,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        child: Row(
                          children: [
                            Icon(Icons.build_outlined, size: 22, color: scheme.primary),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(context.l.mappings, style: TextStyle(fontWeight: FontWeight.w600)),
                                  Text(
                                    _repairing
                                        ? 'Repairing… this can take a few minutes on large catalogs.'
                                        : 'Fixes broken product links after switching Odoo accounts or "Record does not exist" errors.',
                                    style: TextStyle(fontSize: 12, color: scheme.outline),
                                  ),
                                ],
                              ),
                            ),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.deepOrange,
                                side: const BorderSide(color: Colors.deepOrange),
                              ),
                              onPressed: (_configured && !_loading) ? _repairMappings : null,
                              icon: _repairing
                                  ? const SizedBox(width: 14, height: 14,
                                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.deepOrange))
                                  : const SizedBox.shrink(),
                              label: Text(context.l.repairMappings),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    const Divider(),
                    const SizedBox(height: 16),
                    Text(context.l.orderPush, style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(context.l.ordersPushedNote,
                        style: TextStyle(color: scheme.outline, fontSize: 13)),
                    SizedBox(height: 12),
                    SegmentedButton<String>(
                      segments: [
                        ButtonSegment(value: 'SALES', label: Text(context.l.sales), icon: Icon(Icons.receipt_long_outlined)),
                        ButtonSegment(value: 'POS', label: Text(context.l.pointOfSale), icon: Icon(Icons.point_of_sale_outlined)),
                      ],
                      selected: {_pushTarget},
                      onSelectionChanged: (_configured && !_loading)
                          ? (s) => _setPushTarget(s.first)
                          : null,
                    ),
                    const SizedBox(height: 24),
                    const Divider(),
                    const SizedBox(height: 16),
                    _SyncHistorySection(history: _history, onDelete: _deleteHistoryRows),
                  ],

                  if (_queue != null) ...[
                    const SizedBox(height: 24),
                    const Divider(),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: Text(context.l.orderSyncQueue,
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700)),
                        ),
                        FilledButton.icon(
                          icon: _loading
                              ? const SizedBox(width: 14, height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : const Icon(Icons.upload_outlined, size: 18),
                          label: Text(context.l.pushNow),
                          onPressed: _configured && !_loading && (_queue?['ready'] ?? 0) > 0
                              ? _pushOrders : null,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _QueueStats(queue: _queue!),
                  ],
                  const SizedBox(height: 32),
                ],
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
}

// ── Sub-widgets ───────────────────────────────────────────────────────────────

class _StatusCard extends StatelessWidget {
  final bool configured;
  final String? baseUrl;
  const _StatusCard({required this.configured, this.baseUrl});
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final iconColor = configured ? Colors.green.shade700 : scheme.outline;
    return Card(
      elevation: 0,
      color: configured ? Colors.green.shade50 : scheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(configured ? Icons.check_circle_outline : Icons.radio_button_unchecked,
                color: iconColor),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(configured ? 'Connected' : 'Not configured',
                      style: TextStyle(fontWeight: FontWeight.w600, color: iconColor)),
                  if (baseUrl != null && baseUrl!.isNotEmpty)
                    Text(baseUrl!, style: TextStyle(fontSize: 12, color: scheme.outline)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SyncRow extends StatelessWidget {
  final String label;
  final IconData icon;
  final String? lastSync;
  final bool enabled;
  final VoidCallback onPull;
  final VoidCallback? onForcePull;
  const _SyncRow({required this.label, required this.icon, this.lastSync,
                   required this.enabled, required this.onPull, this.onForcePull});
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      color: scheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 22, color: scheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(
                    lastSync != null ? 'Last sync: ${_fmtTs(lastSync!)}' : 'Never synced',
                    style: TextStyle(fontSize: 12, color: scheme.outline),
                  ),
                ],
              ),
            ),
            if (onForcePull != null) ...[
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.deepOrange,
                  side: const BorderSide(color: Colors.deepOrange),
                ),
                onPressed: enabled ? onForcePull : null,
                child: Text(context.l.forceFullPull),
              ),
              const SizedBox(width: 8),
            ],
            FilledButton(
              onPressed: enabled ? onPull : null,
              child: Text(context.l.pull),
            ),
          ],
        ),
      ),
    );
  }

  String _fmtTs(String iso) {
    try {
      final dt = DateTime.parse(iso).toLocal();
      return '${dt.year}-${_p(dt.month)}-${_p(dt.day)} ${_p(dt.hour)}:${_p(dt.minute)}';
    } catch (_) { return iso; }
  }
  String _p(int n) => n.toString().padLeft(2, '0');
}


class _QueueStats extends StatelessWidget {
  final Map<String, dynamic> queue;
  const _QueueStats({required this.queue});
  @override
  Widget build(BuildContext context) {
    final pending = (queue['pending'] as num?)?.toInt() ?? 0;
    final ready = (queue['ready'] as num?)?.toInt() ?? 0;
    // "Pending" alone was confusing next to Push Now finding nothing to do —
    // a PENDING row can still be inside its retry backoff window. Show both.
    return Row(
      children: [
        _Chip(
          label: pending > 0 ? 'Pending (${fmtCount(ready)} ready)' : 'Pending',
          value: fmtCount(pending),
          color: Colors.orange,
        ),
        const SizedBox(width: 8),
        _Chip(label: context.l.failed, value: fmtCount(queue['failed'] ?? 0), color: Colors.red),
        const SizedBox(width: 8),
        _Chip(label: context.l.done, value: fmtCount(queue['done'] ?? 0), color: Colors.green),
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _Chip({required this.label, required this.value, required this.color});
  @override
  Widget build(BuildContext context) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(children: [
        Text(value, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20, color: color)),
        Text(label, style: TextStyle(fontSize: 11, color: color)),
      ]),
    ),
  );
}

// ── Automatic pull + history ──────────────────────────────────────────────────

String _fmtLocal(dynamic iso) {
  if (iso == null) return '—';
  try {
    final dt = DateTime.parse(iso.toString()).toLocal();
    String p(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}-${p(dt.month)}-${p(dt.day)} ${p(dt.hour)}:${p(dt.minute)}';
  } catch (_) {
    return iso.toString();
  }
}

// A CATALOG_PULL row of GET /api/admin/integrations/logs -> the fields the
// history UI shows. payload = {triggeredBy, categoriesPulled, productsPulled};
// created_at has no zone (server time is UTC).
Map<String, dynamic> _toHistory(Map<String, dynamic> r) {
  var payload = r['payload'];
  if (payload is String) {
    try { payload = jsonDecode(payload); } catch (_) { payload = null; }
  }
  final p = payload is Map ? payload : const {};
  String? utc(dynamic v) {
    if (v == null) return null;
    final t = v.toString();
    return RegExp(r'(Z|[+-]\d\d:?\d\d)$').hasMatch(t) ? t : '${t}Z';
  }
  return {
    'id': (r['id'] as num?)?.toInt(),
    'triggeredBy': p['triggeredBy'],
    'startedAt': utc(r['created_at']),
    'categoriesPulled': p['categoriesPulled'] ?? 0,
    'productsPulled': p['productsPulled'] ?? 0,
    // Older rows predate this field; treat missing as 0, per backend.
    'productsSkipped': (p['productsSkipped'] as num?)?.toInt() ?? 0,
    'skipReasons': (p['skipReasons'] is Map) ? p['skipReasons'] as Map : const {},
    'status': r['status'],
    'errorMessage': r['last_error'],
  };
}

class _SyncHistorySection extends StatefulWidget {
  final List<Map<String, dynamic>> history;
  final ValueChanged<List<int>> onDelete;
  const _SyncHistorySection({required this.history, required this.onDelete});

  @override
  State<_SyncHistorySection> createState() => _SyncHistorySectionState();
}

class _SyncHistorySectionState extends State<_SyncHistorySection> {
  bool _expanded = false;
  final Set<int> _selected = {};

  Color _statusColor(String? s) => switch (s) {
        'DONE' => Colors.green.shade700,
        'FAILED' => Colors.red.shade700,
        _ => Colors.orange.shade700,
      };

  // skipReasons: {"NullPointerException": 1018} -> one line per reason.
  String _skipTooltip(Map<String, dynamic> r) {
    final reasons = (r['skipReasons'] as Map?) ?? const {};
    if (reasons.isEmpty) return '${fmtCount(r['productsSkipped'])} product(s) skipped';
    return reasons.entries.map((e) => '${e.key}: ${fmtCount(e.value as num)}').join('\n');
  }

  Widget _pulledSummary(Map<String, dynamic> r, ColorScheme scheme) {
    final text = Text.rich(TextSpan(
      style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
      children: [
        TextSpan(text: 'Pulled: ${fmtCount(r['categoriesPulled'])} categories, '
            '${fmtCount(r['productsPulled'])} products'),
        if ((r['productsSkipped'] ?? 0) > 0)
          TextSpan(
            text: ', ${fmtCount(r['productsSkipped'])} skipped',
            style: TextStyle(color: Colors.orange.shade800, fontWeight: FontWeight.w600),
          ),
      ],
    ));
    if ((r['productsSkipped'] ?? 0) == 0) return text;
    return Tooltip(message: _skipTooltip(r), child: text);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final history = widget.history;
    final last = history.isEmpty ? null : history.first;
    final latest5 = history.take(5).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(context.l.automaticPull, style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(
            'Categories and products are pulled automatically every day at 06:00 KSA.',
            style: TextStyle(color: scheme.outline, fontSize: 13)),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: last == null
                          ? Text(context.l.noSyncRequests, style: TextStyle(color: scheme.outline))
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                    _expanded
                                        ? 'Sync History (Latest ${latest5.length})'
                                        : 'Last sync request: ${_fmtLocal(last['startedAt'])} '
                                            '(${last['triggeredBy'] == 'SCHEDULED' ? 'scheduled' : 'manual'}, '
                                            '${(last['status'] ?? '').toString().toLowerCase()})',
                                    style: const TextStyle(fontWeight: FontWeight.w600)),
                                if (!_expanded) ...[
                                  const SizedBox(height: 4),
                                  _pulledSummary(last, scheme),
                                  if ((last['errorMessage'] ?? '').toString().isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: Text('${last['errorMessage']}',
                                          style: TextStyle(
                                              fontSize: 12,
                                              color: last['status'] == 'FAILED'
                                                  ? scheme.error
                                                  : scheme.onSurfaceVariant)),
                                    ),
                                ],
                              ],
                            ),
                    ),
                    if (history.isNotEmpty)
                      TextButton.icon(
                        onPressed: () => setState(() => _expanded = !_expanded),
                        icon: Icon(_expanded ? Icons.expand_less : Icons.expand_more, size: 18),
                        label: Text(_expanded ? 'Hide details' : 'Show details'),
                      ),
                  ],
                ),
              ),
              if (_expanded) ...[
                Divider(height: 1, color: scheme.outlineVariant),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      Checkbox(
                        value: _selected.isEmpty
                            ? false
                            : (_selected.length == latest5.length ? true : null),
                        tristate: true,
                        onChanged: (v) => setState(() {
                          if (_selected.length == latest5.length) {
                            _selected.clear();
                          } else {
                            _selected
                              ..clear()
                              ..addAll(latest5.map((r) => r['id']).whereType<int>());
                          }
                        }),
                      ),
                      Text(context.l.nSelected(fmtCount(_selected.length)), style: TextStyle(color: scheme.outline, fontSize: 13)),
                      const Spacer(),
                      if (_selected.isNotEmpty)
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.red.shade700,
                            side: BorderSide(color: Colors.red.shade700),
                          ),
                          onPressed: () {
                            final ids = _selected.toList();
                            setState(() => _selected.clear());
                            widget.onDelete(ids);
                          },
                          icon: const Icon(Icons.delete_outline, size: 16),
                          label: Text(context.l.delete),
                        ),
                    ],
                  ),
                ),
                // A custom Table instead of DataTable: DataTable sizes itself to
                // its content width and leaves the rest of the card blank when
                // the content is narrower than the card. FlexColumnWidth on the
                // Details column makes the table always fill the full width.
                Table(
                  columnWidths: const {
                    0: IntrinsicColumnWidth(),
                    1: IntrinsicColumnWidth(),
                    2: IntrinsicColumnWidth(),
                    3: IntrinsicColumnWidth(),
                    4: IntrinsicColumnWidth(),
                    5: IntrinsicColumnWidth(),
                    6: FlexColumnWidth(),
                  },
                  border: TableBorder(
                    horizontalInside: BorderSide(color: scheme.outlineVariant),
                  ),
                  children: [
                    TableRow(
                      decoration: BoxDecoration(color: scheme.surfaceContainerHighest),
                      children: const [
                        _HistoryHeaderCell(''),
                        _HistoryHeaderCell('Started'),
                        _HistoryHeaderCell('Trigger'),
                        _HistoryHeaderCell('Categories', alignEnd: true),
                        _HistoryHeaderCell('Products', alignEnd: true),
                        _HistoryHeaderCell('Status'),
                        _HistoryHeaderCell('Details'),
                      ],
                    ),
                    ...latest5.map((r) => TableRow(children: [
                          _HistoryCell(r['id'] == null ? const SizedBox(width: 18) : Checkbox(
                            value: _selected.contains(r['id']),
                            onChanged: (v) => setState(() {
                              if (v == true) {
                                _selected.add(r['id'] as int);
                              } else {
                                _selected.remove(r['id']);
                              }
                            }),
                          )),
                          _HistoryCell(Text(_fmtLocal(r['startedAt']))),
                          _HistoryCell(Text(r['triggeredBy'] == 'SCHEDULED' ? 'Scheduled' : 'Manual')),
                          _HistoryCell(Text(fmtCount(r['categoriesPulled'])), alignEnd: true),
                          _HistoryCell(Text(fmtCount(r['productsPulled'])), alignEnd: true),
                          _HistoryCell(Text('${r['status'] ?? ''}',
                              style: TextStyle(
                                  color: _statusColor(r['status']?.toString()),
                                  fontWeight: FontWeight.w600))),
                          _HistoryCell(Tooltip(
                            message: (r['productsSkipped'] ?? 0) > 0
                                ? _skipTooltip(r)
                                : '${r['errorMessage'] ?? ''}',
                            child: Text('${r['errorMessage'] ?? ''}',
                                overflow: TextOverflow.ellipsis,
                                maxLines: 1,
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: (r['productsSkipped'] ?? 0) > 0 ? FontWeight.w600 : null,
                                    color: r['status'] == 'FAILED'
                                        ? scheme.error
                                        : (r['productsSkipped'] ?? 0) > 0
                                            ? Colors.orange.shade800
                                            : scheme.onSurfaceVariant)),
                          )),
                        ])),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _HistoryHeaderCell extends StatelessWidget {
  final String label;
  final bool alignEnd;
  const _HistoryHeaderCell(this.label, {this.alignEnd = false});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Align(
          alignment: alignEnd ? Alignment.centerRight : Alignment.centerLeft,
          child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
      );
}

class _HistoryCell extends StatelessWidget {
  final Widget child;
  final bool alignEnd;
  const _HistoryCell(this.child, {this.alignEnd = false});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Align(
          alignment: alignEnd ? Alignment.centerRight : Alignment.centerLeft,
          child: child,
        ),
      );
}
