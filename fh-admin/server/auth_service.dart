import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:dbcrypt/dbcrypt.dart';

import 'redis_service.dart';

/// User role within a tenant
enum TenantRole {
  admin,    // Full tenant access (tenant owner)
  operator, // Read-only + IP blocking access
}

class AuthSession {
  final String tenantId;
  final bool isSuperAdmin;
  final TenantRole role;
  final String? userId;    // null for tenant-admin, set for operational users
  final String? username;  // Display name for operational users
  final bool isApiKeySession;  // true if authenticated via API key
  final String? apiKeyId;      // API key ID for audit logging
  final DateTime createdAt;
  final DateTime expiresAt;

  AuthSession({
    required this.tenantId,
    required this.isSuperAdmin,
    this.role = TenantRole.admin,
    this.userId,
    this.username,
    this.isApiKeySession = false,
    this.apiKeyId,
    required this.createdAt,
    required this.expiresAt,
  });

  bool get isExpired => DateTime.now().isAfter(expiresAt);
  bool get isOperator => role == TenantRole.operator;
  bool get isTenantAdmin => role == TenantRole.admin && !isSuperAdmin;
  bool get isOperationalUser => userId != null;
  bool get hasWriteAccess => isSuperAdmin || role == TenantRole.admin;

  Map<String, dynamic> toJson() => {
        'tenant_id': tenantId,
        'is_super_admin': isSuperAdmin,
        'role': role.name,
        if (userId != null) 'user_id': userId,
        if (username != null) 'username': username,
        if (isApiKeySession) 'is_api_key_session': isApiKeySession,
        if (apiKeyId != null) 'api_key_id': apiKeyId,
        'created_at': createdAt.toIso8601String(),
        'expires_at': expiresAt.toIso8601String(),
      };

  factory AuthSession.fromJson(Map<String, dynamic> json) => AuthSession(
        tenantId: json['tenant_id'] as String,
        isSuperAdmin: json['is_super_admin'] as bool,
        role: TenantRole.values.firstWhere(
          (r) => r.name == (json['role'] as String? ?? 'admin'),
          orElse: () => TenantRole.admin,
        ),
        userId: json['user_id'] as String?,
        username: json['username'] as String?,
        isApiKeySession: json['is_api_key_session'] as bool? ?? false,
        apiKeyId: json['api_key_id'] as String?,
        createdAt: DateTime.parse(json['created_at'] as String),
        expiresAt: DateTime.parse(json['expires_at'] as String),
      );
}

class AuthService {
  final RedisService redisService;
  final String? cliSuperPassword; // Optional CLI password (takes precedence)
  final String _jwtSecret;
  final Duration sessionDuration;

  static const String _sessionPrefix = 'fh:admin:session:';

  AuthService({
    required this.redisService,
    String? superPassword, // Now optional
    String? jwtSecret,
    this.sessionDuration = const Duration(hours: 24),
  })  : cliSuperPassword = superPassword,
        _jwtSecret = jwtSecret ?? _generateSecret();

  static String _generateSecret() {
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    return base64Url.encode(bytes);
  }

  /// Verify super admin password
  /// Checks CLI password first (if provided), then falls back to Redis-stored hash
  Future<bool> verifySuperPassword(String password) async {
    // CLI password takes precedence (backwards compatible)
    if (cliSuperPassword != null && cliSuperPassword!.isNotEmpty) {
      return password == cliSuperPassword;
    }

    // Fall back to Redis-stored bcrypt hash
    final hash = await redisService.get('fh:admin:password');
    if (hash == null || hash.isEmpty) {
      return false;
    }

    try {
      return DBCrypt().checkpw(password, hash);
    } catch (e) {
      return false;
    }
  }

  /// Get super admin email
  Future<String?> getSuperAdminEmail() async {
    return await redisService.get('fh:admin:email');
  }

  /// Set super admin email
  Future<void> setSuperAdminEmail(String email) async {
    await redisService.set('fh:admin:email', email);
  }

  /// Update super admin password (requires current password verification)
  Future<bool> updateSuperAdminPassword(
      String currentPassword, String newPassword) async {
    // Verify current password
    if (!await verifySuperPassword(currentPassword)) {
      return false;
    }

    // Hash and store new password
    final hash = DBCrypt().hashpw(newPassword, DBCrypt().gensalt());
    await redisService.set('fh:admin:password', hash);
    return true;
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
    if (!await verifySuperPassword(password)) {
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
      role: TenantRole.admin,
      createdAt: DateTime.now(),
      expiresAt: DateTime.now().add(sessionDuration),
    );

    return _createToken(session);
  }

