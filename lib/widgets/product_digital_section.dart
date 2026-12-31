import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/number_format.dart';
import 'error_dialog.dart';
import 'subscription_dialogs.dart' show confirmDialog;

/// Digital delivery of a product: rules, downloadable files, licence codes.
class ProductDigitalSection extends StatefulWidget {
  final int productId;
  const ProductDigitalSection({super.key, required this.productId});

  @override
  State<ProductDigitalSection> createState() => _ProductDigitalSectionState();
}

class _ProductDigitalSectionState extends State<ProductDigitalSection> {
  bool _loading = true;
  bool _busy = false;
  Map<String, dynamic> _s = const {};
  final _limit = TextEditingController();
  final _days = TextEditingController();
  bool _codes = false;

  String get _token => context.read<AuthState>().token ?? '';
  String get _base => '/api/products/${widget.productId}/digital';
  bool get _digital => _s['type'] == 'DIGITAL';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _limit.dispose();
    _days.dispose();
    super.dispose();
  }

  void _apply(Map<String, dynamic> s) {
    _s = s;
    _limit.text = '${s['downloadLimit'] ?? ''}';
    _days.text = '${s['accessDays'] ?? ''}';
    _codes = s['licenseCodes'] == true;
  }

  Future<void> _load() async {
    try {
      final s = Map<String, dynamic>.from(await ApiClient().jsonCall('GET', _base, _token) as Map);
      if (mounted) setState(() { _apply(s); _loading = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      await showErrorDialog(context, e is ApiException ? e.message : '$e');
    }
  }

  Future<void> _run(Future<Map<String, dynamic>?> Function() action) async {
    setState(() => _busy = true);
    try {
      final s = await action();
      if (s != null && mounted) setState(() => _apply(s));
    } catch (e) {
      if (mounted) await showErrorDialog(context, e is ApiException ? e.message : '$e');
    }
    if (mounted) setState(() => _busy = false);
  }

  Map<String, dynamic>? _map(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : null;

  Future<void> _save() => _run(() async => _map(await ApiClient().jsonCall('PUT', _base, _token, {
        if (int.tryParse(_limit.text.trim()) != null) 'downloadLimit': int.parse(_limit.text.trim()),
        if (int.tryParse(_days.text.trim()) != null) 'accessDays': int.parse(_days.text.trim()),
        'licenseCodes': _codes,
      })));

  Future<void> _makePhysical() async {
    final l = context.l;
    final yes = await confirmDialog(context,
        title: l.digMakePhysical, message: l.digMakePhysicalConfirm, action: l.digMakePhysical);
    if (yes) await _run(() async => _map(await ApiClient().jsonCall('DELETE', _base, _token)));
  }

  Future<void> _upload({required bool sample}) async {
    final picked = await FilePicker.platform.pickFiles(withData: true);
    final f = picked?.files.firstOrNull;
    if (f == null || f.bytes == null) return;
    final ext = (f.extension ?? '').toLowerCase();
    const types = {
      'pdf': 'application/pdf',
      'epub': 'application/epub+zip',
      'zip': 'application/zip',
      'txt': 'text/plain',
      'csv': 'text/csv',
      'png': 'image/png',
      'jpg': 'image/jpeg',
      'mp3': 'audio/mpeg',
      'mp4': 'video/mp4',
      'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    };
    await _run(() => ApiClient().uploadDigitalFile(
        _token, widget.productId, f.bytes!, f.name, types[ext] ?? 'application/octet-stream',
        sample: sample));
  }

  Future<void> _addCodes() async {
    final l = context.l;
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.digAddCodes),
        content: SizedBox(
          width: 400,
          child: TextField(
              controller: c,
              maxLines: 8,
              decoration: InputDecoration(helperText: l.digCodesHint)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l.digAddCodes)),
        ],
      ),
    );
    final codes = c.text.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    if (ok != true || codes.isEmpty) return;
    await _run(() async {
      final r = Map<String, dynamic>.from(
          await ApiClient().jsonCall('POST', '$_base/codes', _token, {'codes': codes}) as Map);
      return _map(r['settings']);
    });
  }

  Future<void> _removeFile(Map<String, dynamic> f) => _run(() async =>
      _map(await ApiClient().jsonCall('DELETE', '$_base/files/${f['id']}', _token)));

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final small = TextStyle(fontSize: 12, color: scheme.onSurfaceVariant);
    if (_loading) return const SizedBox.shrink();
    final files = ((_s['files'] as List?) ?? const []).cast<Map<String, dynamic>>();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(l.digTitle, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
      const SizedBox(height: 4),
      Text(l.digIntro, style: small),
      const SizedBox(height: 8),
      if (!_digital)
        OutlinedButton.icon(
          icon: const Icon(Icons.cloud_download_outlined, size: 18),
          label: Text(l.digMakeDigital),
          onPressed: _busy ? null : _save,
        )
      else ...[
        Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(
              width: 180,
              child: TextField(
                  controller: _limit,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: l.digDownloadLimit, helperText: l.digEmptyNoLimit))),
          SizedBox(
              width: 180,
              child: TextField(
                  controller: _days,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: l.digAccessDays, helperText: l.digEmptyNoLimit))),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Switch(value: _codes, onChanged: _busy ? null : (v) => setState(() => _codes = v)),
            Text(l.digLicenseCodes),
          ]),
          FilledButton(onPressed: _busy ? null : _save, child: Text(l.save)),
        ]),
        const SizedBox(height: 12),
        Text(l.digFiles, style: const TextStyle(fontWeight: FontWeight.w600)),
        if (files.isEmpty) Text(l.digNoFiles, style: small),
        for (final f in files)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(f['sample'] == true ? Icons.visibility_outlined : Icons.insert_drive_file_outlined),
            title: Text('${f['filename']}  v${f['version'] ?? 1}'),
            subtitle: Text(
                '${fmtCount(((f['sizeBytes'] as num?) ?? 0) / 1024)} KB'
                '${f['sample'] == true ? '  ·  ${l.digSample}' : ''}',
                style: small),
            trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: l.delete,
                onPressed: _busy ? null : () => _removeFile(f)),
          ),
        Wrap(spacing: 8, children: [
          OutlinedButton.icon(
              icon: const Icon(Icons.upload_file, size: 18),
              label: Text(l.digUploadFile),
              onPressed: _busy ? null : () => _upload(sample: false)),
          OutlinedButton.icon(
              icon: const Icon(Icons.visibility_outlined, size: 18),
              label: Text(l.digUploadSample),
              onPressed: _busy ? null : () => _upload(sample: true)),
        ]),
        Text(l.digFileRules, style: small),
        if (_codes) ...[
          const SizedBox(height: 12),
          Row(children: [
            Text('${l.digCodesLeft}: ${fmtCount(_s['codesAvailable'])}'),
            const SizedBox(width: 12),
            OutlinedButton(onPressed: _busy ? null : _addCodes, child: Text(l.digAddCodes)),
          ]),
        ],
        const SizedBox(height: 12),
        TextButton(onPressed: _busy ? null : _makePhysical, child: Text(l.digMakePhysical)),
      ],
    ]);
  }
}
