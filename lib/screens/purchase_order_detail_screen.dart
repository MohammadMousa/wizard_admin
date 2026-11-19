import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/localized_name.dart';
import '../utils/number_format.dart';
import '../utils/purchasing_ui.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/error_dialog.dart';
import '../widgets/framed_card.dart';

/// One purchase order: what was ordered, what has arrived, and what can be done next.
class PurchaseOrderDetailScreen extends StatefulWidget {
  final int orderId;
  const PurchaseOrderDetailScreen({super.key, required this.orderId});

  @override
  State<PurchaseOrderDetailScreen> createState() => _PurchaseOrderDetailScreenState();
}

class _PurchaseOrderDetailScreenState extends State<PurchaseOrderDetailScreen> {
  static final _dtFmt = DateFormat('yyyy-MM-dd HH:mm');

  Map<String, dynamic>? _o;
  List<Map<String, dynamic>> _locations = [];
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
      final o = await ApiClient().getPurchaseOrder(token, widget.orderId);
      try {
        _locations = await ApiClient().getInventoryLocations(token);
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _o = o;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        _redirectLogin();
        return;
      }
      if (mounted) setState(() { _error = e.message; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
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

  Future<void> _run(String action) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    setState(() => _busy = true);
    try {
      await ApiClient().purchaseOrderAction(token, widget.orderId, action);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.l.poUpdated)));
      await _load();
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

  String _when(dynamic iso) {
    if (iso == null) return '';
    try {
      return _dtFmt.format(DateTime.parse('$iso').toLocal());
    } catch (_) {
      return '$iso';
    }
  }

