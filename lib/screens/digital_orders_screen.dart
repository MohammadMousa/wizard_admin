import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/number_format.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/error_dialog.dart';
import '../widgets/framed_card.dart';

/// Digital purchases: who holds access, how much they downloaded, revoke / reissue.
class DigitalOrdersScreen extends StatefulWidget {
  const DigitalOrdersScreen({super.key});

  @override
  State<DigitalOrdersScreen> createState() => _DigitalOrdersScreenState();
}

class _DigitalOrdersScreenState extends State<DigitalOrdersScreen> {
  bool _loading = true;
  bool _busy = false;
  String? _status;
  final _order = TextEditingController();
  final _user = TextEditingController();
  List<Map<String, dynamic>> _rows = const [];

  String get _token => context.read<AuthState>().token ?? '';
  bool get _canAct => context.read<AuthState>().hasPermission('PROCESS_ORDERS');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _order.dispose();
    _user.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final q = Uri(queryParameters: {
        if (_status != null) 'status': _status!,
        if (_order.text.trim().isNotEmpty) 'orderId': _order.text.trim(),
        if (_user.text.trim().isNotEmpty) 'username': _user.text.trim(),
      }).query;
      final data = await ApiClient().jsonCall('GET', '/api/admin/digital/entitlements?$q', _token) as Map;
      if (!mounted) return;
      setState(() {
        _rows = (data['entitlements'] as List).cast<Map<String, dynamic>>();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      await showErrorDialog(context, e is ApiException ? e.message : '$e');
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      await _load();
    } catch (e) {
      if (mounted) await showErrorDialog(context, e is ApiException ? e.message : '$e');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _revoke(Map<String, dynamic> e) async {
    final l = context.l;
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.digRevoke),
        content: SizedBox(
            width: 380,
            child: TextField(
                controller: c, maxLength: 200, decoration: InputDecoration(labelText: l.digReason))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l.digRevoke)),
        ],
      ),
    );
    final reason = c.text.trim();
    if (ok != true) return;
    await _run(() => ApiClient()
        .jsonCall('POST', '/api/admin/digital/entitlements/${e['id']}/revoke', _token, {'reason': reason}));
  }

  Future<void> _reissue(Map<String, dynamic> e) => _run(() => ApiClient()
      .jsonCall('POST', '/api/admin/digital/entitlements/${e['id']}/reissue', _token));

  String _day(dynamic v) => v == null ? '—' : '$v'.replaceFirst('T', ' ').split('.').first;

  Widget _card(Map<String, dynamic> e) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final small = TextStyle(fontSize: 12, color: scheme.onSurfaceVariant);
    final active = e['status'] == 'ACTIVE';
    final history = ((e['history'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final limit = e['downloadLimit'];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: FramedCard(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Text('${e['productName'] ?? '#${e['productId']}'}',
                    style: const TextStyle(fontWeight: FontWeight.w700))),
            Chip(
                label: Text(active ? l.digActive : l.digRevoked,
                    style: TextStyle(color: active ? Colors.green.shade700 : scheme.error))),
          ]),
          Text(
              [
                '${l.digOrder} #${e['orderId']}',
                '${e['username'] ?? ''}',
                '${l.digDownloads}: ${fmtCount(e['downloadsUsed'])}${limit == null ? '' : ' / ${fmtCount(limit)}'}',
                '${l.digExpires}: ${_day(e['expiresAt'])}',
              ].join('  ·  '),
              style: small),
          if ('${e['licenseCode'] ?? ''}'.isNotEmpty)
            SelectableText('${l.digLicense}: ${e['licenseCode']}', style: small),
          if ('${e['revokeReason'] ?? ''}'.isNotEmpty)
            Text('${l.digReason}: ${e['revokeReason']}', style: TextStyle(fontSize: 12, color: scheme.error)),
          if (history.isNotEmpty)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(l.digHistory, style: const TextStyle(fontSize: 13)),
              children: [
                for (final h in history)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text('${_day(h['at'])}  ·  ${h['outcome']}  ·  ${h['ip'] ?? ''}', style: small),
                  ),
              ],
            ),
          if (_canAct)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(spacing: 8, children: [
                if (active)
                  OutlinedButton(onPressed: _busy ? null : () => _revoke(e), child: Text(l.digRevoke)),
                FilledButton(onPressed: _busy ? null : () => _reissue(e), child: Text(l.digReissue)),
              ]),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const AdminSidebar(currentRoute: Routes.digitalOrders),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: EdgeInsets.fromLTRB(pagePad(context), 24, pagePad(context), 8),
              child: Row(children: [
                Text(l.navDigitalOrders,
                    style: Theme.of(context)
                        .textTheme
                        .headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w700)),
                const Spacer(),
                IconButton(
                    icon: const Icon(Icons.refresh_outlined),
                    tooltip: l.refresh,
                    onPressed: _loading ? null : _load),
              ]),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: pagePad(context)),
              child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                for (final s in const [null, 'ACTIVE', 'REVOKED'])
                  ChoiceChip(
                    label: Text(switch (s) { null => l.all, 'ACTIVE' => l.digActive, _ => l.digRevoked }),
                    selected: _status == s,
                    onSelected: (_) {
                      _status = s;
                      _load();
                    },
                  ),
                SizedBox(
                    width: 140,
                    child: TextField(
                        controller: _order,
                        decoration: InputDecoration(labelText: l.digOrder, isDense: true),
                        onSubmitted: (_) => _load())),
                SizedBox(
                    width: 180,
                    child: TextField(
                        controller: _user,
                        decoration: InputDecoration(labelText: l.digCustomer, isDense: true),
                        onSubmitted: (_) => _load())),
              ]),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(padding: EdgeInsets.all(pagePad(context)), children: [
                      if (_rows.isEmpty) Text(l.digNone, style: TextStyle(color: scheme.outline)),
                      for (final e in _rows) _card(e),
                    ]),
            ),
          ]),
        ),
      ]),
    );
  }
}
