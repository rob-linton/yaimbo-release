class Domain {
  final String name;
  final String tenantId;
  final bool isVerified;
  final int? verifiedAt;
  final int? createdAt;
  final String? verificationToken;
  final String? verificationStatus; // pending, verified, failed

  Domain({
    required this.name,
    required this.tenantId,
    this.isVerified = false,
    this.verifiedAt,
    this.createdAt,
    this.verificationToken,
    this.verificationStatus,
  });

  factory Domain.fromJson(Map<String, dynamic> json) {
    return Domain(
      name: json['name'] as String? ?? json['domain'] as String,
      tenantId: json['tenant_id'] as String? ?? '',
      isVerified: json['is_verified'] as bool? ?? json['verified'] as bool? ?? false,
      verifiedAt: json['verified_at'] as int?,
      createdAt: json['created_at'] as int?,
      verificationToken: json['verification_token'] as String?,
      verificationStatus: json['verification_status'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'tenant_id': tenantId,
        'is_verified': isVerified,
        'verified_at': verifiedAt,
        'created_at': createdAt,
        'verification_token': verificationToken,
        'verification_status': verificationStatus,
      };

  Domain copyWith({
    String? name,
    String? tenantId,
    bool? isVerified,
    int? verifiedAt,
    int? createdAt,
    String? verificationToken,
    String? verificationStatus,
  }) {
    return Domain(
      name: name ?? this.name,
      tenantId: tenantId ?? this.tenantId,
      isVerified: isVerified ?? this.isVerified,
      verifiedAt: verifiedAt ?? this.verifiedAt,
      createdAt: createdAt ?? this.createdAt,
      verificationToken: verificationToken ?? this.verificationToken,
      verificationStatus: verificationStatus ?? this.verificationStatus,
    );
  }

  // Computed properties
  DateTime? get verifiedAtDateTime =>
      verifiedAt != null ? DateTime.fromMillisecondsSinceEpoch(verifiedAt! * 1000) : null;

  DateTime? get createdAtDateTime =>
      createdAt != null ? DateTime.fromMillisecondsSinceEpoch(createdAt! * 1000) : null;

  String get cnameTarget => 'fh-verify-${verificationToken ?? 'unknown'}.fronthouse.example.com';

  String get cnameRecord => '_fh-verify.$name';

  bool get isPendingVerification =>
      verificationStatus == 'pending' && !isVerified;

  String get statusDisplay {
    if (isVerified) return 'Verified';
    if (verificationStatus == 'pending') return 'Pending Verification';
    if (verificationStatus == 'failed') return 'Verification Failed';
    return 'Unverified';
  }
}

// Domain registration request
class DomainRegistration {
  final String domain;
  final String tenantId;

  DomainRegistration({
    required this.domain,
    required this.tenantId,
  });

  Map<String, dynamic> toJson() => {
        'domain': domain,
        'tenant_id': tenantId,
      };
}
