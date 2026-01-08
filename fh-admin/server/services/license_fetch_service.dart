import 'dart:convert';
import 'dart:io';

import '../redis_service.dart';
import 'license_service.dart';

/// Result of a license fetch operation
class LicenseFetchResult {
  final bool success;
  final String? licenseKey;
  final String? error;
  final int? statusCode;
  final bool alreadyBound; // 409 - bound to another instance

  LicenseFetchResult({
    required this.success,
    this.licenseKey,
    this.error,
    this.statusCode,
    this.alreadyBound = false,
  });

  factory LicenseFetchResult.success(String licenseKey) {
    return LicenseFetchResult(success: true, licenseKey: licenseKey);
  }

  factory LicenseFetchResult.error(String error, {int? statusCode, bool alreadyBound = false}) {
    return LicenseFetchResult(
      success: false,
      error: error,
      statusCode: statusCode,
      alreadyBound: alreadyBound,
    );
  }
}

/// Service for fetching licenses from the Yaimbo License Portal
class LicenseFetchService {
  final RedisService redisService;
  final LicenseService licenseService;

  /// HTTP client for portal requests
  late final HttpClient _httpClient;

  /// Request timeout
  static const Duration requestTimeout = Duration(seconds: 30);

  LicenseFetchService({
    required this.redisService,
    required this.licenseService,
  }) {
    _httpClient = HttpClient();
    _httpClient.connectionTimeout = requestTimeout;
  }

  /// Get the configured portal URL
  Future<String> getPortalUrl() async {
    final url = await redisService.get('fh:license:portal_url');
    return url ?? LicenseService.defaultPortalUrl;
  }

  /// Get the stored license ID for auto-fetch
  Future<String?> getLicenseId() async {
    return await redisService.get('fh:license:id');
  }

  /// Set the license ID for auto-fetch
  Future<void> setLicenseId(String licenseId) async {
    await redisService.set('fh:license:id', licenseId);
  }

  /// Get the stored portal JWT token
  Future<String?> getPortalToken() async {
    return await redisService.get('fh:license:portal_token');
  }

  /// Store the portal JWT token (for auto-refresh operations)
  Future<void> setPortalToken(String token) async {
    await redisService.set('fh:license:portal_token', token);
  }

  /// Clear the stored portal token
  Future<void> clearPortalToken() async {
    await redisService.del('fh:license:portal_token');
  }

  /// Get the stored portal email
  Future<String?> getPortalEmail() async {
    return await redisService.get('fh:license:portal_email');
  }

  /// Store the portal email
  Future<void> setPortalEmail(String email) async {
    await redisService.set('fh:license:portal_email', email);
  }

  /// Get the stored portal password (decrypted)
  Future<String?> getPortalPassword() async {
    final encrypted = await redisService.get('fh:license:portal_password');
    if (encrypted == null) return null;
    return _decryptAsync(encrypted);
  }

  /// Store the portal password (encrypted)
  Future<void> setPortalPassword(String password) async {
    final encrypted = await _encrypt(password);
    await redisService.set('fh:license:portal_password', encrypted);
  }

  /// Clear all stored portal credentials
  Future<void> clearPortalCredentials() async {
    await redisService.del('fh:license:portal_email');
    await redisService.del('fh:license:portal_password');
    await redisService.del('fh:license:portal_token');
  }

  /// Simple XOR-based encryption using instance ID as key
  /// This provides defense in depth - Redis access is already protected
  Future<String> _encrypt(String plaintext) async {
    final instanceId = await licenseService.getInstanceId();
    final keyBytes = utf8.encode(instanceId);
    final textBytes = utf8.encode(plaintext);
    final encrypted = List<int>.generate(
      textBytes.length,
      (i) => textBytes[i] ^ keyBytes[i % keyBytes.length],
    );
    return base64Encode(encrypted);
  }

