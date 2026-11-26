import 'package:flutter/material.dart';

import '../l10n/l10n_ext.dart';
import '../utils/subscription_text.dart';
import 'framed_card.dart';

/// Says plainly that nothing here limits anyone yet.
class NotEnforcedNotice extends StatelessWidget {
  const NotEnforcedNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.info_outline, size: 18, color: scheme.onSecondaryContainer),
        const SizedBox(width: 10),
        Expanded(
            child: Text(context.l.subNotEnforced,
                style: TextStyle(color: scheme.onSecondaryContainer))),
      ]),
    );
  }
}

class StateChip extends StatelessWidget {
  final String state;
  const StateChip(this.state, {super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = switch (state) {
      'ACTIVE' => Colors.green.shade700,
      'TRIAL' => scheme.primary,
      'GRACE' => Colors.orange.shade800,
      'RESTRICTED' || 'SUSPENDED' => scheme.error,
      _ => scheme.outline,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(subscriptionState(context, state),
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color)),
    );
  }
}

/// A label with its value under it.
class Fact extends StatelessWidget {
  final String label;
  final String value;
  const Fact(this.label, this.value, {super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 140),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(fontSize: 12, color: scheme.outline)),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
      ]),
    );
  }
}

class HistoryList extends StatelessWidget {
  final List<Map<String, dynamic>> events;
  const HistoryList(this.events, {super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final small = TextStyle(fontSize: 12, color: scheme.onSurfaceVariant);
    if (events.isEmpty) {
      return Text(context.l.subNoHistory, style: TextStyle(color: scheme.outline));
    }
    return Column(children: [
      for (final e in events)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: SizedBox(
            width: double.infinity,
            child: FramedCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(historyAction(context, '${e['action']}'),
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                Text('${momentText(context, e['at'])}  ·  ${e['actor'] ?? '—'}', style: small),
                if ('${e['details'] ?? ''}'.isNotEmpty) Text('${e['details']}', style: small),
                if (historyChanges(e['oldValue'], e['newValue']).isNotEmpty)
                  Text(historyChanges(e['oldValue'], e['newValue']),
                      style: TextStyle(fontSize: 11, color: scheme.outline)),
              ]),
            ),
          ),
        ),
    ]);
  }
}
