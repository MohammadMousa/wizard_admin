import 'package:flutter/material.dart';
import '../utils/locale_format.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/localized_name.dart';
import '../utils/number_format.dart';
import '../utils/stock_transfer_ui.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/error_dialog.dart';
import '../widgets/framed_card.dart';

/// One transfer: where it is in its life and the actions that apply.
class StockTransferDetailScreen extends StatefulWidget {
  final int transferId;
  const StockTransferDetailScreen({super.key, required this.transferId});

  @override
  State<StockTransferDetailScreen> createState() => _StockTransferDetailScreenState();
}

class _StockTransferDetailScreenState extends State<StockTransferDetailScreen> {
  static final _dtFmt = DateFormat('yyyy-MM-dd HH:mm');

  Map<String, dynamic>? _t;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  void _redirectLogin() {
    context.read<AuthState>().logout();
    Navigator.of(context).pushReplacementNamed(Routes.login);
  }

  Future<void> _load() async {
    final token = context.read<AuthState>().token;
    if (token == null) {
      _redirectLogin();
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final t = await ApiClient().getStockTransfer(token, widget.transferId);
      if (!mounted) return;
      setState(() {
        _t = t;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        _redirectLogin();
        return;
      }
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  Future<bool> _confirm(String title, String body) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(context.l.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(context.l.confirm)),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _run(String action, {Map<String, dynamic>? body}) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    setState(() => _busy = true);
    try {
      final t = await ApiClient().stockTransferAction(token, widget.transferId, action, body: body);
      if (!mounted) return;
      setState(() => _t = t);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.l.transferUpdated)));
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        _redirectLogin();
        return;
      }
      if (mounted) {
        await showErrorDialog(context, e.message);
        _load();
      }
    } catch (e) {
      if (mounted) await showErrorDialog(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _dispatch() async {
    if (await _confirm(context.l.dispatchQ, context.l.dispatchBody)) await _run('dispatch');
  }

  Future<void> _cancel() async {
    final status = _t?['status'];
    final body = status == 'DISPATCHED' ? context.l.cancelDispatchedBody : context.l.cancelDraftBody;
    if (await _confirm(context.l.cancelTransferQ, body)) await _run('cancel');
  }

  Future<void> _receive() async {
    final lines = ((_t?['lines'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final result = await showDialog<Map<String, dynamic>?>(
      context: context,
      builder: (_) => _ReceiveDialog(lines: lines),
    );
    if (result == null || !mounted) return;
    final shortages = (result['lines'] as List);
    await _run('receive', body: shortages.isEmpty ? null : result);
  }

  String _when(dynamic iso) {
    if (iso == null) return '';
    try {
      return _dtFmt.format(DateTime.parse('$iso').toLocal());
    } catch (_) {
      return '$iso';
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final canManage = context.watch<AuthState>().hasPermission('MANAGE_INVENTORY');
    final t = _t;
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSidebar(currentRoute: Routes.stockTransfers),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null || t == null
                    ? Center(
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Text(_error ?? '—', style: TextStyle(color: scheme.error)),
                          const SizedBox(height: 12),
                          FilledButton(onPressed: _load, child: Text(context.l.retry)),
                        ]),
                      )
                    : ListView(
                        padding: EdgeInsets.fromLTRB(pagePad(context), 24, pagePad(context), 100),
                        children: [
                          Row(children: [
                            IconButton(
                              icon: const BackButtonIcon(),
                              onPressed: () => Navigator.of(context).maybePop(),
                            ),
                            Text('${context.l.transferNo}${t['id']}',
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineSmall
                                    ?.copyWith(fontWeight: FontWeight.w700)),
                            const SizedBox(width: 12),
                            TransferStatusChip(t['status']?.toString()),
                          ]),
                          const SizedBox(height: 16),
                          _summaryCard(t, scheme),
                          const SizedBox(height: 16),
                          _linesCard(t, scheme),
                          const SizedBox(height: 16),
                          if (canManage) _actions(t),
                        ],
                      ),
          ),
        ],
      ),
    );
  }

  Widget _summaryCard(Map<String, dynamic> t, ColorScheme scheme) {
    Widget kv(String k, String v) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 130, child: Text(k, style: TextStyle(color: scheme.outline, fontSize: 13))),
            Expanded(child: Text(v, style: const TextStyle(fontWeight: FontWeight.w600))),
          ]),
        );
    String stamp(String at, String by) {
      final when = _when(t[at]);
      if (when.isEmpty) return '';
      final who = t[by];
      return who == null ? when : '$when  ·  ${context.l.byWho('$who')}';
    }

    final l = context.l;
    final created = stamp('createdAt', 'createdBy');
    final dispatched = stamp('dispatchedAt', 'dispatchedBy');
    final received = stamp('receivedAt', 'receivedBy');
    final cancelled = stamp('cancelledAt', 'cancelledBy');
    return FramedCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          kv(l.fromPlace, transferPlaceName(context, t['fromLocation'] as Map<String, dynamic>?)),
          kv(l.toPlace, transferPlaceName(context, t['toLocation'] as Map<String, dynamic>?)),
          if ('${t['note'] ?? ''}'.isNotEmpty) kv(l.note, '${t['note']}'),
          if (created.isNotEmpty) kv(l.createdAtLabel, created),
          if (dispatched.isNotEmpty) kv(l.dispatchedAtLabel, dispatched),
          if (received.isNotEmpty) kv(l.receivedAtLabel, received),
          if (cancelled.isNotEmpty) kv(l.cancelledAtLabel, cancelled),
        ],
      ),
    );
  }

  Widget _linesCard(Map<String, dynamic> t, ColorScheme scheme) {
    final lines = ((t['lines'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final head = const TextStyle(fontWeight: FontWeight.w600);
    final showReceived = t['status'] == 'RECEIVED';
    return FramedCard(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columnSpacing: 28,
          columns: [
            DataColumn(label: Text(context.l.product, style: head)),
            DataColumn(label: Text(context.l.sentQty, style: head), numeric: true),
            if (showReceived) DataColumn(label: Text(context.l.receivedQty, style: head), numeric: true),
            if (showReceived) DataColumn(label: Text(context.l.shortageQty, style: head), numeric: true),
          ],
          rows: lines.map((ln) {
            final sent = (ln['quantity'] as num?) ?? 0;
            final got = ln['receivedQuantity'] as num?;
            final short = got == null ? 0 : sent - got;
            return DataRow(cells: [
              DataCell(Text(isolate(parseLocalizedName(ln['productName'], fallback: '—')))),
              DataCell(Text(fmtQty(sent))),
              if (showReceived) DataCell(Text(fmtQty(got ?? sent))),
              if (showReceived)
                DataCell(Text(fmtQty(short),
                    style: TextStyle(color: short > 0 ? const Color(0xFFC62828) : null))),
            ]);
          }).toList(),
        ),
      ),
    );
  }

  Widget _actions(Map<String, dynamic> t) {
    final status = t['status'];
    final l = context.l;
    if (status != 'DRAFT' && status != 'DISPATCHED') return const SizedBox.shrink();
    return Wrap(spacing: 12, runSpacing: 8, children: [
      if (status == 'DRAFT')
        FilledButton.icon(
          icon: const Icon(Icons.local_shipping_outlined, size: 18),
          label: Text(l.dispatchAction),
          onPressed: _busy ? null : _dispatch,
        ),
      if (status == 'DISPATCHED')
        FilledButton.icon(
          icon: const Icon(Icons.inventory_2_outlined, size: 18),
          label: Text(l.receiveAction),
          onPressed: _busy ? null : _receive,
        ),
      OutlinedButton.icon(
        icon: const Icon(Icons.cancel_outlined, size: 18),
        label: Text(l.cancelTransfer),
        style: OutlinedButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
        onPressed: _busy ? null : _cancel,
      ),
    ]);
  }
}

