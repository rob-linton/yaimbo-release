/// TLS mode for a domain
enum TlsMode {
  off,
  acme,
  custom;

  static TlsMode fromString(String? s) {
    switch (s) {
      case 'acme':
        return TlsMode.acme;
      case 'custom':
        return TlsMode.custom;
      default:
        return TlsMode.off;
    }
  }

  String get displayName {
    switch (this) {
      case TlsMode.off:
        return 'Self-Signed'; // fh-client auto-generates a self-signed certificate
      case TlsMode.acme:
        return "Let's Encrypt";
      case TlsMode.custom:
        return 'Custom Certificate';
    }
  }
}

/// TLS certificate status
enum TlsStatus {
  notConfigured,
  pending,
  active,
  expiringSoon, // < 30 days
  expired,
  error;

  static TlsStatus fromString(String? s) {
    switch (s) {
      case 'pending':
        return TlsStatus.pending;
      case 'active':
        return TlsStatus.active;
      case 'expiring_soon':
        return TlsStatus.expiringSoon;
      case 'expired':
        return TlsStatus.expired;
      case 'error':
        return TlsStatus.error;
      default:
        return TlsStatus.notConfigured;
    }
  }

  String get displayName {
    switch (this) {
      case TlsStatus.notConfigured:
        return 'Not Configured';
      case TlsStatus.pending:
        return 'Pending';
      case TlsStatus.active:
        return 'Active';
      case TlsStatus.expiringSoon:
        return 'Expiring Soon';
      case TlsStatus.expired:
        return 'Expired';
      case TlsStatus.error:
        return 'Error';
    }
  }

  bool get isHealthy => this == TlsStatus.active;
  bool get needsAttention =>
      this == TlsStatus.expiringSoon ||
      this == TlsStatus.expired ||
      this == TlsStatus.error;
}

/// TLS configuration for a domain
class DomainTlsConfig {
  final TlsMode mode;
  final TlsStatus status;
  final String? acmeEmail;
  final bool? acmeStaging;
  final int? expiresAt;
  final int? issuedAt;
  final String? issuer;
  final String? subject;
  final String? serialNumber;
  final String? signatureAlgorithm;
  final List<String>? subjectAltNames;
  final String? error;

  const DomainTlsConfig({
    this.mode = TlsMode.off,
    this.status = TlsStatus.notConfigured,
    this.acmeEmail,
    this.acmeStaging,
    this.expiresAt,
    this.issuedAt,
    this.issuer,
    this.subject,
    this.serialNumber,
    this.signatureAlgorithm,
    this.subjectAltNames,
    this.error,
  });

  factory DomainTlsConfig.fromJson(Map<String, dynamic> json) {
    // Handle nested 'acme' object from API or flat 'acme_email'/'acme_staging' keys
    String? acmeEmail = json['acme_email'] as String?;
    bool? acmeStaging = json['acme_staging'] as bool?;

    final acme = json['acme'] as Map<String, dynamic>?;
    if (acme != null) {
      acmeEmail ??= acme['email'] as String?;
      acmeStaging ??= acme['staging'] as bool?;
    }

    return DomainTlsConfig(
      mode: TlsMode.fromString(json['mode'] as String?),
      status: TlsStatus.fromString(json['status'] as String?),
      acmeEmail: acmeEmail,
      acmeStaging: acmeStaging,
      expiresAt: json['expires_at'] as int?,
      issuedAt: json['issued_at'] as int?,
      issuer: json['issuer'] as String?,
      subject: json['subject'] as String?,
      serialNumber: json['serial_number'] as String?,
      signatureAlgorithm: json['signature_algorithm'] as String?,
      subjectAltNames: (json['subject_alt_names'] as List<dynamic>?)?.cast<String>(),
      error: json['error'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'mode': mode.name,
        'status': status.name,
        if (acmeEmail != null) 'acme_email': acmeEmail,
        if (acmeStaging != null) 'acme_staging': acmeStaging,
        if (expiresAt != null) 'expires_at': expiresAt,
        if (issuedAt != null) 'issued_at': issuedAt,
        if (issuer != null) 'issuer': issuer,
        if (subject != null) 'subject': subject,
        if (serialNumber != null) 'serial_number': serialNumber,
        if (signatureAlgorithm != null) 'signature_algorithm': signatureAlgorithm,
        if (subjectAltNames != null) 'subject_alt_names': subjectAltNames,
        if (error != null) 'error': error,
      };

  DateTime? get expiresAtDateTime =>
      expiresAt != null ? DateTime.fromMillisecondsSinceEpoch(expiresAt! * 1000) : null;

  DateTime? get issuedAtDateTime =>
      issuedAt != null ? DateTime.fromMillisecondsSinceEpoch(issuedAt! * 1000) : null;

  int? get daysUntilExpiry {
    final exp = expiresAtDateTime;
    if (exp == null) return null;
    return exp.difference(DateTime.now()).inDays;
  }

  String get expiryDisplay {
    final days = daysUntilExpiry;
    if (days == null) return 'N/A';
    if (days < 0) return 'Expired';
    if (days == 0) return 'Today';
    if (days == 1) return 'Tomorrow';
    return '$days days';
  }
}

class Domain {
  final String name;
  final String tenantId;
  final bool isVerified;
  final int? verifiedAt;
  final int? createdAt;
  final String? verificationToken;
  final String? verificationStatus; // pending, verified, failed
  final DomainTlsConfig? tlsConfig;

  Domain({
    required this.name,
    required this.tenantId,
    this.isVerified = false,
    this.verifiedAt,
    this.createdAt,
    this.verificationToken,
    this.verificationStatus,
    this.tlsConfig,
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
      tlsConfig: json['tls'] != null
          ? DomainTlsConfig.fromJson(json['tls'] as Map<String, dynamic>)
          : null,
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
        if (tlsConfig != null) 'tls': tlsConfig!.toJson(),
      };

  Domain copyWith({
    String? name,
    String? tenantId,
    bool? isVerified,
    int? verifiedAt,
    int? createdAt,
    String? verificationToken,
    String? verificationStatus,
    DomainTlsConfig? tlsConfig,
  }) {
    return Domain(
      name: name ?? this.name,
      tenantId: tenantId ?? this.tenantId,
      isVerified: isVerified ?? this.isVerified,
      verifiedAt: verifiedAt ?? this.verifiedAt,
      createdAt: createdAt ?? this.createdAt,
      verificationToken: verificationToken ?? this.verificationToken,
      verificationStatus: verificationStatus ?? this.verificationStatus,
      tlsConfig: tlsConfig ?? this.tlsConfig,
    );
  }

  // Computed properties
  DateTime? get verifiedAtDateTime =>
      verifiedAt != null ? DateTime.fromMillisecondsSinceEpoch(verifiedAt! * 1000) : null;

  DateTime? get createdAtDateTime =>
      createdAt != null ? DateTime.fromMillisecondsSinceEpoch(createdAt! * 1000) : null;

  String get cnameTarget => 'yaimbo-verify-${verificationToken ?? 'unknown'}.yaimbo.example.com';

  String get cnameRecord => '_yaimbo-verify.$name';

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