  /// Decrypt using instance ID as key
  Future<String> _decryptAsync(String encrypted) async {
    final instanceId = await licenseService.getInstanceId();
    final keyBytes = utf8.encode(instanceId);
    final encryptedBytes = base64Decode(encrypted);
    final decrypted = List<int>.generate(
      encryptedBytes.length,
      (i) => encryptedBytes[i] ^ keyBytes[i % keyBytes.length],
    );
    return utf8.decode(decrypted);
  }

  /// Re-authenticate using stored credentials
  /// Called when auto-refresh gets 401 due to expired token
  Future<bool> _reauthenticate() async {
    final email = await getPortalEmail();
    final encryptedPassword = await redisService.get('fh:license:portal_password');

    if (email == null || encryptedPassword == null) {
      print('LicenseFetchService: Cannot re-authenticate - no stored credentials');
      return false;
    }

    try {
      final password = await _decryptAsync(encryptedPassword);
      final portalUrl = await getPortalUrl();
      final token = await _loginToPortal(portalUrl, email, password);

      if (token != null) {
        await setPortalToken(token);
        print('LicenseFetchService: Re-authenticated successfully');
        return true;
      }

      print('LicenseFetchService: Re-authentication failed - invalid credentials');
      return false;
    } catch (e) {
      print('LicenseFetchService: Re-authentication error: $e');
      return false;
    }
  }

  // ============================================
  // Portal API Operations
  // ============================================

  /// Fetch a license key from the portal (for already activated licenses)
  /// GET /api/licenses/{id}/download
  /// Requires JWT authentication - uses provided token or stored token
  Future<LicenseFetchResult> fetchLicense(String licenseId, {String? token}) async {
    try {
      final portalUrl = await getPortalUrl();
      final instanceId = await licenseService.getInstanceId();

      // Get token from parameter or stored value
      final authToken = token ?? await getPortalToken();
      if (authToken == null) {
        return LicenseFetchResult.error('No portal token available. Please re-authenticate.', statusCode: 401);
      }

      final uri = Uri.parse('$portalUrl/api/licenses/$licenseId/download');
      final request = await _httpClient.getUrl(uri);

      // Add authentication and instance ID headers
      request.headers.set('Authorization', 'Bearer $authToken');
      request.headers.set('X-Instance-ID', instanceId);
      request.headers.set('Content-Type', 'application/json');

      final response = await request.close().timeout(requestTimeout);
      final body = await response.transform(utf8.decoder).join();

      if (response.statusCode == 200) {
        final data = jsonDecode(body) as Map<String, dynamic>;
        final licenseKey = data['license_key'] as String?;

        if (licenseKey != null) {
          return LicenseFetchResult.success(licenseKey);
        }

        return LicenseFetchResult.error('No license key in response');
      }

      if (response.statusCode == 409) {
        // License bound to different instance
        final data = jsonDecode(body) as Map<String, dynamic>;
        final error = data['error'] as String? ?? 'License bound to another instance';
        return LicenseFetchResult.error(error, statusCode: 409, alreadyBound: true);
      }

      if (response.statusCode == 404) {
        return LicenseFetchResult.error('License not found', statusCode: 404);
      }

      // Other error
      try {
        final data = jsonDecode(body) as Map<String, dynamic>;
        final error = data['error'] as String? ?? 'Unknown error';
        return LicenseFetchResult.error(error, statusCode: response.statusCode);
      } catch (_) {
        return LicenseFetchResult.error(
          'HTTP ${response.statusCode}',
          statusCode: response.statusCode,
        );
      }
    } catch (e) {
      return LicenseFetchResult.error('Network error: $e');
    }
  }

