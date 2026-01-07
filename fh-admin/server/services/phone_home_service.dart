import 'dart:convert';
import 'dart:io';

import '../redis_service.dart';
import 'license_service.dart';

/// Service for sending anonymous usage analytics to the Yaimbo portal
/// This is opt-in only and helps improve the product
class PhoneHomeService {
  final RedisService redisService;
  final LicenseService licenseService;

  /// HTTP client for portal requests
  late final HttpClient _httpClient;

  /// Request timeout
  static const Duration requestTimeout = Duration(seconds: 30);

  /// Default phone-home endpoint
  static const String defaultPhoneHomeUrl =
      'https://portal.yaimbo.example.com/api/phone-home';

  PhoneHomeService({
    required this.redisService,
    required this.licenseService,
  }) {
    _httpClient = HttpClient();
    _httpClient.connectionTimeout = requestTimeout;
  }

  // ============================================
  // Configuration
  // ============================================

  /// Check if phone-home is enabled
  Future<bool> isEnabled() async {
    final enabled = await redisService.get('fh:config:phone_home:enabled');
    return enabled == 'true';
  }

  /// Enable or disable phone-home
  Future<void> setEnabled(bool enabled) async {
    await redisService.set(
        'fh:config:phone_home:enabled', enabled ? 'true' : 'false');
  }

  /// Get the phone-home URL
  Future<String> getPhoneHomeUrl() async {
    final url = await redisService.get('fh:config:phone_home:url');
    return url ?? defaultPhoneHomeUrl;
  }

  /// Set a custom phone-home URL
  Future<void> setPhoneHomeUrl(String url) async {
    await redisService.set('fh:config:phone_home:url', url);
  }

  /// Get the last report timestamp
  Future<int?> getLastReport() async {
    final timestamp = await redisService.get('fh:config:phone_home:last_report');
    return timestamp != null ? int.tryParse(timestamp) : null;
  }

