import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/organization.dart';
import '../models/subscription.dart';
import '../services/api_client.dart';
import '../utils/branch_names.dart';
import '../utils/localized_name.dart';

class AuthState extends ChangeNotifier {
  String? _token;
  String? _username;
  String? _roleName;
  Set<String> _permissions = {};
  int _apiLevel = 0;

  String? get token => _token;
  String? get username => _username;
  String? get roleName => _roleName;
  Set<String> get permissions => _permissions;
  bool get isLoggedIn => _token != null;

  /// Backend feature level from GET /api/config (0 if the backend predates
  /// this scheme, or the call failed). Lets a feature gate on the exact
  /// level it needs instead of guessing from permissions.
  int get apiLevel => _apiLevel;

  /// Whether the selected company charges VAT (`vatEnabled` from GET
  /// /api/config). True when unknown or absent, so nothing is hidden by mistake.
  bool _vatEnabled = true;
  bool get vatEnabled => _vatEnabled;

  /// Re-reads [vatEnabled] for the signed-in company (or the one a super-admin
  /// acts as). Call after the VAT switch changes. Keeps the old value on failure.
  Future<void> refreshVat() async {
    final token = _token;
    if (token == null) return;
    try {
      final cfg = await ApiClient().getOrgConfig(token, orgId: _acting?.id);
      final v = cfg['vatEnabled']?.toString().toLowerCase();
      final next = v != 'false';
      if (next != _vatEnabled) {
        _vatEnabled = next;
        notifyListeners();
      }
    } catch (_) {}
  }

  bool hasPermission(String permission) => _permissions.contains(permission);

  // ── Super-admin "acting as" organization (backend api level 3) ─────────────
  // A super-admin belongs to organization 0, so org-scoped screens are empty
  // until one is picked. The pick lives in memory only (one per tab) and goes
  // out as a header on every request.
  List<Organization> _organizations = const [];
  Organization? _acting;

  // appName system property (from sign-in), shown where an organization cannot be picked.
  String _appName = 'Wizard';
  String get appName => _appName;

  // The company's subscription, as the server reports it now. Kept in memory
  // only: a saved copy could warn about something already paid.
  SubscriptionNotice? _subscriptionNotice;
  SubscriptionNotice? get subscriptionNotice => _subscriptionNotice;
  bool _subscriptionEnforced = false;
  /// The company's own Subscription page: only where subscriptions apply.
  bool get canViewSubscription => !isSuperAdmin && canManageSettings && _subscriptionEnforced;

  // The company's theme and menu layout. The super admin keeps the Wizard look,
  // so the platform stays visibly apart from the companies on it.
  String? _themeKey;
  String? _navLayout;
  String? get themeKey => _themeKey;
  String get navLayout => _navLayout ?? 'top';

  Future<void> _readAppearance() async {
    final token = _token;
    if (token == null || isSuperAdmin) {
      _themeKey = null;
      _navLayout = null;
      return;
    }
    try {
      final a = await ApiClient().getAppearance(token);
      _themeKey = a['themeKey'] as String?;
      _navLayout = a['navLayout'] as String?;
    } catch (_) {} // an older server, or offline: the look stays
  }

  /// After the company's choice is saved.
  void setAppearance(String? themeKey, String? navLayout) {
    if (isSuperAdmin) return;
    _themeKey = themeKey;
    _navLayout = navLayout;
    notifyListeners();
  }

  Future<void> _readSubscription() async {
    final token = _token;
    if (token == null || isSuperAdmin) {
      _subscriptionNotice = null;
      _subscriptionEnforced = false;
      return;
    }
    try {
      final me = await ApiClient().getMe(token);
      _subscriptionNotice = SubscriptionNotice.fromJson(me['subscription']);
    } catch (_) {} // keep the last answer
    if (!canManageSettings) {
      _subscriptionEnforced = false;
      return;
    }
    try {
      final own = await ApiClient().getOwnSubscription(token);
      _subscriptionEnforced = own['enforced'] == true;
    } on ApiException catch (e) {
      // Not allowed, or a server without subscriptions: no page.
      if (e.statusCode == 403 || e.statusCode == 404) _subscriptionEnforced = false;
    } catch (_) {}
  }

