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

  // ============================================
  // Portal API Operations
  // ============================================

  /// Fetch a license key from the portal (for already activated licenses)
  /// GET /api/licenses/{id}/download
  Future<LicenseFetchResult> fetchLicense(String licenseId) async {
    try {
      final portalUrl = await getPortalUrl();
      final instanceId = await licenseService.getInstanceId();

      final uri = Uri.parse('$portalUrl/api/licenses/$licenseId/download');
      final request = await _httpClient.getUrl(uri);

      // Add instance ID header for binding verification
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
  Future<LicenseFetchResult> activateLicense(String licenseId) async {
    try {
      final portalUrl = await getPortalUrl();
      final instanceId = await licenseService.getInstanceId();

      final uri = Uri.parse('$portalUrl/api/licenses/$licenseId/activate');
      final request = await _httpClient.postUrl(uri);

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
  Future<LicenseFetchResult> activateAndStore(String licenseId, {String? portalUrl}) async {
    // Set portal URL if provided
    if (portalUrl != null) {
      await redisService.set('fh:license:portal_url', portalUrl);
    }

    // Try to activate
    final result = await activateLicense(licenseId);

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

      return result;
    }

    return result;
  }

  /// Check if the stored license needs renewal
  Future<bool> checkForUpdates() async {
    try {
      final licenseId = await getLicenseId();
      if (licenseId == null) {
        return false; // No license ID stored, can't check
      }

      final portalUrl = await getPortalUrl();
      final instanceId = await licenseService.getInstanceId();

      final uri = Uri.parse('$portalUrl/api/licenses/$licenseId/status');
      final request = await _httpClient.getUrl(uri);

      request.headers.set('X-Instance-ID', instanceId);
      request.headers.set('Content-Type', 'application/json');

      final response = await request.close().timeout(requestTimeout);
      final body = await response.transform(utf8.decoder).join();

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
    final result = await fetchLicense(licenseId);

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
  Future<bool> releaseLicense() async {
    try {
      final licenseId = await getLicenseId();
      if (licenseId == null) {
        return false;
      }

      final portalUrl = await getPortalUrl();
      final instanceId = await licenseService.getInstanceId();

      final uri = Uri.parse('$portalUrl/api/licenses/$licenseId/release');
      final request = await _httpClient.postUrl(uri);

      request.headers.set('Content-Type', 'application/json');
      request.write(jsonEncode({'instance_id': instanceId}));

      final response = await request.close().timeout(requestTimeout);

      if (response.statusCode == 200) {
        // Mark as released locally
        await redisService.set('fh:license:status', LicenseStatus.released.name);
        await licenseService.removeLicense();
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

  /// Lookup licenses by customer email
  /// POST /api/licenses/lookup
  /// Returns list of licenses for selection (if multiple) or single license info
  Future<LicenseLookupResult> lookupByEmail(String email) async {
    try {
      final portalUrl = await getPortalUrl();

      final uri = Uri.parse('$portalUrl/api/licenses/lookup');
      final request = await _httpClient.postUrl(uri);

      request.headers.set('Content-Type', 'application/json');
      request.write(jsonEncode({'email': email}));

      final response = await request.close().timeout(requestTimeout);
      final body = await response.transform(utf8.decoder).join();

      if (response.statusCode == 200) {
        final data = jsonDecode(body) as Map<String, dynamic>;
        final count = data['count'] as int? ?? 0;
        final licenses = (data['licenses'] as List<dynamic>?)
            ?.map((l) => l as Map<String, dynamic>)
            .toList() ?? [];

        return LicenseLookupResult.success(count: count, licenses: licenses);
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
  final String? error;
  final int? statusCode;

  LicenseLookupResult({
    required this.success,
    this.count = 0,
    this.licenses = const [],
    this.error,
    this.statusCode,
  });

  factory LicenseLookupResult.success({
    required int count,
    required List<Map<String, dynamic>> licenses,
  }) {
    return LicenseLookupResult(
      success: true,
      count: count,
      licenses: licenses,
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
