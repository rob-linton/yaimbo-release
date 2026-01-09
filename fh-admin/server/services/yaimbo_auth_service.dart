import 'dart:convert';
import 'dart:io';

import '../redis_service.dart';
import 'license_service.dart';

/// Authentication result from yaimbo-web portal
class YaimboAuthResult {
  final bool success;
  final String? token;
  final String? refreshToken;
  final String? customerId;
  final String? email;
  final String? error;
  final int? statusCode;
  final bool verificationRequired;
  final LicenseInfo? license;

  YaimboAuthResult({
    required this.success,
    this.token,
    this.refreshToken,
    this.customerId,
    this.email,
    this.error,
    this.statusCode,
    this.verificationRequired = false,
    this.license,
  });

  factory YaimboAuthResult.success({
    required String token,
    required String refreshToken,
    required String customerId,
    required String email,
    LicenseInfo? license,
  }) {
    return YaimboAuthResult(
      success: true,
      token: token,
      refreshToken: refreshToken,
      customerId: customerId,
      email: email,
      license: license,
    );
  }

  factory YaimboAuthResult.verificationRequired(String email) {
    return YaimboAuthResult(
      success: false,
      email: email,
      verificationRequired: true,
    );
  }

  factory YaimboAuthResult.error(String error, {int? statusCode}) {
    return YaimboAuthResult(
      success: false,
      error: error,
      statusCode: statusCode,
    );
  }
}

/// License information returned from yaimbo-web
class LicenseInfo {
  final String id;
  final String tier;
  final String status;
  final String? boundInstanceId;
  final int? maxDomains;
  final int? maxTenants;
  final int? expiresAt;

  LicenseInfo({
    required this.id,
    required this.tier,
    required this.status,
    this.boundInstanceId,
    this.maxDomains,
    this.maxTenants,
    this.expiresAt,
  });

  factory LicenseInfo.fromJson(Map<String, dynamic> json) {
    // Handle expires_at as either int (unix timestamp) or string (ISO 8601)
    int? expiresAt;
    final expiresAtValue = json['expires_at'];
    if (expiresAtValue is int) {
      expiresAt = expiresAtValue;
    } else if (expiresAtValue is String) {
      final dt = DateTime.tryParse(expiresAtValue);
      if (dt != null) {
        expiresAt = dt.millisecondsSinceEpoch ~/ 1000;
      }
    }

    return LicenseInfo(
      id: json['id'] as String,
      tier: json['tier'] as String? ?? 'free',
      status: json['status'] as String? ?? 'active',
      boundInstanceId: json['bound_instance_id'] as String?,
      maxDomains: json['max_domains'] as int?,
      maxTenants: json['max_tenants'] as int?,
      expiresAt: expiresAt,
    );
  }
}

/// Service for authenticating with yaimbo-web portal
///
/// This service handles:
/// - Login via yaimbo-web instance-login endpoint
/// - Registration via yaimbo-web instance-register endpoint
/// - JWT refresh via instance-refresh endpoint
/// - Token caching in Redis for offline validation
class YaimboAuthService {
  final RedisService redisService;
  final LicenseService licenseService;

  /// HTTP client for portal requests
  late final HttpClient _httpClient;

  /// Request timeout
  static const Duration requestTimeout = Duration(seconds: 30);

  /// Default portal URL
  static const String defaultPortalUrl = 'https://portal.yaimbo.example.com';

  /// Redis keys for account storage
  static const String _keyAccountEmail = 'fh:account:email';
  static const String _keyAccountToken = 'fh:account:token';
  static const String _keyAccountRefreshToken = 'fh:account:refresh_token';
  static const String _keyAccountCustomerId = 'fh:account:customer_id';
  static const String _keyAccountTokenExpiresAt = 'fh:account:token_expires_at';

  YaimboAuthService({
    required this.redisService,
    required this.licenseService,
  }) {
    _httpClient = HttpClient();
    _httpClient.connectionTimeout = requestTimeout;
  }

  /// Get the configured portal URL
  Future<String> getPortalUrl() async {
    final url = await redisService.get('fh:license:portal_url');
    return url ?? defaultPortalUrl;
  }

  // ============================================
  // Account State
  // ============================================

  /// Check if an account is linked to this instance
  Future<bool> isLinked() async {
    final email = await redisService.get(_keyAccountEmail);
    final token = await redisService.get(_keyAccountToken);
    return email != null && email.isNotEmpty && token != null && token.isNotEmpty;
  }

  /// Get the linked account email
  Future<String?> getAccountEmail() async {
    return await redisService.get(_keyAccountEmail);
  }

  /// Get the stored JWT token
  Future<String?> getToken() async {
    return await redisService.get(_keyAccountToken);
  }

  /// Get the stored refresh token
  Future<String?> getRefreshToken() async {
    return await redisService.get(_keyAccountRefreshToken);
  }

  /// Get the stored customer ID
  Future<String?> getCustomerId() async {
    return await redisService.get(_keyAccountCustomerId);
  }