  /// Activate a license on this instance
  /// POST /api/licenses/{id}/activate
  /// Requires JWT authentication - uses provided token or stored token
  Future<LicenseFetchResult> activateLicense(String licenseId, {String? token}) async {
    try {
      final portalUrl = await getPortalUrl();
      final instanceId = await licenseService.getInstanceId();

      // Get token from parameter or stored value
      final authToken = token ?? await getPortalToken();
      if (authToken == null) {
        return LicenseFetchResult.error('No portal token available. Please re-authenticate.', statusCode: 401);
      }

      final uri = Uri.parse('$portalUrl/api/licenses/$licenseId/activate');
      final request = await _httpClient.postUrl(uri);

      request.headers.set('Authorization', 'Bearer $authToken');
      request.headers.set('Content-Type', 'application/json');
      request.write(jsonEncode({'instance_id': instanceId}));

      final response = await request.close().timeout(requestTimeout);
      final body = await response.transform(utf8.decoder).join();

      if (response.statusCode == 200) {
        final data = jsonDecode(body) as Map<String, dynamic>;
        final licenseKey = data['license_key'] as String?;

        if (licenseKey != null) {
          return LicenseFetchResult.success(licenseKey);
        }

        return LicenseFetchResult.error('No license key in response');
      }

      if (response.statusCode == 409) {
        // License already bound to different instance
        final data = jsonDecode(body) as Map<String, dynamic>;
        final error = data['error'] as String? ?? 'License already activated on another instance';
        return LicenseFetchResult.error(error, statusCode: 409, alreadyBound: true);
      }

      if (response.statusCode == 404) {
        return LicenseFetchResult.error('License not found', statusCode: 404);
      }

      // Other error
      try {
        final data = jsonDecode(body) as Map<String, dynamic>;
        final error = data['error'] as String? ?? 'Unknown error';
        return LicenseFetchResult.error(error, statusCode: response.statusCode);
      } catch (_) {
        return LicenseFetchResult.error(
          'HTTP ${response.statusCode}',
          statusCode: response.statusCode,
        );
      }
    } catch (e) {
      return LicenseFetchResult.error('Network error: $e');
    }
  }

  /// Activate a license and store it in Redis
  /// Requires JWT authentication - uses provided token or stored token
  Future<LicenseFetchResult> activateAndStore(String licenseId, {String? portalUrl, String? token}) async {
    // Set portal URL if provided
    if (portalUrl != null) {
      await redisService.set('fh:license:portal_url', portalUrl);
    }

    // Try to activate with token
    final result = await activateLicense(licenseId, token: token);

    if (result.success && result.licenseKey != null) {
      // Validate and store the license
      final payload = await licenseService.validateLicenseKey(result.licenseKey!);

      if (payload == null) {
        return LicenseFetchResult.error('License validation failed');
      }

      // Store the license
      await licenseService.storeLicense(result.licenseKey!, payload);

      // Store license ID and mode for future auto-fetch
      await setLicenseId(licenseId);
      await licenseService.setActivationMode('auto', portalUrl: portalUrl);
      await licenseService.updateLastFetch();

      // Store the token for future auto-refresh operations
      if (token != null) {
        await setPortalToken(token);
      }

      return result;
    }

    return result;
  }