  /// Update the last report timestamp
  Future<void> _updateLastReport() async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await redisService.set('fh:config:phone_home:last_report', now.toString());
  }

  /// Get phone-home settings for API response
  Future<Map<String, dynamic>> getSettings() async {
    return {
      'enabled': await isEnabled(),
      'url': await getPhoneHomeUrl(),
      'last_report': await getLastReport(),
    };
  }

  // ============================================
  // Metrics Collection
  // ============================================

  /// Collect anonymous usage metrics
  Future<Map<String, dynamic>> collectMetrics() async {
    final instanceId = await licenseService.getInstanceId();
    final licenseStatus = await licenseService.getLicenseStatus();

    // Get domain count
    final domainCount =
        int.tryParse(await redisService.get('fh:metrics:total:domains') ?? '0') ?? 0;

    // Get tenant count
    final tenants = await redisService.smembers('fh:tenants');
    final tenantCount = tenants.length;

    // Get total requests (from metrics)
    final totalRequests =
        int.tryParse(await redisService.get('fh:metrics:total:requests') ?? '0') ?? 0;

    // Get total bytes
    final bytesIn =
        int.tryParse(await redisService.get('fh:metrics:total:bytes:in') ?? '0') ?? 0;
    final bytesOut =
        int.tryParse(await redisService.get('fh:metrics:total:bytes:out') ?? '0') ?? 0;

    // Get error count
    final totalErrors =
        int.tryParse(await redisService.get('fh:metrics:total:errors') ?? '0') ?? 0;

    // Check for enabled features
    final crsEnabled = await _isCrsEnabled();
    final dosEnabled = await _isDosEnabled();
    final botProtectionEnabled = await _isBotProtectionEnabled();

    // Get license info if present
    String? licenseId;
    String? licenseTier;
    final key = await licenseService.getLicenseKey();
    if (key != null) {
      final payload = licenseService.parseLicensePayload(key);
      licenseId = payload?.licenseId;
      licenseTier = payload?.tier;
    }

    return {
      'instance_id': instanceId,
      'license_id': licenseId,
      'license_tier': licenseTier,
      'license_status': licenseStatus.name,
      'version': await _getVersion(),
      'metrics': {
        'domains': domainCount,
        'tenants': tenantCount,
        'total_requests': totalRequests,
        'bytes_in': bytesIn,
        'bytes_out': bytesOut,
        'errors': totalErrors,
      },
      'features': {
        'crs_enabled': crsEnabled,
        'dos_enabled': dosEnabled,
        'bot_protection_enabled': botProtectionEnabled,
      },
      'reported_at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
    };
  }

  /// Check if CRS/WAF is enabled for any tenant
  Future<bool> _isCrsEnabled() async {
    final tenants = await redisService.smembers('fh:tenants');
    if (tenants.isEmpty) return false;

    for (final tenantId in tenants) {
      final enabled = await redisService.get('fh:tenant:$tenantId:crs:enabled');
      if (enabled == 'true') return true;
    }
    return false;
  }

  /// Check if DoS protection is enabled for any tenant
  Future<bool> _isDosEnabled() async {
    final tenants = await redisService.smembers('fh:tenants');
    if (tenants.isEmpty) return false;

    for (final tenantId in tenants) {
      final config = await redisService.hgetall('fh:tenant:$tenantId:dos:config');
      if (config['enabled'] == 'true') return true;
    }
    return false;
  }

  /// Check if bot protection is enabled for any tenant
  Future<bool> _isBotProtectionEnabled() async {
    final tenants = await redisService.smembers('fh:tenants');
    if (tenants.isEmpty) return false;

    for (final tenantId in tenants) {
      final categories =
          await redisService.smembers('fh:tenant:$tenantId:bot_protection:categories');
      if (categories.isNotEmpty) return true;
    }
    return false;
  }

  /// Get the current version from environment or VERSION file
  Future<String> _getVersion() async {
    // First check environment variable (set in Docker or deployment)
    final envVersion = Platform.environment['FH_VERSION'];
    if (envVersion != null && envVersion.isNotEmpty) {
      return envVersion;
    }

    // Try to read from VERSION file at various potential locations
    final possiblePaths = [
      'VERSION',           // Current directory
      '../VERSION',        // Parent directory
      '../../VERSION',     // Grandparent (for server/bin/server.dart)
    ];

    for (final path in possiblePaths) {
      try {
        final file = File(path);
        if (await file.exists()) {
          final version = (await file.readAsString()).trim();
          if (version.isNotEmpty) {
            return version;
          }
        }
      } catch (_) {
        // Continue to next path
      }
    }

    // Fallback to unknown
    return 'unknown';
  }

  // ============================================
  // Report Sending
  // ============================================

  /// Send a phone-home report to the portal
  Future<bool> sendReport() async {
    // Check if enabled
    final enabled = await isEnabled();
    if (!enabled) {
      return false;
    }

    try {
      final metrics = await collectMetrics();
      final url = await getPhoneHomeUrl();

      final uri = Uri.parse(url);
      final request = await _httpClient.postUrl(uri);

      request.headers.set('Content-Type', 'application/json');
      request.write(jsonEncode(metrics));

      final response = await request.close().timeout(requestTimeout);

      if (response.statusCode == 200 || response.statusCode == 201) {
        await _updateLastReport();
        return true;
      }

      // Silently fail - phone-home is non-critical
      return false;
    } catch (e) {
      // Network error - silently fail
      return false;
    }
  }

  /// Check if a report should be sent (based on time since last report)
  Future<bool> shouldSendReport() async {
    final enabled = await isEnabled();
    if (!enabled) return false;

    final lastReport = await getLastReport();
    if (lastReport == null) {
      return true; // Never reported
    }

    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final hoursSinceLastReport = (now - lastReport) / 3600;

    // Report once per day
    return hoursSinceLastReport >= 24;
  }

  /// Dispose of HTTP client
  void dispose() {
    _httpClient.close();
  }
}
