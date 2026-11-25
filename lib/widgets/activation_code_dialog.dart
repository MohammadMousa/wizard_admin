import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../l10n/l10n_ext.dart';
import '../models/device.dart';
import 'error_dialog.dart';

/// Shows a one-time terminal activation code with QR, countdown, Copy and
/// Print. [reissue] fetches a new code (the old one dies) and is used by the
/// "New code" button once the code expired or the admin wants another.
Future<void> showActivationCodeDialog(
  BuildContext context, {
  required ActivationCode code,
  required String terminalName,
  required Future<ActivationCode> Function() reissue,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ActivationCodeDialog(initial: code, terminalName: terminalName, reissue: reissue),
  );
}

class _ActivationCodeDialog extends StatefulWidget {
  final ActivationCode initial;
  final String terminalName;
  final Future<ActivationCode> Function() reissue;
  const _ActivationCodeDialog(
      {required this.initial, required this.terminalName, required this.reissue});

  @override
  State<_ActivationCodeDialog> createState() => _ActivationCodeDialogState();
}

class _ActivationCodeDialogState extends State<_ActivationCodeDialog> {
  late ActivationCode _code = widget.initial;
  Timer? _timer;
  Duration _left = Duration.zero;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _tick();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _tick() {
    final left = _code.expiresAt.difference(DateTime.now());
    setState(() => _left = left.isNegative ? Duration.zero : left);
  }

  bool get _expired => _left == Duration.zero;

  String get _leftText {
    final m = _left.inMinutes.toString().padLeft(2, '0');
    final s = (_left.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _newCode() async {
    setState(() => _busy = true);
    try {
      final c = await widget.reissue();
      if (!mounted) return;
      _code = c;
      _tick();
    } catch (e) {
      if (mounted) showErrorDialog(context, e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _print() async {
    try {
      final painter = QrPainter(
        data: _code.qrPayload,
        version: QrVersions.auto,
        gapless: true,
        eyeStyle: const QrEyeStyle(color: Color(0xFF000000), eyeShape: QrEyeShape.square),
        dataModuleStyle: const QrDataModuleStyle(
            color: Color(0xFF000000), dataModuleShape: QrDataModuleShape.square),
      );
      final img = await painter.toImageData(600, format: ui.ImageByteFormat.png);
      final qr = pw.MemoryImage(img!.buffer.asUint8List());
      final doc = pw.Document();
      final name = widget.terminalName;
      final code = _code.code;
      final expires = _code.expiresAt.toLocal();
      doc.addPage(pw.Page(
        build: (_) => pw.Center(
          child: pw.Column(mainAxisSize: pw.MainAxisSize.min, children: [
            pw.Text(name, style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 16),
            pw.Image(qr, width: 220, height: 220),
            pw.SizedBox(height: 16),
            pw.Text(code, style: pw.TextStyle(fontSize: 36, fontWeight: pw.FontWeight.bold, letterSpacing: 4)),
            pw.SizedBox(height: 8),
            pw.Text(
                '${expires.year}-${expires.month.toString().padLeft(2, '0')}-${expires.day.toString().padLeft(2, '0')} '
                '${expires.hour.toString().padLeft(2, '0')}:${expires.minute.toString().padLeft(2, '0')}',
                style: const pw.TextStyle(fontSize: 12)),
          ]),
        ),
      ));
      await Printing.layoutPdf(onLayout: (_) => doc.save(), name: 'terminal-$code');
    } catch (e) {
      if (mounted) showErrorDialog(context, e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text('${context.l.activationCodeTitle} · ${widget.terminalName}'),
      content: SingleChildScrollView(
       child: SizedBox(
        width: 340,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(context.l.activationCodeNote,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          const SizedBox(height: 16),
          Opacity(
            opacity: _expired ? 0.2 : 1,
            child: Container(
              color: Colors.white,
              padding: const EdgeInsets.all(8),
              child: QrImageView(
                data: _code.qrPayload,
                size: 200,
                backgroundColor: Colors.white,
              ),
            ),
          ),
          const SizedBox(height: 12),
          SelectableText(_code.code,
              style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700, letterSpacing: 4)),
          const SizedBox(height: 4),
          Text(_expired ? context.l.codeExpired : context.l.codeExpiresIn(_leftText),
              style: TextStyle(
                  fontWeight: FontWeight.w600, color: _expired ? scheme.error : scheme.outline)),
        ]),
       ),
      ),
      actions: [
        TextButton.icon(
          icon: const Icon(Icons.copy, size: 16),
          label: Text(context.l.copy),
          onPressed: _expired
              ? null
              : () {
                  Clipboard.setData(ClipboardData(text: _code.code));
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(context.l.copied)));
                },
        ),
        TextButton.icon(
          icon: const Icon(Icons.print_outlined, size: 16),
          label: Text(context.l.printAction),
          onPressed: _expired ? null : _print,
        ),
        TextButton(
          onPressed: _busy ? null : _newCode,
          child: Text(context.l.newCode),
        ),
        FilledButton(onPressed: () => Navigator.pop(context), child: Text(context.l.done)),
      ],
    );
  }
}