  Future<void> refreshSubscription() async {
    await _readSubscription();
    await _readAppearance();
    notifyListeners();
  }

  // The account's own company (none for a super admin).
  String? _companyName;
  String? _companyNameAr;

  /// The company's name in the interface language: Arabic shows the Arabic
  /// name from Receipt Info when the server sent one.
  String? get companyName {
    if (_companyName == null && _companyNameAr == null) return null;
    return nameInUi(_companyName, _companyNameAr);
  }

  // The company's picture (a relative path on the server), or null.
  String? _companyLogo;
  String? get companyLogoUrl => _companyLogo;

  Future<void> _keepLogo(Object? path) async {
    final next = path is String && path.isNotEmpty ? path : null;
    final prefs = await SharedPreferences.getInstance();
    if (next == null) {
      await prefs.remove('admin_company_logo');
    } else {
      await prefs.setString('admin_company_logo', next);
    }
    _companyLogo = next;
  }

  Future<void> _refreshLogo() async {
    final token = _token;
    if (token == null || isSuperAdmin) return;
    try {
      await _keepLogo((await ApiClient().getMe(token))['logoUrl']);
    } catch (_) {} // keep the saved picture
  }

  Future<void> _keepCompanyName(String? name, String? nameAr) async {
    _companyName = (name == null || name.isEmpty) ? null : name;
    _companyNameAr = (nameAr == null || nameAr.trim().isEmpty) ? null : nameAr.trim();
    final prefs = await SharedPreferences.getInstance();
    if (_companyName == null) {
      await prefs.remove('admin_company_name');
    } else {
      await prefs.setString('admin_company_name', _companyName!);
    }
    if (_companyNameAr == null) {
      await prefs.remove('admin_company_name_ar');
    } else {
      await prefs.setString('admin_company_name_ar', _companyNameAr!);
    }
  }

  /// Picks up a rename. An account that may not read it keeps the saved name.
  Future<void> _refreshCompanyName() async {
    final token = _token;
    if (token == null || isSuperAdmin) return;
    try {
      final info = await ApiClient().getOrganizationInfo(token);
      final name = info['name']?.toString();
      // Keeps the Arabic name from login unless this answer carries one.
      if (name != null && name.isNotEmpty) {
        await _keepCompanyName(name, info['nameAr']?.toString() ?? _companyNameAr);
      }
    } catch (_) {}
  }

  // Own profile picture (api level 5); loaded once per sign-in.
  int? _avatarResourceId;
  bool _avatarLoaded = false;
  int? get avatarResourceId => _avatarResourceId;
  bool get avatarLoaded => _avatarLoaded;
  void setAvatar(int? id) {
    _avatarResourceId = id;
    _avatarLoaded = true;
    notifyListeners();
  }

  bool get isSuperAdmin => hasPermission('MANAGE_SYSTEM');

  // Permissions split out of broader ones on newer servers. A server that
  // does not know them sends none, so then the screens stay shown as before
  // (settings fall back to the old store permission).
  static const _splitKeys = {
    'VIEW_REPORTS',
    'EXPORT_REPORTS',
    'MANAGE_PAYMENT_METHODS',
    'MANAGE_INTEGRATIONS',
    'MANAGE_SETTINGS',
    'VIEW_INVENTORY_REPORTS',
    'VIEW_ORGANIZATION_AUDIT',
  };
  bool get _serverSplitsPermissions => _permissions.any(_splitKeys.contains);
  // An older server is told apart by what it does send. No permissions at all
  // means no access, not an older server.
  bool get _olderServer => _permissions.isNotEmpty && !_serverSplitsPermissions;
  bool get canViewReports => _olderServer || hasPermission('VIEW_REPORTS');
  bool get canViewInventoryReports =>
      _olderServer || hasPermission('VIEW_INVENTORY_REPORTS');
  bool get canExportReports => _olderServer || hasPermission('EXPORT_REPORTS');
  bool get canManagePaymentMethods =>
      _olderServer || hasPermission('MANAGE_PAYMENT_METHODS');
  bool get canManageIntegrations =>
      _olderServer || hasPermission('MANAGE_INTEGRATIONS');
  bool get canManageSettings =>
      _serverSplitsPermissions ? hasPermission('MANAGE_SETTINGS') : hasPermission('MANAGE_STORES');
  /// Inventory wastes (api level 5).
  bool get canViewWastes => _apiLevel >= 5 && (isSuperAdmin || hasPermission('VIEW_WASTES'));
  bool get canCreateWastes => _apiLevel >= 5 && (isSuperAdmin || hasPermission('CREATE_WASTES'));
  /// Audit menu: super admin, or VIEW_ORGANIZATION_AUDIT (api level 5).
  bool get canViewAudit =>
      _apiLevel >= 5 ? (isSuperAdmin || hasPermission('VIEW_ORGANIZATION_AUDIT')) : (_apiLevel >= 3 && isSuperAdmin);
  List<Organization> get organizations => _organizations;
  Organization? get actingOrganization => _acting;

