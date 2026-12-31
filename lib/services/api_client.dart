import 'dart:convert';
import 'dart:ui' show Locale;
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../config/app_config.dart';
import '../models/account_user.dart';
import '../models/category.dart';
import '../models/device.dart';
import '../models/employee.dart';
import '../models/courtesy.dart';
import '../models/invoice.dart';
import '../models/notification.dart';
import '../models/payment_method.dart';
import '../models/receipt_info.dart';
import '../models/role.dart';
import '../models/resource.dart';
import '../models/branch_group.dart';
import '../utils/subscription_text.dart' show featureLabel;
import 'app_info.dart';
import '../models/organization.dart';
import '../models/shipping_settings.dart';
import '../models/store.dart';
import '../models/subscription.dart';
import '../l10n/app_localizations.dart';
import '../utils/branch_names.dart';

/// Server-enforced max page size for admin list/report endpoints
/// (docs/inventory.md: "size (1–100, default 20)"). Requesting more is
/// silently clamped back down to the default by the backend rather than
/// honored or rejected — screens that need "everything" must page through
/// results at this size instead of asking for one huge page.
const kMaxApiPageSize = 100;

class ApiException implements Exception {
  final int statusCode;
  final String message;
  /// Set on a login lockout (429/423): seconds until the account unlocks.
  final int? retryAfterSeconds;
  const ApiException(this.statusCode, this.message, {this.retryAfterSeconds});
  @override
  String toString() => message;
}

/// The server refused one form field; [field] is its name in the request.
class FieldInvalidException extends ApiException {
  final String field;
  const FieldInvalidException(this.field, String message) : super(400, message);
}

/// Removing a payment account was refused: payments are still waiting there.
class PaymentsPendingException extends ApiException {
  final int pending;
  const PaymentsPendingException(this.pending, String message) : super(409, message);
}

