/// Company subscriptions as the server describes them. The server works out
/// every state and date; the portal only shows them.
library;

double? _money(Object? v) => (v as num?)?.toDouble();
int? _int(Object? v) => (v as num?)?.toInt();

/// A renewal that is waiting to be paid (automatic renewal only).
class SubscriptionCharge {
  final String? billing;
  final double? amount;
  final String currency;
  final String? dueOn;
  final String? periodStartsOn;
  final String? periodEndsOn;

  const SubscriptionCharge(
      {this.billing, this.amount, required this.currency, this.dueOn, this.periodStartsOn, this.periodEndsOn});

  static SubscriptionCharge? fromJson(Object? raw) {
    if (raw is! Map) return null;
    return SubscriptionCharge(
      billing: raw['billing'] as String?,
      amount: _money(raw['amount']),
      currency: '${raw['currency'] ?? ''}',
      dueOn: raw['dueOn'] as String?,
      periodStartsOn: raw['periodStartsOn'] as String?,
      periodEndsOn: raw['periodEndsOn'] as String?,
    );
  }
}

List<String> _strings(Object? raw) => [for (final v in (raw as List?) ?? const []) '$v'];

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
  /// Feature keys the plan includes.
  final List<String> features;

  const SubscriptionPlan({
    required this.id,
    required this.name,
    this.monthlyPrice,
    this.annualPrice,
    required this.currency,
    this.branchLimit,
    this.tillLimit,
    required this.offered,
    this.features = const [],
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
        features: _strings(j['features']),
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
  /// MANUAL or AUTO; null while there is no subscription.
  final String? renewalMode;
  final String? renewalBilling;
  final SubscriptionCharge? charge;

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
    this.renewalMode,
    this.renewalBilling,
    this.charge,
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
      renewalMode: j['renewalMode'] as String?,
      renewalBilling: j['renewalBilling'] as String?,
      charge: SubscriptionCharge.fromJson(j['charge']),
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
  /// What the plan includes; null means everything is allowed.
  final List<String>? features;

  const SubscriptionNotice(
      {required this.state, required this.warning, this.endsOn, this.graceEndsOn, this.daysLeft, this.features});

  bool get hasWarning => warning != 'NONE';

  static SubscriptionNotice? fromJson(Object? raw) {
    if (raw is! Map) return null;
    return SubscriptionNotice(
      state: '${raw['state'] ?? ''}',
      warning: '${raw['warning'] ?? 'NONE'}',
      endsOn: raw['endsOn'] as String?,
      graceEndsOn: raw['graceEndsOn'] as String?,
      daysLeft: _int(raw['daysLeft']),
      features: raw['features'] is List ? _strings(raw['features']) : null,
    );
  }
}