  String _place(Map<String, dynamic> o) {
    final id = (o['locationId'] as num?)?.toInt();
    for (final p in _locations) {
      if ((p['location_id'] as num?)?.toInt() == id) {
        final n = parseLocalizedName(p['display_name'], fallback: '${p['name']}');
        return p['kind'] == 'WAREHOUSE' ? '$n  (${context.l.warehouse})' : n;
      }
    }
    return '${o['locationName'] ?? '—'}';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = context.l;
    final canManage = context.watch<AuthState>().hasPermission('MANAGE_PURCHASING');
    final o = _o;
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSidebar(currentRoute: Routes.purchaseOrders),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null || o == null
                    ? Center(
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Text(_error ?? '—', style: TextStyle(color: scheme.error)),
                          const SizedBox(height: 12),
                          FilledButton(onPressed: _load, child: Text(l.retry)),
                        ]),
                      )
                    : ListView(
                        padding: EdgeInsets.fromLTRB(pagePad(context), 24, pagePad(context), 100),
                        children: [
                          Row(children: [
                            IconButton(
                                icon: const BackButtonIcon(), onPressed: () => Navigator.of(context).maybePop()),
                            Text('${l.poNo}${o['id']}',
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineSmall
                                    ?.copyWith(fontWeight: FontWeight.w700)),
                            const SizedBox(width: 12),
                            PoStatusChip(o['status']?.toString()),
                          ]),
                          const SizedBox(height: 16),
                          _summary(o, scheme),
                          const SizedBox(height: 16),
                          _lines(o, scheme),
                          const SizedBox(height: 16),
                          _receipts(o, scheme),
                          const SizedBox(height: 16),
                          if (canManage) _actions(o),
                        ],
                      ),
          ),
        ],
      ),
    );
  }

  Widget _summary(Map<String, dynamic> o, ColorScheme scheme) {
    final l = context.l;
    Widget kv(String k, String v) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 140, child: Text(k, style: TextStyle(color: scheme.outline, fontSize: 13))),
            Expanded(child: Text(v, style: const TextStyle(fontWeight: FontWeight.w600))),
          ]),
        );
    final created = _when(o['createdAt']);
    return FramedCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          kv(l.poSupplier, '${o['supplierName'] ?? '—'}'),
          kv(l.poDeliverTo, _place(o)),
          if ('${o['reference'] ?? ''}'.isNotEmpty) kv(l.reference, '${o['reference']}'),
          if (o['expectedDate'] != null) kv(l.poExpectedDate, '${o['expectedDate']}'),
          if ('${o['note'] ?? ''}'.isNotEmpty) kv(l.note, '${o['note']}'),
          if (created.isNotEmpty)
            kv(l.createdAtLabel, o['createdBy'] == null ? created : '$created  ·  ${l.byWho('${o['createdBy']}')}'),
          kv(l.poOrderTotal, fmtMoney(o['total'])),
        ],
      ),
    );
  }

  Widget _lines(Map<String, dynamic> o, ColorScheme scheme) {
    final l = context.l;
    final lines = ((o['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final head = const TextStyle(fontWeight: FontWeight.w600);
    return FramedCard(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columnSpacing: 28,
          columns: [
            DataColumn(label: Text(l.product, style: head)),
            DataColumn(label: Text(l.poOrderedQty, style: head), numeric: true),
            DataColumn(label: Text(l.receivedQty, style: head), numeric: true),
            DataColumn(label: Text(l.poRemainingQty, style: head), numeric: true),
            DataColumn(label: Text(l.poUnitCost, style: head), numeric: true),
            DataColumn(label: Text(l.poLineCost, style: head), numeric: true),
          ],
          rows: [
            for (final it in lines)
              DataRow(cells: [
                DataCell(Text(productNameFromRow(context, it))),
                DataCell(Text(fmtQty(it['quantity']))),
                DataCell(Text(fmtQty(it['receivedQuantity']))),
                DataCell(Text(fmtQty(it['remainingQuantity']))),
                DataCell(Text(fmtMoney(it['unitCost']))),
                DataCell(Text(fmtMoney(it['lineCost']))),
              ]),
          ],
        ),
      ),
    );
  }

  Widget _receipts(Map<String, dynamic> o, ColorScheme scheme) {
    final l = context.l;
    final receipts = ((o['receipts'] as List?) ?? const []).cast<Map<String, dynamic>>();
    return FramedCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l.poReceipts, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          if (receipts.isEmpty)
            Text(l.poNoReceipts, style: TextStyle(color: scheme.outline))
          else
            for (final r in receipts)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text([
                  '#${r['id']}',
                  if (r['supplierInvoiceNo'] != null) '${r['supplierInvoiceNo']}',
                  if (r['receivedAt'] != null) _when(r['receivedAt']),
                ].join('  ·  ')),
              ),
        ],
      ),
    );
  }

  Widget _actions(Map<String, dynamic> o) {
    final status = o['status'];
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    if (status != 'DRAFT' && status != 'ORDERED' && status != 'PARTIALLY_RECEIVED') {
      return const SizedBox.shrink();
    }
    return Wrap(spacing: 12, runSpacing: 8, children: [
      if (status == 'DRAFT')
        OutlinedButton.icon(
          icon: const Icon(Icons.edit_outlined, size: 18),
          label: Text(l.edit),
          onPressed: _busy
              ? null
              : () => Navigator.of(context)
                  .pushReplacementNamed(Routes.purchaseOrderForm, arguments: widget.orderId),
        ),
      if (status == 'DRAFT')
        FilledButton.icon(
          icon: const Icon(Icons.send_outlined, size: 18),
          label: Text(l.poSend),
          onPressed: _busy ? null : () async {
            if (await _confirm(l.poSendQ, l.poSendBody)) await _run('send');
          },
        ),
      if (status == 'ORDERED' || status == 'PARTIALLY_RECEIVED')
        FilledButton.icon(
          icon: const Icon(Icons.move_to_inbox_outlined, size: 18),
          label: Text(l.grNew),
          onPressed: _busy
              ? null
              : () => Navigator.of(context)
                  .pushNamed(Routes.goodsReceiptForm, arguments: widget.orderId)
                  .then((_) => _load()),
        ),
      if (status == 'PARTIALLY_RECEIVED')
        OutlinedButton.icon(
          icon: const Icon(Icons.check_circle_outline, size: 18),
          label: Text(l.poClose),
          onPressed: _busy ? null : () async {
            if (await _confirm(l.poCloseQ, l.poCloseBody)) await _run('close');
          },
        ),
      if (status == 'DRAFT' || status == 'ORDERED')
        OutlinedButton.icon(
          icon: const Icon(Icons.cancel_outlined, size: 18),
          label: Text(l.poCancel),
          style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
          onPressed: _busy ? null : () async {
            if (await _confirm(l.poCancelQ, l.poCancelBody)) await _run('cancel');
          },
        ),
    ]);
  }
}
