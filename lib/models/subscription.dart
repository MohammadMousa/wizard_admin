/// Company subscriptions as the server describes them. The server works out
/// every state and date; the portal only shows them.
library;

double? _money(Object? v) => (v as num?)?.toDouble();
int? _int(Object? v) => (v as num?)?.toInt();

class SubscriptionPlan {
  final int id;
  final String name;
  /// Null = agreed with each company.
  final double? monthlyPrice;
  final double? annualPrice;
  final String currency;
  /// Null = no limit.
  final int? branchLimit;
  final int? tillLimit;
  final bool offered;

  const SubscriptionPlan({
    required this.id,
    required this.name,
    this.monthlyPrice,
    this.annualPrice,
    required this.currency,
    this.branchLimit,
    this.tillLimit,
    required this.offered,
  });

  factory SubscriptionPlan.fromJson(Map<String, dynamic> j) => SubscriptionPlan(
        id: (j['id'] as num).toInt(),
        name: j['name'] as String? ?? '',
        monthlyPrice: _money(j['monthlyPrice']),
        annualPrice: _money(j['annualPrice']),
        currency: j['currency'] as String? ?? '',
        branchLimit: _int(j['branchLimit']),
        tillLimit: _int(j['tillLimit']),
        offered: j['offered'] as bool? ?? true,
      );
}

/// What a company pays and may use, in the running period or the next one.
class SubscriptionTerms {
  final int? planId;
  final String planName;
  /// MONTHLY or ANNUAL; null for a trial. Only on the running period.
  final String? billing;
  final double? price;
  final double? monthlyPrice;
  final double? annualPrice;
  final String currency;
  final int? branchLimit;
  final int? tillLimit;

  const SubscriptionTerms({
    this.planId,
    required this.planName,
    this.billing,
    this.price,
    this.monthlyPrice,
    this.annualPrice,
    required this.currency,
    this.branchLimit,
    this.tillLimit,
  });

  static SubscriptionTerms? fromJson(Object? raw) {
    if (raw is! Map) return null;
    return SubscriptionTerms(
      planId: _int(raw['planId']),
      planName: '${raw['planName'] ?? ''}',
      billing: raw['billing'] as String?,
      price: _money(raw['price']),
      monthlyPrice: _money(raw['monthlyPrice']),
      annualPrice: _money(raw['annualPrice']),
      currency: '${raw['currency'] ?? ''}',
      branchLimit: _int(raw['branchLimit']),
      tillLimit: _int(raw['tillLimit']),
    );
  }
}

class SubscriptionSummary {
  final int organizationId;
  final String companyName;
  final String companyCode;
  final bool exempt;
  /// UNLIMITED, TRIAL, ACTIVE, GRACE, RESTRICTED or SUSPENDED.
  final String state;
  final String? endsOn;
  final String? graceEndsOn;
  final int? daysLeft;
  final bool cancelled;
  final SubscriptionTerms? current;
  /// Null while the company has no subscription.
  final SubscriptionTerms? next;
  final int branches;
  final int tills;

  const SubscriptionSummary({
    required this.organizationId,
    this.companyName = '',
    this.companyCode = '',
    this.exempt = false,
    required this.state,
    this.endsOn,
    this.graceEndsOn,
    this.daysLeft,
    this.cancelled = false,
    this.current,
    this.next,
    this.branches = 0,
    this.tills = 0,
  });

  bool get hasSubscription => next != null;

  factory SubscriptionSummary.fromJson(Map<String, dynamic> j) {
    final usage = j['usage'] as Map? ?? const {};
    return SubscriptionSummary(
      organizationId: (j['organizationId'] as num).toInt(),
      companyName: j['companyName'] as String? ?? '',
      companyCode: j['companyCode'] as String? ?? '',
      exempt: j['exempt'] as bool? ?? false,
      state: j['state'] as String? ?? 'UNLIMITED',
      endsOn: j['endsOn'] as String?,
      graceEndsOn: j['graceEndsOn'] as String?,
      daysLeft: _int(j['daysLeft']),
      cancelled: j['cancelled'] as bool? ?? false,
      current: SubscriptionTerms.fromJson(j['current']),
      next: SubscriptionTerms.fromJson(j['next']),
      branches: _int(usage['branches']) ?? 0,
      tills: _int(usage['tills']) ?? 0,
    );
  }
}

class SubscriptionDetail {
  final SubscriptionSummary summary;
  final bool enforced;
  final double? ownMonthlyPrice;
  final double? ownAnnualPrice;
  final bool ownLimits;
  final int? ownBranchLimit;
  final int? ownTillLimit;
  final String? suspendedReason;
  /// Periods that count (reversed ones are left out), oldest first.
  final List<Map<String, dynamic>> periods;
  /// Newest first, reversed ones included.
  final List<Map<String, dynamic>> payments;
  final List<Map<String, dynamic>> history;

  const SubscriptionDetail({
    required this.summary,
    required this.enforced,
    this.ownMonthlyPrice,
    this.ownAnnualPrice,
    this.ownLimits = false,
    this.ownBranchLimit,
    this.ownTillLimit,
    this.suspendedReason,
    this.periods = const [],
    this.payments = const [],
    this.history = const [],
  });

  bool get suspended => summary.state == 'SUSPENDED' || suspendedReason != null;

  static List<Map<String, dynamic>> _rows(Object? raw) =>
      ((raw as List?) ?? const []).cast<Map<String, dynamic>>();

  factory SubscriptionDetail.fromJson(Map<String, dynamic> j) {
    final own = j['own'] as Map? ?? const {};
    return SubscriptionDetail(
      summary: SubscriptionSummary.fromJson(j),
      enforced: j['enforced'] as bool? ?? false,
      ownMonthlyPrice: _money(own['monthlyPrice']),
      ownAnnualPrice: _money(own['annualPrice']),
      ownLimits: own['ownLimits'] as bool? ?? false,
      ownBranchLimit: _int(own['branchLimit']),
      ownTillLimit: _int(own['tillLimit']),
      suspendedReason: j['suspendedReason'] as String?,
      periods: _rows(j['periods']),
      payments: _rows(j['payments']),
      history: _rows(j['history']),
    );
  }
}

/// The short notice sign-in answers carry for the people who run a company.
/// Left out by the server when there is nothing to say.
class SubscriptionNotice {
  final String state;
  /// NONE, SOON, URGENT, GRACE, RESTRICTED or SUSPENDED.
  final String warning;
  final String? endsOn;
  final String? graceEndsOn;
  final int? daysLeft;

  const SubscriptionNotice(
      {required this.state, required this.warning, this.endsOn, this.graceEndsOn, this.daysLeft});

  bool get hasWarning => warning != 'NONE';

  static SubscriptionNotice? fromJson(Object? raw) {
    if (raw is! Map) return null;
    return SubscriptionNotice(
      state: '${raw['state'] ?? ''}',
      warning: '${raw['warning'] ?? 'NONE'}',
      endsOn: raw['endsOn'] as String?,
      graceEndsOn: raw['graceEndsOn'] as String?,
      daysLeft: _int(raw['daysLeft']),
    );
  }
}
