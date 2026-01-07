/// License model for the license portal
class License {
  final String id;
  final String customerId;
  final String licenseKey;
  final int maxDomains;
  final DateTime issuedAt;
  final DateTime expiresAt;
  final String type; // 'free', 'monthly', 'yearly'
  final LicenseStatus status;
  final String? stripeSubscriptionId;
  final String? stripeSubscriptionItemId; // For metered billing (Agency tier)
  final String? boundInstanceId;
  final DateTime? boundAt;

  // Version 2 fields (new pricing tiers)
  final String tier; // 'free', 'personal', 'professional', 'business', 'agency'
  final int maxTenants; // 0 = unlimited (Agency tier)
  final bool apiAccess; // false for Free/Personal tiers

  License({
    required this.id,
    required this.customerId,
    required this.licenseKey,
    required this.maxDomains,
    required this.issuedAt,
    required this.expiresAt,
    required this.type,
    required this.status,
    this.stripeSubscriptionId,
    this.stripeSubscriptionItemId,
    this.boundInstanceId,
    this.boundAt,
    this.tier = 'professional', // Default for v1 licenses
    this.maxTenants = 2,
    this.apiAccess = true,
  });

  /// Check if this is an Agency tier with metered billing
  bool get isMeteredBilling => tier == 'agency' && stripeSubscriptionItemId != null;

  bool get isExpired => DateTime.now().isAfter(expiresAt);

  int get daysUntilExpiry {
    final remaining = expiresAt.difference(DateTime.now());
    return remaining.inDays;
  }

  bool get isBound => boundInstanceId != null;

  /// Check if this is an unlimited tier (Agency)
  bool get isUnlimitedTenants => maxTenants == 0;
  bool get isUnlimitedDomains => maxDomains == 0;

  Map<String, dynamic> toJson() => {
        'id': id,
        'customer_id': customerId,
        'license_key': licenseKey,
        'max_domains': maxDomains,
        'max_tenants': maxTenants,
        'api_access': apiAccess,
        'tier': tier,
        'issued_at': issuedAt.toIso8601String(),
        'expires_at': expiresAt.toIso8601String(),
        'type': type,
        'status': status.name,
        'stripe_subscription_id': stripeSubscriptionId,
        'stripe_subscription_item_id': stripeSubscriptionItemId,
        'bound_instance_id': boundInstanceId,
        'bound_at': boundAt?.toIso8601String(),
      };

  factory License.fromJson(Map<String, dynamic> json) {
    return License(
      id: json['id'] as String,
      customerId: json['customer_id'] as String,
      licenseKey: json['license_key'] as String,
      maxDomains: json['max_domains'] as int,
      issuedAt: DateTime.parse(json['issued_at'] as String),
      expiresAt: DateTime.parse(json['expires_at'] as String),
      type: json['type'] as String,
      status: LicenseStatus.values.firstWhere(
        (s) => s.name == json['status'],
        orElse: () => LicenseStatus.active,
      ),
      stripeSubscriptionId: json['stripe_subscription_id'] as String?,
      stripeSubscriptionItemId: json['stripe_subscription_item_id'] as String?,
      boundInstanceId: json['bound_instance_id'] as String?,
      boundAt: json['bound_at'] != null
          ? DateTime.parse(json['bound_at'] as String)
          : null,
      tier: json['tier'] as String? ?? 'professional',
      maxTenants: json['max_tenants'] as int? ?? 2,
      apiAccess: json['api_access'] as bool? ?? true,
    );
  }

  License copyWith({
    String? id,
    String? customerId,
    String? licenseKey,
    int? maxDomains,
    DateTime? issuedAt,
    DateTime? expiresAt,
    String? type,
    LicenseStatus? status,
    String? stripeSubscriptionId,
    String? stripeSubscriptionItemId,
    String? boundInstanceId,
    DateTime? boundAt,
    String? tier,
    int? maxTenants,
    bool? apiAccess,
  }) {
    return License(
      id: id ?? this.id,
      customerId: customerId ?? this.customerId,
      licenseKey: licenseKey ?? this.licenseKey,
      maxDomains: maxDomains ?? this.maxDomains,
      issuedAt: issuedAt ?? this.issuedAt,
      expiresAt: expiresAt ?? this.expiresAt,
      type: type ?? this.type,
      status: status ?? this.status,
      stripeSubscriptionId: stripeSubscriptionId ?? this.stripeSubscriptionId,
      stripeSubscriptionItemId: stripeSubscriptionItemId ?? this.stripeSubscriptionItemId,
      boundInstanceId: boundInstanceId ?? this.boundInstanceId,
      boundAt: boundAt ?? this.boundAt,
      tier: tier ?? this.tier,
      maxTenants: maxTenants ?? this.maxTenants,
      apiAccess: apiAccess ?? this.apiAccess,
    );
  }
}

/// License status
enum LicenseStatus {
  active,
  expired,
  revoked,
  pending,
}
