// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../config/app_config.dart';
import '../l10n/l10n_ext.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/policy_page_html.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/error_dialog.dart';

/// What the customer app shows about the company: its policy pages (one file
/// per language, company-wide) and the support contact.
class CustomerAppScreen extends StatefulWidget {
  const CustomerAppScreen({super.key});

  @override
  State<CustomerAppScreen> createState() => _CustomerAppScreenState();
}

class _CustomerAppScreenState extends State<CustomerAppScreen> {
  static const _keys = ['TERMS_OF_USE', 'PRIVACY_POLICY', 'FAQ'];
  static const _languages = ['ar', 'en'];
  static const _maxBytes = 2 * 1024 * 1024;

  String? _orgSlug;
  bool _loading = true;
  String? _busy; // file name being saved
  /// File name → its HTML, for the files that exist.
  final Map<String, String> _pages = {};

  final _phone = TextEditingController();
  final _whatsapp = TextEditingController();
  final _email = TextEditingController();
  bool _contactLoaded = false;
  bool _savingContact = false;
  String? _badField;
  String? _badMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _phone.dispose();
    _whatsapp.dispose();
    _email.dispose();
    super.dispose();
  }

  static String _file(String key, String lang) => '${key}_$lang.html';

  Uri _url(String file) => Uri.parse(
      '${AppConfig.apiBaseUrl}/resource/$_orgSlug/pages/$file?t=${DateTime.now().millisecondsSinceEpoch}');

  Future<void> _load() async {
    final auth = context.read<AuthState>();
    final token = auth.token;
    if (token == null) return _logout();
    try {
      if (auth.hasPermission('EDIT_RESOURCES')) {
        final stores = await ApiClient().getStoresForPicker(token);
        _orgSlug = stores.firstOrNull?.orgSlug;
        if (_orgSlug != null) {
          await Future.wait([
            for (final key in _keys)
              for (final lang in _languages) _loadPage(_file(key, lang)),
          ]);
        }
      }
      if (auth.canManageSettings) {
        final contact = await ApiClient().getSupportContact(token);
        _showContact(contact);
        _contactLoaded = true;
      }
    } on ApiException catch (e) {
      if (e.statusCode == 401) return _logout();
      if (mounted) showErrorDialog(context, e.message);
    } catch (e) {
      if (mounted) showErrorDialog(context, '$e');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadPage(String file) async {
    final resp = await http.get(_url(file));
    if (resp.statusCode == 200) _pages[file] = utf8.decode(resp.bodyBytes, allowMalformed: true);
  }

  void _logout() {
    if (!mounted) return;
    context.read<AuthState>().logout();
    Navigator.of(context).pushReplacementNamed(Routes.login);
  }

  void _showContact(Map<String, dynamic> c) {
    _phone.text = c['supportPhone'] as String? ?? '';
    _whatsapp.text = c['supportWhatsapp'] as String? ?? '';
    _email.text = c['supportEmail'] as String? ?? '';
  }

  String _pageName(String key) => switch (key) {
        'TERMS_OF_USE' => context.l.pageTerms,
        'PRIVACY_POLICY' => context.l.pagePrivacy,
        _ => context.l.pageFaq,
      };

  String _languageName(String lang) => lang == 'ar' ? context.l.langArabic : context.l.langEnglish;

  Future<void> _save(String file, String content) async {
    final token = context.read<AuthState>().token;
    final org = _orgSlug;
    if (token == null || org == null) return;
    final bytes = utf8.encode(content);
    if (bytes.length > _maxBytes) {
      showErrorDialog(context, context.l.pageTooLarge);
      return;
    }
    setState(() => _busy = file);
    try {
      try {
        await ApiClient().createDirectory(org, 'pages', token);
      } catch (_) {} // already there
      await ApiClient().uploadAsset(org, 'pages', bytes, file, 'text/html', token, nameOverride: file);
      if (!mounted) return;
      _pages[file] = content;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.l.saved)));
    } catch (e) {
      if (mounted) showErrorDialog(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _write(String key, String lang) async {
    final file = _file(key, lang);
    final existing = _pages[file];
    // A page written here reopens as plain text; an uploaded one as its HTML.
    final plain = existing == null ? '' : textFromPolicyPage(existing);
    final content = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PageTextDialog(
        title: '${_pageName(key)} — ${_languageName(lang)}',
        initial: plain ?? existing!,
        isHtml: plain == null,
        rtl: lang == 'ar',
      ),
    );
    if (content == null || !mounted) return;
    await _save(file, plain == null ? content : policyPageFromText(content, _pageName(key), lang));
  }

  Future<void> _upload(String key, String lang) async {
    final picked = await FilePicker.platform
        .pickFiles(type: FileType.custom, allowedExtensions: ['html', 'htm'], withData: true);
    final bytes = picked?.files.firstOrNull?.bytes;
    if (bytes == null || !mounted) return;
    final String content;
    try {
      content = utf8.decode(bytes);
    } on FormatException {
      showErrorDialog(context, context.l.pageNotUtf8);
      return;
    }
    await _save(_file(key, lang), content);
  }

  void _preview(String file) {
    html.window.open(_url(file).toString(), '_blank', 'width=450,height=800,resizable=yes');
  }

  Future<void> _saveContact() async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    setState(() {
      _savingContact = true;
      _badField = null;
      _badMessage = null;
    });
    try {
      final saved = await ApiClient().saveSupportContact(token, {
        'supportPhone': _phone.text.trim(),
        'supportWhatsapp': _whatsapp.text.trim(),
        'supportEmail': _email.text.trim(),
      });
      if (!mounted) return;
      _showContact(saved); // phones come back in international form
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.l.saved)));
    } on FieldInvalidException catch (e) {
      if (mounted) {
        setState(() {
          _badField = e.field;
          _badMessage = e.message;
        });
      }
    } on ApiException catch (e) {
      if (e.statusCode == 401) return _logout();
      if (mounted) showErrorDialog(context, e.message);
    } catch (e) {
      if (mounted) showErrorDialog(context, '$e');
    } finally {
      if (mounted) setState(() => _savingContact = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final auth = context.watch<AuthState>();
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSidebar(currentRoute: Routes.customerApp),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: EdgeInsets.fromLTRB(pagePad(context), 20, pagePad(context), 40),
                    children: [
                      Text(context.l.navCustomerApp,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 16),
                      Align(
                        alignment: AlignmentDirectional.topStart,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 720),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_orgSlug != null) ...[
                                for (final key in _keys) _pageCard(key, scheme),
                                Padding(
                                  padding: const EdgeInsets.only(top: 4, bottom: 20),
                                  child: Text(context.l.policyPagesHint,
                                      style: TextStyle(fontSize: 12, color: scheme.outline)),
                                ),
                              ],
                              if (auth.canManageSettings && _contactLoaded) _contactCard(scheme),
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

  Widget _pageCard(String key, ColorScheme scheme) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_pageName(key), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            for (final lang in _languages) _languageRow(key, lang, scheme),
          ],
        ),
      ),
    );
  }

  Widget _languageRow(String key, String lang, ColorScheme scheme) {
    final file = _file(key, lang);
    final exists = _pages.containsKey(file);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(width: 80, child: Text(_languageName(lang))),
          SizedBox(
            width: 110,
            child: Text(exists ? context.l.pageAdded : context.l.pageMissing,
                style: TextStyle(fontSize: 12, color: exists ? Colors.green.shade700 : scheme.outline)),
          ),
          TextButton.icon(
            icon: const Icon(Icons.edit_outlined, size: 16),
            label: Text(exists ? context.l.edit : context.l.pageWrite),
            onPressed: _busy != null ? null : () => _write(key, lang),
          ),
          TextButton.icon(
            icon: const Icon(Icons.upload_file_outlined, size: 16),
            label: Text(context.l.pageUploadHtml),
            onPressed: _busy != null ? null : () => _upload(key, lang),
          ),
          if (exists)
            TextButton.icon(
              icon: const Icon(Icons.preview_outlined, size: 16),
              label: Text(context.l.preview),
              onPressed: () => _preview(file),
            ),
          if (_busy == file)
            const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
        ],
      ),
    );
  }

  Widget _contactCard(ColorScheme scheme) {
    Widget field(TextEditingController ctrl, String name, String label,
            {required TextInputType type, String? hint}) =>
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: TextField(
            controller: ctrl,
            keyboardType: type,
            maxLength: 255,
            // Numbers and addresses read left to right in both languages.
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              labelText: label,
              hintText: hint,
              counterText: '',
              border: const OutlineInputBorder(),
              errorText: _badField == name ? _badMessage : null,
              errorMaxLines: 3,
            ),
          ),
        );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.l.supportContact, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            const SizedBox(height: 2),
            Text(context.l.supportContactHint, style: TextStyle(fontSize: 12, color: scheme.outline)),
            field(_phone, 'supportPhone', context.l.supportPhone,
                type: TextInputType.phone, hint: '+9665XXXXXXXX'),
            field(_whatsapp, 'supportWhatsapp', context.l.supportWhatsapp,
                type: TextInputType.phone, hint: '+9665XXXXXXXX'),
            field(_email, 'supportEmail', context.l.supportEmail, type: TextInputType.emailAddress),
            const SizedBox(height: 16),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton(
                onPressed: _savingContact ? null : _saveContact,
                child: Text(context.l.save),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PageTextDialog extends StatefulWidget {
  final String title;
  final String initial;
  final bool isHtml;
  final bool rtl;
  const _PageTextDialog({required this.title, required this.initial, required this.isHtml, required this.rtl});

  @override
  State<_PageTextDialog> createState() => _PageTextDialogState();
}

class _PageTextDialogState extends State<_PageTextDialog> {
  late final _ctrl = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 640,
        height: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.isHtml ? context.l.pageHtmlHint : context.l.pageTextHint,
                style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.outline)),
            const SizedBox(height: 8),
            Expanded(
              child: TextField(
                controller: _ctrl,
                autofocus: true,
                expands: true,
                maxLines: null,
                textAlignVertical: TextAlignVertical.top,
                textDirection: widget.isHtml || !widget.rtl ? TextDirection.ltr : TextDirection.rtl,
                decoration: const InputDecoration(border: OutlineInputBorder()),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(context.l.cancel)),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _ctrl,
          builder: (_, v, _) => FilledButton(
            onPressed: v.text.trim().isEmpty ? null : () => Navigator.pop(context, _ctrl.text),
            child: Text(context.l.save),
          ),
        ),
      ],
    );
  }
}
