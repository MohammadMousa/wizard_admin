import '../l10n/l10n_ext.dart';
import 'package:flutter/material.dart';
import '../utils/locale_format.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/branch_group.dart';
import '../models/store.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/product_image.dart';
import '../widgets/resource_picker_modal.dart';
import '../widgets/error_dialog.dart';

class StoreEditScreen extends StatefulWidget {
  final Store? store;
  const StoreEditScreen({super.key, required this.store});

  @override
  State<StoreEditScreen> createState() => _StoreEditScreenState();
}

class _StoreEditScreenState extends State<StoreEditScreen> {
  bool get _isCreate => widget.store == null;

  late final TextEditingController _nameArCtrl;
  late final TextEditingController _nameEnCtrl;
  late final TextEditingController _slugCtrl;
  final _shortCodeCtrl = TextEditingController();

  int? _imageResourceId;
  bool _active = true;
  bool _isPublic = true;

  List<BranchGroup> _branchGroups = [];
  int? _branchGroupId;

  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final s = widget.store;
    _nameArCtrl   = TextEditingController(text: s?.displayName?['ar'] ?? '');
    _nameEnCtrl   = TextEditingController(text: s?.displayName?['en'] ?? '');
    _slugCtrl     = TextEditingController(text: s?.name ?? '');
    _imageResourceId = s?.imageResourceId;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _nameArCtrl.dispose();
    _nameEnCtrl.dispose();
    _slugCtrl.dispose();
    _shortCodeCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final token = context.read<AuthState>().token;
    if (token == null) { setState(() => _loading = false); return; }
    final api = ApiClient();
    try {
      if (_isCreate) {
        final groups = await api.getBranchGroups(token);
        if (mounted) setState(() { _branchGroups = groups; _loading = false; });
      } else {
        final details = await api.getStoreAdminDetails(widget.store!.id, token: token);
        if (mounted && details != null) {
          setState(() {
            _slugCtrl.text     = details['name'] as String? ?? _slugCtrl.text;
            _shortCodeCtrl.text = details['shortCode'] as String? ?? '';
            _active   = details['active'] as bool? ?? true;
            _isPublic = details['publicFlag'] as bool? ?? true;
            final imgId = details['imageResourceId'];
            if (imgId != null) _imageResourceId = imgId as int;
            _loading = false;
          });
        } else if (mounted) {
          setState(() => _loading = false);
        }
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Suggests a code from the store name: initials of its words, or the first
  /// three letters of a single word. The user can edit it.
  String _suggestShortCode() {
    var base = _nameEnCtrl.text.trim();
    if (base.isEmpty || !RegExp(r'[A-Za-z0-9]').hasMatch(base)) base = _slugCtrl.text.trim();
    final words = base.split(RegExp(r'[^A-Za-z0-9]+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '';
    final code = words.length > 1
        ? words.map((w) => w[0]).join()
        : words.first.substring(0, words.first.length < 3 ? words.first.length : 3);
    final up = code.toUpperCase();
    return up.length > 10 ? up.substring(0, 10) : up;
  }

  Future<void> _pickImage() async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    final storeSlug = widget.store?.name ?? 'root';
    final result = await showImageSourcePicker(context,
        orgSlug: storeSlug, token: token, entityType: 'store');
    if (result == null || !mounted) return;
    setState(() => _imageResourceId = result.resourceId);
  }

  Future<void> _save() async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    final slug = _slugCtrl.text.trim();
    if (slug.isEmpty) { setState(() => _error = 'Slug is required.'); return; }
    setState(() { _saving = true; _error = null; });
    final api = ApiClient();
    try {
      if (_isCreate) {
        final newId = await api.createStore({
          'name': slug,
          'displayName': {'ar': _nameArCtrl.text.trim(), 'en': _nameEnCtrl.text.trim()},
          if (_branchGroupId != null) 'branchGroupId': _branchGroupId,
        }, token: token);
        await api.patchStore(newId, {
          'active': _active,
          'public': _isPublic,
          if (_shortCodeCtrl.text.trim().isNotEmpty) 'shortCode': _shortCodeCtrl.text.trim(),
          if (_imageResourceId != null) 'imageResourceId': _imageResourceId,
        }, token: token);
      } else {
        final body = <String, dynamic>{
          'displayName': {'ar': _nameArCtrl.text.trim(), 'en': _nameEnCtrl.text.trim()},
          'active': _active,
          'public': _isPublic,
          if (slug.isNotEmpty) 'name': slug,
          'shortCode': _shortCodeCtrl.text.trim(),
          if (_imageResourceId != null) 'imageResourceId': _imageResourceId,
        };
        await api.patchStore(widget.store!.id, body, token: token);
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() { _error = e.toString(); _saving = false; });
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
          const AdminSidebar(currentRoute: Routes.stores),
          Expanded(
            child: Column(
              children: [
                // Header bar
                Container(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 16, pagePad(context), 16),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.arrow_back),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 8),
                      Text(_isCreate ? 'New Store' : 'Edit Store',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      if (!_loading)
                        FilledButton(
                          onPressed: _saving ? null : _save,
                          child: _saving
                              ? const SizedBox(width: 18, height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2,
                                      color: Colors.white))
                              : Text(context.l.save),
                        ),
                    ],
                  ),
                ),
                // Form body
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : SingleChildScrollView(
                          padding: const EdgeInsets.all(24),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 540),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  // Avatar
                                  Center(
                                    child: GestureDetector(
                                      onTap: _pickImage,
                                      child: Stack(
                                        children: [
                                          ClipRRect(
                                            borderRadius: BorderRadius.circular(52),
                                            child: _imageResourceId != null
                                                ? ProductImage(imageResourceId: _imageResourceId,
                                                    width: 104, height: 104)
                                                : Container(
                                                    width: 104, height: 104,
                                                    color: scheme.surfaceContainerHighest,
                                                    child: Icon(Icons.storefront_outlined, size: 40,
                                                        color: scheme.onSurfaceVariant)),
                                          ),
                                          Positioned(
                                            bottom: 0, right: 0,
                                            child: CircleAvatar(radius: 16,
                                                backgroundColor: scheme.primary,
                                                child: Icon(Icons.edit, size: 16,
                                                    color: scheme.onPrimary)),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 28),

                                  Text(context.l.displayName, style: Theme.of(context).textTheme.titleSmall),
                                  const SizedBox(height: 8),
                                  TextField(
                                    controller: _nameArCtrl,
                                    textDirection: TextDirection.rtl,
                                    decoration: InputDecoration(
                                        labelText: context.l.arabicNameLabel,),
                                  ),
                                  const SizedBox(height: 10),
                                  ContentDirection(
                                    controller: _nameEnCtrl,
                                    builder: (_, dir) => TextField(
                                      controller: _nameEnCtrl,
                                      textDirection: dir,
                                      decoration: InputDecoration(
                                          labelText: context.l.englishLabel,),
                                    ),
                                  ),
                                  const SizedBox(height: 20),

                                  Text(context.l.branchSlug,
                                      style: Theme.of(context).textTheme.titleSmall),
                                  const SizedBox(height: 4),
                                  Text(
                                    _isCreate
                                        ? 'URL-safe name, letters/digits/hyphens only.'
                                        : 'Changing this may break integrations.',
                                    style: TextStyle(color: scheme.outline, fontSize: 12),
                                  ),
                                  const SizedBox(height: 8),
                                  TextField(
                                    controller: _slugCtrl,
                                    decoration: InputDecoration(
                                        labelText: context.l.slugEg,),
                                  ),
                                  const SizedBox(height: 20),

                                  Text(context.l.shortCode,
                                      style: Theme.of(context).textTheme.titleSmall),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Prefix of offline order references, for example WH-01-233. '
                                    'Up to 10 letters or digits. Leave empty to use the store id.',
                                    style: TextStyle(color: scheme.outline, fontSize: 12),
                                  ),
                                  const SizedBox(height: 8),
                                  TextField(
                                    controller: _shortCodeCtrl,
                                    maxLength: 10,
                                    textCapitalization: TextCapitalization.characters,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')),
                                      TextInputFormatter.withFunction((o, n) =>
                                          n.copyWith(text: n.text.toUpperCase())),
                                    ],
                                    decoration: InputDecoration(
                                      labelText: context.l.shortCodeEg,
                                      counterText: '',
                                      suffixIcon: TextButton(
                                        onPressed: () => setState(
                                            () => _shortCodeCtrl.text = _suggestShortCode()),
                                        child: Text(context.l.suggest),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 20),

                                  if (_isCreate && _branchGroups.isNotEmpty) ...[
                                    Text(context.l.branchGroup,
                                        style: Theme.of(context).textTheme.titleSmall),
                                    const SizedBox(height: 4),
                                    Text(context.l.branchGroupHelp,
                                        style: TextStyle(color: scheme.outline, fontSize: 12)),
                                    const SizedBox(height: 8),
                                    DropdownButtonFormField<int?>(
                                      value: _branchGroupId,
                                      decoration: const InputDecoration(),
                                      items: [
                                        DropdownMenuItem<int?>(value: null,
                                            child: Text(context.l.noGroup)),
                                        ..._branchGroups.map((g) => DropdownMenuItem<int?>(
                                            value: g.id,
                                            child: Text(g.name, overflow: TextOverflow.ellipsis))),
                                      ],
                                      onChanged: (v) => setState(() => _branchGroupId = v),
                                    ),
                                    const SizedBox(height: 20),
                                  ],

                                  Text(context.l.visibility, style: Theme.of(context).textTheme.titleSmall),
                                  const SizedBox(height: 4),
                                  SwitchListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(context.l.active),
                                    subtitle: Text(context.l.inactiveBranchNote),
                                    value: _active,
                                    onChanged: (v) => setState(() => _active = v),
                                  ),
                                  SwitchListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(context.l.public_),
                                    subtitle: const Text(
                                        'Public stores appear in the customer store picker'),
                                    value: _isPublic,
                                    onChanged: (v) => setState(() => _isPublic = v),
                                  ),


                                  const SizedBox(height: 40),
                                ],
                              ),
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
