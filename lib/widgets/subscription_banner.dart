import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../models/subscription.dart';
import '../router/routes.dart';
import '../state/auth_state.dart';
import '../utils/number_format.dart';
import '../utils/subscription_text.dart';

/// The server's warning about the company's subscription, above every page.
/// It stays until the server stops sending it. Always in the layout, empty when
/// there is nothing to say, so the page below keeps its place.
class SubscriptionBanner extends StatelessWidget {
  final String currentRoute;
  const SubscriptionBanner({super.key, required this.currentRoute});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    final notice = auth.subscriptionNotice;
    if (notice == null || !notice.hasWarning) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final (background, ink) = switch (notice.warning) {
      'SOON' => (scheme.secondaryContainer, scheme.onSecondaryContainer),
      'URGENT' || 'GRACE' => (Colors.orange.shade100, Colors.brown.shade900),
      _ => (scheme.errorContainer, scheme.onErrorContainer),
    };
    return Material(
      color: background,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(children: [
          Icon(
              notice.warning == 'SOON' ? Icons.info_outline : Icons.warning_amber_rounded,
              size: 18,
              color: ink),
          const SizedBox(width: 10),
          Expanded(
            child: Text(subscriptionWarning(context, notice),
                style: TextStyle(color: ink, fontWeight: FontWeight.w600)),
          ),
          if (auth.canViewSubscription && currentRoute != Routes.mySubscription)
            TextButton(
              onPressed: () =>
                  Navigator.of(context).pushReplacementNamed(Routes.mySubscription),
              style: TextButton.styleFrom(foregroundColor: ink),
              child: Text(context.l.subView),
            ),
        ]),
      ),
    );
  }
}

String subscriptionWarning(BuildContext context, SubscriptionNotice notice) {
  final l = context.l;
  final ends = dayText(context, notice.endsOn);
  final days = fmtCount(notice.daysLeft ?? 0);
  return switch (notice.warning) {
    'SOON' || 'URGENT' => notice.state == 'TRIAL'
        ? l.subWarnTrialEnds(ends, days)
        : l.subWarnEnds(ends, days),
    'GRACE' => l.subWarnGrace(ends, dayText(context, notice.graceEndsOn)),
    'RESTRICTED' => l.subWarnRestricted,
    'SUSPENDED' => l.subWarnSuspended,
    _ => l.subWarnCheck,
  };
}
