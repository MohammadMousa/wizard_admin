import '../l10n/l10n_ext.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/branch_group.dart';
import '../models/role.dart';
import '../models/store.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import 'error_dialog.dart';
import '../utils/role_labels.dart';

/// Roles given to one person (an account or an employee). Adding and removing
/// save at once, because the server answers with the person's updated list.
class PersonRolesSection extends StatefulWidget {
  /// 'users' for accounts, 'employees' for POS employees.
  final String kind;

  /// Null while the person is still being created: roles are then only held in
  /// [pending] (owned by the form) and given by [givePendingRoles] after save.
  final int? personId;
  final List<RoleAssignment>? pending;

  /// False disables "Add role" (shown with [disabledHint]).
  final bool canAdd;
  final String? disabledHint;

  /// Line shown above the list.
  final String note;
  const PersonRolesSection({
    super.key,
    required this.kind,
    this.personId,
    this.pending,
    this.canAdd = true,
    this.disabledHint,
    this.note = 'Permissions add up across all roles.',
  });

  @override
  State<PersonRolesSection> createState() => _PersonRolesSectionState();
}

/// Gives the roles chosen on a new person's form. Returns an error text naming
/// every role the server refused, or null when all were given.
Future<String?> givePendingRoles(
    String kind, int personId, List<RoleAssignment> pending, String token) async {
  final failures = <String>[];
  for (final a in pending) {
    try {
      await ApiClient().addPersonRole(kind, personId,
          roleId: a.roleId, scopeType: a.scopeType, scopeId: a.scopeId, token: token);
    } on ApiException catch (e) {
      failures.add('${a.roleName ?? 'Role #${a.roleId}'}: ${e.message}');
    }
  }
  if (failures.isEmpty) return null;
  return 'The account was saved, but these roles could not be given. '
      'Open it again to add them.\n${failures.join('\n')}';
}

// These can never be given through the roles calls.
const _kNotGivable = {'ORGANIZATION_OWNER', 'SUPER_ADMIN', 'KIOSK'};

class _PersonRolesSectionState extends State<PersonRolesSection> {
  List<RoleAssignment>? _assignments;
  List<RoleInfo> _roles = [];
  List<Store> _stores = [];
  List<BranchGroup> _groups = [];
  bool _loading = true;
  String? _error;

  bool get _isUser => widget.kind == 'users';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  String? get _token => context.read<AuthState>().token;

  Future<void> _load() async {
    final token = _token;
    if (token == null) return;
    try {
      final api = ApiClient();
      final id = widget.personId;
      final results = await Future.wait([
        id == null
            ? Future.value(widget.pending ?? <RoleAssignment>[])
            : api.getPersonRoles(widget.kind, id, token: token),
        api.getRoles(token),
        api.getAdminStores(token),
        api.getBranchGroups(token),
      ]);
      if (!mounted) return;
      setState(() {
        _assignments = results[0] as List<RoleAssignment>;
        _roles = results[1] as List<RoleInfo>;
        _stores = results[2] as List<Store>;
        _groups = results[3] as List<BranchGroup>;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    }
  }

  String _scopeLabel(RoleAssignment a) {
    switch (a.scopeType) {
      case 'COMPANY':
        return 'Company';
      case 'BRANCH_GROUP':
        final g = _groups.where((g) => g.id == a.scopeId);
        return 'Branch group: ${g.isEmpty ? '#${a.scopeId}' : g.first.name}';
      default:
        final s = _stores.where((s) => s.id == a.scopeId);
        return 'Branch: ${s.isEmpty ? '#${a.scopeId}' : s.first.name}';
    }
  }

  Future<void> _remove(RoleAssignment a) async {
    final token = _token;
    if (token == null) return;
    if (widget.personId == null) {
      setState(() => widget.pending?.remove(a));
      return;
    }
    try {
      final list = await ApiClient().removePersonRole(widget.kind, widget.personId!, a, token: token);
      if (mounted) setState(() => _assignments = list);
    } on ApiException catch (e) {
      if (mounted) showErrorDialog(context, e.message);
    }
  }

  Future<void> _add() async {
    final givable = _roles.where((r) => !(r.builtIn && _kNotGivable.contains(r.name))).toList();
    final picked = await showDialog<_NewAssignment>(
      context: context,
      builder: (_) => _AddRoleDialog(
        roles: givable,
        stores: _stores,
        groups: _groups,
        allowCompany: _isUser,
      ),
    );
    if (picked == null || !mounted) return;
    final token = _token;
    if (token == null) return;
    if (widget.personId == null) {
      final dup = widget.pending?.any((a) =>
              a.roleId == picked.roleId &&
              a.scopeType == picked.scopeType &&
              a.scopeId == picked.scopeId) ??
          false;
      if (!dup) {
        final name = _roles.where((r) => r.id == picked.roleId).map((r) => r.name).firstOrNull;
        setState(() => widget.pending?.add(RoleAssignment(
            roleId: picked.roleId,
            roleName: name,
            scopeType: picked.scopeType,
            scopeId: picked.scopeId)));
      }
      return;
    }
    try {
      final list = await ApiClient().addPersonRole(widget.kind, widget.personId!,
          roleId: picked.roleId, scopeType: picked.scopeType, scopeId: picked.scopeId, token: token);
      if (mounted) setState(() => _assignments = list);
    } on ApiException catch (e) {
      if (mounted) showErrorDialog(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (_loading) return const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator());
    if (_error != null) {
      return Text(_error!, style: TextStyle(color: scheme.error));
    }
    final list = _assignments ?? const <RoleAssignment>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Expanded(
            child: Text(widget.note,
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          ),
          OutlinedButton.icon(
            onPressed: widget.canAdd ? _add : null,
            icon: const Icon(Icons.add, size: 18),
            label: Text(context.l.addRole),
          ),
        ]),
        if (!widget.canAdd && widget.disabledHint != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(widget.disabledHint!,
                style: TextStyle(fontSize: 12, color: scheme.outline)),
          ),
        const SizedBox(height: 8),
        if (list.isEmpty)
          Text(widget.personId == null
                  ? 'No roles chosen. They are given when you save.'
                  : 'No roles given yet.', style: TextStyle(color: scheme.outline))
        else
          for (final a in list)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
              decoration: BoxDecoration(
                border: Border.all(color: scheme.outlineVariant),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(children: [
                Expanded(
                  child: Text.rich(TextSpan(children: [
                    TextSpan(
                        text: a.roleName ?? 'Role #${a.roleId}',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    TextSpan(
                        text: '   ${_scopeLabel(a)}',
                        style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
                  ])),
                ),
                IconButton(
                  tooltip: context.l.takeAway,
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => _remove(a),
                ),
              ]),
            ),
      ],
    );
  }
}

class _NewAssignment {
  final int roleId;
  final String scopeType;
  final int scopeId;
  const _NewAssignment(this.roleId, this.scopeType, this.scopeId);
}

class _AddRoleDialog extends StatefulWidget {
  final List<RoleInfo> roles;
  final List<Store> stores;
  final List<BranchGroup> groups;
  final bool allowCompany;
  const _AddRoleDialog({
    required this.roles,
    required this.stores,
    required this.groups,
    required this.allowCompany,
  });

  @override
  State<_AddRoleDialog> createState() => _AddRoleDialogState();
}

class _AddRoleDialogState extends State<_AddRoleDialog> {
  int? _roleId;
  late String _scopeType = widget.allowCompany ? 'COMPANY' : 'BRANCH';
  int? _targetId;

  @override
  Widget build(BuildContext context) {
    final needsTarget = _scopeType != 'COMPANY';
    final ready = _roleId != null && (!needsTarget || _targetId != null);
    return AlertDialog(
      title: Text(context.l.addRole),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<int>(
              initialValue: _roleId,
              isExpanded: true,
              decoration: InputDecoration(labelText: context.l.role),
              items: [
                for (final r in widget.roles)
                  DropdownMenuItem(value: r.id, child: Text(r.builtIn ? roleDisplayName(r.name, context.l) : r.name)),
              ],
              onChanged: (v) => setState(() => _roleId = v),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _scopeType,
              decoration: InputDecoration(labelText: context.l.scope),
              items: [
                if (widget.allowCompany)
                  DropdownMenuItem(value: 'COMPANY', child: Text(context.l.company)),
                if (widget.groups.isNotEmpty)
                  DropdownMenuItem(value: 'BRANCH_GROUP', child: Text(context.l.branchGroupLabel)),
                DropdownMenuItem(value: 'BRANCH', child: Text(context.l.branch)),
              ],
              onChanged: (v) => setState(() {
                _scopeType = v!;
                _targetId = null;
              }),
            ),
            if (needsTarget) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                key: ValueKey(_scopeType),
                initialValue: _targetId,
                isExpanded: true,
                decoration: InputDecoration(
                    labelText: _scopeType == 'BRANCH' ? 'Branch' : 'Branch group',),
                items: _scopeType == 'BRANCH'
                    ? [for (final s in widget.stores) DropdownMenuItem(value: s.id, child: Text(s.name))]
                    : [for (final g in widget.groups) DropdownMenuItem(value: g.id, child: Text(g.name))],
                onChanged: (v) => setState(() => _targetId = v),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(context.l.cancel)),
        FilledButton(
          onPressed: ready
              ? () => Navigator.pop(context, _NewAssignment(_roleId!, _scopeType, needsTarget ? _targetId! : 0))
              : null,
          child: Text(context.l.add),
        ),
      ],
    );
  }
}
