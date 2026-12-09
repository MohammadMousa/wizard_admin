import '../utils/localized_name.dart';

class Device {
  final int id;
  final String username;
  final String? name;
  final String? nameAr;
  final String? deviceKey;
  final String deviceType;
  final int? organizationId;
  final int? storeId;
  final String? storeName;
  final bool enabled;
  final String? createdAt;
  final DateTime? lockedUntil;
  final int? deviceNo;
  final DateTime? lastPullAt;
  final DateTime? lastPushAt;
  final int? pendingOrders;
  final int? failedOrders;
  /// POS terminals: active | not_activated | disabled | revoked (null on older servers).
  final String? status;
  final DateTime? lastSeenAt;
  final String? appVersion;
  /// True when a cashier's sign-in created this terminal (no admin code).
  final bool selfRegistered;

  bool get isLocked => lockedUntil != null && lockedUntil!.isAfter(DateTime.now().toUtc());

  const Device({
    required this.id,
    required this.username,
    this.name,
    this.nameAr,
    this.deviceKey,
    required this.deviceType,
    this.organizationId,
    this.storeId,
    this.storeName,
    required this.enabled,
    this.createdAt,
    this.lockedUntil,
    this.deviceNo,
    this.lastPullAt,
    this.lastPushAt,
    this.pendingOrders,
    this.failedOrders,
    this.status,
    this.lastSeenAt,
    this.appVersion,
    this.selfRegistered = false,
  });

  factory Device.fromJson(Map<String, dynamic> j) => Device(
        id: (j['id'] as num).toInt(),
        username: j['username'] as String,
        name: j['name'] as String?,
        nameAr: j['nameAr'] as String?,
        deviceKey: j['deviceKey'] as String?,
        deviceType: j['deviceType'] as String? ?? 'KIOSK',
        organizationId: j['organizationId'] == null ? null : (j['organizationId'] as num).toInt(),
        storeId: j['storeId'] == null ? null : (j['storeId'] as num).toInt(),
        storeName: j['storeName'] as String?,
        enabled: j['enabled'] as bool? ?? true,
        createdAt: j['createdAt'] as String?,
        lockedUntil: j['lockedUntil'] == null
            ? null
            : DateTime.tryParse(j['lockedUntil'] as String),
        deviceNo: (j['deviceNo'] as num?)?.toInt(),
        lastPullAt: DateTime.tryParse(j['lastPullAt']?.toString() ?? ''),
        lastPushAt: DateTime.tryParse(j['lastPushAt']?.toString() ?? ''),
        pendingOrders: (j['pendingOrders'] as num?)?.toInt(),
        failedOrders: (j['failedOrders'] as num?)?.toInt(),
        status: j['status'] as String?,
        lastSeenAt: DateTime.tryParse(j['lastSeenAt']?.toString() ?? ''),
        appVersion: j['appVersion'] as String?,
        selfRegistered: j['selfRegistered'] == true,
      );

  /// Name in the interface language: Arabic shows [nameAr] when set.
  String get displayName => nameInUi(name, nameAr, fallback: username);
}

/// One-time terminal activation code. The server shows it once (stored hashed).
class ActivationCode {
  final int deviceId;
  final String code;
  final DateTime expiresAt;
  final String qrPayload;

  const ActivationCode({
    required this.deviceId,
    required this.code,
    required this.expiresAt,
    required this.qrPayload,
  });

  factory ActivationCode.fromJson(Map<String, dynamic> j, {int? deviceId}) => ActivationCode(
        deviceId: (j['deviceId'] as num?)?.toInt() ?? deviceId ?? 0,
        code: j['code'] as String,
        expiresAt: DateTime.parse(j['expiresAt'] as String),
        qrPayload: j['qrPayload'] as String? ?? j['code'] as String,
      );
}
