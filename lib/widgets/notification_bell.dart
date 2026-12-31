import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../models/notification.dart';
import '../models/subscription.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/locale_format.dart';
import '../utils/number_format.dart';
import '../utils/subscription_text.dart';
import 'error_dialog.dart';
import 'written_text.dart';

/// The last count seen, shared by every page's bell so it does not blink on
/// navigation. Kept for one sign-in only.
final _unread = ValueNotifier<int>(0);
String? _unreadFor;

/// The bell in the top bar, for the super admin and company owners. Asks again
/// about once a minute while its page is the one on screen.
class NotificationBell extends StatefulWidget {
  final Color color;
  const NotificationBell({super.key, required this.color});

  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _count());
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) _count();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  bool _shown(AuthState auth) => auth.isSuperAdmin || auth.canViewSubscription;

  Future<void> _count() async {
    if (!mounted) return;
    final auth = context.read<AuthState>();
    final token = auth.token;
    if (token == null || !_shown(auth)) return;
    if (token != _unreadFor) {
      _unreadFor = token;
      _unread.value = 0;
    }
    try {
      final page = await ApiClient().getNotifications(token, limit: 1);
      if (_unreadFor == token) _unread.value = page.unreadCount;
    } catch (_) {
      // A background check stays quiet; opening the list shows the error.
    }
  }

  Future<void> _open() async {
    final picked = await showDialog<AppNotification>(
        context: context, builder: (_) => const _NotificationsDialog());
    if (picked != null && mounted) await _follow(picked);
    await _count();
  }

  /// Opens the page a notification is about.
  Future<void> _follow(AppNotification n) async {
    final auth = context.read<AuthState>();
    final nav = Navigator.of(context);
    if (!auth.isSuperAdmin) {
      nav.pushReplacementNamed(Routes.mySubscription);
      return;
    }
    if (n.type == 'PAYMENT_CLAIMED' || n.type == 'PAID_TWICE' || n.type == 'CARD_CHARGE_GAVE_UP') {
      nav.pushReplacementNamed(Routes.subscriptions, arguments: 'invoices');
      return;
    }
    if (n.type == 'COURTESY_REQUESTED') {
      nav.pushReplacementNamed(Routes.subscriptions, arguments: 'courtesy');
      return;
    }
    try {
      final overview = await ApiClient().getSubscriptions(auth.token ?? '');
      final company = [
        for (final c in (overview['companies'] as List? ?? const []))
          SubscriptionSummary.fromJson(c as Map<String, dynamic>),
      ].where((c) => c.organizationId == n.organizationId).firstOrNull;
      if (!mounted) return;
      if (company == null) {
        nav.pushReplacementNamed(Routes.subscriptions);
      } else {
        nav.pushNamed(Routes.subscriptionCompany, arguments: company);
      }
    } catch (e) {
      if (mounted) await showErrorDialog(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_shown(context.watch<AuthState>())) return const SizedBox.shrink();
    return ValueListenableBuilder<int>(
      valueListenable: _unread,
      builder: (context, count, _) => IconButton(
        tooltip: context.l.ntfTitle,
        onPressed: _open,
        icon: Badge(
          isLabelVisible: count > 0,
          label: Text(fmtCount(count)),
          child: Icon(Icons.notifications_outlined, size: 20, color: widget.color),
        ),
      ),
    );
  }
}

class _NotificationsDialog extends StatefulWidget {
  const _NotificationsDialog();

  @override
  State<_NotificationsDialog> createState() => _NotificationsDialogState();
}

class _NotificationsDialogState extends State<_NotificationsDialog> {
  static const _pageSize = 30;
  final List<AppNotification> _items = [];
  bool _loading = true;
  bool _more = false;
  int _unreadCount = 0;

  String get _token => context.read<AuthState>().token ?? '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load({bool fresh = true}) async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final page = await ApiClient().getNotifications(_token,
          limit: _pageSize, beforeId: fresh || _items.isEmpty ? null : _items.last.id);
      if (!mounted) return;
      setState(() {
        if (fresh) _items.clear();
        _items.addAll(page.items);
        _more = page.items.length == _pageSize;
        _unreadCount = page.unreadCount;
        _unread.value = page.unreadCount;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      await showErrorDialog(context, '$e');
    }
  }

  Future<void> _markAll() async {
    try {
      await ApiClient().markNotificationsRead(_token);
      await _load();
    } catch (e) {
      if (mounted) await showErrorDialog(context, '$e');
    }
  }

  Future<void> _pick(AppNotification n) async {
    final nav = Navigator.of(context);
    if (!n.read) {
      try {
        await ApiClient().markNotificationsRead(_token, id: n.id);
      } catch (e) {
        if (mounted) await showErrorDialog(context, '$e');
        return;
      }
    }
    if (mounted) nav.pop(n);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final language = languageOf(context);
    final superAdmin = context.read<AuthState>().isSuperAdmin;
    return AlertDialog(
      title: Row(children: [
        Expanded(child: Text(l.ntfTitle)),
        if (_unreadCount > 0) TextButton(onPressed: _markAll, child: Text(l.ntfMarkAll)),
      ]),
      contentPadding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
      content: SizedBox(
        width: 480,
        height: 440,
        child: _items.isEmpty
            ? Center(child: _loading ? const CircularProgressIndicator() : Text(l.ntfNone))
            // Tile colours are painted on the nearest Material, so the list
            // needs its own to stay inside its box.
            : Material(
                type: MaterialType.transparency,
                clipBehavior: Clip.hardEdge,
                child: ListView(children: [
                for (final n in _items)
                  ListTile(
                    onTap: () => _pick(n),
                    tileColor: n.read ? null : scheme.primary.withValues(alpha: 0.07),
                    leading: Icon(
                      switch (n.severity) {
                        'URGENT' => Icons.error_outline,
                        'WARNING' => Icons.warning_amber_rounded,
                        _ => Icons.info_outline,
                      },
                      color: switch (n.severity) {
                        'URGENT' => scheme.error,
                        'WARNING' => Colors.orange.shade800,
                        _ => scheme.primary,
                      },
                    ),
                    title: WrittenText(nameFor(n.title, language) ?? '',
                        style: TextStyle(
                            fontWeight: n.read ? FontWeight.w500 : FontWeight.w700)),
                    subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      WrittenText(nameFor(n.body, language) ?? ''),
                      const SizedBox(height: 2),
                      Text(
                          [
                            if (superAdmin && n.companyName != null) isolate(n.companyName!),
                            momentText(context, n.createdAt?.toIso8601String()),
                          ].join('  ·  '),
                          style: TextStyle(fontSize: 12, color: scheme.outline)),
                    ]),
                  ),
                if (_more)
                  Center(
                    child: TextButton(
                      onPressed: _loading ? null : () => _load(fresh: false),
                      child: Text(l.ntfLoadMore),
                    ),
                  ),
              ])),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(l.close))],
    );
  }
}
