import '../l10n/l10n_ext.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/device.dart';
import '../models/store.dart';
import '../widgets/activation_code_dialog.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../widgets/account_sessions_dialog.dart' show sessionInfoText;
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/reset_pin_dialog.dart';
import '../widgets/error_dialog.dart';
import '../widgets/framed_card.dart';

class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key});

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  List<Device>? _devices;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    final token = context.read<AuthState>().token;
    if (token == null) { _redirectLogin(); return; }
    try {
      final list = await ApiClient().getDevices(token);
      if (!mounted) return;
      setState(() { _devices = list; _loading = false; });
    } on ApiException catch (e) {
      if (e.statusCode == 401) { _redirectLogin(); return; }
      if (mounted) setState(() { _error = e.message; _loading = false; });
    }
  }

  void _redirectLogin() {
    context.read<AuthState>().logout();
    Navigator.of(context).pushReplacementNamed(Routes.login);
  }

  Future<void> _toggleEnabled(Device d) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      await ApiClient().patchDevice(d.id, {'enabled': !d.enabled}, token: token);
      _load();
    } on ApiException catch (err) {
      if (mounted) showErrorDialog(context, err.message);
    }
  }

  Future<void> _resetPin(Device d) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    final newPin = await showResetPinDialog(context, name: d.displayName);
    if (newPin == null || !mounted) return;
    try {
      await ApiClient().patchDevice(d.id, {'pinCode': newPin}, token: token);
      _load();
    } on ApiException catch (err) {
      if (mounted) showErrorDialog(context, err.message);
    }
  }

  Future<void> _signOut(Device d) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.l.signOutTerminalQ),
        content: Text(context.l.signOutDeviceNameQ(d.displayName)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(context.l.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(context.l.signOutAction)),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      final n = await ApiClient().signOutDevice(d.id, token: token);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(n > 0 ? 'Device signed out.' : 'Device had no active session.')),
        );
      }
    } on ApiException catch (err) {
      if (mounted) showErrorDialog(context, err.message);
    }
  }

  Future<void> _addPosTerminal() async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      final stores = await ApiClient().getAdminStores(token);
      if (!mounted) return;
      final pick = await showDialog<({Store store, String name})>(
          context: context, builder: (_) => _AddTerminalDialog(stores: stores));
      if (pick == null || !mounted) return;
      final code = await ApiClient().createTerminalActivation(pick.store.id, pick.name, token: token);
      if (!mounted) return;
      _load();
      await showActivationCodeDialog(context,
          code: code,
          terminalName: pick.name.isEmpty ? pick.store.name : pick.name,
          reissue: () => ApiClient().reissueActivationCode(code.deviceId, token: token));
      if (mounted) _load();
    } on ApiException catch (err) {
      if (mounted) showErrorDialog(context, err.message);
    }
  }

  Future<void> _reissue(Device d) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      final code = await ApiClient().reissueActivationCode(d.id, token: token);
      if (!mounted) return;
      await showActivationCodeDialog(context,
          code: code,
          terminalName: d.displayName,
          reissue: () => ApiClient().reissueActivationCode(d.id, token: token));
      if (mounted) _load();
    } on ApiException catch (err) {
      if (mounted) showErrorDialog(context, err.message);
    }
  }

  Future<void> _revoke(Device d) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.l.revokeTerminalQ),
        content: Text(context.l.revokeTerminalBody(d.displayName)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(context.l.cancel)),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(context.l.revokeAction),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      await ApiClient().revokeDevice(d.id, token: token);
      _load();
    } on ApiException catch (err) {
      if (mounted) showErrorDialog(context, err.message);
    }
  }

  Future<void> _showSessions(Device d) async {
    await showDialog<void>(context: context, builder: (_) => _DeviceSessionsDialog(device: d));
  }

  Future<void> _delete(Device d) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.l.deleteTerminalQ),
        content: Text(context.l.deleteNameQ(d.displayName)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(context.l.cancel)),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(context.l.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      await ApiClient().deleteDevice(d.id, token: token);
      _load();
    } on ApiException catch (err) {
      if (mounted) showErrorDialog(context, err.message);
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
          const AdminSidebar(currentRoute: Routes.devices),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 24, pagePad(context), 8),
                  child: adaptiveRow(context,
                    children: [
                      Text(context.l.navPosTerminals,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      FilledButton.icon(
                        icon: const Icon(Icons.qr_code_2, size: 18),
                        label: Text(context.l.addPosTerminal),
                        onPressed: _addPosTerminal,
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.add_to_queue_outlined, size: 18),
                        label: Text(context.l.newTerminal),
                        onPressed: () => Navigator.of(context)
                            .pushNamed(Routes.deviceEdit, arguments: null)
                            .then((_) => _load()),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _error != null
                          ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                              Text(_error!, style: TextStyle(color: scheme.error)),
                              const SizedBox(height: 16),
                              FilledButton(onPressed: _load, child: Text(context.l.retry)),
                            ]))
                          : _devices == null || _devices!.isEmpty
                              ? Center(child: Text(context.l.noTerminals))
                              : RefreshIndicator(
                                  onRefresh: _load,
                                  child: CardGrid(
                                    itemCount: _devices!.length,
                                    itemBuilder: (_, i) => _DeviceCard(
                                      device: _devices![i],
                                      onEdit: () => Navigator.of(context)
                                          .pushNamed(Routes.deviceEdit, arguments: _devices![i])
                                          .then((_) => _load()),
                                      onToggle: () => _toggleEnabled(_devices![i]),
                                      onResetPin: () => _resetPin(_devices![i]),
                                      onSessions: () => _showSessions(_devices![i]),
                                      onSignOut: () => _signOut(_devices![i]),
                                      onDelete: () => _delete(_devices![i]),
                                      onReissue: () => _reissue(_devices![i]),
                                      onRevoke: () => _revoke(_devices![i]),
                                      )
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

class _DeviceCard extends StatelessWidget {
  final Device device;
  final VoidCallback onEdit;
  final VoidCallback onToggle;
  final VoidCallback onResetPin;
  final VoidCallback onSessions;
  final VoidCallback onSignOut;
  final VoidCallback onDelete;
  final VoidCallback onReissue;
  final VoidCallback onRevoke;

  const _DeviceCard({
    required this.device,
    required this.onEdit,
    required this.onToggle,
    required this.onResetPin,
    required this.onSessions,
    required this.onSignOut,
    required this.onDelete,
    required this.onReissue,
    required this.onRevoke,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final d = device;
    return FramedCard(
      child: Row(
          children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: Colors.deepPurple.withValues(alpha: 0.15),
              child: const Icon(Icons.tv_outlined, color: Colors.deepPurple),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text(d.displayName, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                    _Badge(d.deviceType, Colors.deepPurple),
                    if (d.deviceNo != null)
                      _Badge('Device ${d.deviceNo.toString().padLeft(2, '0')}', Colors.teal),
                    if (d.selfRegistered) _Badge(context.l.selfRegistered, Colors.blue),
                    if (d.status != null)
                      _statusBadge(context, d.status!)
                    else if (!d.enabled)
                      _Badge('Disabled', Colors.grey),
                    if (d.isLocked) ...[
                        _Badge(
                          'Locked until ${DateFormat('h:mm a').format(d.lockedUntil!.toLocal())}',
                          Colors.red),
                    ],
                  ]),
                  if (d.displayName != d.username) ...[
                    const SizedBox(height: 2),
                    Text('@${d.username}', style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
                  ],
                  const SizedBox(height: 4),
                  Wrap(spacing: 8, children: [
                    if (d.storeName != null)
                      Text(d.storeName!, style: TextStyle(fontSize: 12, color: scheme.outline)),
                    if (d.deviceKey != null)
                      Text(context.l.keyLabel('${d.deviceKey}'), style: TextStyle(fontSize: 11, color: scheme.outline)),
                  ]),
                  if (d.status != null) ...[
                    const SizedBox(height: 4),
                    Wrap(spacing: 12, children: [
                      Text(
                          d.lastSeenAt == null
                              ? context.l.neverSeen
                              : context.l.lastSeenAt(_syncFmt.format(d.lastSeenAt!.toLocal())),
                          style: TextStyle(fontSize: 11, color: scheme.outline)),
                      if (d.appVersion != null)
                        Text(context.l.appVersionLabel(d.appVersion!),
                            style: TextStyle(fontSize: 11, color: scheme.outline)),
                    ]),
                  ],
                  if (d.lastPullAt != null || d.lastPushAt != null || d.pendingOrders != null || d.failedOrders != null) ...[
                    const SizedBox(height: 4),
                    Wrap(spacing: 12, children: [
                      if (d.lastPullAt != null)
                        Text(context.l.lastPull(_syncFmt.format(d.lastPullAt!.toLocal())),
                            style: TextStyle(fontSize: 11, color: scheme.outline)),
                      if (d.lastPushAt != null)
                        Text(context.l.lastPush(_syncFmt.format(d.lastPushAt!.toLocal())),
                            style: TextStyle(fontSize: 11, color: scheme.outline)),
                      if (d.pendingOrders != null)
                        Text(context.l.pendingOrders('${d.pendingOrders}'),
                            style: TextStyle(fontSize: 11, color: scheme.outline)),
                      if (d.failedOrders != null)
                        Text(context.l.failedOrders('${d.failedOrders}'),
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: d.failedOrders! > 0 ? FontWeight.w700 : FontWeight.w400,
                                color: d.failedOrders! > 0 ? Colors.red : scheme.outline)),
                    ]),
                  ],
                ],
              ),
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert),
              onSelected: (v) {
                if (v == 'edit') onEdit();
                if (v == 'toggle') onToggle();
                if (v == 'resetPin') onResetPin();
                if (v == 'sessions') onSessions();
                if (v == 'signOut') onSignOut();
                if (v == 'delete') onDelete();
                if (v == 'reissue') onReissue();
                if (v == 'revoke') onRevoke();
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'edit', child: Text(context.l.edit)),
                if (d.status != null) ...[
                  PopupMenuItem(value: 'reissue', child: Text(context.l.reissueCode)),
                  if (d.status != 'revoked')
                    PopupMenuItem(value: 'revoke', child: Text(context.l.revokeAction)),
                ],
                PopupMenuItem(value: 'toggle', child: Text(d.enabled ? 'Disable' : 'Enable')),
                PopupMenuItem(value: 'resetPin', child: Text(context.l.resetPin)),
                PopupMenuItem(value: 'sessions', child: Text(context.l.sessions)),
                PopupMenuItem(value: 'signOut', child: Text(context.l.signOutAction)),
                PopupMenuItem(value: 'delete',
                    child: Text(context.l.delete, style: TextStyle(color: Colors.red))),
              ],
            ),
          ],
        ),
    );
  }
}

