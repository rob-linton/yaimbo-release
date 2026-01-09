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

    // Collect security metrics (bot/WAF/DoS)
    final securityMetrics = await _collectSecurityMetrics(tenants);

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
      'security_metrics': securityMetrics,
      'reported_at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
    };
  }

  /// Collect security metrics (bot protection, WAF, DoS) across all tenants
  Future<Map<String, dynamic>> _collectSecurityMetrics(Set<String> tenants) async {
    var botTotalBlocked = 0;
    var wafTotalBlocked = 0;
    var wafTotalWarned = 0;
    var dosTotalBlocked = 0;
    var dosTotalThrottled = 0;

    final botByCategory = <String, int>{};
    final wafByCategory = <String, int>{};

    // Aggregate attacker IPs across all tenants and attack types
    // Map: IP -> {bot: count, waf: count, dos: count}
    final attackerIps = <String, Map<String, int>>{};

    for (final tenantId in tenants) {
      // Bot protection metrics
      final botBlocked = int.tryParse(
          await redisService.get('fh:tenant:$tenantId:metrics:bot:total_blocked') ?? '0') ?? 0;
      botTotalBlocked += botBlocked;

      // Bot top IPs (ZSET with scores)
      final botTopIps = await redisService.zrevrangeWithScores(
          'fh:tenant:$tenantId:metrics:bot:top_ips', 0, 99);
      for (final (ip, score) in botTopIps) {
        attackerIps.putIfAbsent(ip, () => {'bot': 0, 'waf': 0, 'dos': 0});
        attackerIps[ip]!['bot'] = (attackerIps[ip]!['bot'] ?? 0) + score.toInt();
      }

      // WAF/CRS metrics
      final wafBlocked = int.tryParse(
          await redisService.get('fh:tenant:$tenantId:metrics:crs:total_blocked') ?? '0') ?? 0;
      final wafWarned = int.tryParse(
          await redisService.get('fh:tenant:$tenantId:metrics:crs:total_warned') ?? '0') ?? 0;
      wafTotalBlocked += wafBlocked;
      wafTotalWarned += wafWarned;

      // WAF top IPs
      final wafTopIps = await redisService.zrevrangeWithScores(
          'fh:tenant:$tenantId:metrics:crs:top_ips', 0, 99);
      for (final (ip, score) in wafTopIps) {
        attackerIps.putIfAbsent(ip, () => {'bot': 0, 'waf': 0, 'dos': 0});
        attackerIps[ip]!['waf'] = (attackerIps[ip]!['waf'] ?? 0) + score.toInt();
      }

      // DoS metrics
      final dosBlocked = int.tryParse(
          await redisService.get('fh:tenant:$tenantId:metrics:dos:blocked_count') ?? '0') ?? 0;
      final dosThrottled = int.tryParse(
          await redisService.get('fh:tenant:$tenantId:metrics:dos:throttled_count') ?? '0') ?? 0;
      dosTotalBlocked += dosBlocked;
      dosTotalThrottled += dosThrottled;

      // DoS top offenders
      final dosTopIps = await redisService.zrevrangeWithScores(
          'fh:tenant:$tenantId:metrics:dos:top_offenders', 0, 99);
      for (final (ip, score) in dosTopIps) {
        attackerIps.putIfAbsent(ip, () => {'bot': 0, 'waf': 0, 'dos': 0});
        attackerIps[ip]!['dos'] = (attackerIps[ip]!['dos'] ?? 0) + score.toInt();
      }

      // Aggregate bot categories
      final botCategories = await redisService.smembers('fh:tenant:$tenantId:bot_protection:categories');
      for (final cat in botCategories) {
        final count = int.tryParse(
            await redisService.get('fh:tenant:$tenantId:metrics:bot:category:$cat') ?? '0') ?? 0;
        botByCategory[cat] = (botByCategory[cat] ?? 0) + count;
      }

      // Aggregate WAF categories
      final wafCategories = await redisService.smembers('fh:tenant:$tenantId:crs:categories');
      for (final cat in wafCategories) {
        final count = int.tryParse(
            await redisService.get('fh:tenant:$tenantId:metrics:crs:category:$cat') ?? '0') ?? 0;
        wafByCategory[cat] = (wafByCategory[cat] ?? 0) + count;
      }
    }

    // Sort attacker IPs by total volume and take top 100
    final sortedIps = attackerIps.entries.toList()
      ..sort((a, b) {
        final aTotal = (a.value['bot'] ?? 0) + (a.value['waf'] ?? 0) + (a.value['dos'] ?? 0);
        final bTotal = (b.value['bot'] ?? 0) + (b.value['waf'] ?? 0) + (b.value['dos'] ?? 0);
        return bTotal.compareTo(aTotal);
      });

    final topAttackerIps = sortedIps.take(100).map((e) => {
      'ip': e.key,
      'bot': e.value['bot'] ?? 0,
      'waf': e.value['waf'] ?? 0,
      'dos': e.value['dos'] ?? 0,
    }).toList();

    return {
      'period_hours': 1,
      'report_type': 'hourly',
      'bot_protection': {
        'total_blocked': botTotalBlocked,
        'by_category': botByCategory,
      },
      'waf': {
        'total_blocked': wafTotalBlocked,
        'total_warned': wafTotalWarned,
        'by_category': wafByCategory,
      },
      'dos': {
        'total_blocked': dosTotalBlocked,
        'total_throttled': dosTotalThrottled,
      },
      'attacker_ips': topAttackerIps,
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

    // Report once per hour for real-time attack dashboard updates
    return hoursSinceLastReport >= 1;
  }

  /// Dispose of HTTP client
  void dispose() {
    _httpClient.close();
  }
}
