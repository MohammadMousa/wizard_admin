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
import '../widgets/subscription_dialogs.dart' show confirmDialog;

/// Customer reviews of products: approve, reject, answer, remove.
class ReviewsScreen extends StatefulWidget {
  const ReviewsScreen({super.key});

  @override
  State<ReviewsScreen> createState() => _ReviewsScreenState();
}

class _ReviewsScreenState extends State<ReviewsScreen> {
  static const _size = 20;
  bool _loading = true;
  bool _busy = false;
  String? _status = 'PENDING';
  int _page = 0;
  int _total = 0;
  bool _moderated = true;
  List<Map<String, dynamic>> _reviews = const [];

  String get _token => context.read<AuthState>().token ?? '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final api = ApiClient();
      final q = Uri(queryParameters: {
        'page': '$_page',
        'size': '$_size',
        if (_status != null) 'status': _status!,
      }).query;
      final data = await api.jsonCall('GET', '/api/admin/reviews?$q', _token) as Map;
      var moderated = _moderated;
      try {
        final props = await api.getOrganizationProperties(_token);
        final p = props.where((e) => e['key'] == 'reviews_require_approval').firstOrNull;
        if (p != null) moderated = '${p['value']}'.toLowerCase() != 'false';
      } catch (_) {/* the setting is optional here */}
      if (!mounted) return;
      setState(() {
        _reviews = (data['reviews'] as List).cast<Map<String, dynamic>>();
        _total = (data['totalCount'] as num?)?.toInt() ?? _reviews.length;
        _moderated = moderated;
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

  Future<void> _setModeration(bool on) => _run(() async {
        await ApiClient().putOrganizationProperties(
            _token, {'reviews_require_approval': on ? 'true' : 'false'});
      });

  Future<void> _reply(Map<String, dynamic> r) async {
    final l = context.l;
    final c = TextEditingController(text: '${r['merchantReply'] ?? ''}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.revReply),
        content: SizedBox(
          width: 420,
          child: TextField(
              controller: c,
              maxLines: 4,
              maxLength: 1000,
              decoration: InputDecoration(helperText: l.revReplyHint)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l.save)),
        ],
      ),
    );
    final text = c.text.trim();
    if (ok != true) return;
    await _run(() => ApiClient().jsonCall('PUT', '/api/admin/reviews/${r['id']}/reply', _token, {'reply': text}));
  }

  Future<void> _delete(Map<String, dynamic> r) async {
    final l = context.l;
    final yes = await confirmDialog(context,
        title: l.revDelete, message: l.revDeleteConfirm, action: l.revDelete);
    if (yes) await _run(() => ApiClient().jsonCall('DELETE', '/api/admin/reviews/${r['id']}', _token));
  }

  Color _color(String s, ColorScheme c) => switch (s) {
        'APPROVED' => Colors.green.shade700,
        'REJECTED' => c.error,
        _ => Colors.orange.shade800,
      };

  Widget _card(Map<String, dynamic> r) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final status = '${r['status']}';
    final rating = (r['rating'] as num?)?.toInt() ?? 0;
    final small = TextStyle(fontSize: 12, color: scheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: FramedCard(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Text('${r['productName'] ?? ''}',
                    style: const TextStyle(fontWeight: FontWeight.w700))),
            Chip(
                label: Text(switch (status) {
                  'APPROVED' => l.revApproved,
                  'REJECTED' => l.revRejected,
                  _ => l.revPending,
                }, style: TextStyle(color: _color(status, scheme)))),
          ]),
          Row(children: [
            for (var i = 1; i <= 5; i++)
              Icon(i <= rating ? Icons.star : Icons.star_border, size: 18, color: Colors.amber.shade700),
            const SizedBox(width: 8),
            Text(
                [
                  '${r['username'] ?? r['reviewer'] ?? ''}',
                  if (r['verifiedPurchase'] == true) l.revVerified,
                  '${r['createdAt'] ?? ''}'.replaceFirst('T', ' ').split('.').first,
                ].join('  ·  '),
                style: small),
          ]),
          if ('${r['title'] ?? ''}'.isNotEmpty)
            Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('${r['title']}', style: const TextStyle(fontWeight: FontWeight.w600))),
          if ('${r['body'] ?? ''}'.isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 4), child: Text('${r['body']}')),
          if ('${r['merchantReply'] ?? ''}'.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(8),
              color: scheme.surfaceContainerHighest,
              child: Text('${l.revYourReply}: ${r['merchantReply']}', style: small),
            ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            if (status != 'APPROVED')
              FilledButton(
                  onPressed: _busy
                      ? null
                      : () => _run(() => ApiClient()
                          .jsonCall('POST', '/api/admin/reviews/${r['id']}/approve', _token)),
                  child: Text(l.revApprove)),
            if (status != 'REJECTED')
              OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _run(() => ApiClient()
                          .jsonCall('POST', '/api/admin/reviews/${r['id']}/reject', _token)),
                  child: Text(l.revReject)),
            TextButton(onPressed: _busy ? null : () => _reply(r), child: Text(l.revReply)),
            TextButton(onPressed: _busy ? null : () => _delete(r), child: Text(l.revDelete)),
          ]),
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
        const AdminSidebar(currentRoute: Routes.reviews),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: EdgeInsets.fromLTRB(pagePad(context), 24, pagePad(context), 8),
              child: Row(children: [
                Text(l.navReviews,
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
                for (final s in const [null, 'PENDING', 'APPROVED', 'REJECTED'])
                  ChoiceChip(
                    label: Text(switch (s) {
                      null => l.all,
                      'PENDING' => l.revPending,
                      'APPROVED' => l.revApproved,
                      _ => l.revRejected,
                    }),
                    selected: _status == s,
                    onSelected: (_) {
                      _status = s;
                      _page = 0;
                      _load();
                    },
                  ),
                const SizedBox(width: 16),
                Switch(value: _moderated, onChanged: _busy ? null : _setModeration),
                Text(l.revRequireApproval),
              ]),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(padding: EdgeInsets.all(pagePad(context)), children: [
                      if (_reviews.isEmpty)
                        Text(l.revNone, style: TextStyle(color: scheme.outline)),
                      for (final r in _reviews) _card(r),
                      if (_total > _size)
                        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          IconButton(
                              icon: const Icon(Icons.chevron_left),
                              onPressed: _page == 0
                                  ? null
                                  : () {
                                      _page--;
                                      _load();
                                    }),
                          Text('${fmtCount(_page + 1)} / ${fmtCount((_total / _size).ceil())}'),
                          IconButton(
                              icon: const Icon(Icons.chevron_right),
                              onPressed: (_page + 1) * _size >= _total
                                  ? null
                                  : () {
                                      _page++;
                                      _load();
                                    }),
                        ]),
                    ]),
            ),
          ]),
        ),
      ]),
    );
  }
}
