/// One area free delivery covers. Customers type their city and district, so a
/// place lists every spelling it should match.
class DeliveryPlace {
  final String countryCode;
  final List<String> cityNames;
  /// Empty = the whole city.
  final List<String> districtNames;

  const DeliveryPlace(
      {required this.countryCode, required this.cityNames, this.districtNames = const []});

  static List<String> _names(Object? raw) =>
      [for (final v in (raw as List?) ?? const []) v.toString()];

  factory DeliveryPlace.fromJson(Map<String, dynamic> j) => DeliveryPlace(
        countryCode: j['countryCode'] as String? ?? '',
        cityNames: _names(j['cityNames']),
        districtNames: _names(j['districtNames']),
      );

  Map<String, dynamic> toJson() => {
        'countryCode': countryCode,
        'cityNames': cityNames,
        'districtNames': districtNames,
      };
}

/// How one branch's online orders can be received.
class ShippingSettings {
  /// False until the branch saves settings of its own.
  final bool configured;
  final String currency;
  final bool pickupEnabled;
  final bool freeShippingEnabled;
  final bool locationRuleEnabled;
  final List<DeliveryPlace> places;
  final bool minimumAmountEnabled;
  final double? minimumAmount;

  const ShippingSettings({
    this.configured = false,
    this.currency = '',
    this.pickupEnabled = true,
    this.freeShippingEnabled = true,
    this.locationRuleEnabled = false,
    this.places = const [],
    this.minimumAmountEnabled = false,
    this.minimumAmount,
  });

  factory ShippingSettings.fromJson(Map<String, dynamic> j) => ShippingSettings(
        configured: j['configured'] as bool? ?? false,
        currency: j['currency'] as String? ?? '',
        pickupEnabled: j['pickupEnabled'] as bool? ?? true,
        freeShippingEnabled: j['freeShippingEnabled'] as bool? ?? true,
        locationRuleEnabled: j['locationRuleEnabled'] as bool? ?? false,
        places: [
          for (final p in (j['places'] as List?) ?? const [])
            DeliveryPlace.fromJson(p as Map<String, dynamic>),
        ],
        minimumAmountEnabled: j['minimumAmountEnabled'] as bool? ?? false,
        minimumAmount: (j['minimumAmount'] as num?)?.toDouble(),
      );

  /// What a save sends: everything the portal can set.
  Map<String, dynamic> toJson() => {
        'pickupEnabled': pickupEnabled,
        'freeShippingEnabled': freeShippingEnabled,
        'locationRuleEnabled': locationRuleEnabled,
        'places': [for (final p in places) p.toJson()],
        'minimumAmountEnabled': minimumAmountEnabled,
        'minimumAmount': minimumAmount,
      };
}