  /// Check if the stored license needs renewal
  /// Requires JWT authentication - uses stored token, re-authenticates if expired
  Future<bool> checkForUpdates() async {
    try {
      final licenseId = await getLicenseId();
      if (licenseId == null) {
        return false; // No license ID stored, can't check
      }

      // Get stored token for authentication
      var authToken = await getPortalToken();
      if (authToken == null) {
        // Try to re-authenticate using stored credentials
        if (!await _reauthenticate()) {
          return false; // No token and can't re-authenticate
        }
        authToken = await getPortalToken();
        if (authToken == null) return false;
      }

      final portalUrl = await getPortalUrl();
      final instanceId = await licenseService.getInstanceId();

      // Helper to make the status check request
      Future<HttpClientResponse> makeRequest(String token) async {
        final uri = Uri.parse('$portalUrl/api/licenses/$licenseId/status');
        final request = await _httpClient.getUrl(uri);
        request.headers.set('Authorization', 'Bearer $token');
        request.headers.set('X-Instance-ID', instanceId);
        request.headers.set('Content-Type', 'application/json');
        return request.close().timeout(requestTimeout);
      }

      var response = await makeRequest(authToken);
      var body = await response.transform(utf8.decoder).join();

      // If 401 (token expired), try to re-authenticate and retry
      if (response.statusCode == 401) {
        if (await _reauthenticate()) {
          authToken = await getPortalToken();
          if (authToken != null) {
            response = await makeRequest(authToken);
            body = await response.transform(utf8.decoder).join();
          }
        }
      }

      if (response.statusCode == 200) {
        final data = jsonDecode(body) as Map<String, dynamic>;
        final renewalAvailable = data['renewal_available'] as bool? ?? false;
        return renewalAvailable;
      }

      return false;
    } catch (e) {
      // Network error - assume no update available
      return false;
    }
  }

  /// Refresh the license from the portal (for auto-fetch mode)
  /// Automatically re-authenticates if token is expired
  Future<LicenseFetchResult?> refreshLicense() async {
    final licenseId = await getLicenseId();
    if (licenseId == null) {
      return null; // No license ID stored
    }

    final mode = await redisService.get('fh:license:mode');
    if (mode != 'auto') {
      return null; // Not in auto-fetch mode
    }

    // Fetch the latest license
    var result = await fetchLicense(licenseId);

    // If 401 (token expired), try to re-authenticate and retry
    if (!result.success && result.statusCode == 401) {
      if (await _reauthenticate()) {
        result = await fetchLicense(licenseId);
      }
    }

    if (result.success && result.licenseKey != null) {
      // Validate and store
      final payload = await licenseService.validateLicenseKey(result.licenseKey!);

      if (payload != null) {
        await licenseService.storeLicense(result.licenseKey!, payload);
        await licenseService.updateLastFetch();
      }
    }

    return result;
  }

  /// Release the license from this instance (transfer to another)
  /// POST /api/licenses/{id}/release
  /// Requires JWT authentication - uses stored token, re-authenticates if expired
  Future<bool> releaseLicense() async {
    try {
      final licenseId = await getLicenseId();
      if (licenseId == null) {
        return false;
      }

      // Get stored token for authentication
      var authToken = await getPortalToken();
      if (authToken == null) {
        // Try to re-authenticate
        if (!await _reauthenticate()) {
          return false; // No token and can't re-authenticate
        }
        authToken = await getPortalToken();
        if (authToken == null) return false;
      }

      final portalUrl = await getPortalUrl();
      final instanceId = await licenseService.getInstanceId();

      // Helper to make the release request
      Future<HttpClientResponse> makeRequest(String token) async {
        final uri = Uri.parse('$portalUrl/api/licenses/$licenseId/release');
        final request = await _httpClient.postUrl(uri);
        request.headers.set('Authorization', 'Bearer $token');
        request.headers.set('Content-Type', 'application/json');
        request.write(jsonEncode({'instance_id': instanceId}));
        return request.close().timeout(requestTimeout);
      }

      var response = await makeRequest(authToken);

      // If 401 (token expired), try to re-authenticate and retry
      if (response.statusCode == 401) {
        if (await _reauthenticate()) {
          authToken = await getPortalToken();
          if (authToken != null) {
            response = await makeRequest(authToken);
          }
        }
      }

      if (response.statusCode == 200) {
        // Mark as released locally
        await redisService.set('fh:license:status', LicenseStatus.released.name);
        await licenseService.removeLicense();
        // Clear all stored credentials
        await clearPortalCredentials();
        return true;
      }

      return false;
    } catch (e) {
      return false;
    }
  }

  // ============================================
  // Email-Based License Lookup
  // ============================================

