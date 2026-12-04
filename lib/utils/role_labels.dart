import '../l10n/app_localizations.dart';

/// Friendly, translated names for the server's built-in role constants
/// (`ORGANIZATION_OWNER`, `BRANCH_ADMIN`, …). Custom roles keep their own name.
String? builtInRoleLabel(String? role, AppLocalizations l) => switch (role) {
      'SUPER_ADMIN' => l.roleSuperAdmin,
      'ORGANIZATION_OWNER' => l.roleOrgOwner,
      'BRANCH_ADMIN' => l.roleBranchAdmin,
      'OPERATOR' => l.roleOperator,
      'CASHIER' => l.roleCashier,
      'KIOSK' => l.roleKiosk,
      _ => null,
    };

/// The role's display name; a custom role name is shown as typed.
String roleDisplayName(String? role, AppLocalizations l) {
  if (role == null || role.isEmpty) return l.user;
  return builtInRoleLabel(role, l) ?? role;
}
