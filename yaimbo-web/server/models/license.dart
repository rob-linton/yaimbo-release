/// License model for the license portal
class License {
  final String id;
  final String customerId;
  final String licenseKey;
  final int maxDomains;
  final DateTime issuedAt;
  final DateTime expiresAt;
  final String type; // 'trial', 'monthly', 'yearly'
  final LicenseStatus status;
  final String? stripeSubscriptionId;
  final String? boundInstanceId;
  final DateTime? boundAt;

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
    this.boundInstanceId,
    this.boundAt,
  });

  bool get isExpired => DateTime.now().isAfter(expiresAt);

  int get daysUntilExpiry {
    final remaining = expiresAt.difference(DateTime.now());
    return remaining.inDays;
  }

  bool get isBound => boundInstanceId != null;

  Map<String, dynamic> toJson() => {
        'id': id,
        'customer_id': customerId,
        'license_key': licenseKey,
        'max_domains': maxDomains,
        'issued_at': issuedAt.toIso8601String(),
        'expires_at': expiresAt.toIso8601String(),
        'type': type,
        'status': status.name,
        'stripe_subscription_id': stripeSubscriptionId,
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
      boundInstanceId: json['bound_instance_id'] as String?,
      boundAt: json['bound_at'] != null
          ? DateTime.parse(json['bound_at'] as String)
          : null,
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
    String? boundInstanceId,
    DateTime? boundAt,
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
      boundInstanceId: boundInstanceId ?? this.boundInstanceId,
      boundAt: boundAt ?? this.boundAt,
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
