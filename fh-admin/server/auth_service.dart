import 'dart:convert';
import 'dart:math';

import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:dbcrypt/dbcrypt.dart';

import 'redis_service.dart';

class AuthSession {
  final String tenantId;
  final bool isSuperAdmin;
  final DateTime createdAt;
  final DateTime expiresAt;

  AuthSession({
    required this.tenantId,
    required this.isSuperAdmin,
    required this.createdAt,
    required this.expiresAt,
  });

  bool get isExpired => DateTime.now().isAfter(expiresAt);

  Map<String, dynamic> toJson() => {
        'tenant_id': tenantId,
        'is_super_admin': isSuperAdmin,
        'created_at': createdAt.toIso8601String(),
        'expires_at': expiresAt.toIso8601String(),
      };

  factory AuthSession.fromJson(Map<String, dynamic> json) => AuthSession(
        tenantId: json['tenant_id'] as String,
        isSuperAdmin: json['is_super_admin'] as bool,
        createdAt: DateTime.parse(json['created_at'] as String),
        expiresAt: DateTime.parse(json['expires_at'] as String),
      );
}

class AuthService {
  final RedisService redisService;
  final String superPassword;
  final String _jwtSecret;
  final Duration sessionDuration;

  static const String _sessionPrefix = 'fh:admin:session:';

  AuthService({
    required this.redisService,
    required this.superPassword,
    String? jwtSecret,
    this.sessionDuration = const Duration(hours: 24),
  }) : _jwtSecret = jwtSecret ?? _generateSecret();

  static String _generateSecret() {
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    return base64Url.encode(bytes);
  }

  /// Verify super admin password
  bool verifySuperPassword(String password) {
    return password == superPassword;
  }

  /// Verify tenant password against bcrypt hash in Redis
  Future<bool> verifyTenantPassword(String tenantId, String password) async {
    // Check if tenant exists
    final exists = await redisService.sismember('fh:tenants', tenantId);
    if (!exists) return false;

    // Get password hash
    final hash = await redisService.get('fh:tenant:$tenantId:password');
    if (hash == null) return false;

    // Verify bcrypt hash
    try {
      return DBCrypt().checkpw(password, hash);
    } catch (e) {
      return false;
    }
  }

  /// Check if tenant is enabled
  Future<bool> isTenantEnabled(String tenantId) async {
    final enabled = await redisService.get('fh:tenant:$tenantId:enabled');
    return enabled == 'true' || enabled == '1';
  }

  /// Login as super admin
  Future<String?> loginAsSuperAdmin(String password) async {
    if (!verifySuperPassword(password)) {
      return null;
    }

    final session = AuthSession(
      tenantId: '__super__',
      isSuperAdmin: true,
      createdAt: DateTime.now(),
      expiresAt: DateTime.now().add(sessionDuration),
    );

    return _createToken(session);
  }

  /// Login as tenant admin
  Future<String?> loginAsTenant(String tenantId, String password) async {
    if (!await verifyTenantPassword(tenantId, password)) {
      return null;
    }

    if (!await isTenantEnabled(tenantId)) {
      return null;
    }

    final session = AuthSession(
      tenantId: tenantId,
      isSuperAdmin: false,
      createdAt: DateTime.now(),
      expiresAt: DateTime.now().add(sessionDuration),
    );

    return _createToken(session);
  }

  /// Create JWT token
  String _createToken(AuthSession session) {
    final jwt = JWT(
      session.toJson(),
      issuer: 'fh-admin',
    );

    return jwt.sign(
      SecretKey(_jwtSecret),
      expiresIn: sessionDuration,
    );
  }

  /// Verify JWT token and return session
  AuthSession? verifyToken(String token) {
    try {
      final jwt = JWT.verify(token, SecretKey(_jwtSecret));
      final payload = jwt.payload as Map<String, dynamic>;
      final session = AuthSession.fromJson(payload);

      if (session.isExpired) {
        return null;
      }

      return session;
    } catch (e) {
      return null;
    }
  }

  /// Store session in Redis (optional, for server-side session tracking)
  Future<void> storeSession(String token, AuthSession session) async {
    await redisService.setJson(
      '$_sessionPrefix$token',
      session.toJson(),
      expireSeconds: sessionDuration.inSeconds,
    );
  }

  /// Invalidate session (logout)
  Future<void> invalidateSession(String token) async {
    await redisService.del('$_sessionPrefix$token');
  }

  /// Check if user can access tenant data
  bool canAccessTenant(AuthSession session, String tenantId) {
    if (session.isSuperAdmin) return true;
    return session.tenantId == tenantId;
  }

  /// Check if user is super admin
  bool isSuperAdmin(AuthSession session) {
    return session.isSuperAdmin;
  }

  /// Hash a password (for creating/updating tenant passwords)
  String hashPassword(String password) {
    return DBCrypt().hashpw(password, DBCrypt().gensalt());
  }

  /// Set tenant password
  Future<void> setTenantPassword(String tenantId, String password) async {
    final hash = hashPassword(password);
    await redisService.set('fh:tenant:$tenantId:password', hash);
  }
}
