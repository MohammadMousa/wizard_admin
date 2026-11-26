import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../models/payment_method.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import 'error_dialog.dart';
import 'product_image.dart';
import 'resource_picker_modal.dart';

/// The company's own name, icon, order and payment link for one method.
/// True when something was changed.
Future<bool> showCompanyPaymentMethodDialog(
    BuildContext context, AdminPaymentMethodView method) async {
  final changed = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _CompanyPaymentMethodDialog(method: method),
  );
  return changed == true;
}

class _CompanyPaymentMethodDialog extends StatefulWidget {
  final AdminPaymentMethodView method;
  const _CompanyPaymentMethodDialog({required this.method});

  @override
  State<_CompanyPaymentMethodDialog> createState() => _CompanyPaymentMethodDialogState();
}

class _CompanyPaymentMethodDialogState extends State<_CompanyPaymentMethodDialog> {
  AdminPaymentMethodView get _m => widget.method;

  late final _nameEn = TextEditingController(text: '${_m.displayName?['en'] ?? ''}');
  late final _nameAr = TextEditingController(text: '${_m.displayName?['ar'] ?? ''}');
  late final _order = TextEditingController(text: '${_m.sortOrder}');
  late final _link = TextEditingController(text: _m.paymentUrl ?? '');
  late int? _iconId = _m.iconResourceId;
  bool _saving = false;

  bool get _hasLink => _m.provider == 'PAYMENT_URL';

  @override
  void dispose() {
    _nameEn.dispose();
    _nameAr.dispose();
    _order.dispose();
    _link.dispose();
    super.dispose();
  }

  Future<void> _pickIcon() async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      final company = await ApiClient().getOrganizationInfo(token);
      if (!mounted) return;
      final picked = await showImageSourcePicker(context,
          orgSlug: '${company['slug'] ?? ''}', token: token, entityType: 'payment_method');
      if (picked != null && mounted) setState(() => _iconId = picked.resourceId);
    } catch (e) {
      if (mounted) await showErrorDialog(context, '$e');
    }
  }

  Future<void> _send(Map<String, dynamic> changes) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    setState(() => _saving = true);
    try {
      await ApiClient().updateCompanyPaymentMethod(_m.id, changes, token: token);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      await showErrorDialog(context, '$e');
    }
  }

  Future<void> _save() async {
    final l = context.l;
    final en = _nameEn.text.trim(), ar = _nameAr.text.trim();
    final order = int.tryParse(_order.text.trim());
    final link = _link.text.trim();
    final changes = <String, dynamic>{};
    if (en != '${_m.displayName?['en'] ?? ''}' || ar != '${_m.displayName?['ar'] ?? ''}') {
      if (en.isEmpty || ar.isEmpty) {
        await showErrorDialog(context, l.payBothNames);
        return;
      }
      changes['displayName'] = {'en': en, 'ar': ar};
    }
    if (order == null) {
      await showErrorDialog(context, l.payOrderNumber);
      return;
    }
    if (order != _m.sortOrder) changes['sortOrder'] = order;
    if (_iconId != _m.iconResourceId) changes['iconResourceId'] = _iconId;
    // Emptying the link goes back to the shared default.
    if (_hasLink && link != (_m.paymentUrl ?? '')) {
      changes['paymentUrl'] = link.isEmpty ? null : link;
    }
    if (changes.isEmpty) {
      Navigator.pop(context, false);
      return;
    }
    await _send(changes);
  }

  String _fieldLabel(String field) {
    final l = context.l;
    return switch (field) {
      'active' => l.payFieldActive,
      'displayName' => l.payFieldName,
      'iconResourceId' => l.payFieldIcon,
      'sortOrder' => l.payFieldOrder,
      'paymentUrl' => l.payFieldLink,
      _ => field,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text(l.editPaymentMethod),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 56,
                      height: 56,
                      child: _iconId != null
                          ? ProductImage(imageResourceId: _iconId, fit: BoxFit.cover)
                          : ColoredBox(
                              color: scheme.surfaceContainerHighest,
                              child: Icon(Icons.payments_outlined,
                                  color: scheme.onSurfaceVariant)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton.icon(
                    onPressed: _saving ? null : _pickIcon,
                    icon: const Icon(Icons.image_outlined, size: 18),
                    label: Text(l.changeIcon),
                  ),
                ]),
                const SizedBox(height: 16),
                TextField(
                  controller: _nameEn,
                  enabled: !_saving,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(labelText: l.nameEnglish),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _nameAr,
                  enabled: !_saving,
                  textDirection: TextDirection.rtl,
                  decoration: InputDecoration(labelText: l.nameArabic),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _order,
                  enabled: !_saving,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: l.sortOrder),
                ),
                if (_hasLink) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _link,
                    enabled: !_saving,
                    keyboardType: TextInputType.url,
                    textDirection: TextDirection.ltr,
                    decoration: InputDecoration(labelText: l.paymentUrl),
                  ),
                ],
                if (_m.customised.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Text(l.payYourSettings, style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(l.payResetHelp, style: TextStyle(fontSize: 12, color: scheme.outline)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final field in _m.customised)
                      InputChip(
                        label: Text(_fieldLabel(field)),
                        onDeleted: _saving ? null : () => _send({field: null}),
                      ),
                  ]),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: _saving ? null : () => Navigator.pop(context, false),
              child: Text(l.cancel)),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(l.save),
          ),
        ],
      ),
    );
  }
}
