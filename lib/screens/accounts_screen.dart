import '../l10n/l10n_ext.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/account_user.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/error_dialog.dart';
import '../widgets/framed_card.dart';

class AccountsScreen extends StatefulWidget {
  const AccountsScreen({super.key});

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  List<AccountUser>? _accounts;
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
      // Accounts always shows the `users` table only — SUPER_ADMIN,
      // ORGANIZATION_OWNER, BRANCH_ADMIN, OPERATOR. KIOSK devices and
      // CASHIER/employee-level staff live in separate tables now
      // (see Devices / Employees screens), so there's no role filter here.
      final list = await ApiClient().getAdminAccounts(token);
      if (!mounted) return;
      setState(() { _accounts = list; _loading = false; });
    } on ApiException catch (e) {
      if (e.statusCode == 401) { _redirectLogin(); return; }
      if (mounted) setState(() { _error = e.message; _loading = false; });
    }
  }

  void _redirectLogin() {
    context.read<AuthState>().logout();
    Navigator.of(context).pushReplacementNamed(Routes.login);
  }

  Future<void> _toggleEnabled(AccountUser u) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      await ApiClient().patchAdminAccount(u.id, {'enabled': !u.enabled}, token: token);
      _load();
    } on ApiException catch (e) {
      if (mounted) showErrorDialog(context, e.message);
    }
  }

  Future<void> _delete(AccountUser u) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.l.deleteAccountQ),
        content: Text('Delete "${u.username}"? This cannot be undone.'),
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
      await ApiClient().deleteAdminAccount(u.id, token: token);
      _load();
    } on ApiException catch (e) {
      if (mounted) showErrorDialog(context, e.message);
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
          const AdminSidebar(currentRoute: Routes.accounts),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 24, pagePad(context), 8),
                  child: adaptiveRow(context,
                    children: [
                      Text(context.l.navAccounts,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      FilledButton.icon(
                        icon: const Icon(Icons.person_add_outlined, size: 18),
                        label: Text(context.l.newAccount),
                        onPressed: () => Navigator.of(context)
                            .pushNamed(Routes.accountEdit, arguments: null)
                            .then((_) => _load()),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _error != null
                          ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                              Text(_error!, style: TextStyle(color: scheme.error)),
                              const SizedBox(height: 16),
                              FilledButton(onPressed: _load, child: Text(context.l.retry)),
                            ]))
                          : _accounts == null || _accounts!.isEmpty
                              ? Center(child: Text(context.l.noAccounts))
                              : RefreshIndicator(
                                  onRefresh: _load,
                                  child: CardGrid(
                                    itemCount: _accounts!.length,
                                    itemBuilder: (_, i) => _AccountCard(
                                      account: _accounts![i],
                                      onEdit: () => Navigator.of(context)
                                          .pushNamed(Routes.accountEdit, arguments: _accounts![i])
                                          .then((_) => _load()),
                                      onToggle: () => _toggleEnabled(_accounts![i]),
                                      onDelete: () => _delete(_accounts![i]),
                                    ),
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


class _AccountCard extends StatelessWidget {
  final AccountUser account;
  final VoidCallback onEdit;
  final VoidCallback onToggle;
  final VoidCallback onDelete;

  const _AccountCard({required this.account, required this.onEdit,
      required this.onToggle, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final u = account;
    return FramedCard(
      child: Row(
          children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: scheme.primary.withValues(alpha: 0.15),
              foregroundImage: u.avatarResourceId == null
                  ? null
                  : NetworkImage(ApiClient().resourceUrl(u.avatarResourceId!)),
              onForegroundImageError: u.avatarResourceId == null ? null : (_, __) {},
              child: Text(u.initials, style: TextStyle(
                color: scheme.primary,
                fontWeight: FontWeight.w700, fontSize: 18,
              )),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text(u.username, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                    if (!u.enabled) _Badge('Disabled', Colors.grey),
                  ]),
                  if (u.displayName != u.username) ...[
                    const SizedBox(height: 2),
                    Text(u.displayName, style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
                  ],
                  const SizedBox(height: 4),
                  Wrap(spacing: 8, children: [
                    if (u.roleName != null)
                      Text(u.roleName!, style: TextStyle(fontSize: 12, color: scheme.primary,
                          fontWeight: FontWeight.w500)),
                    if (u.storeName != null)
                      Text(u.storeName!, style: TextStyle(fontSize: 12, color: scheme.outline)),
                    if (u.lastLoginAt != null)
                      Text('Last login: ${_fmtDate(u.lastLoginAt!)}',
                          style: TextStyle(fontSize: 11, color: scheme.outline)),
                  ]),
                ],
              ),
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert),
              onSelected: (v) {
                if (v == 'edit') onEdit();
                if (v == 'toggle') onToggle();
                if (v == 'delete') onDelete();
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'edit', child: Text(context.l.edit)),
                PopupMenuItem(value: 'toggle', child: Text(u.enabled ? 'Disable' : 'Enable')),
                PopupMenuItem(value: 'delete',
                    child: Text(context.l.delete, style: TextStyle(color: Colors.red))),
              ],
            ),
          ],
      ),
    );
  }

  String _fmtDate(String iso) {
    try {
      final dt = DateTime.parse(iso);
      return '${dt.year}-${dt.month.toString().padLeft(2,'0')}-${dt.day.toString().padLeft(2,'0')}';
    } catch (_) {
      return iso.length > 10 ? iso.substring(0, 10) : iso;
    }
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
