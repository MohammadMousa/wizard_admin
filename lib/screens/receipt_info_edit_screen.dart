import '../l10n/l10n_ext.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/app_config.dart';
import '../models/store.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/resource_picker_modal.dart';
import '../widgets/error_dialog.dart';
import '../utils/locale_format.dart';

class ReceiptInfoEditScreen extends StatefulWidget {
  /// Receipt info belongs to the company. Without a branch, the server uses
  /// the signed-in (or selected) company.
  final Store? store;
  const ReceiptInfoEditScreen({super.key, this.store});

  @override
  State<ReceiptInfoEditScreen> createState() => _ReceiptInfoEditScreenState();
}

class _ReceiptInfoEditScreenState extends State<ReceiptInfoEditScreen> {
  bool _loading = true;
  bool _saving = false;
  String? _error;
  bool _loadFailed = false;
  String _companyName = '';
  String _companySlug = '';

  final _nameArCtrl    = TextEditingController();
  final _nameEnCtrl    = TextEditingController();
  final _addressCtrl   = TextEditingController();
  final _vatCtrl       = TextEditingController();
  final _crCtrl        = TextEditingController();
  // Invoice titles are stored as {"en":"…","ar":"…"}.
  final _unpaidTitleArCtrl = TextEditingController();
  final _unpaidTitleEnCtrl = TextEditingController();
  final _paidTitleArCtrl   = TextEditingController();
  final _paidTitleEnCtrl   = TextEditingController();
  int? _logoResourceId;
  String? _logoUrl;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nameArCtrl.dispose();
    _nameEnCtrl.dispose();
    _addressCtrl.dispose();
    _vatCtrl.dispose();
    _crCtrl.dispose();
    _unpaidTitleArCtrl.dispose();
    _unpaidTitleEnCtrl.dispose();
    _paidTitleArCtrl.dispose();
    _paidTitleEnCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final token = context.read<AuthState>().token;
    try {
      final (info, company) = await (
        ApiClient().getReceiptInfo(storeId: widget.store?.id, token: token),
        ApiClient().getOrganizationInfo(token!),
      ).wait;
      if (!mounted) return;
      // A company with nothing saved yet still gets an answer, so "not found"
      // must not look like an empty form that could be saved.
      if (info == null) {
        setState(() {
          _error = context.l.receiptInfoLoadFailed;
          _loadFailed = true;
          _loading = false;
        });
        return;
      }
      _companyName           = '${company['name'] ?? ''}';
      _companySlug           = '${company['slug'] ?? ''}';
      _nameArCtrl.text       = info.nameAr ?? '';
      _nameEnCtrl.text       = info.nameEn ?? '';
      _addressCtrl.text      = info.addressText ?? '';
      _vatCtrl.text          = info.vatNumber ?? '';
      _crCtrl.text           = info.crNumber ?? '';
      _splitTitle(info.unpaidInvoiceTitle, _unpaidTitleEnCtrl, _unpaidTitleArCtrl);
      _splitTitle(info.paidInvoiceTitle, _paidTitleEnCtrl, _paidTitleArCtrl);
      _logoResourceId        = info.logoResourceId;
      setState(() => _loading = false);
    } catch (e) {
      if (!mounted) return;
      // Two requests run together; report the failing one's own message.
      final cause = e is ParallelWaitError
          ? (e.errors.$1 ?? e.errors.$2)?.error ?? e
          : e;
      setState(() { _error = cause.toString(); _loadFailed = true; _loading = false; });
    }
  }

  void _retry() {
    setState(() { _loadFailed = false; _loading = true; });
    _load();
  }

  Future<void> _pickLogo() async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    final result = await showImageSourcePicker(context,
        orgSlug: _companySlug, token: token, entityType: 'receipt');
    if (result == null || !mounted) return;
    setState(() {
      _logoResourceId = result.resourceId;
      _logoUrl = result.publicUrl;
    });
  }

  /// Fills the two fields from a stored title: JSON {"en","ar"}, or an old
  /// plain value, which goes into both.
  static void _splitTitle(String? raw, TextEditingController en, TextEditingController ar) {
    final v = (raw ?? '').trim();
    if (v.startsWith('{')) {
      try {
        final m = jsonDecode(v);
        if (m is Map) {
          en.text = '${m['en'] ?? ''}';
          ar.text = '${m['ar'] ?? ''}';
          return;
        }
      } catch (_) {}
    }
    en.text = v;
    ar.text = v;
  }

  /// Both empty saves '', so the default title applies; one empty takes the other.
  static String _joinTitle(TextEditingController enCtrl, TextEditingController arCtrl) {
    final en = enCtrl.text.trim(), ar = arCtrl.text.trim();
    if (en.isEmpty && ar.isEmpty) return '';
    return jsonEncode({'en': en.isEmpty ? ar : en, 'ar': ar.isEmpty ? en : ar});
  }

  Future<void> _save() async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    setState(() { _saving = true; _error = null; });
    try {
      await ApiClient().patchReceiptInfo({
        'nameAr': _nameArCtrl.text.trim(),
        'nameEn': _nameEnCtrl.text.trim(),
        'addressText': _addressCtrl.text.trim(),
        'vatNumber': _vatCtrl.text.trim(),
        'crNumber': _crCtrl.text.trim(),
        'unpaidInvoiceTitle': _joinTitle(_unpaidTitleEnCtrl, _unpaidTitleArCtrl),
        'paidInvoiceTitle': _joinTitle(_paidTitleEnCtrl, _paidTitleArCtrl),
        if (_logoResourceId != null) 'logoResourceId': _logoResourceId,
      }, token: token, storeId: widget.store?.id);
      if (!mounted) return;
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop(true);
      } else {
        // Opened straight from the sidebar: nothing to go back to, so stay.
        setState(() => _saving = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(context.l.saved)));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() { _error = e.toString(); _saving = false; });
    }
  }

  void _cancel() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).pushReplacementNamed(Routes.dashboard);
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
          AdminSidebar(currentRoute: Routes.receiptInfoGlobal),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header bar with Cancel + Save
                Container(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 16, pagePad(context), 16),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(context.l.navReceiptInfo,
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineSmall
                                    ?.copyWith(fontWeight: FontWeight.w700)),
                            Text(widget.store?.label() ?? _companyName,
                                style: TextStyle(fontSize: 13, color: scheme.outline)),
                          ],
                        ),
                      ),
                      OutlinedButton(
                        onPressed: _saving ? null : _cancel,
                        child: Text(context.l.cancel),
                      ),
                      const SizedBox(width: 10),
                      FilledButton(
                        onPressed: (_saving || _loading || _loadFailed) ? null : _save,
                        child: _saving
                            ? const SizedBox(width: 18, height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2))
                            : Text(context.l.save),
                      ),
                    ],
                  ),
                ),
                // Form body
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _loadFailed
                      ? Center(
                          child: FilledButton(onPressed: _retry, child: Text(context.l.retry)))
                      : ListView(
                          padding: const EdgeInsets.all(24),
                          children: [
                            Center(
                              child: GestureDetector(
                                onTap: _pickLogo,
                                child: Stack(
                                  children: [
                                    Container(
                                      width: 104, height: 104,
                                      decoration: BoxDecoration(
                                        color: scheme.surfaceContainerHighest,
                                        borderRadius: BorderRadius.circular(12)),
                                      clipBehavior: Clip.antiAlias,
                                      child: _logoUrl != null
                                          ? Image.network('${AppConfig.apiBaseUrl}$_logoUrl', fit: BoxFit.contain)
                                          : _logoResourceId != null
                                              ? Image.network('${AppConfig.apiBaseUrl}/api/resources/$_logoResourceId',
                                                  fit: BoxFit.contain)
                                              : Icon(Icons.store_outlined, size: 48, color: scheme.onSurfaceVariant),
                                    ),
                                    PositionedDirectional(
                                      bottom: 0, end: 0,
                                      child: CircleAvatar(radius: 16, backgroundColor: scheme.primary,
                                          child: Icon(Icons.edit, size: 16, color: scheme.onPrimary)),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 28),
                            _Section(context.l.riStoreName),
                            const SizedBox(height: 8),
                            _Field(ctrl: _nameArCtrl, label: context.l.arabicLabel, rtl: true),
                            const SizedBox(height: 10),
                            _Field(ctrl: _nameEnCtrl, label: context.l.englishLabel),
                            const SizedBox(height: 20),
                            _Section(context.l.address),
                            const SizedBox(height: 8),
                            _Field(ctrl: _addressCtrl, label: context.l.riAddressText, maxLines: 3),
                            const SizedBox(height: 20),
                            _Section(context.watch<AuthState>().vatEnabled ? context.l.riVatCr : context.l.riCrOnly),
                            const SizedBox(height: 8),
                            if (context.watch<AuthState>().vatEnabled) ...[
                              _Field(ctrl: _vatCtrl, label: context.l.riVatNumber),
                              const SizedBox(height: 10),
                            ],
                            _Field(ctrl: _crCtrl, label: context.l.riCrNumber),
                            const SizedBox(height: 20),
                            _Section(context.l.riUnpaidTitle),
                            const SizedBox(height: 8),
                            _Field(ctrl: _unpaidTitleArCtrl, label: context.l.arabicLabel, rtl: true, maxLength: 100),
                            const SizedBox(height: 10),
                            _Field(ctrl: _unpaidTitleEnCtrl, label: context.l.englishLabel, maxLength: 100),
                            const SizedBox(height: 20),
                            _Section(context.l.riPaidTitle),
                            const SizedBox(height: 8),
                            _Field(ctrl: _paidTitleArCtrl, label: context.l.arabicLabel, rtl: true, maxLength: 100),
                            const SizedBox(height: 10),
                            _Field(ctrl: _paidTitleEnCtrl, label: context.l.englishLabel, maxLength: 100),

                            const SizedBox(height: 32),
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
}

class _Section extends StatelessWidget {
  final String title;
  const _Section(this.title);
  @override
  Widget build(BuildContext context) =>
      Text(title, style: Theme.of(context).textTheme.titleSmall);
}

class _Field extends StatelessWidget {
  final TextEditingController ctrl;
  final String label;
  final bool rtl;
  final int maxLines;
  final int? maxLength;
  const _Field(
      {required this.ctrl, required this.label, this.rtl = false, this.maxLines = 1, this.maxLength});
  @override
  Widget build(BuildContext context) => ContentDirection(
        controller: ctrl,
        builder: (_, dir) => TextField(
          controller: ctrl,
          textDirection: dir ?? (rtl ? TextDirection.rtl : null),
          maxLines: maxLines,
          maxLength: maxLength,
          decoration: InputDecoration(
            labelText: label,
            alignLabelWithHint: maxLines > 1,
          ),
        ),
      );
}