final _syncFmt = DateFormat('yyyy-MM-dd HH:mm');

class _Badge extends StatelessWidget {
  final String label;
  final Color color;
  const _Badge(this.label, this.color);
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
        child: Text(label, style: TextStyle(fontSize: 10, color: color, fontWeight: FontWeight.w600)),
      );
}

// ── Sessions popup ───────────────────────────────────────────────────────────

class _DeviceSessionsDialog extends StatefulWidget {
  final Device device;
  const _DeviceSessionsDialog({required this.device});

  @override
  State<_DeviceSessionsDialog> createState() => _DeviceSessionsDialogState();
}

class _DeviceSessionsDialogState extends State<_DeviceSessionsDialog> {
  List<Map<String, dynamic>>? _sessions;
  bool _busy = false;
  final Set<String> _selected = {};

  static final _dtFmt = DateFormat('yyyy-MM-dd HH:mm');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      final items = await ApiClient().getDeviceSessions(widget.device.id, token: token);
      // Live session first, then most recently active; never-used sessions last.
      items.sort((a, b) {
        final aLatest = a['latest'] == true;
        final bLatest = b['latest'] == true;
        if (aLatest != bLatest) return aLatest ? -1 : 1;
        final aLs = a['lastSeenAt']?.toString();
        final bLs = b['lastSeenAt']?.toString();
        if (aLs == null && bLs == null) return 0;
        if (aLs == null) return 1;
        if (bLs == null) return -1;
        return bLs.compareTo(aLs);
      });
      if (mounted) {
        setState(() {
          _sessions = items;
          _selected.retainWhere((ref) => items.any((s) => s['ref'].toString() == ref));
        });
      }
    } on ApiException catch (e) {
      if (mounted) { Navigator.of(context).pop(); showErrorDialogLater(context, e.message); }
    } catch (e) {
      if (mounted) { Navigator.of(context).pop(); showErrorDialogLater(context, e.toString()); }
    }
  }

  Future<void> _disconnect(String ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.l.disconnectSessionQ),
        content: Text(context.l.terminalSignOutNote),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(context.l.cancel)),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(context.l.disconnect),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final token = context.read<AuthState>().token;
    if (token == null) return;
    setState(() => _busy = true);
    try {
      await ApiClient().deleteDeviceSession(widget.device.id, ref, token: token);
      await _load();
    } on ApiException catch (e) {
      if (mounted) showErrorDialog(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disconnectSelected() async {
    final refs = _selected.toList();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.l.disconnectSelectedQ),
        content: Text('Disconnect ${refs.length} session(s)? Those kiosks will get signed out and need to log in again on their next action.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(context.l.cancel)),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(context.l.disconnect),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final token = context.read<AuthState>().token;
    if (token == null) return;
    setState(() => _busy = true);
    try {
      final n = await ApiClient().deleteDeviceSessions(widget.device.id, refs, token: token);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l.disconnectedN('$n'))),
        );
      }
      _selected.clear();
      await _load();
    } on ApiException catch (e) {
      if (mounted) showErrorDialog(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signOutAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.l.signOutAllQ),
        content: Text(context.l.signOutDeviceEverywhereQ(widget.device.displayName)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(context.l.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(context.l.signOutAll)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final token = context.read<AuthState>().token;
    if (token == null) return;
    setState(() => _busy = true);
    try {
      final n = await ApiClient().signOutDevice(widget.device.id, token: token);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(n > 0 ? 'Signed out $n session(s).' : 'No active session.')),
        );
      }
      await _load();
    } on ApiException catch (e) {
      if (mounted) showErrorDialog(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dialogWidth = (MediaQuery.of(context).size.width * 0.7).clamp(500.0, 820.0);
    final dialogHeight = (MediaQuery.of(context).size.height * 0.6).clamp(260.0, 520.0);
    return AlertDialog(
      title: Text(context.l.sessionsOf(widget.device.displayName)),
      content: SizedBox(
        width: dialogWidth,
        child: _sessions == null
            ? const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))
            : _sessions!.isEmpty
                ? Padding(padding: EdgeInsets.all(16), child: Text(context.l.noActiveSessions))
                : ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: dialogHeight),
                    child: SingleChildScrollView(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(minWidth: dialogWidth),
                          child: DataTable(
                            columnSpacing: 16,
                            columns: [
                              DataColumn(
                                label: Checkbox(
                                  value: _selected.isNotEmpty && _selected.length == _sessions!.length,
                                  tristate: true,
                                  onChanged: _busy
                                      ? null
                                      : (_) => setState(() {
                                            if (_selected.length == _sessions!.length) {
                                              _selected.clear();
                                            } else {
                                              _selected
                                                ..clear()
                                                ..addAll(_sessions!.map((s) => s['ref'].toString()));
                                            }
                                          }),
                                ),
                              ),
                              const DataColumn(label: Text('')),
                              DataColumn(label: Text(context.l.terminal)),
                              DataColumn(label: Text(context.l.branch)),
                              DataColumn(label: Text(context.l.appVersion)),
                              DataColumn(label: Text(context.l.created)),
                              DataColumn(label: Text(context.l.lastSeen)),
                              const DataColumn(label: Text('')),
                            ],
                            rows: _sessions!.map((s) {
                              final isLatest = s['latest'] == true;
                              final created = s['createdAt'] != null
                                  ? _dtFmt.format(DateTime.parse(s['createdAt'].toString()).toLocal())
                                  : '—';
                              final lastSeen = s['lastSeenAt'] != null
                                  ? _dtFmt.format(DateTime.parse(s['lastSeenAt'].toString()).toLocal())
                                  : 'Never used';
                              final ref = s['ref'].toString();
                              return DataRow(cells: [
                                DataCell(Checkbox(
                                  value: _selected.contains(ref),
                                  onChanged: _busy
                                      ? null
                                      : (v) => setState(() {
                                            if (v == true) {
                                              _selected.add(ref);
                                            } else {
                                              _selected.remove(ref);
                                            }
                                          }),
                                )),
                                DataCell(isLatest ? const _Badge('Current', Colors.green) : const SizedBox.shrink()),
                                DataCell(Text(sessionInfoText(s['info']))),
                                DataCell(Text(s['storeName']?.toString() ?? '—')),
                                DataCell(Text(s['appVersion']?.toString() ?? '—')),
                                DataCell(Text(created)),
                                DataCell(Text(lastSeen)),
                                DataCell(IconButton(
                                  icon: const Icon(Icons.link_off, size: 18),
                                  tooltip: context.l.disconnect,
                                  onPressed: _busy ? null : () => _disconnect(ref),
                                )),
                              ]);
                            }).toList(),
                          ),
                        ),
                      ),
                    ),
                  ),
      ),
      actions: [
        TextButton.icon(
          onPressed: _busy || _selected.isEmpty ? null : _disconnectSelected,
          icon: const Icon(Icons.link_off, size: 16),
          label: Text(context.l.disconnectSelected + (_selected.isEmpty ? '' : ' (${_selected.length})')),
        ),
        TextButton.icon(
          onPressed: _busy || (_sessions?.isEmpty ?? true) ? null : _signOutAll,
          icon: const Icon(Icons.logout, size: 16),
          label: Text(context.l.signOutAll),
        ),
        FilledButton(onPressed: () => Navigator.pop(context), child: Text(context.l.close)),
      ],
    );
  }
}

