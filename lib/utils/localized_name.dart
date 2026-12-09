import 'dart:convert';

/// The interface language ('en' or 'ar'), kept in step with the app locale by
/// WizardAdminApp, so names follow the language without a BuildContext.
String uiLanguage = 'en';

/// Parses a name field that may be a raw JSON string or map like
/// `{"ar":"...","en":"..."}` (as returned by the inventory reports API for
/// `product_name` / `branch_display_name`), preferring the interface
/// language ([uiLanguage]), then the other one. Falls back
/// to [fallback] (e.g. a plain `branch_name` column) if parsing fails or
/// yields nothing.
String parseLocalizedName(dynamic raw, {String fallback = '—'}) {
  if (raw != null) {
    try {
      final m = (raw is Map)
          ? Map<String, dynamic>.from(raw)
          : Map<String, dynamic>.from(jsonDecode(raw.toString()) as Map);
      // First non-empty value: an Arabic-only product is saved with an empty
      // English name, which must not hide the Arabic one.
      for (final v in [m[uiLanguage], m['en'], m['ar'], ...m.values]) {
        final name = (v ?? '').toString().trim();
        if (name.isNotEmpty) return name;
      }
    } catch (_) {}
  }
  return fallback;
}

/// A record's name in the interface language, for records that keep a plain
/// `name` plus an optional `nameAr`: Arabic shows [nameAr] when set.
String nameInUi(Object? name, Object? nameAr, {String fallback = ''}) {
  final ar = '${nameAr ?? ''}'.trim();
  if (uiLanguage == 'ar' && ar.isNotEmpty) return ar;
  final n = '${name ?? ''}'.trim();
  return n.isNotEmpty ? n : (ar.isNotEmpty ? ar : fallback);
}
