import 'package:flutter/material.dart';

import '../l10n/l10n_ext.dart';
import 'localized_name.dart';

/// Shared bits for the stock transfer screens.
const kTransferStatuses = ['DRAFT', 'DISPATCHED', 'RECEIVED', 'CANCELLED'];

String transferStatusLabel(BuildContext context, String? status) {
  final l = context.l;
  return switch (status) {
    'DRAFT' => l.statusDraft,
    'DISPATCHED' => l.statusDispatched,
    'RECEIVED' => l.statusReceived,
    'CANCELLED' => l.statusCancelled,
    _ => status ?? '—',
  };
}

Color transferStatusColor(String? status) => switch (status) {
      'DISPATCHED' => const Color(0xFFF57C00),
      'RECEIVED' => const Color(0xFF2E7D32),
      'CANCELLED' => const Color(0xFFC62828),
      _ => const Color(0xFF607D8B),
    };

class TransferStatusChip extends StatelessWidget {
  final String? status;
  const TransferStatusChip(this.status, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = transferStatusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(transferStatusLabel(context, status),
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c)),
    );
  }
}

/// Display name of a place in the current language ("Main Branch" or the Arabic
/// name), falling back to the raw name. [displayName] is the {en, ar} object.
String placeDisplayName(BuildContext context, dynamic displayName, String? fallback) {
  final lang = Localizations.localeOf(context).languageCode;
  if (displayName is Map) {
    final preferred = (displayName[lang] ?? '').toString().trim();
    if (preferred.isNotEmpty) return preferred;
    for (final v in [displayName[uiLanguage], displayName['en'], displayName['ar']]) {
      if (v != null && v.toString().trim().isNotEmpty) return v.toString();
    }
  }
  return fallback ?? '—';
}

/// "Central Warehouse (Warehouse)" for a {kind, name, displayName} place map.
String transferPlaceName(BuildContext context, Map<String, dynamic>? place) {
  if (place == null) return '—';
  final name = placeDisplayName(context, place['displayName'], '${place['name'] ?? '—'}');
  return place['kind'] == 'WAREHOUSE' ? '$name  (${context.l.warehouse})' : name;
}