  /// True when a super-admin must choose before org-scoped screens show data.
  bool get needsOrganizationPick =>
      isSuperAdmin && _apiLevel >= 3 && _organizations.length > 1 && _acting == null;

  /// Loads the organizations a super-admin can act as; with exactly one it is
  /// picked automatically. Never sends the header to a backend below level 3.
  Future<void> loadOrganizations() async {
    if (_token == null || !isSuperAdmin || _apiLevel < 3) {
      _clearActing();
      _organizations = const [];
      return;
    }
    try {
      _organizations = await ApiClient().getOrganizations(_token!);
    } catch (_) {
      return; // keep what we had
    }
    if (_organizations.length == 1) {
      _setActing(_organizations.first);
    } else if (_organizations.isEmpty) {
      _clearActing();
    } else if (_acting == null || !_organizations.any((o) => o.id == _acting!.id)) {
      // The company this username used last on this browser, else the first.
      final saved = (await SharedPreferences.getInstance()).getInt(_actingOrgKey);
      _setActing(_organizations.where((o) => o.id == saved).firstOrNull ?? _organizations.first);
    }
  }

  String get _actingOrgKey => 'admin_acting_org_$_username';

  /// Re-reads the list and tells the screens (the refresh button).
  Future<void> refreshOrganizations() async {
    await loadOrganizations();
    notifyListeners();
  }

  /// Switches the organization the super-admin acts as.
  void selectOrganization(Organization org) {
    BranchNames.clear();
    _setActing(org);
    final key = _actingOrgKey;
    SharedPreferences.getInstance().then((p) => p.setInt(key, org.id));
    notifyListeners();
    refreshVat();
  }

  void _setActing(Organization org) {
    _acting = org;
    ApiClient.actingOrganizationId = org.id;
  }

