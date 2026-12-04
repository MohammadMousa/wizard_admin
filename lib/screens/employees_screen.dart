import '../l10n/l10n_ext.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/employee.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../widgets/account_sessions_dialog.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/reset_pin_dialog.dart';
import '../widgets/error_dialog.dart';
import '../widgets/framed_card.dart';
import '../utils/branch_names.dart';
import '../utils/role_labels.dart';
import '../utils/locale_format.dart';

class EmployeesScreen extends StatefulWidget {
  const EmployeesScreen({super.key});

  @override
  State<EmployeesScreen> createState() => _EmployeesScreenState();
}

class _EmployeesScreenState extends State<EmployeesScreen> {
  List<Employee>? _employees;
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
      await ApiClient().ensureBranchNames(token);
      final list = await ApiClient().getEmployees(token);
      if (!mounted) return;
      setState(() { _employees = list; _loading = false; });
    } on ApiException catch (e) {
      if (e.statusCode == 401) { _redirectLogin(); return; }
      if (mounted) setState(() { _error = e.message; _loading = false; });
    }
  }

  void _redirectLogin() {
    context.read<AuthState>().logout();
    Navigator.of(context).pushReplacementNamed(Routes.login);
  }

  Future<void> _toggleEnabled(Employee e) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      await ApiClient().patchEmployee(e.id, {'enabled': !e.enabled}, token: token);
      _load();
    } on ApiException catch (err) {
      if (mounted) showErrorDialog(context, err.message);
    }
  }

  Future<void> _resetPin(Employee e) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    final newPin = await showResetPinDialog(context, name: e.displayName);
    if (newPin == null || !mounted) return;
    try {
      await ApiClient().patchEmployee(e.id, {'pinCode': newPin}, token: token);
      _load();
    } on ApiException catch (err) {
      if (mounted) showErrorDialog(context, err.message);
    }
  }

  void _showSessions(Employee e) {
    showDialog<void>(
      context: context,
      builder: (_) => AccountSessionsDialog(
        title: context.l.sessionsOf(e.displayName),
        load: (t) => ApiClient().getEmployeeSessions(e.id, t),
        deleteOne: (ref, t) => ApiClient().deleteEmployeeSession(e.id, ref, t),
        deleteMany: (refs, t) => ApiClient().deleteEmployeeSessions(e.id, refs, t),
        signOutAll: (t) => ApiClient().signOutEmployee(e.id, token: t),
        noStoreText: context.l.noBranch,
        signOutQuestion: context.l.signOutEverywhereQ(e.displayName),
        disconnectNote: context.l.sessionSignOutNote,
      ),
    );
  }

  Future<void> _signOut(Employee e) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.l.signOutCashierQ),
        content: Text(context.l.signOutNameQ(e.displayName)),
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
      final n = await ApiClient().signOutEmployee(e.id, token: token);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(n > 0 ? context.l.cashierSignedOut : context.l.cashierNoSession)),
        );
      }
    } on ApiException catch (err) {
      if (mounted) showErrorDialog(context, err.message);
    }
  }

  Future<void> _delete(Employee e) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.l.deleteCashierQ),
        content: Text(context.l.deleteNameQ(e.displayName)),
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
      await ApiClient().deleteEmployee(e.id, token: token);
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
          const AdminSidebar(currentRoute: Routes.employees),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 24, pagePad(context), 8),
                  child: adaptiveRow(context,
                    children: [
                      Text(context.l.navCashiers,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      FilledButton.icon(
                        icon: const Icon(Icons.person_add_outlined, size: 18),
                        label: Text(context.l.newCashier),
                        onPressed: () => Navigator.of(context)
                            .pushNamed(Routes.employeeEdit, arguments: null)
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
                          : _employees == null || _employees!.isEmpty
                              ? Center(child: Text(context.l.noCashiers))
                              : RefreshIndicator(
                                  onRefresh: _load,
                                  child: CardGrid(
                                    itemCount: _employees!.length,
                                    itemBuilder: (_, i) => _EmployeeCard(
                                      employee: _employees![i],
                                      onEdit: () => Navigator.of(context)
                                          .pushNamed(Routes.employeeEdit, arguments: _employees![i])
                                          .then((_) => _load()),
                                      onToggle: () => _toggleEnabled(_employees![i]),
                                      onResetPin: () => _resetPin(_employees![i]),
                                      onSignOut: () => _signOut(_employees![i]),
                                      onSessions: context.watch<AuthState>().apiLevel >= 3
                                          ? () => _showSessions(_employees![i])
                                          : null,
                                      onDelete: () => _delete(_employees![i]),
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

class _EmployeeCard extends StatelessWidget {
  final Employee employee;
  final VoidCallback onEdit;
  final VoidCallback onToggle;
  final VoidCallback onResetPin;
  final VoidCallback onSignOut;
  /// Null when the backend is below api level 3 (no sessions API).
  final VoidCallback? onSessions;
  final VoidCallback onDelete;

  const _EmployeeCard({
    required this.employee,
    required this.onEdit,
    required this.onToggle,
    required this.onResetPin,
    required this.onSignOut,
    this.onSessions,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final e = employee;
    return FramedCard(
      child: Row(
          children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: scheme.primary.withValues(alpha: 0.15),
              child: Text(e.initials,
                  style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w700, fontSize: 18)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text(e.displayName, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                    if (!e.enabled) ...[
                        _Badge(context.l.disabled, Colors.grey),
                    ],
                    if (e.isLocked) ...[
                        _Badge(
                          context.l.lockedUntil(numericDateTime(e.lockedUntil!.toLocal())),
                          Colors.red),
                    ],
                  ]),
                  if (e.displayName != e.username) ...[
                    const SizedBox(height: 2),
                    Text('@${e.username}', style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
                  ],
                  const SizedBox(height: 4),
                  Wrap(spacing: 8, children: [
                    if (e.roleName != null)
                      Text(roleDisplayName(e.roleName, context.l), style: TextStyle(fontSize: 12, color: scheme.primary,
                          fontWeight: FontWeight.w500)),
                    if (e.storeName != null || e.storeId != null)
                      Text(branchName(e.storeName, id: e.storeId), style: TextStyle(fontSize: 12, color: scheme.outline)),
                    if (e.phone != null && e.phone!.isNotEmpty)
                      Text(e.phone!, style: TextStyle(fontSize: 12, color: scheme.outline)),
                  ]),
                ],
              ),
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert),
              onSelected: (v) {
                if (v == 'edit') onEdit();
                if (v == 'toggle') onToggle();
                if (v == 'resetPin') onResetPin();
                if (v == 'signOut') onSignOut();
                if (v == 'sessions') onSessions?.call();
                if (v == 'delete') onDelete();
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'edit', child: Text(context.l.edit)),
                PopupMenuItem(value: 'toggle', child: Text(e.enabled ? context.l.disableAction : context.l.enableAction)),
                PopupMenuItem(value: 'resetPin', child: Text(context.l.resetPin)),
                if (onSessions != null)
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