/// Asks what actually arrived. Lines that arrived in full are not sent; only
/// shortages are reported.
class _ReceiveDialog extends StatefulWidget {
  final List<Map<String, dynamic>> lines;
  const _ReceiveDialog({required this.lines});

  @override
  State<_ReceiveDialog> createState() => _ReceiveDialogState();
}

class _ReceiveDialogState extends State<_ReceiveDialog> {
  static final _qtyPattern = RegExp(r'^\d+(\.\d{1,3})?$');
  late final List<TextEditingController> _ctrls;
  String? _error;

  @override
  void initState() {
    super.initState();
    _ctrls = [for (final ln in widget.lines) TextEditingController(text: fmtQty(ln['quantity']).replaceAll(',', ''))];
  }

  @override
  void dispose() {
    for (final c in _ctrls) {
      c.dispose();
    }
    super.dispose();
  }

  void _submit() {
    final out = <Map<String, dynamic>>[];
    for (var i = 0; i < widget.lines.length; i++) {
      final text = _ctrls[i].text.trim();
      if (!_qtyPattern.hasMatch(text)) {
        setState(() => _error = context.l.badTransferQuantity);
        return;
      }
      final got = num.parse(text);
      final sent = (widget.lines[i]['quantity'] as num?) ?? 0;
      if (got > sent) {
        setState(() => _error = context.l.receivedTooMuch);
        return;
      }
      if (got != sent) {
        out.add({'productId': widget.lines[i]['productId'], 'receivedQuantity': got});
      }
    }
    Navigator.pop(context, {'lines': out});
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return AlertDialog(
      title: Text(l.receiveTitle),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.receiveNote, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.outline)),
              const SizedBox(height: 12),
              for (var i = 0; i < widget.lines.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(children: [
                    Expanded(
                      child: Text(
                        '${parseLocalizedName(widget.lines[i]['productName'], fallback: '—')}  (${l.sentQty}: ${fmtQty(widget.lines[i]['quantity'])})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 110,
                      child: TextField(
                        controller: _ctrls[i],
                        textDirection: TextDirection.ltr,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(labelText: l.receivedQty, isDense: true),
                      ),
                    ),
                  ]),
                ),
              if (_error != null)
                Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.cancel)),
        FilledButton(onPressed: _submit, child: Text(l.receiveAction)),
      ],
    );
  }
}