  /// Check if the cached token is expired (with 5 minute buffer)
  Future<bool> isTokenExpired() async {
    final expiresAtStr = await redisService.get(_keyAccountTokenExpiresAt);
    if (expiresAtStr == null) return true;

    final expiresAt = int.tryParse(expiresAtStr);
    if (expiresAt == null) return true;

    // Add 5 minute buffer for safety
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return now >= (expiresAt - 300);
  }

  // ============================================
  // Authentication Operations
  // ============================================

  /// Login to yaimbo-web portal
  ///
  /// Authenticates the user and binds/creates a license for this instance.
  /// Returns the auth result with JWT token and license info.
  Future<YaimboAuthResult> login(String email, String password) async {
    try {
      final portalUrl = await getPortalUrl();
      final instanceId = await licenseService.getInstanceId();

      print('[YaimboAuth] login() called with email: $email, portalUrl: $portalUrl, instanceId: $instanceId');

      final uri = Uri.parse('$portalUrl/api/auth/instance-login');
      final request = await _httpClient.postUrl(uri);

      request.headers.set('Content-Type', 'application/json');
      request.write(jsonEncode({
        'email': email,
        'password': password,
        'instance_id': instanceId,
      }));

      final response = await request.close().timeout(requestTimeout);
      final body = await response.transform(utf8.decoder).join();
      print('[YaimboAuth] Response status: ${response.statusCode}, body: $body');

      if (response.statusCode == 200) {
        final data = jsonDecode(body) as Map<String, dynamic>;

        final token = data['token'] as String;
        final refreshToken = data['refresh_token'] as String;
        final customer = data['customer'] as Map<String, dynamic>;
        final licenseData = data['license'] as Map<String, dynamic>?;

        // Store account info
        await _storeAccountInfo(
          email: customer['email'] as String,
          token: token,
          refreshToken: refreshToken,
          customerId: customer['id'] as String,
        );

        // If license key is provided, store it
        final licenseKey = data['license_key'] as String?;
        if (licenseKey != null) {
          final payload = await licenseService.validateLicenseKey(licenseKey);
          if (payload != null) {
            await licenseService.storeLicense(licenseKey, payload);
          }
        }

        return YaimboAuthResult.success(
          token: token,
          refreshToken: refreshToken,
          customerId: customer['id'] as String,
          email: customer['email'] as String,
          license: licenseData != null ? LicenseInfo.fromJson(licenseData) : null,
        );
      }

      if (response.statusCode == 403) {
        // Email not verified
        try {
          final data = jsonDecode(body) as Map<String, dynamic>;
          // Check for verification_required flag OR known error messages
          if (data['verification_required'] == true ||
              data['error'] == 'email_not_verified' ||
              data['error'] == 'Email not verified') {
            print('[YaimboAuth] Email verification required for: $email');
            return YaimboAuthResult.verificationRequired(email);
          }
          return YaimboAuthResult.error(
            data['error'] as String? ?? 'Access denied',
            statusCode: 403,
          );
        } catch (_) {
          return YaimboAuthResult.error('Access denied', statusCode: 403);
        }
      }

      if (response.statusCode == 409) {
        // License bound to another instance
        try {
          final data = jsonDecode(body) as Map<String, dynamic>;
          return YaimboAuthResult.error(
            data['error'] as String? ?? 'License bound to another instance',
            statusCode: 409,
          );
        } catch (_) {
          return YaimboAuthResult.error(
            'License bound to another instance',
            statusCode: 409,
          );
        }
      }

      // Other error
      try {
        final data = jsonDecode(body) as Map<String, dynamic>;
        return YaimboAuthResult.error(
          data['error'] as String? ?? 'Unknown error',
          statusCode: response.statusCode,
        );
      } catch (_) {
        return YaimboAuthResult.error(
          'HTTP ${response.statusCode}',
          statusCode: response.statusCode,
        );
      }
    } catch (e) {
      return YaimboAuthResult.error('Network error: $e');
    }
  }

  /// Register a new account on yaimbo-web portal
  ///
  /// Creates a new customer account and sends verification email.
  /// After verification, call login() to complete the binding.
  Future<YaimboAuthResult> register(String email, String password) async {
    try {
      final portalUrl = await getPortalUrl();
      final instanceId = await licenseService.getInstanceId();

      final uri = Uri.parse('$portalUrl/api/auth/instance-register');
      final request = await _httpClient.postUrl(uri);

      request.headers.set('Content-Type', 'application/json');
      request.write(jsonEncode({
        'email': email,
        'password': password,
        'instance_id': instanceId,
      }));

      final response = await request.close().timeout(requestTimeout);
      final body = await response.transform(utf8.decoder).join();

      if (response.statusCode == 201) {
        // Account created, verification required
        return YaimboAuthResult.verificationRequired(email);
      }

      // Error
      try {
        final data = jsonDecode(body) as Map<String, dynamic>;
        return YaimboAuthResult.error(
          data['error'] as String? ?? 'Registration failed',
          statusCode: response.statusCode,
        );
      } catch (_) {
        return YaimboAuthResult.error(
          'HTTP ${response.statusCode}',
          statusCode: response.statusCode,
        );
      }
    } catch (e) {
      return YaimboAuthResult.error('Network error: $e');
    }
  }

