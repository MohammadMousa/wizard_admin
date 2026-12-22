import '../l10n/l10n_ext.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:flutter/material.dart';
import '../utils/locale_format.dart';
import 'package:provider/provider.dart';

import '../models/employee.dart';
import '../models/store.dart';
import '../models/role.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../widgets/form_page.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/person_roles_section.dart';
import '../widgets/resource_picker_modal.dart';
import '../widgets/error_dialog.dart';
import '../utils/role_labels.dart';

const _kAssignablePosRoles = ['CASHIER', 'OPERATOR', 'BRANCH_ADMIN'];
const _kGenders = ['MALE', 'FEMALE'];

class EmployeeEditScreen extends StatefulWidget {
  final Employee? employee;
  const EmployeeEditScreen({super.key, this.employee});

  @override
  State<EmployeeEditScreen> createState() => _EmployeeEditScreenState();
}

class _EmployeeEditScreenState extends State<EmployeeEditScreen> {
  /// With the permission to give roles, roles are managed in the roles list
  /// instead of the single role dropdown: saved at once for an existing
  /// employee, given right after saving for a new one.
  bool get _roleListMode => context.read<AuthState>().hasPermission('ASSIGN_ROLES');
  final List<RoleAssignment> _pendingRoles = [];

  bool get _isCreate => widget.employee == null;

  // Org-wide asset bucket for avatar uploads — same real org slug the
  // branch picker below is already fetching, same mechanism landing pages
  // use for global (no-branch) resource scope.
  String? get _orgSlug => _stores?.firstOrNull?.orgSlug;

  final _username = TextEditingController();
  final _pinCode = TextEditingController();
  final _firstName = TextEditingController();
  final _lastName = TextEditingController();
  final _nameAr = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  final _notes = TextEditingController();

  static final _dateFmt = DateFormat('yyyy-MM-dd');

  String? _role; // null = no POS role assigned
  String? _gender;
  DateTime? _birthDate;
  DateTime? _hiredAt;
  bool _enabled = true;
  bool _obscurePin = true;
  int? _avatarResourceId;