Widget _statusBadge(BuildContext context, String status) {
  final l = context.l;
  switch (status) {
    case 'active':
      return _Badge(l.statusActive, Colors.green);
    case 'not_activated':
      return _Badge(l.statusNotActivated, Colors.orange);
    case 'revoked':
      return _Badge(l.statusRevoked, Colors.red);
    default:
      return _Badge(l.statusDisabled, Colors.grey);
  }
}

class _AddTerminalDialog extends StatefulWidget {
  final List<Store> stores;
  const _AddTerminalDialog({required this.stores});

  @override
  State<_AddTerminalDialog> createState() => _AddTerminalDialogState();
}

class _AddTerminalDialogState extends State<_AddTerminalDialog> {
  late Store? _store = widget.stores.length == 1 ? widget.stores.first : null;
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.l.addPosTerminal),
      content: SizedBox(
        width: 340,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<Store>(
            initialValue: _store,
            decoration: InputDecoration(labelText: context.l.branch),
            items: [
              for (final s in widget.stores) DropdownMenuItem(value: s, child: Text(s.name)),
            ],
            onChanged: (v) => setState(() => _store = v),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _name,
            decoration: InputDecoration(labelText: context.l.terminalName),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(context.l.cancel)),
        FilledButton(
          onPressed: _store == null
              ? null
              : () => Navigator.pop(context, (store: _store!, name: _name.text.trim())),
          child: Text(context.l.next),
        ),
      ],
    );
  }
}
