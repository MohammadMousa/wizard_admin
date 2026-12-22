/// Subscription invoices and the ways to pay them, as the server describes them.
library;

class InvoiceClaim {
  final String reference;
  final String? note;
  final String? at;
  final bool hasReceipt;

  const InvoiceClaim({required this.reference, this.note, this.at, this.hasReceipt = false});
}

class SubscriptionInvoice {
  final int id;
  final String number;
  final int organizationId;
  final String companyName;
  final String planName;
  /// MONTHLY or ANNUAL.
  final String billing;
  final double amount;
  final String currency;
  /// OPEN, AWAITING_CONFIRMATION, PAID, CANCELLED or REVERSED.
  final String status;
  /// OWNER, or AUTO for automatic renewal.
  final String source;
  final String? createdAt;
  final String? paidAt;
  final String? periodStartsOn;
  final String? periodEndsOn;
  final String? methodKey;
  final InvoiceClaim? claim;
  final String? rejectionReason;
  /// RENEWAL, or TOPUP for a short renewal.
  final String kind;
  final String? extendUnit;
  final int? extendCount;

  const SubscriptionInvoice({
    required this.id,
    required this.number,
    required this.organizationId,
    this.companyName = '',
    this.planName = '',
    required this.billing,
    required this.amount,
    required this.currency,
    required this.status,
    this.source = 'OWNER',
    this.createdAt,
    this.paidAt,
    this.periodStartsOn,
    this.periodEndsOn,
    this.methodKey,
    this.claim,
    this.rejectionReason,
    this.kind = 'RENEWAL',
    this.extendUnit,
    this.extendCount,
  });

  bool get isTopUp => kind == 'TOPUP';
  bool get isOpen => status == 'OPEN';
  bool get isAwaiting => status == 'AWAITING_CONFIRMATION';

  factory SubscriptionInvoice.fromJson(Map<String, dynamic> j) {
    final claim = j['claim'] as Map?;
    return SubscriptionInvoice(
      id: (j['id'] as num).toInt(),
      number: j['number'] as String? ?? '',
      organizationId: (j['organizationId'] as num).toInt(),
      companyName: j['companyName'] as String? ?? '',
      planName: j['planName'] as String? ?? '',
      billing: j['billing'] as String? ?? '',
      amount: (j['amount'] as num).toDouble(),
      currency: j['currency'] as String? ?? '',
      status: j['status'] as String? ?? '',
      source: j['source'] as String? ?? 'OWNER',
      createdAt: j['createdAt'] as String?,
      paidAt: j['paidAt'] as String?,
      periodStartsOn: j['periodStartsOn'] as String?,
      periodEndsOn: j['periodEndsOn'] as String?,
      methodKey: j['methodKey'] as String?,
      claim: claim == null
          ? null
          : InvoiceClaim(
              reference: '${claim['reference'] ?? ''}',
              note: claim['note'] as String?,
              at: claim['at'] as String?,
              hasReceipt: claim['hasReceipt'] as bool? ?? false,
            ),
      rejectionReason: j['rejectionReason'] as String?,
      kind: j['kind'] as String? ?? 'RENEWAL',
      extendUnit: j['extendUnit'] as String?,
      extendCount: (j['extendCount'] as num?)?.toInt(),
    );
  }
}

/// A way to pay the platform: a payment provider, or a transfer by hand.
class PayMethod {
  final String key;
  /// GATEWAY or MANUAL.
  final String type;
  final String nameEn;
  final String nameAr;
  final String instructionsEn;
  final String instructionsAr;
  /// Empty = any.
  final List<String> currencies;
  final bool enabled;
  /// False for a payment provider whose keys are not set on the server.
  final bool available;

  const PayMethod({
    required this.key,
    required this.type,
    this.nameEn = '',
    this.nameAr = '',
    this.instructionsEn = '',
    this.instructionsAr = '',
    this.currencies = const [],
    this.enabled = false,
    this.available = true,
  });

  bool get isGateway => type == 'GATEWAY';

  String name(String language) {
    final own = language == 'ar' ? nameAr : nameEn;
    if (own.isNotEmpty) return own;
    final other = language == 'ar' ? nameEn : nameAr;
    return other.isNotEmpty ? other : key;
  }

  String instructions(String language) {
    final own = language == 'ar' ? instructionsAr : instructionsEn;
    return own.isNotEmpty ? own : (language == 'ar' ? instructionsEn : instructionsAr);
  }

  factory PayMethod.fromJson(Map<String, dynamic> j) {
    final name = j['name'] as Map? ?? const {};
    final how = j['instructions'] as Map? ?? const {};
    return PayMethod(
      key: j['key'] as String,
      type: j['type'] as String? ?? 'MANUAL',
      nameEn: '${name['en'] ?? ''}',
      nameAr: '${name['ar'] ?? ''}',
      instructionsEn: '${how['en'] ?? ''}',
      instructionsAr: '${how['ar'] ?? ''}',
      currencies: [for (final c in (j['currencies'] as List?) ?? const []) '$c'],
      enabled: j['enabled'] as bool? ?? false,
      available: j['available'] as bool? ?? true,
    );
  }
}

/// An uploaded receipt, as the server returns it.
class ReceiptFile {
  final String contentType;
  final List<int> bytes;
  const ReceiptFile(this.contentType, this.bytes);
}