class ApiClient {
  final http.Client _http;
  ApiClient({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  Uri _uri(String path) => Uri.parse('${AppConfig.apiBaseUrl}$path');

  /// Organization a super-admin is acting as (null = none picked). Kept in memory
  /// only, so every browser tab has its own; set by AuthState, sent on every call.
  static int? actingOrganizationId;

  /// Authorization plus, for a super-admin acting as an organization, the
  /// organization header. Use this for any request built outside `_headers`.
  static Map<String, String> authHeaders(String token) => {
        'Authorization': 'Bearer $token',
        if (actingOrganizationId != null) 'X-Organization-Id': '$actingOrganizationId',
      };

  Map<String, String> _headers({String? token}) => {
        'Content-Type': 'application/json',
        if (token != null) ...authHeaders(token),
      };

  /// The interface language, for the few messages the portal words itself.
  /// Kept current by LocaleState.
  static String uiLanguage = 'en';

  /// What the portal says when the company's subscription refuses an action.
  static String? _subscriptionRefusal(Object? code, [Object? feature]) {
    final l = lookupAppLocalizations(Locale(uiLanguage));
    return switch (code) {
      'FEATURE_NOT_IN_PLAN' => l.subRefusedFeature(feature is String ? featureLabel(l, feature) : '—'),
      'REQUEST_PENDING' => l.subRefusedPending,
      'PLAN_LIMIT_REACHED' => l.subRefusedLimit,
      'SUBSCRIPTION_RESTRICTED' => l.subRefusedRestricted,
      'SUBSCRIPTION_SUSPENDED' => l.subRefusedSuspended,
      'PRICE_NOT_SET' => l.subRefusedNoPrice,
      'INVOICE_AWAITING' => l.subRefusedAwaiting,
      'GATEWAY_UNAVAILABLE' => l.subRefusedGateway,
      _ => null,
    };
  }

  String _extractMessage(http.Response resp) {
    try {
      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      final refusal = _subscriptionRefusal(body['error'], body['feature']);
      if (refusal != null) return refusal;
      final msg = body['message'] as String? ?? 'Request failed (${resp.statusCode})';
      // Validation replies carry per-field texts; list them all in the one message.
      final errors = body['errors'];
      if (errors is Map && errors.isNotEmpty) {
        return '$msg\n${errors.entries.map((e) => '• ${e.key}: ${e.value}').join('\n')}';
      }
      return msg;
    } catch (_) {
      return 'Request failed (${resp.statusCode})';
    }
  }

  /// Public backend config, incl. `api_level` (string digits; absent on
  /// backends from before this scheme — callers should treat that as "0").
  Future<Map<String, dynamic>> getConfig() async {
    final resp = await _http.get(_uri('/api/config'), headers: _headers());
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Config as the signed-in session sees it (`vatEnabled` is the string
  /// "true"/"false" there; absent means true). [orgId] is for a super-admin
  /// reading another company's values.
  Future<Map<String, dynamic>> getOrgConfig(String token, {int? orgId}) async {
    final resp = await _http.get(_uri('/api/config${orgId != null ? '?orgId=$orgId' : ''}'),
        headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Public deployment info: `deploymentMode` (single_tenant | multi_tenant),
  /// `setupRequired` (no company exists yet), and the company name when set.
  Future<Map<String, dynamic>> getDeployment() async {
    final resp = await _http.get(_uri('/api/public/deployment'), headers: _headers())
        .timeout(const Duration(seconds: 8));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// First-run setup: creates the first company and its owner. Only works
  /// while no company exists. [setupToken] is needed only if the server asks.
  Future<void> firstRunSetup(String companyName, String username, String password,
      {String? setupToken}) async {
    final resp = await _http.post(_uri('/api/public/setup'),
        headers: {..._headers(), if (setupToken != null && setupToken.isNotEmpty) 'X-Setup-Token': setupToken},
        body: jsonEncode({'companyName': companyName, 'username': username, 'password': password}));
    if (resp.statusCode == 200 || resp.statusCode == 201) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Auth ──────────────────────────────────────────────────────────────────

  /// Ends this token's session on the server. Best effort: a failure (offline,
  /// token already invalid) never blocks signing out locally.
  Future<void> logout(String token) async {
    try {
      await _http
          .post(_uri('/api/auth/logout'), headers: _headers(token: token))
          .timeout(const Duration(seconds: 5));
    } catch (_) {}
  }

  /// The signed-in user's current role and permissions (GET /api/auth/me).
  /// A company's public name and logo, for the sign-in page before anyone is signed in.
  Future<Map<String, dynamic>> getPublicBrand(String companyCode) async {
    final resp = await _http.get(
        _uri('/api/public/brand').replace(queryParameters: {'companyCode': companyCode}),
        headers: _headers());
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> getMe(String token) async {
    final resp = await _http.get(_uri('/api/auth/me'), headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// [companyCode] says which company the account belongs to. It is only needed
  /// when the server holds several companies.
  Future<Map<String, dynamic>> login(String username, String password,
      {String? companyCode}) async {
    final resp = await _http.post(
      _uri('/api/auth/login'),
      headers: _headers(),
      // appVersion goes in the body, as the kiosk does; a custom header would be
      // blocked by the browser's CORS check on this backend.
      body: jsonEncode({
        'username': username,
        'password': password,
        if (companyCode != null && companyCode.isNotEmpty) 'companyCode': companyCode,
        'appVersion': AppInfo.version,
      }),
    );
    if (resp.statusCode == 200) return jsonDecode(resp.body) as Map<String, dynamic>;
    throw _loginError(resp);
  }

  // 401 INVALID_CREDENTIALS carries attempts_remaining; 429/423 ACCOUNT_LOCKED
  // carries retry_after_seconds (also the Retry-After header).
  ApiException _loginError(http.Response resp) {
    try {
      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      final code = body['code'];
      if (code == 'INVALID_CREDENTIALS') {
        final left = (body['attempts_remaining'] as num?)?.toInt();
        return ApiException(
            resp.statusCode,
            left == null
                ? 'Invalid credentials.'
                : 'Invalid credentials. $left ${left == 1 ? 'attempt' : 'attempts'} remaining before temporary lock.');
      }
      if (code == 'ACCOUNT_LOCKED' || code == 'TOO_MANY_REQUESTS' || resp.statusCode == 429 || resp.statusCode == 423) {
        final secs = (body['retry_after_seconds'] as num?)?.toInt() ??
            int.tryParse(resp.headers['retry-after'] ?? '');
        return ApiException(
            resp.statusCode,
            code == 'TOO_MANY_REQUESTS'
                ? (body['message'] as String? ?? 'Too many requests — please try again later.')
                : 'Account temporarily locked.',
            retryAfterSeconds: secs);
      }
      return ApiException(resp.statusCode, body['message'] as String? ?? 'Login failed (${resp.statusCode})');
    } catch (_) {
      return ApiException(resp.statusCode, 'Login failed (${resp.statusCode})');
    }
  }

  Future<void> changeOwnPassword(
      String currentPassword, String newPassword, {required String token}) async {
    final resp = await _http.patch(
      _uri('/api/auth/me/password'),
      headers: _headers(token: token),
      body: jsonEncode({'currentPassword': currentPassword, 'newPassword': newPassword}),
    );
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Device logs (admin, organization-filtered, MANAGE_DEVICES) ─────────────

  Future<Map<String, dynamic>> getDeviceLogs(
    String token, {
    int page = 0,
    int size = 20,
    int? deviceId,
    DateTime? from,
    DateTime? to,
  }) async {
    final uri = _uri('/api/logs').replace(queryParameters: {
      'page': '$page',
      'size': '$size',
      'sort': 'createdAt,desc',
      if (deviceId != null) 'deviceId': '$deviceId',
      if (from != null) 'from': from.toUtc().toIso8601String(),
      if (to != null) 'to': to.toUtc().toIso8601String(),
    });
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Raw log text (admin token required — never a public URL).
  Future<String> getDeviceLogText(int id, {required String token}) async {
    final resp = await _http.get(_uri('/api/logs/$id'), headers: _headers(token: token));
    if (resp.statusCode == 200) return utf8.decode(resp.bodyBytes);
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Returns how many logs were actually deleted.
  Future<int> deleteDeviceLogs(List<int> ids, {required String token}) async {
    final resp = await _http.post(
      _uri('/api/logs/delete'),
      headers: _headers(token: token),
      body: jsonEncode({'ids': ids}),
    );
    if (resp.statusCode == 200) {
      final body = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      return (body['deleted'] as num?)?.toInt() ?? 0;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Organization identity (name/slug/vatRate) — MANAGE_STORES ──────────────

  Future<Map<String, dynamic>> getOrganizationInfo(String token) async {
    final resp = await _http.get(
        _uri('/api/admin/organization/info'), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// changes may contain any subset of name/slug/vatRate (vatRate as a 0–1
  /// decimal fraction, e.g. 0.15 for 15%).
  Future<Map<String, dynamic>> patchOrganizationInfo(
      String token, Map<String, dynamic> changes) async {
    final resp = await _http.patch(
      _uri('/api/admin/organization/info'),
      headers: _headers(token: token),
      body: jsonEncode(changes),
    );
    if (resp.statusCode == 200) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // id is the order's UUID — unguessable, so (per backend) no auth is
  // required to read it; the admin token is sent anyway since we have it.
  Future<Map<String, dynamic>> getOrder(String orderId, {String? token}) async {
    final resp = await _http.get(_uri('/api/orders/$orderId'), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Odoo order sync retry (one sync_queue row, MANAGE_STORES) ──────────────

  /// Resets one FAILED order sync row and immediately re-pushes it to Odoo.
  /// 200 -> {"id","status":"DONE"}; 502 -> {"id","status":"FAILED","error"}
  /// (still a normal, decodable failure response, not a transport error).
  Future<Map<String, dynamic>> retryOdooSyncPush(String token, int id) async {
    final resp = await _http.post(
        _uri('/api/admin/odoo/sync/$id/push'), headers: _headers(token: token));
    if (resp.statusCode == 200 || resp.statusCode == 502) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Organization properties (MANAGE_STORES, org derived from session) ──────

  Future<List<Map<String, dynamic>>> getOrganizationProperties(String token) async {
    final resp = await _http.get(
        _uri('/api/admin/organization/properties'), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      final body = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      return (body['items'] as List? ?? []).cast<Map<String, dynamic>>();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Known keys with type/description/constraints, for the "add property"
  /// picker — free-form keys are still allowed beyond this list.
  Future<List<Map<String, dynamic>>> getOrganizationPropertyKeys(String token) async {
    final resp = await _http.get(
        _uri('/api/admin/organization/properties/keys'), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      final body = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      return (body['knownKeys'] as List? ?? []).cast<Map<String, dynamic>>();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Upserts one or more org properties (only the keys being changed).
  Future<List<Map<String, dynamic>>> putOrganizationProperties(
      String token, Map<String, String> changes) async {
    final resp = await _http.put(
      _uri('/api/admin/organization/properties'),
      headers: _headers(token: token),
      body: jsonEncode(changes),
    );
    if (resp.statusCode == 200) {
      final body = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      return (body['items'] as List? ?? []).cast<Map<String, dynamic>>();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> deleteOrganizationProperty(String token, String key) async {
    final resp = await _http.delete(
        _uri('/api/admin/organization/properties/${Uri.encodeComponent(key)}'),
        headers: _headers(token: token));
    if (resp.statusCode == 204 || resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Dashboard ─────────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getDashboardKpis(String token, {int? storeId}) async {
    final uri = _uri('/api/admin/dashboard/kpis')
        .replace(queryParameters: storeId != null ? {'storeId': '$storeId'} : null);
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<List<Map<String, dynamic>>> getDashboardSeries(
      String token, String metric, String period, {int? storeId}) async {
    final uri = _uri('/api/admin/dashboard/series').replace(queryParameters: {
      'metric': metric,
      'period': period,
      if (storeId != null) 'storeId': '$storeId',
    });
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return (jsonDecode(utf8.decode(resp.bodyBytes)) as List)
          .cast<Map<String, dynamic>>();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<List<Map<String, dynamic>>> getDashboardMonthly(
      String token, String period, {int? storeId}) async {
    final uri = _uri('/api/admin/dashboard/monthly').replace(queryParameters: {
      'period': period,
      if (storeId != null) 'storeId': '$storeId',
    });
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return (jsonDecode(utf8.decode(resp.bodyBytes)) as List)
          .cast<Map<String, dynamic>>();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<List<Map<String, dynamic>>> getRecentOrders(String token, {int? storeId}) async {
    final uri = _uri('/api/admin/dashboard/recent-orders')
        .replace(queryParameters: storeId != null ? {'storeId': '$storeId'} : null);
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return (jsonDecode(utf8.decode(resp.bodyBytes)) as List)
          .cast<Map<String, dynamic>>();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Reports ───────────────────────────────────────────────────────────────

  /// Per-terminal sales for the home page: today and the last 7 days. Newer
  /// servers only (older ones answer 404).
  Future<Map<String, dynamic>> getTerminalSales(String token, {int? storeId}) async {
    final uri = _uri('/api/admin/dashboard/terminal-sales')
        .replace(queryParameters: storeId != null ? {'storeId': '$storeId'} : null);
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<List<Map<String, dynamic>>> getReportStores(String token) async {
    final resp = await _http.get(_uri('/api/admin/reports/stores'),
        headers: _headers(token: token));
    if (resp.statusCode == 200) {
      final rows = (jsonDecode(utf8.decode(resp.bodyBytes)) as List)
          .cast<Map<String, dynamic>>();
      for (final r in rows) {
        BranchNames.remember(id: r['id'], code: r['name'], displayName: r['display_name']);
      }
      return rows;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<List<Map<String, dynamic>>> getReportCategories(String token) async {
    final resp = await _http.get(_uri('/api/admin/reports/categories'),
        headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return (jsonDecode(utf8.decode(resp.bodyBytes)) as List)
          .cast<Map<String, dynamic>>();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<List<Map<String, dynamic>>> getReportKiosks(String token) async {
    final resp = await _http.get(_uri('/api/admin/reports/kiosks'),
        headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return (jsonDecode(utf8.decode(resp.bodyBytes)) as List)
          .cast<Map<String, dynamic>>();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<List<Map<String, dynamic>>> getReportPaymentMethods(String token) async {
    final resp = await _http.get(_uri('/api/admin/reports/payment-methods'),
        headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return (jsonDecode(utf8.decode(resp.bodyBytes)) as List)
          .cast<Map<String, dynamic>>();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Inventory reports (admin) ────────────────────────────────────────────────

  Future<Map<String, dynamic>> getInventoryVisits(
    String token, {
    int? branchId,
    int? employeeId,
    String? from,
    String? to,
    int page = 0,
    int size = 20,
  }) async {
    final uri = _uri('/api/admin/inventory/visits').replace(queryParameters: {
      if (branchId    != null) 'branchId':   '$branchId',
      if (employeeId  != null) 'employeeId': '$employeeId',
      if (from        != null) 'from': from,
      if (to          != null) 'to': to,
      'page': '$page',
      'size': '$size',
    });
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> _getInventoryOperations(
    String path,
    String token, {
    int? branchId,
    int? productId,
    int? employeeId,
    String? from,
    String? to,
    int page = 0,
    int size = 20,
  }) async {
    final uri = _uri(path).replace(queryParameters: {
      if (branchId    != null) 'branchId':   '$branchId',
      if (productId   != null) 'productId':  '$productId',
      if (employeeId  != null) 'employeeId': '$employeeId',
      if (from        != null) 'from': from,
      if (to          != null) 'to': to,
      'page': '$page',
      'size': '$size',
    });
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> getInventoryTransfers(
    String token, {
    int? branchId,
    int? productId,
    int? employeeId,
    String? from,
    String? to,
    int page = 0,
    int size = 20,
  }) =>
      _getInventoryOperations('/api/admin/inventory/transfers', token,
          branchId: branchId, productId: productId, employeeId: employeeId,
          from: from, to: to, page: page, size: size);

  Future<Map<String, dynamic>> getInventoryReturns(
    String token, {
    int? branchId,
    int? productId,
    int? employeeId,
    String? from,
    String? to,
    int page = 0,
    int size = 20,
  }) =>
      _getInventoryOperations('/api/admin/inventory/returns', token,
          branchId: branchId, productId: productId, employeeId: employeeId,
          from: from, to: to, page: page, size: size);

  // ---- Inventory wastes (api level 5) ----

  Map<String, String> _wasteQuery({
    int? locationId, String? reason, int? employeeId, int? productId,
    String? search, String? from, String? to,
  }) => {
        if (locationId != null) 'locationId': '$locationId',
        if (reason != null) 'reason': reason,
        if (employeeId != null) 'employeeId': '$employeeId',
        if (productId != null) 'productId': '$productId',
        if (search != null && search.isNotEmpty) 'search': search,
        if (from != null) 'from': from,
        if (to != null) 'to': to,
      };

  Future<List<Map<String, dynamic>>> getWasteReasons(String token) async {
    final resp = await _http.get(_uri('/api/admin/inventory/wastes/reasons'), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return (jsonDecode(utf8.decode(resp.bodyBytes)) as List).cast<Map<String, dynamic>>();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> getWastes(
    String token, {
    int? locationId, String? reason, int? employeeId, int? productId,
    String? search, String? from, String? to, int page = 0, int size = 20,
  }) async {
    final uri = _uri('/api/admin/inventory/wastes').replace(queryParameters: {
      ..._wasteQuery(locationId: locationId, reason: reason, employeeId: employeeId,
          productId: productId, search: search, from: from, to: to),
      'page': '$page',
      'size': '$size',
    });
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// groupBy: place | reason | product | day. Same filters as the list.
  Future<Map<String, dynamic>> getWasteReport(
    String token, String groupBy, {
    int? locationId, String? reason, int? employeeId, int? productId,
    String? from, String? to,
  }) async {
    final uri = _uri('/api/admin/inventory/wastes/report').replace(queryParameters: {
      ..._wasteQuery(locationId: locationId, reason: reason, employeeId: employeeId,
          productId: productId, from: from, to: to),
      'groupBy': groupBy,
    });
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> getWaste(String token, int id) async {
    final resp = await _http.get(_uri('/api/admin/inventory/wastes/$id'), headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// [clientRef] makes a retry safe: the same ref again returns the first waste.
  Future<Map<String, dynamic>> createWaste(String token, Map<String, dynamic> body) async {
    final resp = await _http.post(_uri('/api/admin/inventory/wastes'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200 || resp.statusCode == 201) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Uint8List> exportWastes(
    String token, String format, {
    int? locationId, String? reason, int? employeeId, int? productId,
    String? search, String? from, String? to,
  }) async {
    final uri = _uri('/api/admin/inventory/wastes/export').replace(queryParameters: {
      ..._wasteQuery(locationId: locationId, reason: reason, employeeId: employeeId,
          productId: productId, search: search, from: from, to: to),
      'format': format,
    });
    final resp = await _http.get(uri, headers: authHeaders(token));
    if (resp.statusCode == 200) return resp.bodyBytes;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> getInventoryStock(
    String token, {
    String scope = 'BRANCHES',
    int? branchId,
    int? locationId,
    int? productId,
    int? categoryId,
    int page = 0,
    int size = 20,
  }) async {
    final uri = _uri('/api/admin/inventory/stock').replace(queryParameters: {
      'scope': scope,
      if (branchId    != null) 'branchId':    '$branchId',
      if (locationId  != null) 'locationId':  '$locationId',
      if (productId   != null) 'productId':   '$productId',
      if (categoryId  != null) 'categoryId':  '$categoryId',
      'page': '$page',
      'size': '$size',
    });
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> getIntegrationLogs(String token, {
    String? entityType, String? status, int page = 0, int size = 20,
  }) async {
    final params = <String, String>{
      if (entityType != null) 'entityType': entityType,
      if (status     != null) 'status':     status,
      'page': '$page', 'size': '$size',
    };
    final resp = await _http.get(
      _uri('/api/admin/integrations/logs').replace(queryParameters: params),
      headers: _headers(token: token),
    );
    if (resp.statusCode == 200) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Warehouses and stock places ──────────────────────────────────────────

  Future<List<Map<String, dynamic>>> getWarehouses(String token) async {
    final resp = await _http.get(_uri('/api/admin/warehouses'), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      final body = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      return ((body['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> createWarehouse(String token, Map<String, dynamic> body) async {
    final resp = await _http.post(_uri('/api/admin/warehouses'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200 || resp.statusCode == 201) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> patchWarehouse(String token, int id, Map<String, dynamic> body) async {
    final resp = await _http.patch(_uri('/api/admin/warehouses/$id'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> deleteWarehouse(String token, int id) async {
    final resp = await _http.delete(_uri('/api/admin/warehouses/$id'), headers: _headers(token: token));
    if (resp.statusCode == 200 || resp.statusCode == 204) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Suppliers ────────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getSuppliers(String token, {
    String? search,
    bool? active,
    int page = 0,
    int size = 20,
  }) async {
    final uri = _uri('/api/admin/suppliers').replace(queryParameters: {
      if (search != null && search.isNotEmpty) 'search': search,
      if (active != null) 'active': '$active',
      'page': '$page',
      'size': '$size',
    });
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> createSupplier(String token, Map<String, dynamic> body) async {
    final resp = await _http.post(_uri('/api/admin/suppliers'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200 || resp.statusCode == 201) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> patchSupplier(String token, int id, Map<String, dynamic> body) async {
    final resp = await _http.patch(_uri('/api/admin/suppliers/$id'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> deleteSupplier(String token, int id) async {
    final resp = await _http.delete(_uri('/api/admin/suppliers/$id'), headers: _headers(token: token));
    if (resp.statusCode == 200 || resp.statusCode == 204) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Purchase orders ──────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getPurchaseOrders(String token, {
    String? status,
    int? supplierId,
    int? locationId,
    String? from,
    String? to,
    int page = 0,
    int size = 20,
  }) async {
    final uri = _uri('/api/admin/purchase-orders').replace(queryParameters: {
      if (status     != null) 'status':     status,
      if (supplierId != null) 'supplierId': '$supplierId',
      if (locationId != null) 'locationId': '$locationId',
      if (from       != null) 'from':       from,
      if (to         != null) 'to':         to,
      'page': '$page',
      'size': '$size',
    });
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> getPurchaseOrder(String token, int id) async {
    final resp = await _http.get(_uri('/api/admin/purchase-orders/$id'), headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> createPurchaseOrder(String token, Map<String, dynamic> body) async {
    final resp = await _http.post(_uri('/api/admin/purchase-orders'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200 || resp.statusCode == 201) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> updatePurchaseOrder(String token, int id, Map<String, dynamic> body) async {
    final resp = await _http.patch(_uri('/api/admin/purchase-orders/$id'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// action: send | cancel | close
  Future<void> purchaseOrderAction(String token, int id, String action) async {
    final resp = await _http.post(_uri('/api/admin/purchase-orders/$id/$action'),
        headers: _headers(token: token));
    if (resp.statusCode == 200 || resp.statusCode == 201) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Goods receipts ───────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getGoodsReceipts(String token, {
    int? supplierId,
    int? locationId,
    int? purchaseOrderId,
    String? search,
    String? from,
    String? to,
    int page = 0,
    int size = 20,
  }) async {
    final uri = _uri('/api/admin/goods-receipts').replace(queryParameters: {
      if (supplierId      != null) 'supplierId':      '$supplierId',
      if (locationId      != null) 'locationId':      '$locationId',
      if (purchaseOrderId != null) 'purchaseOrderId': '$purchaseOrderId',
      if (search != null && search.isNotEmpty) 'search': search,
      if (from != null) 'from': from,
      if (to   != null) 'to':   to,
      'page': '$page',
      'size': '$size',
    });
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> getGoodsReceipt(String token, int id) async {
    final resp = await _http.get(_uri('/api/admin/goods-receipts/$id'), headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> createGoodsReceipt(String token, Map<String, dynamic> body) async {
    final resp = await _http.post(_uri('/api/admin/goods-receipts'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200 || resp.statusCode == 201) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Supplier returns ─────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getSupplierReturns(String token, {
    int? supplierId,
    int? locationId,
    int? goodsReceiptId,
    String? search,
    String? from,
    String? to,
    int page = 0,
    int size = 20,
  }) async {
    final uri = _uri('/api/admin/supplier-returns').replace(queryParameters: {
      if (supplierId     != null) 'supplierId':     '$supplierId',
      if (locationId     != null) 'locationId':     '$locationId',
      if (goodsReceiptId != null) 'goodsReceiptId': '$goodsReceiptId',
      if (search != null && search.isNotEmpty) 'search': search,
      if (from != null) 'from': from,
      if (to   != null) 'to':   to,
      'page': '$page',
      'size': '$size',
    });
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> getSupplierReturn(String token, int id) async {
    final resp = await _http.get(_uri('/api/admin/supplier-returns/$id'), headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> createSupplierReturn(String token, Map<String, dynamic> body) async {
    final resp = await _http.post(_uri('/api/admin/supplier-returns'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200 || resp.statusCode == 201) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Customer returns ─────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getOrderReturnInfo(String token, String orderId) async {
    final resp = await _http.get(_uri('/api/orders/$orderId/returns'), headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> createOrderReturn(String token, String orderId, Map<String, dynamic> body) async {
    final resp = await _http.post(_uri('/api/orders/$orderId/returns'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200 || resp.statusCode == 201) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> getCustomerReturns(String token, {
    int? storeId,
    String? search,
    String? reason,
    String? refundStatus,
    int? cashierId,
    int? terminalId,
    String? from,
    String? to,
    int page = 0,
    int size = 20,
  }) async {
    final uri = _uri('/api/admin/returns').replace(queryParameters: {
      if (storeId != null) 'storeId': '$storeId',
      if (search != null && search.isNotEmpty) 'search': search,
      if (reason != null) 'reason': reason,
      if (refundStatus != null) 'refundStatus': refundStatus,
      if (cashierId != null) 'cashierId': '$cashierId',
      if (terminalId != null) 'terminalId': '$terminalId',
      if (from != null) 'from': from,
      if (to != null) 'to': to,
      'page': '$page',
      'size': '$size',
    });
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> getCustomerReturn(String token, int id) async {
    final resp = await _http.get(_uri('/api/admin/returns/$id'), headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> markReturnRefunded(String token, int id, {String? reference}) async {
    final resp = await _http.post(_uri('/api/admin/returns/$id/provider-refunded'),
        headers: _headers(token: token),
        body: jsonEncode({if (reference != null && reference.isNotEmpty) 'reference': reference}));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Sends the card part of a pending return back to the card (Stripe only).
  Future<Map<String, dynamic>> refundReturnToCard(String token, int id) async {
    final resp = await _http.post(_uri('/api/admin/returns/$id/refund-to-card'),
        headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Stocktakes ───────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getStocktakes(String token, {
    String? status,
    int? locationId,
    int page = 0,
    int size = 20,
  }) async {
    final uri = _uri('/api/admin/stocktakes').replace(queryParameters: {
      if (status != null) 'status': status,
      if (locationId != null) 'locationId': '$locationId',
      'page': '$page',
      'size': '$size',
    });
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// filter: ALL | UNCOUNTED | DIFFERENCES
  Future<Map<String, dynamic>> getStocktake(String token, int id,
      {String filter = 'ALL', int page = 0, int size = 200}) async {
    final uri = _uri('/api/admin/stocktakes/$id')
        .replace(queryParameters: {'filter': filter, 'page': '$page', 'size': '$size'});
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> startStocktake(String token, Map<String, dynamic> body) async {
    final resp = await _http.post(_uri('/api/admin/stocktakes'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200 || resp.statusCode == 201) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> saveStocktakeCounts(String token, int id, List<Map<String, dynamic>> lines) async {
    final resp = await _http.put(_uri('/api/admin/stocktakes/$id/counts'),
        headers: _headers(token: token), body: jsonEncode({'lines': lines}));
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> applyStocktake(String token, int id, {required bool uncountedAsZero}) async {
    final resp = await _http.post(_uri('/api/admin/stocktakes/$id/apply'),
        headers: _headers(token: token), body: jsonEncode({'uncounted': uncountedAsZero ? 'ZERO' : 'IGNORE'}));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> cancelStocktake(String token, int id) async {
    final resp = await _http.post(_uri('/api/admin/stocktakes/$id/cancel'), headers: _headers(token: token));
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Product costs and stock value (VIEW_COSTS) ───────────────────────────

  Future<Map<String, dynamic>> getProductCosts(String token, {
    String? search,
    bool? costed,
    int page = 0,
    int size = 20,
  }) async {
    final uri = _uri('/api/admin/product-costs').replace(queryParameters: {
      if (search != null && search.isNotEmpty) 'search': search,
      if (costed != null) 'costed': '$costed',
      'page': '$page',
      'size': '$size',
    });
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// costPrice null clears the cost.
  Future<void> setProductCost(String token, int productId, num? costPrice) async {
    final resp = await _http.put(_uri('/api/admin/product-costs/$productId'),
        headers: _headers(token: token), body: jsonEncode({'costPrice': costPrice}));
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> getStockValuation(String token, {String? kind}) async {
    final uri = _uri('/api/admin/stock/valuation')
        .replace(queryParameters: {if (kind != null) 'kind': kind});
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Cashier shifts ───────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getShifts(String token, {
    int? storeId,
    int? terminalId,
    int? cashierId,
    String? status,
    String? from,
    String? to,
    int page = 0,
    int size = 20,
  }) async {
    final uri = _uri('/api/admin/shifts').replace(queryParameters: {
      if (storeId != null) 'storeId': '$storeId',
      if (terminalId != null) 'terminalId': '$terminalId',
      if (cashierId != null) 'cashierId': '$cashierId',
      if (status != null) 'status': status,
      if (from != null) 'from': from,
      if (to != null) 'to': to,
      'page': '$page',
      'size': '$size',
    });
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> getShift(String token, int id) async {
    final resp = await _http.get(_uri('/api/admin/shifts/$id'), headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> closeShift(String token, int id, num countedCash, {String? note}) async {
    final resp = await _http.post(_uri('/api/admin/shifts/$id/close'),
        headers: _headers(token: token),
        body: jsonEncode({'countedCash': countedCash, if (note != null && note.isNotEmpty) 'note': note}));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Supplier payments and payables ───────────────────────────────────────

  Future<Map<String, dynamic>> getPayables(String token, {int? supplierId, bool includeSettled = false}) async {
    final uri = _uri('/api/admin/payables').replace(queryParameters: {
      if (supplierId != null) 'supplierId': '$supplierId',
      if (includeSettled) 'includeSettled': 'true',
    });
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> getSupplierStatement(String token, int supplierId, {String? from, String? to}) async {
    final uri = _uri('/api/admin/suppliers/$supplierId/statement').replace(queryParameters: {
      if (from != null) 'from': from,
      if (to != null) 'to': to,
    });
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> getSupplierPayments(String token, {
    int? supplierId,
    String? method,
    String? status,
    String? search,
    String? from,
    String? to,
    int page = 0,
    int size = 20,
  }) async {
    final uri = _uri('/api/admin/supplier-payments').replace(queryParameters: {
      if (supplierId != null) 'supplierId': '$supplierId',
      if (method != null) 'method': method,
      if (status != null) 'status': status,
      if (search != null && search.isNotEmpty) 'search': search,
      if (from != null) 'from': from,
      if (to != null) 'to': to,
      'page': '$page',
      'size': '$size',
    });
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> getSupplierPayment(String token, int id) async {
    final resp = await _http.get(_uri('/api/admin/supplier-payments/$id'), headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> createSupplierPayment(String token, Map<String, dynamic> body) async {
    final resp = await _http.post(_uri('/api/admin/supplier-payments'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200 || resp.statusCode == 201) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> voidSupplierPayment(String token, int id, String reason) async {
    final resp = await _http.post(_uri('/api/admin/supplier-payments/$id/void'),
        headers: _headers(token: token), body: jsonEncode({'reason': reason}));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> getInvoices(String token, {
    int? storeId,
    String? number,
    String? from,
    String? to,
    int? terminalId,
    int? cashierId,
    int page = 0,
    int size = 20,
  }) async {
    final uri = _uri('/api/admin/invoices').replace(queryParameters: {
      if (storeId    != null) 'storeId':    '$storeId',
      if (number     != null && number.isNotEmpty) 'number': number,
      if (from       != null) 'from':       from,
      if (to         != null) 'to':         to,
      if (terminalId != null) 'terminalId': '$terminalId',
      if (cashierId  != null) 'cashierId':  '$cashierId',
      'page': '$page',
      'size': '$size',
    });
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> getInventoryMovements(String token, {
    int? locationId,
    int? productId,
    String? type,
    String? from,
    String? to,
    int page = 0,
    int size = 20,
  }) async {
    final uri = _uri('/api/admin/inventory/movements').replace(queryParameters: {
      if (locationId != null) 'locationId': '$locationId',
      if (productId  != null) 'productId':  '$productId',
      if (type       != null) 'type':       type,
      if (from       != null) 'from':       from,
      if (to         != null) 'to':         to,
      'page': '$page',
      'size': '$size',
    });
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Manual stock entry: [body] is {locationId, type OPENING|ADJUSTMENT, note?,
  /// lines:[{productId, quantity}]}. Returns the number of lines saved.
  Future<int> postInventoryAdjustment(String token, Map<String, dynamic> body) async {
    final resp = await _http.post(_uri('/api/admin/inventory/adjustments'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200 || resp.statusCode == 201) {
      final data = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      return (data['saved'] as num?)?.toInt() ?? 0;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Stock transfers between places (not the old employee-visit transfers) ──

  Future<Map<String, dynamic>> getStockTransfers(String token, {
    String? status,
    int? locationId,
    int page = 0,
    int size = 20,
  }) async {
    final uri = _uri('/api/admin/stock-transfers').replace(queryParameters: {
      if (status     != null) 'status':     status,
      if (locationId != null) 'locationId': '$locationId',
      'page': '$page',
      'size': '$size',
    });
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> getStockTransfer(String token, int id) async {
    final resp = await _http.get(_uri('/api/admin/stock-transfers/$id'), headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> createStockTransfer(String token, Map<String, dynamic> body) async {
    final resp = await _http.post(_uri('/api/admin/stock-transfers'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200 || resp.statusCode == 201) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// [action] is dispatch, receive or cancel. [body] only for receive, and only
  /// to report a shortage: {lines:[{productId, receivedQuantity}]}.
  Future<Map<String, dynamic>> stockTransferAction(String token, int id, String action,
      {Map<String, dynamic>? body}) async {
    final resp = await _http.post(_uri('/api/admin/stock-transfers/$id/$action'),
        headers: _headers(token: token), body: body == null ? null : jsonEncode(body));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Goods sent but not yet received, per receiving place and product.
  Future<List<Map<String, dynamic>>> getStockInTransit(String token) async {
    final resp = await _http.get(_uri('/api/admin/stock-transfers/in-transit'), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      final body = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      return ((body['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Every stock place (branches and warehouses), for the place filter.
  Future<List<Map<String, dynamic>>> getInventoryLocations(String token) async {
    final resp = await _http.get(_uri('/api/admin/inventory/locations'), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      final body = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      return ((body['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Stores ────────────────────────────────────────────────────────────────

  Future<List<Store>> getAdminStores(String token) async {
    final resp = await _http.get(_uri('/api/stores/admin'), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      final stores = (jsonDecode(utf8.decode(resp.bodyBytes)) as List)
          .map((e) => Store.fromJson(e as Map<String, dynamic>))
          .toList();
      for (final st in stores) {
        BranchNames.remember(id: st.id, code: st.name, displayName: st.displayName);
      }
      return stores;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Store list for names and dropdowns. The full list needs the stores
  /// permission; people without it get the id/name list that the report
  /// screens already use, so those screens still load.
  Future<List<Store>> getStoresForPicker(String token) async {
    try {
      return await getAdminStores(token);
    } on ApiException catch (e) {
      if (e.statusCode != 403) rethrow;
      // The id/name list needs the orders permission; without it the screen
      // still loads, just without store names.
      final List<Map<String, dynamic>> rows;
      try {
        rows = await getReportStores(token);
      } on ApiException {
        return <Store>[];
      }
      return rows
          .where((r) => r['id'] != null && r['name'] != null)
          .map((r) => Store(id: (r['id'] as num).toInt(), name: r['name'].toString()))
          .toList();
    }
  }

  /// Loads branch display names once, for screens whose rows carry only the
  /// branch code. Never fails: without names the codes are shown.
  Future<void> ensureBranchNames(String? token) async {
    if (token == null || !BranchNames.isEmpty) return;
    try {
      await getStoresForPicker(token);
    } catch (_) {}
  }

  Future<Map<String, dynamic>?> getStoreAdminDetails(int storeId, {required String token}) async {
    final resp = await _http.get(_uri('/api/stores/$storeId/admin'), headers: _headers(token: token));
    if (resp.statusCode == 404) return null;
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> patchStore(int id, Map<String, dynamic> body, {required String token}) async {
    final resp = await _http.patch(_uri('/api/stores/$id'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<int> createStore(Map<String, dynamic> body, {required String token}) async {
    final resp = await _http.post(_uri('/api/stores'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200) {
      return ((jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>)['id'] as num).toInt();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<List<Organization>> getOrganizations(String token) async {
    final resp = await _http.get(_uri('/api/organizations'), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return (jsonDecode(utf8.decode(resp.bodyBytes)) as List)
          .map((e) => Organization.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Adds a company with its owner account and, optionally, its first branch.
  /// Super admin only.
  Future<Map<String, dynamic>> createCompany(Map<String, dynamic> body,
      {required String token}) async {
    final resp = await _http.post(_uri('/api/admin/system/companies'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 201 || resp.statusCode == 200) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<List<BranchGroup>> getBranchGroups(String token) async {
    final resp = await _http.get(_uri('/api/branch-groups'), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return (jsonDecode(utf8.decode(resp.bodyBytes)) as List)
          .map((e) => BranchGroup.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Categories ────────────────────────────────────────────────────────────

  Future<List<Category>> getCategories({required int storeId, String? token}) async {
    final resp = await _http.get(
      _uri('/api/categories').replace(queryParameters: {'storeId': '$storeId'}),
      headers: _headers(token: token),
    );
    if (resp.statusCode == 200) {
      return (jsonDecode(utf8.decode(resp.bodyBytes)) as List)
          .map((e) => Category.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> patchCategory(int id, Map<String, dynamic> body, {required String token}) async {
    final resp = await _http.patch(_uri('/api/categories/$id'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Deletes an empty category. The server refuses (409) while it still has products.
  Future<void> deleteCategory(int id, {required String token}) async {
    final resp = await _http.delete(_uri('/api/categories/$id'), headers: _headers(token: token));
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Products ──────────────────────────────────────────────────────────────

  /// Admin product list with server-side search (name or any barcode), category and
  /// active filters; answers {products, page, size, totalCount, hasMore}.
  Future<Map<String, dynamic>> getAdminProductList(
    String token, {
    String? search,
    int? categoryId,
    bool? active,
    bool? publicListed,
    int page = 0,
    int size = 24,
  }) async {
    final uri = _uri('/api/admin/products').replace(queryParameters: {
      if (search != null && search.isNotEmpty) 'search': search,
      if (categoryId != null) 'categoryId': '$categoryId',
      if (active != null) 'active': '$active',
      if (publicListed != null) 'publicListed': '$publicListed',
      'page': '$page',
      'size': '$size',
    });
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> getProducts({
    required int storeId,
    int? categoryId,
    int page = 0,
    int size = 20,
    required String token,
  }) async {
    final uri = _uri('/api/products').replace(queryParameters: {
      'storeId': storeId.toString(),
      if (categoryId != null) 'categoryId': categoryId.toString(),
      'page': page.toString(),
      'size': size.toString(),
    });
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Org-wide lookup (no storeId) for filter pickers — e.g. the Transfers/
  /// Returns/Stock inventory reports. Capped at 100 results, unpaginated.
  Future<List<Map<String, dynamic>>> getAdminProducts(
    String token, {
    String? search,
    int? categoryId,
    bool? active,
  }) async {
    final uri = _uri('/api/admin/reports/products').replace(queryParameters: {
      if (search      != null) 'search':     search,
      if (categoryId  != null) 'categoryId': '$categoryId',
      if (active      != null) 'active':     '$active',
    });
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return (jsonDecode(utf8.decode(resp.bodyBytes)) as List)
          .cast<Map<String, dynamic>>();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> getProductDetail(int id, {String? token}) async {
    final resp = await _http.get(_uri('/api/products/$id'), headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> patchProduct(int id, Map<String, dynamic> body, {required String token}) async {
    final resp = await _http.patch(_uri('/api/products/$id'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<List<Map<String, dynamic>>> getChartData({
    required String token,
    required String endpoint,
    required DateTime from,
    required DateTime to,
  }) async {
    String pad(int n) => n.toString().padLeft(2, '0');
    String fmt(DateTime d) => '${d.year}-${pad(d.month)}-${pad(d.day)}';
    final uri = _uri('/api/admin/charts/$endpoint').replace(
        queryParameters: {'from': fmt(from), 'to': fmt(to)});
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return (jsonDecode(utf8.decode(resp.bodyBytes)) as List)
          .cast<Map<String, dynamic>>();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<int> createProduct(Map<String, dynamic> body, {required String token}) async {
    final resp = await _http.post(_uri('/api/products'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200) {
      final data = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      return (data['id'] as num).toInt();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Whole product catalog as a file (stored prices, without VAT). [format] is csv or xlsx.
  Future<Uint8List> exportProducts(String token, String format) async {
    final uri = _uri('/api/admin/products/export').replace(queryParameters: {'format': format});
    final resp = await _http.get(uri, headers: authHeaders(token));
    if (resp.statusCode == 200) return resp.bodyBytes;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Uploads a csv/xlsx product file. [mode] validate only checks it; apply writes it.
  /// Returns {created, updated, unchanged, errors:[{row, field, message}]}.
  Future<Map<String, dynamic>> importProducts(
      String token, Uint8List bytes, String filename, String mode) async {
    final uri = _uri('/api/admin/products/import').replace(queryParameters: {'mode': mode});
    final request = http.MultipartRequest('POST', uri)
      ..headers.addAll(authHeaders(token))
      ..files.add(http.MultipartFile.fromBytes('file', bytes, filename: filename));
    final streamed = await _http.send(request);
    final resp = await http.Response.fromStream(streamed);
    if (resp.statusCode == 200) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> addProductGalleryImage(int productId, int resourceId, {required String token}) async {
    final resp = await _http.post(_uri('/api/products/$productId/images'),
        headers: _headers(token: token), body: jsonEncode({'resourceId': resourceId}));
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<List<Map<String, dynamic>>> getProductBarcodes(int productId, {required String token}) async {
    final resp = await _http.get(_uri('/api/products/$productId/barcodes'),
        headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return (jsonDecode(utf8.decode(resp.bodyBytes)) as List)
          .cast<Map<String, dynamic>>();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> addProductBarcode(int productId, String barcode, {required String token}) async {
    final resp = await _http.post(_uri('/api/products/$productId/barcodes'),
        headers: _headers(token: token), body: jsonEncode({'barcode': barcode}));
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> removeProductBarcode(int productId, String barcode, {required String token}) async {
    final resp = await _http.delete(
        _uri('/api/products/$productId/barcodes/${Uri.encodeComponent(barcode)}'),
        headers: _headers(token: token));
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> removeProductGalleryImage(int productId, int resourceId, {required String token}) async {
    final resp = await _http.delete(_uri('/api/products/$productId/images/$resourceId'),
        headers: _headers(token: token));
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Accounts ──────────────────────────────────────────────────────────────

  Future<List<String>> getAssignableRoles(String token) async {
    final resp = await _http.get(_uri('/api/admin/users/roles'), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return (jsonDecode(utf8.decode(resp.bodyBytes)) as List).cast<String>();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<List<AccountUser>> getAdminAccounts(String token, {String? role}) async {
    final uri = _uri('/api/admin/users').replace(
      queryParameters: role != null ? {'role': role} : null,
    );
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return (jsonDecode(utf8.decode(resp.bodyBytes)) as List)
          .map((e) => AccountUser.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<int> createAdminAccount(Map<String, dynamic> body, {required String token}) async {
    final resp = await _http.post(_uri('/api/admin/users'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200) {
      return ((jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>)['id'] as num).toInt();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> patchAdminAccount(int id, Map<String, dynamic> body, {required String token}) async {
    final resp = await _http.patch(_uri('/api/admin/users/$id'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> deleteAdminAccount(int id, {required String token}) async {
    final resp = await _http.delete(_uri('/api/admin/users/$id'), headers: _headers(token: token));
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> register(String username, String password) async {
    final resp = await _http.post(_uri('/api/auth/register'),
        headers: _headers(), body: jsonEncode({'username': username, 'password': password}));
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Employees (POS staff — org owner manages) ────────────────────────────────

  Future<List<Employee>> getEmployees(String token) async {
    final resp = await _http.get(_uri('/api/admin/employees'), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return (jsonDecode(utf8.decode(resp.bodyBytes)) as List)
          .map((e) => Employee.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Employee> getEmployee(int id, {required String token}) async {
    final resp = await _http.get(_uri('/api/admin/employees/$id'), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return Employee.fromJson(jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>);
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<int> createEmployee(Map<String, dynamic> body, {required String token}) async {
    final resp = await _http.post(_uri('/api/admin/employees'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200) {
      return ((jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>)['id'] as num).toInt();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> patchEmployee(int id, Map<String, dynamic> body, {required String token}) async {
    final resp = await _http.patch(_uri('/api/admin/employees/$id'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> deleteEmployee(int id, {required String token}) async {
    final resp = await _http.delete(_uri('/api/admin/employees/$id'), headers: _headers(token: token));
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Creates a POS terminal on [storeId] plus its first activation code.
  Future<ActivationCode> createTerminalActivation(int storeId, String? name,
      {String? nameAr, required String token}) async {
    final resp = await _http.post(_uri('/api/admin/devices/activation-codes'),
        headers: _headers(token: token),
        body: jsonEncode({
          'storeId': storeId,
          if (name != null && name.isNotEmpty) 'name': name,
          if (nameAr != null && nameAr.isNotEmpty) 'nameAr': nameAr,
        }));
    if (resp.statusCode == 200 || resp.statusCode == 201) {
      return ActivationCode.fromJson(jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>);
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// New code for an existing terminal. The old unused code stops working,
  /// and this is also how a revoked terminal is brought back.
  Future<ActivationCode> reissueActivationCode(int id, {required String token}) async {
    final resp = await _http.post(_uri('/api/admin/devices/$id/activation-codes'),
        headers: _headers(token: token));
    if (resp.statusCode == 200 || resp.statusCode == 201) {
      return ActivationCode.fromJson(
          jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>, deviceId: id);
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Disables the terminal and ends its sessions.
  Future<void> revokeDevice(int id, {required String token}) async {
    final resp = await _http.post(_uri('/api/admin/devices/$id/revoke'),
        headers: _headers(token: token));
    if (resp.statusCode == 204 || resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Returns how many active sessions were signed out (0 or 1).
  Future<int> signOutEmployee(int id, {required String token}) async {
    final resp = await _http.post(_uri('/api/admin/employees/$id/sign-out'), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      final body = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      return (body['signedOut'] as num?)?.toInt() ?? 0;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> addEmployeeStore(int id, int storeId, {required String token}) async {
    final resp = await _http.post(_uri('/api/admin/employees/$id/stores'),
        headers: _headers(token: token), body: jsonEncode({'storeId': storeId}));
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> removeEmployeeStore(int id, int storeId, {required String token}) async {
    final resp = await _http.delete(_uri('/api/admin/employees/$id/stores/$storeId'),
        headers: _headers(token: token));
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Roles & permissions ──────────────────────────────────────────────────────

  Future<List<PermissionInfo>> getPermissions(String token) async {
    final resp = await _http.get(_uri('/api/admin/permissions'), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return (jsonDecode(utf8.decode(resp.bodyBytes)) as List)
          .map((e) => PermissionInfo.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<List<RoleInfo>> getRoles(String token) async {
    final resp = await _http.get(_uri('/api/admin/roles'), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return (jsonDecode(utf8.decode(resp.bodyBytes)) as List)
          .map((e) => RoleInfo.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<RoleInfo> createRole(Map<String, dynamic> body, {required String token}) async {
    final resp = await _http.post(_uri('/api/admin/roles'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200 || resp.statusCode == 201) {
      return RoleInfo.fromJson(jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>);
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<RoleInfo> updateRole(int id, Map<String, dynamic> body, {required String token}) async {
    final resp = await _http.put(_uri('/api/admin/roles/$id'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200) {
      return RoleInfo.fromJson(jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>);
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> deleteRole(int id, {required String token}) async {
    final resp = await _http.delete(_uri('/api/admin/roles/$id'), headers: _headers(token: token));
    if (resp.statusCode == 200 || resp.statusCode == 204) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  List<RoleAssignment> _parseAssignments(http.Response resp) {
    if (resp.statusCode == 200) {
      return (jsonDecode(utf8.decode(resp.bodyBytes)) as List)
          .map((e) => RoleAssignment.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// [kind] is 'users' or 'employees'.
  Future<List<RoleAssignment>> getPersonRoles(String kind, int id, {required String token}) async {
    final resp = await _http.get(_uri('/api/admin/$kind/$id/roles'), headers: _headers(token: token));
    return _parseAssignments(resp);
  }

  Future<List<RoleAssignment>> addPersonRole(String kind, int id,
      {required int roleId, required String scopeType, required int scopeId, required String token}) async {
    final resp = await _http.post(_uri('/api/admin/$kind/$id/roles'),
        headers: _headers(token: token),
        body: jsonEncode({'roleId': roleId, 'scopeType': scopeType, 'scopeId': scopeId}));
    return _parseAssignments(resp);
  }

  Future<List<RoleAssignment>> removePersonRole(String kind, int id, RoleAssignment a,
      {required String token}) async {
    final resp = await _http.delete(
        _uri('/api/admin/$kind/$id/roles/${a.roleId}?scopeType=${a.scopeType}&scopeId=${a.scopeId}'),
        headers: _headers(token: token));
    return _parseAssignments(resp);
  }

  // ── Devices (kiosks — org owner manages) ─────────────────────────────────────

  Future<List<Device>> getDevices(String token) async {
    final resp = await _http.get(_uri('/api/admin/devices'), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return (jsonDecode(utf8.decode(resp.bodyBytes)) as List)
          .map((e) => Device.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Device> getDevice(int id, {required String token}) async {
    final resp = await _http.get(_uri('/api/admin/devices/$id'), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return Device.fromJson(jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>);
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> createDevice(Map<String, dynamic> body, {required String token}) async {
    final resp = await _http.post(_uri('/api/admin/devices'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> patchDevice(int id, Map<String, dynamic> body, {required String token}) async {
    final resp = await _http.patch(_uri('/api/admin/devices/$id'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> deleteDevice(int id, {required String token}) async {
    final resp = await _http.delete(_uri('/api/admin/devices/$id'), headers: _headers(token: token));
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Returns how many active sessions were signed out (0 or 1).
  Future<int> signOutDevice(int id, {required String token}) async {
    final resp = await _http.post(_uri('/api/admin/devices/$id/sign-out'), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      final body = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      return (body['signedOut'] as num?)?.toInt() ?? 0;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// All live login sessions for one device (ref, createdAt, lastSeenAt,
  /// appVersion, store, latest). 404 if the device isn't in the admin's org.
  Future<List<Map<String, dynamic>>> getDeviceSessions(int id, {required String token}) async {
    final resp = await _http.get(_uri('/api/admin/devices/$id/sessions'), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      final body = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      return (body['items'] as List? ?? []).cast<Map<String, dynamic>>();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Disconnects one session by its `ref` (not the token itself). 404 if not found.
  Future<void> deleteDeviceSession(int id, String ref, {required String token}) async {
    final resp = await _http.delete(
        _uri('/api/admin/devices/$id/sessions/$ref'), headers: _headers(token: token));
    if (resp.statusCode == 204) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Disconnects up to 200 sessions by `ref` in one call. Unknown refs, or
  /// refs belonging to another device, are skipped (not an error), so the
  /// returned count may be lower than `refs.length`.
  Future<int> deleteDeviceSessions(int id, List<String> refs, {required String token}) async {
    final resp = await _http.post(
      _uri('/api/admin/devices/$id/sessions/delete'),
      headers: _headers(token: token),
      body: jsonEncode({'refs': refs}),
    );
    if (resp.statusCode == 200) {
      final body = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      return (body['disconnected'] as num?)?.toInt() ?? 0;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Per-device online status for the Device Status dashboard (MANAGE_DEVICES).
  Future<Map<String, dynamic>> getDeviceStatus(String token) async {
    final resp = await _http.get(_uri('/api/admin/device-status'), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Offers (api level 2) ─────────────────────────────────────────────────

  Future<Map<String, dynamic>> getOffers(String token,
      {String? status, String? search, int page = 0, int size = 20}) async {
    final uri = _uri('/api/admin/offers').replace(queryParameters: {
      if (status != null) 'status': status,
      if (search != null && search.isNotEmpty) 'q': search,
      'page': '$page',
      'size': '$size',
    });
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> getOffer(int id, String token) async {
    final resp = await _http.get(_uri('/api/admin/offers/$id'), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Creates (id == null) or edits an offer. `type` is only accepted on create.
  Future<void> saveOffer(Map<String, dynamic> body, {int? id, required String token}) async {
    final resp = id == null
        ? await _http.post(_uri('/api/admin/offers'),
            headers: _headers(token: token), body: jsonEncode(body))
        : await _http.put(_uri('/api/admin/offers/$id'),
            headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200 || resp.statusCode == 201) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> setOfferEnabled(int id, bool enabled, {required String token}) async {
    final resp = await _http.patch(_uri('/api/admin/offers/$id/enabled'),
        headers: _headers(token: token), body: jsonEncode({'enabled': enabled}));
    if (resp.statusCode == 200 || resp.statusCode == 204) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> deleteOffer(int id, {required String token}) async {
    final resp = await _http.delete(_uri('/api/admin/offers/$id'), headers: _headers(token: token));
    if (resp.statusCode == 204 || resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Coupons ──────────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> _getJson(Uri uri, String token) async {
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> getCoupons(String token,
      {String? q, String? status, int? employeeId, int page = 0, int size = 20}) {
    final uri = _uri('/api/admin/coupons').replace(queryParameters: {
      if (q != null && q.isNotEmpty) 'q': q,
      if (status != null) 'status': status,
      if (employeeId != null) 'employeeId': '$employeeId',
      'page': '$page',
      'size': '$size',
    });
    return _getJson(uri, token);
  }

  Future<Map<String, dynamic>> getCoupon(int id, String token) =>
      _getJson(_uri('/api/admin/coupons/$id'), token);

  Future<void> saveCoupon(Map<String, dynamic> body, {int? id, required String token}) async {
    final resp = id == null
        ? await _http.post(_uri('/api/admin/coupons'),
            headers: _headers(token: token), body: jsonEncode(body))
        : await _http.put(_uri('/api/admin/coupons/$id'),
            headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200 || resp.statusCode == 201) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> setCouponEnabled(int id, bool enabled, {required String token}) async {
    final resp = await _http.patch(_uri('/api/admin/coupons/$id/enabled'),
        headers: _headers(token: token), body: jsonEncode({'enabled': enabled}));
    if (resp.statusCode == 200 || resp.statusCode == 204) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> deleteCoupon(int id, {required String token}) async {
    final resp = await _http.delete(_uri('/api/admin/coupons/$id'), headers: _headers(token: token));
    if (resp.statusCode == 204 || resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Batch create: same body as a single coupon plus `codes` or `count`/`prefix`.
  /// Returns the created codes, `[{id, code}]`.
  Future<List<Map<String, dynamic>>> generateCoupons(Map<String, dynamic> body, {required String token}) async {
    final resp = await _http.post(_uri('/api/admin/coupons/generate'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 201 || resp.statusCode == 200) {
      final data = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      return (data['created'] as List? ?? []).cast<Map<String, dynamic>>();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> getCouponRedemptions(int id, String token, {int page = 0, int size = 20}) =>
      _getJson(_uri('/api/admin/coupons/$id/redemptions')
          .replace(queryParameters: {'page': '$page', 'size': '$size'}), token);

  Uri _couponReportUri(String path, Map<String, String?> q) => _uri(path)
      .replace(queryParameters: {for (final e in q.entries) if (e.value != null && e.value!.isNotEmpty) e.key: e.value!});

  /// Coupon sales report; [filters] holds groupBy, from, to, storeId, couponId,
  /// employeeId, username, sort, dir, page, size.
  Future<Map<String, dynamic>> getCouponReport(String token, Map<String, String?> filters) =>
      _getJson(_couponReportUri('/api/admin/coupons/report', filters), token);

  Future<Uint8List> exportCouponReport(String token, Map<String, String?> filters) async {
    final resp = await _http.get(_couponReportUri('/api/admin/coupons/report/export', filters),
        headers: authHeaders(token));
    if (resp.statusCode == 200) return resp.bodyBytes;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Missing products ─────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getMissingProducts(String token,
      {int? storeId, String? q, String? username, String? from, String? to,
       String status = 'open', String sort = 'last', String dir = 'desc', String groupBy = 'record',
       int page = 0, int size = 50}) {
    final uri = _uri('/api/admin/products/missing').replace(queryParameters: {
      if (storeId != null) 'storeId': '$storeId',
      if (q != null && q.isNotEmpty) 'q': q,
      if (username != null && username.isNotEmpty) 'username': username,
      if (from != null) 'from': from,
      if (to != null) 'to': to,
      'groupBy': groupBy,
      'status': status,
      'sort': sort,
      'dir': dir,
      'page': '$page',
      'size': '$size',
    });
    return _getJson(uri, token);
  }

  /// Removes records whose product now exists. Returns `{removed, notFound, items}`.
  Future<Map<String, dynamic>> cleanMissingProducts(String token, {int? storeId}) async {
    final uri = _uri('/api/admin/products/missing/clean')
        .replace(queryParameters: {if (storeId != null) 'storeId': '$storeId'});
    final resp = await _http.post(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Removes by record ids, or by barcodes (every record of those barcodes in all branches).
  Future<int> removeMissingProducts({List<int>? ids, List<String>? barcodes, required String token}) async {
    final resp = await _http.post(_uri('/api/admin/products/missing/remove'),
        headers: _headers(token: token),
        body: jsonEncode(ids != null ? {'ids': ids} : {'barcodes': barcodes}));
    if (resp.statusCode == 200) {
      final data = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      return (data['removed'] as num?)?.toInt() ?? 0;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Account sessions (api level 3) ───────────────────────────────────────

  Future<List<Map<String, dynamic>>> _getSessionList(String path, String token) async {
    final resp = await _http.get(_uri(path), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      final body = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      return (body['items'] as List? ?? []).cast<Map<String, dynamic>>();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> _deleteSession(String path, String token) async {
    final resp = await _http.delete(_uri(path), headers: _headers(token: token));
    if (resp.statusCode == 200 || resp.statusCode == 204) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<int> _postSessionCount(String path, String token, String field, [Object? body]) async {
    final resp = await _http.post(_uri(path),
        headers: _headers(token: token), body: body == null ? null : jsonEncode(body));
    if (resp.statusCode == 200) {
      final json = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      return (json[field] as num?)?.toInt() ?? 0;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<List<Map<String, dynamic>>> getEmployeeSessions(int id, String token) =>
      _getSessionList('/api/admin/employees/$id/sessions', token);

  Future<void> deleteEmployeeSession(int id, String ref, String token) =>
      _deleteSession('/api/admin/employees/$id/sessions/$ref', token);

  Future<int> deleteEmployeeSessions(int id, List<String> refs, String token) =>
      _postSessionCount('/api/admin/employees/$id/sessions/delete', token, 'disconnected', {'refs': refs});

  /// The signed-in account's own sessions; the row of this browser has `current: true`.
  Future<List<Map<String, dynamic>>> getMySessions(String token) =>
      _getSessionList('/api/auth/me/sessions', token);

  Future<void> deleteMySession(String ref, String token) =>
      _deleteSession('/api/auth/me/sessions/$ref', token);

  /// Ends every session of this account except the one making the call.
  Future<int> signOutMyOtherSessions(String token) =>
      _postSessionCount('/api/auth/me/sessions/sign-out-others', token, 'signedOut');

  // ── System configuration, caches, lockouts, audit (api level 3, MANAGE_SYSTEM) ──

  Future<Map<String, dynamic>> _systemRequest(String method, String path, String token,
      {Object? body}) async {
    final uri = _uri(path);
    final headers = _headers(token: token);
    final encoded = body == null ? null : jsonEncode(body);
    final resp = switch (method) {
      'GET' => await _http.get(uri, headers: headers),
      'PUT' => await _http.put(uri, headers: headers, body: encoded),
      'DELETE' => await _http.delete(uri, headers: headers),
      _ => await _http.post(uri, headers: headers, body: encoded),
    };
    if (resp.statusCode == 200 || resp.statusCode == 201) {
      return resp.bodyBytes.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> getSystemProperties(String token) =>
      _systemRequest('GET', '/api/admin/system/properties', token);

  /// Saves the given global settings; returns the refreshed list.
  Future<Map<String, dynamic>> putSystemProperties(String token, Map<String, String> values) =>
      _systemRequest('PUT', '/api/admin/system/properties', token, body: values);

  // Data cleanup (api level 5, MANAGE_SYSTEM).
  Future<Map<String, dynamic>> getSystemCleanup(String token) =>
      _systemRequest('GET', '/api/admin/system/cleanup', token);

  /// Runs one task (by key) or, with no key, every task that is on.
  Future<Map<String, dynamic>> runSystemCleanup(String token, {String? table}) =>
      _systemRequest('POST', '/api/admin/system/cleanup/run', token,
          body: table == null ? null : {'table': table});

  Future<Map<String, dynamic>> getSystemCaches(String token) =>
      _systemRequest('GET', '/api/admin/system/caches', token);

  /// action: clear | save for one cache, or clear-all | save-all for every cache.
  Future<Map<String, dynamic>> systemCacheAction(String token, String action, {String? name}) =>
      _systemRequest('POST',
          name != null ? '/api/admin/system/caches/$name/$action' : '/api/admin/system/caches/$action',
          token);

  Future<int> clearLockouts(String token) async {
    final r = await _systemRequest('POST', '/api/admin/system/lockouts/clear', token);
    return (r['cleared'] as num?)?.toInt() ?? 0;
  }

  Future<Map<String, dynamic>> getSystemAudit(String token,
      {int page = 0, int size = 50, String? action, String? actor, String? from, String? to}) {
    final q = {
      'page': '$page',
      'size': '$size',
      if (action != null && action.isNotEmpty) 'action': action,
      if (actor != null && actor.isNotEmpty) 'actor': actor,
      if (from != null) 'from': from,
      if (to != null) 'to': to,
    };
    return _systemRequest('GET', '/api/admin/system/audit?${Uri(queryParameters: q).query}', token);
  }

  Future<void> deleteSystemAuditRow(String token, int id) =>
      _systemRequest('DELETE', '/api/admin/system/audit/$id', token);

  /// Clears the audit (all rows, or only those before [before], yyyy-MM-dd).
  Future<int> clearSystemAudit(String token, {String? before}) async {
    final r = await _systemRequest('POST', '/api/admin/system/audit/clear', token,
        body: before == null ? null : {'before': before});
    return (r['deleted'] as num?)?.toInt() ?? 0;
  }

  // Shared audit history (api level 5): MANAGE_SYSTEM sees everything, owners and
  // VIEW_ORGANIZATION_AUDIT holders see their own organization.
  Future<Map<String, dynamic>> getAudit(String token,
      {int page = 0,
      int size = 50,
      String? scope,
      String? type,
      String? action,
      String? actor,
      int? organizationId,
      String? from,
      String? to}) {
    final q = {
      'page': '$page',
      'size': '$size',
      if (scope != null && scope.isNotEmpty) 'scope': scope,
      if (type != null && type.isNotEmpty) 'type': type,
      if (action != null && action.isNotEmpty) 'action': action,
      if (actor != null && actor.isNotEmpty) 'actor': actor,
      if (organizationId != null) 'organizationId': '$organizationId',
      if (from != null) 'from': from,
      if (to != null) 'to': to,
    };
    return _systemRequest('GET', '/api/admin/audit?${Uri(queryParameters: q).query}', token);
  }

  Future<int> deleteAuditRows(String token, List<int> ids) async {
    final r = await _systemRequest('POST', '/api/admin/audit/delete', token, body: {'ids': ids});
    return (r['deleted'] as num?)?.toInt() ?? 0;
  }

  Future<int> clearAudit(String token, {String? before, String? scope}) async {
    final r = await _systemRequest('POST', '/api/admin/audit/clear', token, body: {
      if (before != null) 'before': before,
      if (scope != null) 'scope': scope,
    });
    return (r['deleted'] as num?)?.toInt() ?? 0;
  }

  // ── Own personal profile (api level 5) ──

  Future<Map<String, dynamic>> getProfile(String token) =>
      _systemRequest('GET', '/api/profile', token);

  /// Only the fields given are changed; an empty string clears one.
  Future<Map<String, dynamic>> updateProfile(String token, Map<String, dynamic> fields) =>
      _systemRequest('PUT', '/api/profile', token, body: fields);

  Future<Map<String, dynamic>> uploadProfileAvatar(
          String token, Uint8List bytes, String filename) =>
      _uploadAvatar('/api/profile/avatar', token, bytes, filename);

  // Another account's profile and picture (MANAGE_USERS, api level 5).
  Future<Map<String, dynamic>> getAdminProfile(String token, int id) =>
      _systemRequest('GET', '/api/admin/users/$id/profile', token);

  Future<Map<String, dynamic>> updateAdminProfile(
          String token, int id, Map<String, dynamic> fields) =>
      _systemRequest('PUT', '/api/admin/users/$id/profile', token, body: fields);

  Future<Map<String, dynamic>> uploadAdminAvatar(
          String token, int id, Uint8List bytes, String filename) =>
      _uploadAvatar('/api/admin/users/$id/avatar', token, bytes, filename);

  Future<Map<String, dynamic>> deleteAdminAvatar(String token, int id) =>
      _systemRequest('DELETE', '/api/admin/users/$id/avatar', token);

  Future<Map<String, dynamic>> _uploadAvatar(
      String path, String token, Uint8List bytes, String filename) async {
    final isPng = filename.toLowerCase().endsWith('.png');
    final request = http.MultipartRequest('PUT', _uri(path))
      ..headers.addAll(authHeaders(token))
      ..files.add(http.MultipartFile.fromBytes('file', bytes,
          filename: filename,
          contentType: http.MediaType.parse(isPng ? 'image/png' : 'image/jpeg')));
    final streamed = await _http.send(request);
    final resp = await http.Response.fromStream(streamed);
    if (resp.statusCode == 200) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    if (resp.statusCode == 413) {
      throw ApiException(413, 'The picture is too large (5 MB at most).');
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> deleteProfileAvatar(String token) =>
      _systemRequest('DELETE', '/api/profile/avatar', token);

  /// Picture of a resource, public by id.
  String resourceUrl(int id) => '${AppConfig.apiBaseUrl}/api/resources/$id';

  // ── Payment methods ───────────────────────────────────────────────────────

  Future<List<AdminPaymentMethodView>> getAdminPaymentMethods({int? storeId, String? token}) async {
    final resp = await _http.get(
      _uri('/api/payment-methods/admin').replace(
          queryParameters: storeId != null ? {'storeId': '$storeId'} : null),
      headers: _headers(token: token),
    );
    if (resp.statusCode == 200) {
      return (jsonDecode(utf8.decode(resp.bodyBytes)) as List)
          .map((e) => AdminPaymentMethodView.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> setPaymentMethodStoreActive(int id,
      {required bool active, int? storeId, String? token}) async {
    final resp = await _http.put(
      _uri('/api/payment-methods/$id/store-active').replace(queryParameters: {
        'active': '$active',
        if (storeId != null) 'storeId': '$storeId',
      }),
      headers: _headers(token: token),
    );
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Every payment method on the server with its server-wide on/off switch,
  /// including ones switched off. Super admin only.
  Future<List<AdminPaymentMethodView>> getGlobalPaymentMethods({String? token}) async {
    final resp = await _http.get(_uri('/api/payment-methods/admin/all'),
        headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return (jsonDecode(utf8.decode(resp.bodyBytes)) as List)
          .map((e) => AdminPaymentMethodView.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Turns a payment method on or off for every company on the server.
  Future<void> setPaymentMethodGlobalActive(int id,
      {required bool active, String? token}) async {
    final resp = await _http.put(
      _uri('/api/payment-methods/$id/active').replace(queryParameters: {'active': '$active'}),
      headers: _headers(token: token),
    );
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Changes only the given fields of a payment method (never the key).
  Future<AdminPaymentMethodView> updatePaymentMethod(int id, Map<String, dynamic> body,
      {required String token}) async {
    final resp = await _http.patch(_uri('/api/payment-methods/$id'),
        headers: _headers(token: token), body: jsonEncode(body));
    if (resp.statusCode == 200) {
      return AdminPaymentMethodView.fromJson(
          jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>);
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Sets the payment method's icon; a null resourceId clears it.
  Future<void> setPaymentMethodIcon(int id, int? resourceId, {required String token}) async {
    final resp = await _http.put(
      _uri('/api/payment-methods/$id/icon').replace(
          queryParameters: resourceId == null ? null : {'resourceId': '$resourceId'}),
      headers: _headers(token: token),
    );
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── The company's own payment settings ────────────────────────────────────

  Future<List<AdminPaymentMethodView>> getCompanyPaymentMethods(String token) async {
    final resp = await _http.get(_uri('/api/company/payment-methods'),
        headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return (jsonDecode(utf8.decode(resp.bodyBytes)) as List)
          .map((e) => AdminPaymentMethodView.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Send only what changes; a null value goes back to the shared default.
  Future<void> updateCompanyPaymentMethod(int id, Map<String, dynamic> changes,
      {required String token}) async {
    final resp = await _http.patch(_uri('/api/company/payment-methods/$id'),
        headers: _headers(token: token), body: jsonEncode(changes));
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<List<PaymentAccount>> getPaymentAccounts(String token) async {
    final resp = await _http.get(_uri('/api/company/payment-accounts'),
        headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return (jsonDecode(utf8.decode(resp.bodyBytes)) as List)
          .map((e) => PaymentAccount.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// The keys go to the server only; blank fields keep what is saved there.
  /// Returns false when the key was saved but the provider could not check it.
  Future<bool> savePaymentAccount(String provider, Map<String, String> fields,
      {required String token}) async {
    final resp = await _http.put(_uri('/api/company/payment-accounts/$provider'),
        headers: _headers(token: token), body: jsonEncode(fields));
    if (resp.statusCode == 200) {
      final body = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      return body['keyCheck'] != 'NOT_CHECKED';
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// [force] removes the account even with payments waiting at the provider.
  Future<void> deletePaymentAccount(String provider,
      {required String token, bool force = false}) async {
    final uri = _uri('/api/company/payment-accounts/$provider')
        .replace(queryParameters: force ? {'force': 'true'} : null);
    final resp = await _http.delete(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) return;
    if (resp.statusCode == 409) {
      Object? body;
      try {
        body = jsonDecode(utf8.decode(resp.bodyBytes));
      } on FormatException {
        // not JSON: reported below like any other failure
      }
      if (body is Map && body['error'] == 'PAYMENTS_PENDING') {
        throw PaymentsPendingException(
            (body['pending'] as num?)?.toInt() ?? 0, _extractMessage(resp));
      }
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// The signed-in company's own subscription; `{enforced: false}` when
  /// subscriptions do not apply to it.
  Future<Map<String, dynamic>> getOwnSubscription(String token) async {
    final resp = await _http.get(_uri('/api/company/subscription'),
        headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Company theme and menu layout ─────────────────────────────────────────

  Future<Map<String, dynamic>> getAppearance(String token) async {
    final resp = await _http.get(_uri('/api/company/appearance'),
        headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Both values are replaced; null is the default.
  Future<void> saveAppearance(String token, {String? themeKey, String? navLayout}) async {
    final resp = await _http.put(_uri('/api/company/appearance'),
        headers: _headers(token: token),
        body: jsonEncode({'themeKey': themeKey, 'navLayout': navLayout}));
    if (resp.statusCode != 200 && resp.statusCode != 204) {
      throw ApiException(resp.statusCode, _extractMessage(resp));
    }
  }

  // ── Notifications ─────────────────────────────────────────────────────────

  Future<NotificationPage> getNotifications(String token,
      {int limit = 30, int? beforeId}) async {
    final resp = await _http.get(
        _uri('/api/notifications?limit=$limit${beforeId == null ? '' : '&beforeId=$beforeId'}'),
        headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return NotificationPage.fromJson(
          jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>);
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// One notification, or with no [id] all of them.
  Future<void> markNotificationsRead(String token, {int? id}) async {
    final resp = await _http.post(
        _uri('/api/notifications/${id == null ? 'read-all' : '$id/read'}'),
        headers: _headers(token: token));
    if (resp.statusCode != 204 && resp.statusCode != 200) {
      throw ApiException(resp.statusCode, _extractMessage(resp));
    }
  }

  // ── Reviews and digital products ─────────────────────────────────────────

  /// One JSON call for the reviews / digital endpoints; the answer, or null when empty.
  Future<dynamic> jsonCall(String method, String path, String token, [Object? body]) async {
    final uri = _uri(path);
    final headers = _headers(token: token);
    final encoded = body == null ? null : jsonEncode(body);
    final resp = switch (method) {
      'GET' => await _http.get(uri, headers: headers),
      'PUT' => await _http.put(uri, headers: headers, body: encoded),
      'DELETE' => await _http.delete(uri, headers: headers),
      _ => await _http.post(uri, headers: headers, body: encoded),
    };
    if (resp.statusCode >= 200 && resp.statusCode < 300) {
      return resp.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(resp.bodyBytes));
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Attaches a file to a digital product; answers the product's settings.
  Future<Map<String, dynamic>> uploadDigitalFile(
      String token, int productId, Uint8List bytes, String filename, String mimeType,
      {required bool sample}) async {
    final request = http.MultipartRequest('POST', _uri('/api/products/$productId/digital/files'))
      ..headers.addAll(authHeaders(token))
      ..fields['sample'] = '$sample'
      ..files.add(http.MultipartFile.fromBytes('file', bytes,
          filename: filename,
          contentType: http.MediaType.parse(mimeType.isNotEmpty ? mimeType : 'application/octet-stream')));
    final resp = await http.Response.fromStream(await _http.send(request));
    if (resp.statusCode >= 200 && resp.statusCode < 300) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── ZATCA e-invoicing (company, or the super admin for Wizard's own) ───

  Future<dynamic> zatcaCall(String method, String path, String token,
      {required bool platform, Object? body}) async {
    final uri = _uri('${platform ? '/api/admin/system/zatca' : '/api/company/zatca'}$path');
    final headers = _headers(token: token);
    final encoded = body == null ? null : jsonEncode(body);
    final resp = switch (method) {
      'GET' => await _http.get(uri, headers: headers),
      'PUT' => await _http.put(uri, headers: headers, body: encoded),
      _ => await _http.post(uri, headers: headers, body: encoded),
    };
    if (resp.statusCode >= 200 && resp.statusCode < 300) {
      return resp.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(resp.bodyBytes));
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Subscription invoices (company owner) ─────────────────────────────────

  Future<dynamic> _ownCall(String method, String path, String token, [Object? body]) async {
    final uri = _uri('/api/company/subscription$path');
    final headers = _headers(token: token);
    final resp = method == 'GET'
        ? await _http.get(uri, headers: headers)
        : method == 'DELETE'
            ? await _http.delete(uri, headers: headers)
            : await _http.post(uri,
                headers: headers, body: body == null ? null : jsonEncode(body));
    if (resp.statusCode == 200 || resp.statusCode == 201 || resp.statusCode == 204) {
      return resp.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(resp.bodyBytes));
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<List<SubscriptionInvoice>> getOwnInvoices(String token) async => [
        for (final i in await _ownCall('GET', '/invoices', token) as List)
          SubscriptionInvoice.fromJson(i as Map<String, dynamic>),
      ];

  /// The methods on offer that can charge the subscription currency.
  Future<List<PayMethod>> getOwnPayMethods(String token) async => [
        for (final m in await _ownCall('GET', '/payment-methods', token) as List)
          PayMethod.fromJson(m as Map<String, dynamic>),
      ];

  /// Replaces an open invoice.
  Future<void> createInvoice(String token, {int? planId, required String billing}) =>
      _ownCall('POST', '/invoices', token,
          {if (planId != null) 'planId': planId, 'billing': billing});

  Future<void> cancelOwnInvoice(String token, int id) =>
      _ownCall('POST', '/invoices/$id/cancel', token);

  /// The payment page to open. The browser comes back to [returnUrl] with the
  /// invoice's id added.
  Future<String> payInvoice(String token, int id,
      {required String methodKey, required String returnUrl, bool saveCard = false}) async {
    final body = await _ownCall('POST', '/invoices/$id/pay', token, {
      'methodKey': methodKey,
      'returnUrl': returnUrl,
      if (saveCard) 'saveCard': true,
    }) as Map<String, dynamic>;
    return body['paymentUrl'] as String;
  }

  /// The card kept for automatic renewal: `{saved, brand, last4, expMonth, expYear, ...}`.
  Future<Map<String, dynamic>> getOwnCard(String token) async =>
      (await _ownCall('GET', '/card', token) as Map<String, dynamic>?) ?? const {};

  Future<void> removeOwnCard(String token) => _ownCall('DELETE', '/card', token);

  /// Asks the payment provider now and returns the invoice.
  Future<SubscriptionInvoice> checkInvoice(String token, int id) async =>
      SubscriptionInvoice.fromJson(
          await _ownCall('POST', '/invoices/$id/check', token) as Map<String, dynamic>);

  Future<void> claimInvoice(String token, int id, Map<String, dynamic> body) =>
      _ownCall('POST', '/invoices/$id/claim', token, body);

  /// What a short renewal costs for the company's plan.
  Future<List<TopUpPrice>> getTopUpPrices(String token) async => [
        for (final p in await _ownCall('GET', '/top-up-prices', token) as List)
          TopUpPrice.fromJson(p as Map<String, dynamic>),
      ];

  /// Raises the invoice for a short renewal (replacing an open one).
  Future<void> createTopUp(String token, {required String unit, required int count}) =>
      _ownCall('POST', '/top-ups', token, {'unit': unit, 'count': count});

  Future<List<CourtesyRequest>> getOwnCourtesy(String token) async => [
        for (final r in await _ownCall('GET', '/courtesy-requests', token) as List)
          CourtesyRequest.fromJson(r as Map<String, dynamic>),
      ];

  Future<void> requestCourtesy(String token, Map<String, dynamic> body) =>
      _ownCall('POST', '/courtesy-requests', token, body);

  Future<void> cancelCourtesy(String token, int id) =>
      _ownCall('POST', '/courtesy-requests/$id/cancel', token);

  Future<ReceiptFile> _receipt(String path, String token) async {
    final resp = await _http.get(_uri(path), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return ReceiptFile(
          resp.headers['content-type'] ?? 'application/octet-stream', resp.bodyBytes);
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<ReceiptFile> getOwnReceipt(String token, int id) =>
      _receipt('/api/company/subscription/invoices/$id/receipt', token);

  // ── Subscriptions (super admin) ───────────────────────────────────────────

  Future<dynamic> _subscriptionCall(String method, String path, String token,
      [Object? body]) async {
    final uri = _uri('/api/admin/system/subscriptions$path');
    final headers = _headers(token: token);
    final encoded = body == null ? null : jsonEncode(body);
    final resp = switch (method) {
      'GET' => await _http.get(uri, headers: headers),
      'PUT' => await _http.put(uri, headers: headers, body: encoded),
      'PATCH' => await _http.patch(uri, headers: headers, body: encoded),
      _ => await _http.post(uri, headers: headers, body: encoded),
    };
    if (resp.statusCode == 200 || resp.statusCode == 201) {
      return resp.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(resp.bodyBytes));
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Subscription revenue, recurring revenue, companies by state, renewals due
  /// and recent activity.
  Future<Map<String, dynamic>> getPlatformDashboard(String token) async =>
      await _subscriptionCall('GET', '/dashboard?months=12&dueDays=30&activityLimit=15', token)
          as Map<String, dynamic>;

  /// `{enforced, companies: [...]}`.
  Future<Map<String, dynamic>> getSubscriptions(String token) async =>
      await _subscriptionCall('GET', '', token) as Map<String, dynamic>;

  Future<List<SubscriptionPlan>> getSubscriptionPlans(String token) async => [
        for (final p in await _subscriptionCall('GET', '/plans', token) as List)
          SubscriptionPlan.fromJson(p as Map<String, dynamic>),
      ];

  /// A new plan, or with [id] only the fields sent.
  Future<void> saveSubscriptionPlan(String token, Map<String, dynamic> body, {int? id}) =>
      _subscriptionCall(id == null ? 'POST' : 'PATCH',
          id == null ? '/plans' : '/plans/$id', token, body);

  Future<Map<String, dynamic>> getSubscriptionSettings(String token) async =>
      await _subscriptionCall('GET', '/settings', token) as Map<String, dynamic>;

  Future<void> saveSubscriptionSettings(String token, Map<String, dynamic> body) =>
      _subscriptionCall('PUT', '/settings', token, body);

  /// Changes to plans and settings.
  Future<List<Map<String, dynamic>>> getSubscriptionHistory(String token) async =>
      (await _subscriptionCall('GET', '/history', token) as List).cast<Map<String, dynamic>>();

  Future<SubscriptionDetail> getCompanySubscriptionDetail(String token, int org) async =>
      SubscriptionDetail.fromJson(
          await _subscriptionCall('GET', '/$org', token) as Map<String, dynamic>);

  Future<void> changeSubscription(String token, int org, Map<String, dynamic> body) =>
      _subscriptionCall('PATCH', '/$org', token, body);

  /// Records a payment made outside Wizard. True when this form's payment had
  /// already been saved, so nothing new was recorded.
  Future<bool> recordSubscriptionPayment(
      String token, int org, Map<String, dynamic> body) async {
    final saved = await _subscriptionCall('POST', '/$org/payments', token, body);
    return saved is Map && saved['alreadySaved'] == true;
  }

  /// Requests and direct grants of courtesy days.
  Future<List<CourtesyRequest>> getCourtesyReport(String token, Map<String, String> filters) async => [
        for (final r in await _subscriptionCall('GET', '/courtesy${_reportQuery(filters)}', token) as List)
          CourtesyRequest.fromJson(r as Map<String, dynamic>),
      ];

  Future<ReceiptFile> exportCourtesyReport(
          String token, Map<String, String> filters, String language) =>
      _receipt(
          '/api/admin/system/subscriptions/courtesy/export${_reportQuery({...filters, 'lang': language})}',
          token);

  Future<void> decideCourtesy(String token, int id, String action, Map<String, dynamic> body) =>
      _subscriptionCall('POST', '/courtesy/$id/$action', token, body);

  /// trial, extend, suspend, resume, cancel and the two reversals.
  Future<void> postSubscriptionAction(String token, int org, String path,
          [Map<String, dynamic>? body]) =>
      _subscriptionCall('POST', '/$org/$path', token, body);

  String _reportQuery(Map<String, String> filters) =>
      filters.isEmpty ? '' : '?${Uri(queryParameters: filters).query}';

  Future<List<Map<String, dynamic>>> getSubscriberReport(
          String token, Map<String, String> filters) async =>
      (await _subscriptionCall('GET', '/report${_reportQuery(filters)}', token) as List)
          .cast<Map<String, dynamic>>();

  /// The same rows as a spreadsheet the server builds.
  Future<ReceiptFile> exportSubscriberReport(
          String token, Map<String, String> filters, String language) =>
      _receipt(
          '/api/admin/system/subscriptions/report/export${_reportQuery({...filters, 'lang': language})}',
          token);

  /// To one company, or with no [organizationId] to all. Returns how many.
  Future<int> sendSubscriptionMessage(String token,
      {int? organizationId,
      required Map<String, String> title,
      required Map<String, String> body}) async {
    final sent = await _subscriptionCall('POST', '/messages', token,
        {'organizationId': organizationId, 'title': title, 'body': body});
    return ((sent as Map)['companies'] as num).toInt();
  }

  Future<List<SubscriptionInvoice>> getSubscriptionInvoices(String token) async => [
        for (final i in await _subscriptionCall('GET', '/invoices', token) as List)
          SubscriptionInvoice.fromJson(i as Map<String, dynamic>),
      ];

  Future<ReceiptFile> getSubscriptionReceipt(String token, int id) =>
      _receipt('/api/admin/system/subscriptions/invoices/$id/receipt', token);

  /// approve, reject or cancel.
  Future<void> postInvoiceAction(String token, int id, String action,
          [Map<String, dynamic>? body]) =>
      _subscriptionCall('POST', '/invoices/$id/$action', token, body);

  Future<List<PayMethod>> getSubscriptionPayMethods(String token) async => [
        for (final m in await _subscriptionCall('GET', '/payment-methods', token) as List)
          PayMethod.fromJson(m as Map<String, dynamic>),
      ];

  /// A new manual method, or with [key] only the fields sent.
  Future<void> saveSubscriptionPayMethod(String token, Map<String, dynamic> body,
          {String? key}) =>
      _subscriptionCall(key == null ? 'POST' : 'PATCH',
          key == null ? '/payment-methods' : '/payment-methods/$key', token, body);

  // ── Shipping (per branch) ─────────────────────────────────────────────────

  Future<ShippingSettings> getShippingSettings(String token, int storeId) async {
    final resp = await _http.get(_uri('/api/stores/$storeId/shipping'),
        headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return ShippingSettings.fromJson(
          jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>);
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// Sends the whole settings; returns them as the server saved them.
  Future<ShippingSettings> saveShippingSettings(
      String token, int storeId, Map<String, dynamic> settings) async {
    final resp = await _http.put(_uri('/api/stores/$storeId/shipping'),
        headers: _headers(token: token), body: jsonEncode(settings));
    if (resp.statusCode == 200) {
      return ShippingSettings.fromJson(
          jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>);
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Receipt info ──────────────────────────────────────────────────────────

  Future<ReceiptInfoData?> getReceiptInfo({int? storeId, String? token}) async {
    final resp = await _http.get(
      _uri('/api/receipt-info').replace(
          queryParameters: storeId != null ? {'storeId': '$storeId'} : null),
      headers: _headers(token: token),
    );
    if (resp.statusCode == 404) return null;
    if (resp.statusCode == 200) {
      return ReceiptInfoData.fromJson(jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>);
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> patchReceiptInfo(Map<String, dynamic> body, {required String token, int? storeId}) async {
    final resp = await _http.patch(
      _uri('/api/receipt-info').replace(
          queryParameters: storeId != null ? {'storeId': '$storeId'} : null),
      headers: _headers(token: token),
      body: jsonEncode(body),
    );
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // {"deleted": n, "refused": [{"id":123,"reason":"STILL_PENDING|ORDER_SENT_TO_ODOO|NOT_FOUND"}]}
  Future<Map<String, dynamic>> deleteIntegrationLogs(String token, List<int> ids) async {
    final resp = await _http.delete(_uri('/api/admin/integrations/logs'),
        headers: _headers(token: token), body: jsonEncode({'ids': ids}));
    if (resp.statusCode == 200) return jsonDecode(resp.body) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Odoo ──────────────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> odooStatus(String token, {int? storeId}) async {
    final uri = _uri('/api/admin/odoo/status')
        .replace(queryParameters: storeId != null ? {'storeId': '$storeId'} : null);
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> oodooConfigure(String token, String baseUrl, String apiKey,
      String username, {String? customerOverride, int? storeId, String? pushTarget}) async {
    final uri = _uri('/api/admin/odoo/configure')
        .replace(queryParameters: storeId != null ? {'storeId': '$storeId'} : null);
    final resp = await _http.post(uri,
        headers: _headers(token: token),
        body: jsonEncode({
          'baseUrl': baseUrl,
          'apiKey': apiKey,
          'username': username,
          if (customerOverride != null && customerOverride.isNotEmpty)
            'customerOverride': customerOverride,
          if (pushTarget != null) 'pushTarget': pushTarget,
        }));
    if (resp.statusCode != 200) throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // {"pointsOfSale": [{id, name}], "paymentMethods": [{id, name}]}, read live
  // from Odoo. 404 if Odoo isn't configured, 502 on an Odoo-side error.
  Future<Map<String, dynamic>> oodooPosOptions(String token) async {
    final resp = await _http.get(_uri('/api/admin/odoo/pos/options'), headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(resp.body) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // {"branches": [{storeId, posConfigId}], "paymentMethods": [{paymentMethodKey, odooPaymentMethodId}]}
  Future<Map<String, dynamic>> oodooPosLinks(String token) async {
    final resp = await _http.get(_uri('/api/admin/odoo/pos/links'), headers: _headers(token: token));
    if (resp.statusCode == 200) return jsonDecode(resp.body) as Map<String, dynamic>;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> oodooSetBranchPosLink(String token, int storeId, int? odooId) async {
    final resp = await _http.put(_uri('/api/admin/odoo/pos/links/branches/$storeId'),
        headers: _headers(token: token), body: jsonEncode({'odooId': odooId}));
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> oodooSetPaymentMethodPosLink(String token, String key, int? odooId) async {
    final resp = await _http.put(_uri('/api/admin/odoo/pos/links/payment-methods/$key'),
        headers: _headers(token: token), body: jsonEncode({'odooId': odooId}));
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<int> oodooPullCategories(String token, {int? storeId}) async {
    final uri = _uri('/api/admin/odoo/pull/categories')
        .replace(queryParameters: storeId != null ? {'storeId': '$storeId'} : null);
    final resp = await _http.post(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return (jsonDecode(resp.body) as Map<String, dynamic>)['pulled'] as int? ?? 0;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<(int, int)> oodooPullProducts(String token, {int? storeId}) async {
    final uri = _uri('/api/admin/odoo/pull/products')
        .replace(queryParameters: storeId != null ? {'storeId': '$storeId'} : null);
    final resp = await _http.post(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) {
      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      return (body['pulled'] as int? ?? 0, body['visible'] as int? ?? 0);
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> oodooForceFullPullProducts(String token) async {
    final resp = await _http.post(
        _uri('/api/admin/odoo/pull/products/full'), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return jsonDecode(resp.body) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> deleteProduct(int id, String token) async {
    final resp = await _http.delete(_uri('/api/products/$id'), headers: _headers(token: token));
    if (resp.statusCode == 200 || resp.statusCode == 404) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> oodooRepairMappings(String token) async {
    final resp = await _http
        .post(_uri('/api/admin/odoo/mappings/repair'), headers: _headers(token: token))
        .timeout(const Duration(minutes: 5), onTimeout: () => throw const ApiException(
            408, 'Repair is taking longer than expected. It may still finish on the server — check back and try again.'));
    if (resp.statusCode == 200) {
      return jsonDecode(resp.body) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<int> oodooPushOrders(String token, {int? storeId}) async {
    final uri = _uri('/api/admin/odoo/push/orders')
        .replace(queryParameters: storeId != null ? {'storeId': '$storeId'} : null);
    final resp = await _http.post(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return (jsonDecode(resp.body) as Map<String, dynamic>)['pushed'] as int? ?? 0;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Resource library ──────────────────────────────────────────────────────

  Future<List<ResourceDirectory>> getDirectories(String store, String token) async {
    final resp = await _http.get(
        _uri('/api/resources/$store/directories'), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return (jsonDecode(utf8.decode(resp.bodyBytes)) as List)
          .map((e) => ResourceDirectory.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<ResourceDirectory> createDirectory(String store, String name, String token) async {
    final resp = await _http.post(
      _uri('/api/resources/$store/directories'),
      headers: _headers(token: token),
      body: jsonEncode({'name': name}),
    );
    if (resp.statusCode == 200) {
      return ResourceDirectory.fromJson(
          jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>);
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<List<ResourceAsset>> getAssets(String store, String dir, String token) async {
    final resp = await _http.get(
        _uri('/api/resources/$store/directories/$dir'), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return (jsonDecode(utf8.decode(resp.bodyBytes)) as List)
          .map((e) => ResourceAsset.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<ResourceAsset> uploadAsset(
      String store, String dir, Uint8List bytes, String filename, String mimeType, String token,
      {String? nameOverride}) async {
    final uri = _uri('/api/resources/$store/directories/$dir');
    final request = http.MultipartRequest('POST', uri)
      ..headers.addAll(authHeaders(token))
      ..files.add(http.MultipartFile.fromBytes('file', bytes,
          filename: filename,
          contentType: http.MediaType.parse(mimeType.isNotEmpty ? mimeType : 'application/octet-stream')));
    if (nameOverride != null) request.fields['name'] = nameOverride;
    final streamed = await _http.send(request);
    final resp = await http.Response.fromStream(streamed);
    if (resp.statusCode == 200) {
      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      final rid = (body['resourceId'] as num).toInt();
      return ResourceAsset(
        id: 0, // upload response has no resource_assets.id
        resourceId: rid,
        name: body['name'] as String,
        mimeType: mimeType,
        sizeBytes: bytes.length,
        sha256: body['sha256'] as String,
      );
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> deleteAsset(String store, String dir, String name, String token) async {
    final resp = await _http.delete(
        _uri('/api/resources/$store/directories/$dir/$name'), headers: _headers(token: token));
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> moveAsset(
      String store, String dir, String name, String targetDir, String token) async {
    final resp = await _http.patch(
      _uri('/api/resources/$store/directories/$dir/$name/move'),
      headers: _headers(token: token),
      body: jsonEncode({'targetDir': targetDir}),
    );
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<void> renameAsset(
      String store, String dir, String name, String newName, String token) async {
    final resp = await _http.patch(
      _uri('/api/resources/$store/directories/$dir/$name/rename'),
      headers: _headers(token: token),
      body: jsonEncode({'newName': newName}),
    );
    if (resp.statusCode == 200) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Landing page ──────────────────────────────────────────────────────────

  Future<Map<String, dynamic>?> getLandingPage(String pageKey, String? token,
      {int? storeId, String? lang}) async {
    final params = [if (storeId != null) 'storeId=$storeId', if (lang != null) 'lang=$lang'];
    final query = params.isEmpty ? '' : '?${params.join('&')}';
    final resp = await _http.get(_uri('/api/landing/$pageKey$query'), headers: _headers(token: token));
    if (resp.statusCode == 404) return null;
    if (resp.statusCode == 200) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Reports ───────────────────────────────────────────────────────────────

  // ── Stock documents, purchase summary ─────────────────────────────────────

  Future<Map<String, dynamic>> getStockDocuments(String token, Map<String, String> query) =>
      _accounting('GET', '/api/admin/inventory/vouchers', token, query: query);

  Future<Map<String, dynamic>> getStockDocument(String token, int id) =>
      _accounting('GET', '/api/admin/inventory/vouchers/$id', token);

  Future<Map<String, dynamic>> createStockDocument(String token, Map<String, dynamic> body) =>
      _accounting('POST', '/api/admin/inventory/vouchers', token, body: body);

  Future<void> voidStockDocument(String token, int id, String? reason) =>
      _accounting('POST', '/api/admin/inventory/vouchers/$id/void', token,
          body: {if (reason != null && reason.isNotEmpty) 'reason': reason});

  Future<Map<String, dynamic>> getPurchaseSummary(String token, Map<String, String> query) =>
      _accounting('GET', '/api/admin/reports/purchases', token, query: query);

  /// {productId, minStock, reorderQuantity}; null = not set.
  Future<Map<String, dynamic>> getStockLevels(String token, int productId) =>
      _accounting('GET', '/api/admin/inventory/stock-levels/$productId', token);

  // ── Batches, expiry and low stock ─────────────────────────────────────────

  Future<Map<String, dynamic>> getStockBatches(String token, Map<String, String> query) =>
      _accounting('GET', '/api/admin/inventory/batches', token, query: query);

  Future<Map<String, dynamic>> writeOffBatch(String token, int id, String? reason) =>
      _accounting('POST', '/api/admin/inventory/batches/$id/write-off', token,
          body: {if (reason != null && reason.isNotEmpty) 'reason': reason});

  Future<List<Map<String, dynamic>>> getLowStock(String token, {int? locationId}) async {
    final data = await _accounting('GET', '/api/admin/inventory/low-stock', token,
        query: {if (locationId != null) 'locationId': '$locationId'});
    return ((data['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
  }

  /// A level left out stays as it is; null clears it.
  Future<void> setStockLevels(String token, int productId, Map<String, dynamic> levels) =>
      _accounting('PUT', '/api/admin/inventory/stock-levels/$productId', token, body: levels);

  Future<Map<String, dynamic>> getInventoryAlerts(String token, {int days = 30}) =>
      _accounting('GET', '/api/admin/inventory/alerts', token, query: {'days': '$days'});

  // ── Product units (a carton of 12) ────────────────────────────────────────

  Future<List<Map<String, dynamic>>> getProductUnits(int productId, String token) async {
    final data = await _accounting('GET', '/api/products/$productId/units', token);
    return ((data['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
  }

  Future<void> createProductUnit(int productId, Map<String, dynamic> body, String token) =>
      _accounting('POST', '/api/products/$productId/units', token, body: body);

  Future<void> updateProductUnit(int productId, int unitId, Map<String, dynamic> body, String token) =>
      _accounting('PUT', '/api/products/$productId/units/$unitId', token, body: body);

  Future<void> deleteProductUnit(int productId, int unitId, String token) async {
    final resp = await _http.delete(_uri('/api/products/$productId/units/$unitId'), headers: _headers(token: token));
    if (resp.statusCode == 200 || resp.statusCode == 204) return;
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  // ── Accounting ────────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> _accounting(String method, String path, String token,
      {Map<String, String>? query, Object? body}) async {
    final uri = _uri(path).replace(queryParameters: query == null || query.isEmpty ? null : query);
    final headers = _headers(token: token);
    final http.Response resp;
    switch (method) {
      case 'POST':
        resp = await _http.post(uri, headers: headers, body: jsonEncode(body ?? const {}));
      case 'PUT':
        resp = await _http.put(uri, headers: headers, body: jsonEncode(body ?? const {}));
      default:
        resp = await _http.get(uri, headers: headers);
    }
    if (resp.statusCode >= 200 && resp.statusCode < 300) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<List<Map<String, dynamic>>> getTreasuryAccounts(String token) async =>
      (((await _accounting('GET', '/api/admin/treasury-accounts', token))['items'] as List?) ?? const [])
          .cast<Map<String, dynamic>>();

  Future<void> createTreasuryAccount(String token, Map<String, dynamic> body) =>
      _accounting('POST', '/api/admin/treasury-accounts', token, body: body);

  Future<void> updateTreasuryAccount(String token, int id, Map<String, dynamic> body) =>
      _accounting('PUT', '/api/admin/treasury-accounts/$id', token, body: body);

  Future<List<Map<String, dynamic>>> getAccountingCategories(String token, {String? kind}) async =>
      (((await _accounting('GET', '/api/admin/accounting-categories', token,
              query: {if (kind != null) 'kind': kind}))['items'] as List?) ??
              const [])
          .cast<Map<String, dynamic>>();

  Future<void> createAccountingCategory(String token, Map<String, dynamic> body) =>
      _accounting('POST', '/api/admin/accounting-categories', token, body: body);

  Future<void> updateAccountingCategory(String token, int id, Map<String, dynamic> body) =>
      _accounting('PUT', '/api/admin/accounting-categories/$id', token, body: body);

  Future<Map<String, dynamic>> getLedger(String token, Map<String, String> query) =>
      _accounting('GET', '/api/admin/ledger', token, query: query);

  Future<void> createLedgerEntry(String token, Map<String, dynamic> body) =>
      _accounting('POST', '/api/admin/ledger', token, body: body);

  Future<void> transferBetweenAccounts(String token, Map<String, dynamic> body) =>
      _accounting('POST', '/api/admin/ledger/transfer', token, body: body);

  Future<void> voidLedgerEntry(String token, int id, String? reason) =>
      _accounting('POST', '/api/admin/ledger/$id/void', token,
          body: {if (reason != null && reason.isNotEmpty) 'reason': reason});

  Future<Map<String, dynamic>> getProfitLoss(String token, Map<String, String> query) =>
      _accounting('GET', '/api/admin/reports/profit-loss', token, query: query);

  Future<Map<String, dynamic>> getProfitItems(String token, Map<String, String> query) =>
      _accounting('GET', '/api/admin/reports/profit-items', token, query: query);

  // ── Customer credit ───────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getCustomers(String token, Map<String, String> query) =>
      _accounting('GET', '/api/admin/customers', token, query: query);

  Future<Map<String, dynamic>> createCustomer(String token, Map<String, dynamic> body) =>
      _accounting('POST', '/api/admin/customers', token, body: body);

  Future<Map<String, dynamic>> updateCustomer(String token, int id, Map<String, dynamic> body) =>
      _accounting('PUT', '/api/admin/customers/$id', token, body: body);

  Future<Map<String, dynamic>> getCustomerStatement(String token, int id, {String? from, String? to}) =>
      _accounting('GET', '/api/admin/customers/$id/statement', token,
          query: {if (from != null) 'from': from, if (to != null) 'to': to});

  Future<Map<String, dynamic>> createCustomerPayment(String token, Map<String, dynamic> body) =>
      _accounting('POST', '/api/admin/customer-payments', token, body: body);

  Future<void> voidCustomerPayment(String token, int id, String? reason) =>
      _accounting('POST', '/api/admin/customer-payments/$id/void', token,
          body: {if (reason != null && reason.isNotEmpty) 'reason': reason});

  Future<void> createCustomerAdjustment(String token, Map<String, dynamic> body) =>
      _accounting('POST', '/api/admin/customer-adjustments', token, body: body);

  Future<Map<String, dynamic>> getReceivables(String token) =>
      _accounting('GET', '/api/admin/receivables', token);

  // Support contact (the signed-in company)

  Future<Map<String, dynamic>> getSupportContact(String token) async {
    final resp = await _http.get(_uri('/api/admin/support-contact'), headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  /// An empty value clears that field.
  Future<Map<String, dynamic>> saveSupportContact(String token, Map<String, String> contact) async {
    final resp = await _http.put(_uri('/api/admin/support-contact'),
        headers: _headers(token: token), body: jsonEncode(contact));
    if (resp.statusCode == 200) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    if (resp.statusCode == 400) {
      final body = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      if (body['error'] == 'FIELD_INVALID') {
        throw FieldInvalidException('${body['field']}', '${body['message']}');
      }
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }

  Future<Map<String, dynamic>> getProductsSales(
    String token, {
    int? storeId,
    int? categoryId,
    int? productId,
    String? from,
    String? to,
    int page = 0,
    int size = 10,
  }) async {
    final qp = <String, String>{
      'page': '$page',
      'size': '$size',
      if (storeId    != null) 'storeId':    '$storeId',
      if (categoryId != null) 'categoryId': '$categoryId',
      if (productId  != null) 'productId':  '$productId',
      if (from != null) 'from': from,
      if (to   != null) 'to':   to,
    };
    final uri = _uri('/api/admin/reports/products-sales').replace(queryParameters: qp);
    final resp = await _http.get(uri, headers: _headers(token: token));
    if (resp.statusCode == 200) {
      return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    }
    throw ApiException(resp.statusCode, _extractMessage(resp));
  }
}
