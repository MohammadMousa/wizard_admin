class AdminPaymentMethodView {
  final int id;
  final String key;
  final Map<String, dynamic>? displayName;
  final String provider;
  final bool effectiveActive;
  final bool hasStoreOverride;
  // Only sent by the server-wide list.
  final List<String> availableModes;
  final bool offlineCapable;
  final int sortOrder;
  final String? paymentUrl;
  final int? iconResourceId;
  /// False when the method cannot be used yet, whatever the switches say.
  final bool available;
  final String? unavailableReason;
  // Only sent by the company's own list: what the company set itself.
  final List<String> customised;
  final String? onlineProvider;

  const AdminPaymentMethodView({
    required this.id,
    required this.key,
    required this.displayName,
    required this.provider,
    required this.effectiveActive,
    required this.hasStoreOverride,
    this.availableModes = const [],
    this.offlineCapable = false,
    this.sortOrder = 0,
    this.paymentUrl,
    this.iconResourceId,
    this.available = true,
    this.unavailableReason,
    this.customised = const [],
    this.onlineProvider,
  });

  factory AdminPaymentMethodView.fromJson(Map<String, dynamic> json) =>
      AdminPaymentMethodView(
        id: (json['id'] as num).toInt(),
        key: json['key'] as String,
        displayName: json['displayName'] as Map<String, dynamic>?,
        provider: json['provider'] as String,
        // The server-wide list sends a plain "active" instead.
        effectiveActive: json['effectiveActive'] as bool? ?? json['active'] as bool? ?? true,
        hasStoreOverride: json['hasStoreOverride'] as bool? ?? false,
        availableModes: ((json['availableModes'] as List?) ?? const []).map((e) => e.toString()).toList(),
        offlineCapable: json['offlineCapable'] as bool? ?? false,
        sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
        paymentUrl: json['paymentUrl'] as String?,
        iconResourceId: (json['iconResourceId'] as num?)?.toInt(),
        available: json['available'] as bool? ?? true,
        unavailableReason: json['unavailableReason'] as String?,
        customised: ((json['customised'] as List?) ?? const []).map((e) => e.toString()).toList(),
        onlineProvider: json['onlineProvider'] as String?,
      );
}

/// A company's account with an online payment provider. The secrets are never
/// sent back: only whether one is set up and the end of the key.
class PaymentAccount {
  final String provider;
  final bool configured;
  /// 'COMPANY' (saved by the company), 'SERVER' (server settings) or null.
  final String? source;
  final String? secretKeyLast4;
  final bool hasWebhookSecret;
  final String? baseUrl;
  final String webhookUrl;

  const PaymentAccount({
    required this.provider,
    required this.configured,
    this.source,
    this.secretKeyLast4,
    this.hasWebhookSecret = false,
    this.baseUrl,
    this.webhookUrl = '',
  });

  bool get isCompanyOwn => source == 'COMPANY';

  factory PaymentAccount.fromJson(Map<String, dynamic> json) => PaymentAccount(
        provider: json['provider'] as String,
        configured: json['configured'] as bool? ?? false,
        source: json['source'] as String?,
        secretKeyLast4: json['secretKeyLast4'] as String?,
        hasWebhookSecret: json['hasWebhookSecret'] as bool? ?? false,
        baseUrl: json['baseUrl'] as String?,
        webhookUrl: json['webhookUrl'] as String? ?? '',
      );
}