  /// Login to portal and get JWT token
  Future<String?> _loginToPortal(String portalUrl, String email, String password) async {
    final uri = Uri.parse('$portalUrl/api/auth/login');
    final request = await _httpClient.postUrl(uri);

    request.headers.set('Content-Type', 'application/json');
    request.write(jsonEncode({'email': email, 'password': password}));

    final response = await request.close().timeout(requestTimeout);
    final body = await response.transform(utf8.decoder).join();

    if (response.statusCode == 200) {
      final data = jsonDecode(body) as Map<String, dynamic>;
      return data['token'] as String?;
    }

    return null;
  }

  /// Lookup licenses by customer email and password
  /// First logs in to portal to get JWT token, then calls lookup API
  /// POST /api/licenses/lookup (with Authorization header)
  /// Returns list of licenses for selection (if multiple) or single license info
  Future<LicenseLookupResult> lookupByEmail(String email, String password) async {
    try {
      final portalUrl = await getPortalUrl();

      // Step 1: Login to portal to get JWT token
      final token = await _loginToPortal(portalUrl, email, password);
      if (token == null) {
        return LicenseLookupResult.error(
          'Invalid portal credentials',
          statusCode: 401,
        );
      }

      // Step 2: Call lookup API with JWT token
      final uri = Uri.parse('$portalUrl/api/licenses/lookup');
      final request = await _httpClient.postUrl(uri);

      request.headers.set('Content-Type', 'application/json');
      request.headers.set('Authorization', 'Bearer $token');
      request.write(jsonEncode({'email': email}));

      final response = await request.close().timeout(requestTimeout);
      final body = await response.transform(utf8.decoder).join();

      if (response.statusCode == 200) {
        final data = jsonDecode(body) as Map<String, dynamic>;
        final count = data['count'] as int? ?? 0;
        final licenses = (data['licenses'] as List<dynamic>?)
            ?.map((l) => l as Map<String, dynamic>)
            .toList() ?? [];

        // Store credentials for auto-refresh (on successful login)
        await setPortalEmail(email);
        await setPortalPassword(password);
        await setPortalToken(token);

        return LicenseLookupResult.success(
          count: count,
          licenses: licenses,
          token: token,
        );
      }

      if (response.statusCode == 404) {
        try {
          final data = jsonDecode(body) as Map<String, dynamic>;
          final error = data['error'] as String? ?? 'Not found';
          return LicenseLookupResult.error(error, statusCode: 404);
        } catch (_) {
          return LicenseLookupResult.error('No licenses found', statusCode: 404);
        }
      }

      // Other error
      try {
        final data = jsonDecode(body) as Map<String, dynamic>;
        final error = data['error'] as String? ?? 'Unknown error';
        return LicenseLookupResult.error(error, statusCode: response.statusCode);
      } catch (_) {
        return LicenseLookupResult.error(
          'HTTP ${response.statusCode}',
          statusCode: response.statusCode,
        );
      }
    } catch (e) {
      return LicenseLookupResult.error('Network error: $e');
    }
  }

  /// Dispose of HTTP client
  void dispose() {
    _httpClient.close();
  }
}

/// Result of a license lookup by email
class LicenseLookupResult {
  final bool success;
  final int count;
  final List<Map<String, dynamic>> licenses;
  final String? token; // JWT token from portal login
  final String? error;
  final int? statusCode;

  LicenseLookupResult({
    required this.success,
    this.count = 0,
    this.licenses = const [],
    this.token,
    this.error,
    this.statusCode,
  });

  factory LicenseLookupResult.success({
    required int count,
    required List<Map<String, dynamic>> licenses,
    String? token,
  }) {
    return LicenseLookupResult(
      success: true,
      count: count,
      licenses: licenses,
      token: token,
    );
  }

  factory LicenseLookupResult.error(String error, {int? statusCode}) {
    return LicenseLookupResult(
      success: false,
      error: error,
      statusCode: statusCode,
    );
  }
}
