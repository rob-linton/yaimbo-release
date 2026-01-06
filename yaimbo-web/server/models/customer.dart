/// Customer model for the license portal
class Customer {
  final String id;
  final String email;
  final String? stripeCustomerId;
  final DateTime createdAt;
  final bool isDeveloper;
  final String? passwordHash;

  Customer({
    required this.id,
    required this.email,
    this.stripeCustomerId,
    required this.createdAt,
    this.isDeveloper = false,
    this.passwordHash,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'email': email,
        'stripe_customer_id': stripeCustomerId,
        'created_at': createdAt.toIso8601String(),
        'is_developer': isDeveloper,
      };

  factory Customer.fromJson(Map<String, dynamic> json) {
    return Customer(
      id: json['id'] as String,
      email: json['email'] as String,
      stripeCustomerId: json['stripe_customer_id'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      isDeveloper: json['is_developer'] as bool? ?? false,
      passwordHash: json['password_hash'] as String?,
    );
  }

  Customer copyWith({
    String? id,
    String? email,
    String? stripeCustomerId,
    DateTime? createdAt,
    bool? isDeveloper,
    String? passwordHash,
  }) {
    return Customer(
      id: id ?? this.id,
      email: email ?? this.email,
      stripeCustomerId: stripeCustomerId ?? this.stripeCustomerId,
      createdAt: createdAt ?? this.createdAt,
      isDeveloper: isDeveloper ?? this.isDeveloper,
      passwordHash: passwordHash ?? this.passwordHash,
    );
  }
}