  /// Login as operational user (team member)
  Future<String?> loginAsUser(
    String tenantId,
    String username,
    String password,
  ) async {
    if (!await isTenantEnabled(tenantId)) {
      return null;
    }

    // Find user by username in this tenant
    final userIds = await redisService.smembers('fh:tenant:$tenantId:users');

    for (final userId in userIds) {
      final userInfo =
          await redisService.hgetall('fh:tenant:$tenantId:user:$userId');
      if (userInfo['username'] == username) {
        // Check if user is enabled
        if (userInfo['enabled'] != 'true') return null;

        // Verify password
        final hash = userInfo['password'];
        if (hash == null) return null;

        try {
          if (!DBCrypt().checkpw(password, hash)) return null;
        } catch (e) {
          return null;
        }

        // Determine role
        final role = userInfo['role'] == 'admin'
            ? TenantRole.admin
            : TenantRole.operator;

        // Update last_login
        await redisService.hset(
          'fh:tenant:$tenantId:user:$userId',
          'last_login',
          (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString(),
        );

        // Create session with role info
        final session = AuthSession(
          tenantId: tenantId,
          isSuperAdmin: false,
          role: role,
          userId: userId,
          username: username,
          createdAt: DateTime.now(),
          expiresAt: DateTime.now().add(sessionDuration),
        );

        return _createToken(session);
      }
    }

    return null; // User not found
  }

  /// Combined login method that handles both tenant-admin and operational user
  Future<String?> login(
    String tenantId,
    String password, {
    String? username,
  }) async {
    if (username != null) {
      // Operational user login
      return loginAsUser(tenantId, username, password);
    } else {
      // Tenant admin login
      return loginAsTenant(tenantId, password);
    }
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

  /// Update tenant password (requires current password verification)
  Future<bool> updateTenantPassword(
      String tenantId, String currentPassword, String newPassword) async {
    // Verify current password
    if (!await verifyTenantPassword(tenantId, currentPassword)) {
      return false;
    }

    // Hash and store new password
    final hash = hashPassword(newPassword);
    await redisService.set('fh:tenant:$tenantId:password', hash);
    return true;
  }

  /// Hash an API key using SHA-256
  String _hashApiKey(String key) {
    final bytes = utf8.encode(key);
    final digest = sha256.convert(bytes);
    return digest.toString();
  }

  /// Verify API key and return session
  /// Returns null if key is invalid or tenant is disabled
  /// Tenant API keys get operator-level access (read + IP blocking)
  /// Super-admin API keys (__super__) get full admin access
  Future<AuthSession?> verifyApiKey(String apiKey) async {
    // Validate key format
    if (!apiKey.startsWith('fh_')) {
      return null;
    }

    // Hash the key for lookup
    final keyHash = _hashApiKey(apiKey);

    // Look up the key
    final tenantId = await redisService.get('fh:apikey:$keyHash');
    if (tenantId == null) {
      return null;
    }

    // Extract key ID from the key for audit logging
    // Format: fh_key_XXXXXXXX... where XXXXXXXX is the keyId
    String? apiKeyId;
    if (apiKey.length > 7 && apiKey.startsWith('fh_key_')) {
      apiKeyId = 'key_${apiKey.substring(7, 15)}';
    }

    // Check for super-admin API key
    if (tenantId == '__super__') {
      // Update last_used_at for super-admin key
      if (apiKeyId != null) {
        await redisService.hset(
          'fh:admin:apikey:$apiKeyId',
          'last_used_at',
          (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString(),
        );
      }

      return AuthSession(
        tenantId: '__super__',
        isSuperAdmin: true,
        role: TenantRole.admin,
        isApiKeySession: true,
        apiKeyId: apiKeyId,
        createdAt: DateTime.now(),
        expiresAt: DateTime.now().add(const Duration(hours: 1)), // Short-lived
      );
    }

    // Tenant API key - check if tenant is enabled
    if (!await isTenantEnabled(tenantId)) {
      return null;
    }

    // Update last_used_at on the tenant's API key
    if (apiKeyId != null) {
      await redisService.hset(
        'fh:tenant:$tenantId:apikey:$apiKeyId',
        'last_used_at',
        (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString(),
      );
    }

    // Tenant API keys get OPERATOR level access (read-only + IP blocking)
    return AuthSession(
      tenantId: tenantId,
      isSuperAdmin: false,
      role: TenantRole.operator, // API keys are operator-level, not admin
      isApiKeySession: true,
      apiKeyId: apiKeyId,
      createdAt: DateTime.now(),
      expiresAt: DateTime.now().add(const Duration(hours: 1)), // Short-lived
    );
  }
}
