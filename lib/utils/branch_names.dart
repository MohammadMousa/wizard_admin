import 'localized_name.dart';

/// Branch display names ("Al Malqa – Riyadh" / "الملقا – الرياض") for screens
/// whose rows carry only the branch code ("malqa") or id. Filled from every
/// store list the app loads; [branchName] falls back to the code.
class BranchNames {
  static final _byId = <int, Object?>{};
  static final _byCode = <String, Object?>{};

  /// Remember one store. [displayName] is a `{"en":..,"ar":..}` map or its JSON.
  static void remember({Object? id, Object? code, Object? displayName}) {
    if (displayName == null) return;
    final i = id is num ? id.toInt() : int.tryParse('${id ?? ''}');
    if (i != null) _byId[i] = displayName;
    final c = '${code ?? ''}'.trim();
    if (c.isNotEmpty) _byCode[c] = displayName;
  }

  static bool get isEmpty => _byId.isEmpty && _byCode.isEmpty;

  /// Forget everything, e.g. when another company is picked.
  static void clear() {
    _byId.clear();
    _byCode.clear();
  }
}

/// The branch's name in the interface language, from its id or code; the code
/// itself (or [fallback]) when no name is known.
String branchName(Object? code, {Object? id, String fallback = '—'}) {
  final i = id is num ? id.toInt() : int.tryParse('${id ?? ''}');
  final c = '${code ?? ''}'.trim();
  final raw = (i != null ? BranchNames._byId[i] : null) ?? BranchNames._byCode[c];
  final name = parseLocalizedName(raw, fallback: '');
  if (name.isNotEmpty) return name;
  return c.isNotEmpty && c != 'null' ? c : fallback;
}
