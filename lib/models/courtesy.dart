/// One price on offer for a short renewal.
class TopUpPrice {
  /// WEEKS or MONTHS.
  final String unit;
  final int count;
  /// Null when the plan's price is agreed with the company.
  final double? amount;
  final String currency;

  const TopUpPrice(
      {required this.unit, required this.count, required this.amount, required this.currency});

  factory TopUpPrice.fromJson(Map<String, dynamic> j) => TopUpPrice(
        unit: j['unit'] as String? ?? 'WEEKS',
        count: (j['count'] as num?)?.toInt() ?? 1,
        amount: (j['amount'] as num?)?.toDouble(),
        currency: j['currency'] as String? ?? '',
      );
}

/// Free time asked for by a company, or granted to it directly.
class CourtesyRequest {
  final int id;
  final int organizationId;
  final String companyName;
  final String companyCode;
  /// REQUEST or GRANT.
  final String source;
  /// Either [days], or [unit] with [count].
  final int? days;
  final String? unit;
  final int? count;
  final String reason;
  /// PENDING, APPROVED, REJECTED or CANCELLED.
  final String status;
  final String? requestedBy;
  final String? requestedAt;
  final String? decidedBy;
  final String? decidedAt;
  final String? decisionNote;
  final String? startsOn;
  final String? endsOn;
  final bool reversed;

  const CourtesyRequest({
    required this.id,
    required this.organizationId,
    this.companyName = '',
    this.companyCode = '',
    this.source = 'REQUEST',
    this.days,
    this.unit,
    this.count,
    this.reason = '',
    required this.status,
    this.requestedBy,
    this.requestedAt,
    this.decidedBy,
    this.decidedAt,
    this.decisionNote,
    this.startsOn,
    this.endsOn,
    this.reversed = false,
  });

  bool get isPending => status == 'PENDING';
  bool get isGrant => source == 'GRANT';

  factory CourtesyRequest.fromJson(Map<String, dynamic> j) => CourtesyRequest(
        id: (j['id'] as num).toInt(),
        organizationId: (j['organizationId'] as num?)?.toInt() ?? 0,
        companyName: j['companyName'] as String? ?? '',
        companyCode: j['companyCode'] as String? ?? '',
        source: j['source'] as String? ?? 'REQUEST',
        days: (j['days'] as num?)?.toInt(),
        unit: j['unit'] as String?,
        count: (j['count'] as num?)?.toInt(),
        reason: j['reason'] as String? ?? '',
        status: j['status'] as String? ?? '',
        requestedBy: j['requestedBy'] as String?,
        requestedAt: j['requestedAt'] as String?,
        decidedBy: j['decidedBy'] as String?,
        decidedAt: j['decidedAt'] as String?,
        decisionNote: j['decisionNote'] as String?,
        startsOn: j['startsOn'] as String?,
        endsOn: j['endsOn'] as String?,
        reversed: j['reversed'] as bool? ?? false,
      );
}