  void _clearActing() {
    _acting = null;
    ApiClient.actingOrganizationId = null;
  }

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString('admin_token');
    _username = prefs.getString('admin_username');
    _appName = prefs.getString('admin_app_name') ?? _appName;
    _roleName = prefs.getString('admin_role');
    _companyName = prefs.getString('admin_company_name');
    _companyNameAr = prefs.getString('admin_company_name_ar');
    _companyLogo = prefs.getString('admin_company_logo');
    _permissions = (prefs.getStringList('admin_permissions') ?? const []).toSet();
    await _loadApiLevel();
    // The saved role and permissions are only a copy from the last login or
    // refresh. A backend release can add permissions (e.g. coupons) that an
    // already-saved session never received, so those menu entries stayed
    // hidden until the user signed in again. Whenever the backend's feature
    // level differs from the level the copy was saved at, re-read it once.
    // Normal starts cost nothing extra: the level is fetched above anyway.
    // A saved copy without a level (older app version) counts as different,
    // so it refreshes once on the first start after this change.
    if (_token != null && _apiLevel > 0 && prefs.getInt('admin_permissions_level') != _apiLevel) {
      try {
        await refreshSession();
        return;
      } on ApiException catch (e) {
        if (e.statusCode == 401) {
          await logout(); // the session is gone on the server
          return;
        }
        // Any other failure: keep the saved copy and try again next start.
      } catch (_) {}
    }
    await loadOrganizations();
    await refreshVat();
    await _refreshCompanyName();
    await _refreshLogo();
    await _readSubscription();
    await _readAppearance();
    notifyListeners();
  }

  Future<void> _loadApiLevel() async {
    try {
      final config = await ApiClient().getConfig();
      _apiLevel = int.tryParse(config['api_level']?.toString() ?? '') ?? 0;
    } catch (_) {
      // Keep the previous level — never enable new features on a failed check.
    }
  }

  Future<void> setSession(
    String token,
    String username, {
    String? roleName,
    Set<String> permissions = const {},
    String? appName,
    String? companyName,
    String? companyNameAr,
    String? logoUrl,
  }) async {
    await _keepCompanyName(companyName, companyNameAr);
    await _keepLogo(logoUrl);
    if (appName != null && appName.isNotEmpty) {
      _appName = appName;
      (await SharedPreferences.getInstance()).setString('admin_app_name', appName);
    }
    _token = token;
    _username = username;
    _roleName = roleName ?? _inferRoleName(permissions);
    _permissions = permissions;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('admin_token', token);
    await prefs.setString('admin_username', username);
    if (_roleName != null) {
      await prefs.setString('admin_role', _roleName!);
    } else {
      await prefs.remove('admin_role');
    }
    await prefs.setStringList('admin_permissions', permissions.toList());
    await _loadApiLevel();
    if (_apiLevel > 0) await prefs.setInt('admin_permissions_level', _apiLevel);
    await loadOrganizations();
    await refreshVat();
    await _refreshCompanyName();
    await _readSubscription();
    await _readAppearance();
    notifyListeners();
  }

  /// Re-reads role and permissions from the server without a new login, so a
  /// permission change shows up at once. Throws [ApiException] on failure
  /// (a 401 means the session is gone: the caller signs out).
  Future<void> refreshSession() async {
    final token = _token;
    if (token == null) return;
    final me = await ApiClient().getMe(token);
    final permissions = ((me['permissions'] as List?) ?? const []).map((e) => e.toString()).toSet();
    _permissions = permissions;
    _roleName = me['roleName']?.toString() ?? _inferRoleName(permissions);
    final prefs = await SharedPreferences.getInstance();
    if (_roleName != null) {
      await prefs.setString('admin_role', _roleName!);
    } else {
      await prefs.remove('admin_role');
    }
    await prefs.setStringList('admin_permissions', permissions.toList());
    await _loadApiLevel();
    if (_apiLevel > 0) await prefs.setInt('admin_permissions_level', _apiLevel);
    await loadOrganizations();
    await refreshVat();
    await _refreshCompanyName();
    await _keepLogo(me['logoUrl']);
    await _readSubscription();
    await _readAppearance();
    notifyListeners();
  }

  // Fallback only — used when the server sends no role name (old servers). A
  // custom role's name always comes from the server, never from this guess.
  String? _inferRoleName(Set<String> permissions) {
    if (permissions.contains('MANAGE_SYSTEM')) return 'SUPER_ADMIN';
    if (permissions.contains('MANAGE_USERS')) return 'ORGANIZATION_OWNER';
    if (permissions.contains('MANAGE_STORES')) return 'BRANCH_ADMIN';
    if (permissions.contains('EDIT_PRODUCTS')) return 'OPERATOR';
    if (permissions.contains('VIEW_ALL_ORDERS')) return 'CASHIER';
    if (permissions.isNotEmpty) return 'KIOSK';
    return null;
  }

  Future<void> logout() async {
    BranchNames.clear();
    final oldToken = _token;
    _token = null;
    _username = null;
    _roleName = null;
    _permissions = {};
    _organizations = const [];
    _avatarResourceId = null;
    _avatarLoaded = false;
    _vatEnabled = true;
    _companyName = null;
    _companyNameAr = null;
    _companyLogo = null;
    _subscriptionNotice = null;
    _subscriptionEnforced = false;
    _themeKey = null;
    _navLayout = null;
    _clearActing();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('admin_token');
    await prefs.remove('admin_username');
    await prefs.remove('admin_role');
    await prefs.remove('admin_permissions');
    await prefs.remove('admin_permissions_level');
    await prefs.remove('admin_company_name');
    await prefs.remove('admin_company_logo');
    notifyListeners();
    // Delete the session row on the server too (tokens never expire).
    if (oldToken != null) await ApiClient().logout(oldToken);
  }
}