  List<Store>? _stores;
  List<int> _selectedBranchIds = [];
  List<int> _originalBranchIds = [];
  bool _loadingStores = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.employee;
    if (e != null) {
      _username.text = e.username;
      _firstName.text = e.firstName ?? '';
      _lastName.text = e.lastName ?? '';
      _nameAr.text = e.nameAr ?? '';
      _email.text = e.email ?? '';
      _phone.text = e.phone ?? '';
      _address.text = e.address ?? '';
      _notes.text = e.notes ?? '';
      _role = e.roleName;
      _gender = e.gender;
      _enabled = e.enabled;
      _avatarResourceId = e.avatarResourceId;
      _birthDate = e.birthDate != null ? DateTime.tryParse(e.birthDate!) : null;
      _hiredAt = e.hiredAt != null ? DateTime.tryParse(e.hiredAt!) : null;
      _selectedBranchIds = List.of(e.branchIds);
      _originalBranchIds = List.of(e.branchIds);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadStores());
  }

  @override
  void dispose() {
    _username.dispose();
    _pinCode.dispose();
    _firstName.dispose();
    _lastName.dispose();
    _nameAr.dispose();
    _email.dispose();
    _phone.dispose();
    _address.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _loadStores() async {
    final token = context.read<AuthState>().token;
    if (token == null) {
      setState(() => _loadingStores = false);
      return;
    }
    try {
      final stores = await ApiClient().getStoresForPicker(token);
      if (mounted)
        setState(() {
          _stores = stores;
          _loadingStores = false;
        });
    } on ApiException catch (_) {
      if (mounted) setState(() => _loadingStores = false);
    }
  }

  Future<void> _pickBirthDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthDate ?? DateTime(2000),
      firstDate: DateTime(1940),
      lastDate: DateTime.now(),
    );
    if (picked != null) setState(() => _birthDate = picked);
  }

  Future<void> _pickHiredAt() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _hiredAt ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _hiredAt = picked);
  }

  Future<void> _pickAvatar() async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    final orgSlug = _orgSlug;
    if (orgSlug == null) {
      showErrorDialog(context, 'No organization found for this account');
      return;
    }
    final result = await showImageSourcePicker(
      context,
      orgSlug: orgSlug,
      token: token,
      entityType: 'employee',
    );
    if (result == null || !mounted) return;
    setState(() => _avatarResourceId = result.resourceId);
  }

  Future<void> _save() async {
    final username = _username.text.trim();
    if (username.isEmpty) {
      setState(() => _error = 'Username is required.');
      return;
    }
    if (_isCreate && _pinCode.text.trim().length != 6) {
      setState(() => _error = 'PIN must be exactly 6 digits');
      return;
    }
    if (!_isCreate && _pinCode.text.trim().isNotEmpty && _pinCode.text.trim().length != 6) {
      setState(() => _error = 'PIN must be exactly 6 digits');
      return;
    }
    if (_role != null && !_roleListMode && _selectedBranchIds.isEmpty) {
      setState(
        () => _error = 'At least one branch is required when assigning a role.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final token = context.read<AuthState>().token;
    if (token == null) {
      setState(() {
        _saving = false;
        _error = 'Not logged in.';
      });
      return;
    }
    final roleStoreId = _selectedBranchIds.isNotEmpty
        ? _selectedBranchIds.first
        : null;
    try {
      final api = ApiClient();
      int employeeId;
      if (_isCreate) {
        employeeId = await api.createEmployee({
          'username': username,
          'pinCode': _pinCode.text.trim(),
          'enabled': _enabled,
          if (_firstName.text.trim().isNotEmpty)
            'firstName': _firstName.text.trim(),
          if (_lastName.text.trim().isNotEmpty)
            'lastName': _lastName.text.trim(),
          if (_nameAr.text.trim().isNotEmpty) 'nameAr': _nameAr.text.trim(),
          if (_gender != null) 'gender': _gender,
          if (_birthDate != null) 'birthDate': _dateFmt.format(_birthDate!),
          if (_email.text.trim().isNotEmpty) 'email': _email.text.trim(),
          if (_phone.text.trim().isNotEmpty) 'phone': _phone.text.trim(),
          if (_hiredAt != null) 'hiredAt': _dateFmt.format(_hiredAt!),
          if (_address.text.trim().isNotEmpty) 'address': _address.text.trim(),
          if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
          if (_avatarResourceId != null) 'avatarResourceId': _avatarResourceId,
          if (_role != null) 'role': _role,
          if (roleStoreId != null) 'storeId': roleStoreId,
        }, token: token);
      } else {
        employeeId = widget.employee!.id;
        await api.patchEmployee(employeeId, {
          'enabled': _enabled,
          'firstName': _firstName.text.trim().isNotEmpty
              ? _firstName.text.trim()
              : null,
          'lastName': _lastName.text.trim().isNotEmpty
              ? _lastName.text.trim()
              : null,
          'nameAr': _nameAr.text.trim(),
          'gender': _gender,
          if (_birthDate != null) 'birthDate': _dateFmt.format(_birthDate!),
          'email': _email.text.trim().isNotEmpty ? _email.text.trim() : null,
          'phone': _phone.text.trim().isNotEmpty ? _phone.text.trim() : null,
          if (_hiredAt != null) 'hiredAt': _dateFmt.format(_hiredAt!),
          'address': _address.text.trim().isNotEmpty
              ? _address.text.trim()
              : null,
          'notes': _notes.text.trim().isNotEmpty ? _notes.text.trim() : null,
          if (_avatarResourceId != null) 'avatarResourceId': _avatarResourceId,
          if (_pinCode.text.trim().isNotEmpty) 'pinCode': _pinCode.text.trim(),
          if (_role != null && !_roleListMode) ...{'role': _role, 'storeId': roleStoreId},
        }, token: token);
      }
      if (_isCreate && _pendingRoles.isNotEmpty) {
        final problem = await givePendingRoles('employees', employeeId, _pendingRoles, token);
        if (problem != null && mounted) await showErrorDialog(context, problem);
      }
      // Sync branch assignments (INSERT IGNORE server-side, so re-adding the
      // role's own store here is harmless).
      final added = _selectedBranchIds.where(
        (id) => !_originalBranchIds.contains(id),
      );
      final removed = _originalBranchIds.where(
        (id) => !_selectedBranchIds.contains(id),
      );
      await Future.wait([
        ...added.map(
          (id) => api.addEmployeeStore(employeeId, id, token: token),
        ),
        ...removed.map(
          (id) => api.removeEmployeeStore(employeeId, id, token: token),
        ),
      ]);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted)
        setState(() {
          _error = e.message;
          _saving = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      showErrorDialogLater(context, _error!);
      _error = null;
    }
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSidebar(currentRoute: Routes.employees),
          Expanded(
            child: Column(
              children: [
                FormPageHeader(
                  title: _isCreate ? 'New Employee' : 'Edit Employee',
                  badge: (!_isCreate && (widget.employee?.isLocked ?? false))
                      ? Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.red.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            context.l.lockedUntilAt(timeLabel(widget.employee!.lockedUntil!.toLocal(), languageOf(context))),
                            style: const TextStyle(
                                fontSize: 11, color: Colors.red, fontWeight: FontWeight.w600),
                          ),
                        )
                      : null,
                  showSave: !_loadingStores,
                  saving: _saving,
                  onSave: _save,
                ),
                Expanded(
                  child: _loadingStores
                      ? const Center(child: CircularProgressIndicator())
                      : FormPageBody(
                          children: [
                                  PersonAvatar(
                                    avatarId: _avatarResourceId,
                                    onPick: _pickAvatar,
                                    onRemove: () => setState(() => _avatarResourceId = null),
                                  ),
                                  const SizedBox(height: 24),
                                  FormSectionLabel('Credentials'),
                                  const SizedBox(height: 8),
                                  TextField(
                                    controller: _username,
                                    enabled: _isCreate,
                                    autocorrect: false,
                                    decoration: InputDecoration(
                                      labelText: context.l.usernameReq,
                                      prefixIcon: Icon(Icons.person_outline),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  TextField(
                                    controller: _pinCode,
                                    obscureText: _obscurePin,
                                    keyboardType: TextInputType.number,
                                    maxLength: 6,
                                    decoration: InputDecoration(
                                      labelText: _isCreate
                                          ? 'PIN code *'
                                          : 'New PIN (leave blank to keep)',
                                      counterText: '',
                                      prefixIcon: const Icon(
                                        Icons.pin_outlined,
                                      ),
                                      suffixIcon: IconButton(
                                        icon: Icon(
                                          _obscurePin
                                              ? Icons.visibility_outlined
                                              : Icons.visibility_off_outlined,
                                        ),
                                        onPressed: () => setState(
                                          () => _obscurePin = !_obscurePin,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 20),
                                  SwitchListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(context.l.enabled),
                                    subtitle: Text(
                                      _enabled
                                          ? 'Can sign in to POS'
                                          : 'Sign-in disabled',
                                    ),
                                    value: _enabled,
                                    onChanged: (v) =>
                                        setState(() => _enabled = v),
                                  ),
                                  const Divider(height: 32),
                                  FormSectionLabel('Role & Branches'),
                                  const SizedBox(height: 12),
                                  if (_roleListMode)
                                    PersonRolesSection(
                                        kind: 'employees',
                                        personId: widget.employee?.id,
                                        pending: _isCreate ? _pendingRoles : null)
                                  else
                                  DropdownButtonFormField<String?>(
                                    value: _role,
                                    decoration: InputDecoration(
                                      labelText: context.l.role,
                                      prefixIcon: Icon(Icons.badge_outlined),
                                    ),
                                    items: [
                                      DropdownMenuItem<String?>(
                                        value: null,
                                        child: Text(context.l.noRoleAssigned),
                                      ),
                                      ..._kAssignablePosRoles.map(
                                        (r) => DropdownMenuItem(
                                          value: r,
                                          child: Text(roleDisplayName(r, context.l)),
                                        ),
                                      ),
                                    ],
                                    onChanged: (v) => setState(() => _role = v),
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    'Branches',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      for (final id in _selectedBranchIds)
                                        InputChip(
                                          label: Text(_storeName(id)),
                                          onDeleted: () => setState(
                                            () => _selectedBranchIds.remove(id),
                                          ),
                                        ),
                                      _AddBranchButton(
                                        stores: (_stores ?? [])
                                            .where(
                                              (s) => !_selectedBranchIds
                                                  .contains(s.id),
                                            )
                                            .toList(),
                                        onSelected: (id) => setState(
                                          () => _selectedBranchIds.add(id),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const Divider(height: 32),
                                  FormSectionLabel('Personal Info'),
                                  const SizedBox(height: 12),
                                  Row(children: [
                                    Expanded(
                                      child: TextField(
                                        controller: _firstName,
                                        decoration: InputDecoration(labelText: context.l.firstName),
                                      ),
                                    ),
                                    const SizedBox(width: 16),
                                    Expanded(
                                      child: TextField(
                                        controller: _lastName,
                                        decoration: InputDecoration(labelText: context.l.lastName),
                                      ),
                                    ),
                                  ]),
                                  const SizedBox(height: 12),
                                  TextField(
                                    controller: _nameAr,
                                    maxLength: 200,
                                    textDirection: TextDirection.rtl,
                                    decoration: InputDecoration(
                                      labelText: context.l.fullNameArOptional,
                                      counterText: '',
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  DropdownButtonFormField<String?>(
                                    value: _gender,
                                    decoration: InputDecoration(
                                      labelText: context.l.gender,
                                      prefixIcon: Icon(Icons.wc_outlined),
                                    ),
                                    items: [
                                      DropdownMenuItem<String?>(
                                        value: null,
                                        child: Text(context.l.notSpecified),
                                      ),
                                      ..._kGenders.map(
                                        (g) => DropdownMenuItem(
                                          value: g,
                                          child: Text(
                                            g[0] + g.substring(1).toLowerCase(),
                                          ),
                                        ),
                                      ),
                                    ],
                                    onChanged: (v) =>
                                        setState(() => _gender = v),
                                  ),
                                  const SizedBox(height: 12),
                                  _DateField(
                                    label: context.l.birthDate,
                                    value: _birthDate,
                                    onTap: _pickBirthDate,
                                  ),
                                  const SizedBox(height: 12),
                                  TextField(
                                    controller: _email,
                                    keyboardType: TextInputType.emailAddress,
                                    decoration: InputDecoration(
                                      labelText: context.l.email,
                                      prefixIcon: Icon(Icons.email_outlined),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  TextField(
                                    controller: _phone,
                                    keyboardType: TextInputType.phone,
                                    decoration: InputDecoration(
                                      labelText: context.l.phone,
                                      prefixIcon: Icon(Icons.phone_outlined),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  _DateField(
                                    label: context.l.cashierSince,
                                    value: _hiredAt,
                                    onTap: _pickHiredAt,
                                  ),
                                  const SizedBox(height: 12),
                                  TextField(
                                    controller: _address,
                                    minLines: 2,
                                    maxLines: 4,
                                    decoration: InputDecoration(
                                      labelText: context.l.address,
                                      prefixIcon: Icon(
                                        Icons.location_on_outlined,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  TextField(
                                    controller: _notes,
                                    minLines: 2,
                                    maxLines: 4,
                                    decoration: InputDecoration(
                                      labelText: context.l.notes,
                                      prefixIcon: Icon(Icons.notes_outlined),
                                    ),
                                  ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _storeName(int id) {
    final match = (_stores ?? []).where((s) => s.id == id).firstOrNull;
    return match?.label() ?? '#$id';
  }
}

class _AddBranchButton extends StatelessWidget {
  final List<Store> stores;
  final ValueChanged<int> onSelected;
  const _AddBranchButton({required this.stores, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (stores.isEmpty) return const SizedBox.shrink();
    return PopupMenuButton<int>(
      onSelected: onSelected,
      itemBuilder: (_) => stores
          .map((s) => PopupMenuItem(value: s.id, child: Text(s.label())))
          .toList(),
      child: Chip(
        avatar: Icon(Icons.add, size: 18, color: scheme.primary),
        label: Text(context.l.addBranch),
        backgroundColor: scheme.surfaceContainerHighest,
      ),
    );
  }
}

class _DateField extends StatelessWidget {
  final String label;
  final DateTime? value;
  final VoidCallback onTap;
  
  const _DateField({
    required this.label,
    required this.value,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: const Icon(Icons.calendar_today_outlined),
        ),
        child: Text(value != null ? dayLabel(value!, languageOf(context)) : context.l.notSet),
      ),
    );
  }
}

