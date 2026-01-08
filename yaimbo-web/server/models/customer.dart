/// Customer model for the license portal
class Customer {
  final String id;
  final String email;
  final String? stripeCustomerId;
  final DateTime createdAt;
  final bool isDeveloper;
  final String? passwordHash;
  final bool emailVerified;
  final String? verificationToken;
  final DateTime? verificationTokenExpiresAt;

  /// Instance ID waiting for email verification to complete binding
  final String? pendingInstanceId;

  /// Refresh token for instance auth (longer lived than JWT)
  final String? refreshToken;
  final DateTime? refreshTokenExpiresAt;

  Customer({
    required this.id,
    required this.email,
    this.stripeCustomerId,
    required this.createdAt,
    this.isDeveloper = false,
    this.passwordHash,
    this.emailVerified = false,
    this.verificationToken,
    this.verificationTokenExpiresAt,
    this.pendingInstanceId,
    this.refreshToken,
    this.refreshTokenExpiresAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'email': email,
        'stripe_customer_id': stripeCustomerId,
        'created_at': createdAt.toIso8601String(),
        'is_developer': isDeveloper,
        'email_verified': emailVerified,
      };

  factory Customer.fromJson(Map<String, dynamic> json) {
    return Customer(
      id: json['id'] as String,
      email: json['email'] as String,
      stripeCustomerId: json['stripe_customer_id'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      isDeveloper: json['is_developer'] as bool? ?? false,
      passwordHash: json['password_hash'] as String?,
      emailVerified: json['email_verified'] as bool? ?? false,
      verificationToken: json['verification_token'] as String?,
      verificationTokenExpiresAt: json['verification_token_expires_at'] != null
          ? DateTime.parse(json['verification_token_expires_at'] as String)
          : null,
      pendingInstanceId: json['pending_instance_id'] as String?,
      refreshToken: json['refresh_token'] as String?,
      refreshTokenExpiresAt: json['refresh_token_expires_at'] != null
          ? DateTime.parse(json['refresh_token_expires_at'] as String)
          : null,
    );
  }

  Customer copyWith({
    String? id,
    String? email,
    String? stripeCustomerId,
    DateTime? createdAt,
    bool? isDeveloper,
    String? passwordHash,
    bool? emailVerified,
    String? verificationToken,
    DateTime? verificationTokenExpiresAt,
    String? pendingInstanceId,
    String? refreshToken,
    DateTime? refreshTokenExpiresAt,
  }) {
    return Customer(
      id: id ?? this.id,
      email: email ?? this.email,
      stripeCustomerId: stripeCustomerId ?? this.stripeCustomerId,
      createdAt: createdAt ?? this.createdAt,
      isDeveloper: isDeveloper ?? this.isDeveloper,
      passwordHash: passwordHash ?? this.passwordHash,
      emailVerified: emailVerified ?? this.emailVerified,
      verificationToken: verificationToken ?? this.verificationToken,
      verificationTokenExpiresAt: verificationTokenExpiresAt ?? this.verificationTokenExpiresAt,
      pendingInstanceId: pendingInstanceId ?? this.pendingInstanceId,
      refreshToken: refreshToken ?? this.refreshToken,
      refreshTokenExpiresAt: refreshTokenExpiresAt ?? this.refreshTokenExpiresAt,
    );
  }
}