  /// Refresh the JWT token using the refresh token
  ///
  /// Returns new tokens if successful, null if refresh failed.
  Future<YaimboAuthResult?> refreshToken() async {
    try {
      final refreshToken = await getRefreshToken();
      if (refreshToken == null) {
        return null;
      }

      final portalUrl = await getPortalUrl();
      final instanceId = await licenseService.getInstanceId();

      final uri = Uri.parse('$portalUrl/api/auth/instance-refresh');
      final request = await _httpClient.postUrl(uri);

      request.headers.set('Content-Type', 'application/json');
      request.write(jsonEncode({
        'refresh_token': refreshToken,
        'instance_id': instanceId,
      }));

      final response = await request.close().timeout(requestTimeout);
      final body = await response.transform(utf8.decoder).join();

      if (response.statusCode == 200) {
        final data = jsonDecode(body) as Map<String, dynamic>;

        final newToken = data['token'] as String;
        final newRefreshToken = data['refresh_token'] as String;

        // Update stored tokens
        await redisService.set(_keyAccountToken, newToken);
        await redisService.set(_keyAccountRefreshToken, newRefreshToken);

        // Update expiry (7 days from now)
        final expiresAt = DateTime.now().millisecondsSinceEpoch ~/ 1000 + (7 * 24 * 60 * 60);
        await redisService.set(_keyAccountTokenExpiresAt, expiresAt.toString());

        final email = await getAccountEmail();
        final customerId = await getCustomerId();

        return YaimboAuthResult.success(
          token: newToken,
          refreshToken: newRefreshToken,
          customerId: customerId ?? '',
          email: email ?? '',
        );
      }

      // Refresh failed - token expired or invalid
      return null;
    } catch (e) {
      return null;
    }
  }

  /// Validate the cached session (offline-capable)
  ///
  /// Checks if we have a valid cached token that hasn't expired.
  /// Does NOT make a network request - use refreshToken() or login() to revalidate.
  Future<bool> validateCachedSession() async {
    final token = await getToken();
    if (token == null || token.isEmpty) {
      return false;
    }

    // Check if token is expired
    return !await isTokenExpired();
  }

  /// Get a valid token, refreshing if needed
  ///
  /// Returns the current token if valid, tries to refresh if expired,
  /// returns null if no valid token can be obtained.
  Future<String?> getValidToken() async {
    if (await validateCachedSession()) {
      return await getToken();
    }

    // Try to refresh
    final result = await refreshToken();
    if (result != null && result.success) {
      return result.token;
    }

    return null;
  }

  // ============================================
  // Verification Status Check
  // ============================================

  /// Check if email verification is complete
  ///
  /// Polls the portal to check verification status.
  /// Returns true if verified, false otherwise.
  Future<bool> checkVerificationStatus(String email) async {
    try {
      final portalUrl = await getPortalUrl();

      final uri = Uri.parse('$portalUrl/api/auth/check-verification');
      final request = await _httpClient.postUrl(uri);

      request.headers.set('Content-Type', 'application/json');
      request.write(jsonEncode({'email': email}));

      final response = await request.close().timeout(requestTimeout);
      final body = await response.transform(utf8.decoder).join();

      if (response.statusCode == 200) {
        final data = jsonDecode(body) as Map<String, dynamic>;
        return data['verified'] as bool? ?? false;
      }

      return false;
    } catch (e) {
      return false;
    }
  }

  /// Resend verification email
  Future<bool> resendVerification(String email) async {
    try {
      final portalUrl = await getPortalUrl();

      final uri = Uri.parse('$portalUrl/api/auth/resend-verification');
      final request = await _httpClient.postUrl(uri);

      request.headers.set('Content-Type', 'application/json');
      request.write(jsonEncode({'email': email}));

      final response = await request.close().timeout(requestTimeout);
      return response.statusCode == 200;
    } catch (e) {
      return false;
    }
  }

  // ============================================
  // Account Management
  // ============================================

  /// Clear all stored account information
  ///
  /// Used when logging out or unlinking from portal.
  Future<void> clearAccount() async {
    await redisService.del(_keyAccountEmail);
    await redisService.del(_keyAccountToken);
    await redisService.del(_keyAccountRefreshToken);
    await redisService.del(_keyAccountCustomerId);
    await redisService.del(_keyAccountTokenExpiresAt);
  }

  /// Store account information in Redis
  Future<void> _storeAccountInfo({
    required String email,
    required String token,
    required String refreshToken,
    required String customerId,
  }) async {
    await redisService.set(_keyAccountEmail, email);
    await redisService.set(_keyAccountToken, token);
    await redisService.set(_keyAccountRefreshToken, refreshToken);
    await redisService.set(_keyAccountCustomerId, customerId);

    // Store token expiry (7 days from now)
    final expiresAt = DateTime.now().millisecondsSinceEpoch ~/ 1000 + (7 * 24 * 60 * 60);
    await redisService.set(_keyAccountTokenExpiresAt, expiresAt.toString());
  }

  /// Dispose of HTTP client
  void dispose() {
    _httpClient.close();
  }
}
