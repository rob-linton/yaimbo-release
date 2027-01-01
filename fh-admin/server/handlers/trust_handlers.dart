import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../auth_service.dart';
import '../redis_service.dart';
import '../trust_ip_hash.dart';
import '../middleware/auth_middleware.dart';

/// Handlers for Trust System management.
///
/// Per-tenant endpoints:
/// - GET /api/tenants/{id}/trust - Get trust config and stats
/// - PUT /api/tenants/{id}/trust - Update trust config
/// - GET /api/tenants/{id}/trust/stats - Get cache stats only
/// - GET /api/tenants/{id}/trust/events - Get recent trust events
/// - GET /api/tenants/{id}/trust/lookup/{ip} - Lookup specific IP trust profile
/// - POST /api/tenants/{id}/trust/reset/{ip} - Reset IP to Unknown (super-admin)
/// - POST /api/tenants/{id}/trust/set-level/{ip} - Set IP trust level (super-admin)
class TrustHandlers {
  final RedisService redisService;
  final AuthService authService;

  TrustHandlers({
    required this.redisService,
    required this.authService,
  });

  // Redis key helpers
  String _configKey(String tenantId) => 'fh:tenant:$tenantId:trust:config';
  String _eventsKey(String tenantId) => 'fh:tenant:$tenantId:trust:events';
  String _profileKey(String tenantId, String ipHash) =>
      'fh:tenant:$tenantId:trust:$ipHash';

  /// Add an entry to the tenant's audit log for trust changes
  Future<void> _auditLog(
    Request request,
    String tenantId,
    String action,
    Map<String, dynamic> details,
  ) async {
    final session = request.context['session'] as AuthSession?;
    String? actor;
    if (session != null) {
      if (session.isApiKeySession && session.apiKeyId != null) {
        actor = session.apiKeyId;
      } else {
        actor = session.isSuperAdmin ? 'super_admin' : session.tenantId;
      }
    }

    final entry = {
      'action': 'trust_$action',
      'timestamp': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      'actor': actor,
      ...details,
    };
    await redisService.lpush('fh:tenant:$tenantId:audit', jsonEncode(entry));
    await redisService.ltrim('fh:tenant:$tenantId:audit', 0, 99);
  }

  /// Publish trust config update to fh-client via pub/sub
  Future<void> _publishTrustUpdate(String tenantId) async {
    final message = {
      'action': 'trust_config_updated',
      'tenant_id': tenantId,
    };
    await redisService.publish('fh:routes:updates', jsonEncode(message));
  }

  /// Tell fh-client to drop its copy of a profile and reload it from Redis
  Future<void> _publishProfileChange(
      String tenantId, String action, String ipHash) async {
    await redisService.publish('fh:routes:updates', jsonEncode({
      'action': action,
      'tenant_id': tenantId,
      'ip_hash': ipHash,
    }));
  }

  /// GET /api/tenants/{id}/trust - Get trust config and stats
  Future<Response> getConfig(Request request, String tenantId) async {
    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    // Load config from Redis
    final configMap = await redisService.hgetall(_configKey(tenantId));

    // Build response with defaults
    final config = {
      'enabled': configMap['enabled'] != 'false',
      'level_0_adjustment': int.tryParse(configMap['level_0_adjustment'] ?? '') ?? 0,
      'level_1_adjustment': int.tryParse(configMap['level_1_adjustment'] ?? '') ?? 0,
      'level_2_adjustment': int.tryParse(configMap['level_2_adjustment'] ?? '') ?? 5,
      'level_3_adjustment': int.tryParse(configMap['level_3_adjustment'] ?? '') ?? -2,
      'promote_threshold': int.tryParse(configMap['promote_threshold'] ?? '') ?? 100,
      'recovery_cooldown_secs': int.tryParse(configMap['recovery_cooldown_secs'] ?? '') ?? 1800,
      'behavioral_enabled': configMap['behavioral_enabled'] != 'false',
      'cross_system_enabled': configMap['cross_system_enabled'] != 'false',
    };

    // Get trust level distribution stats by scanning trust profile keys
    final stats = await _getTrustStats(tenantId);

    return Response.ok(
      jsonEncode({
        'config': config,
        'stats': stats,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT /api/tenants/{id}/trust - Update trust config
  Future<Response> updateConfig(Request request, String tenantId) async {
    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    final body = await request.readAsString();
    final data = jsonDecode(body) as Map<String, dynamic>;

    // Build hash set for Redis
    final updates = <String, String>{};

    if (data.containsKey('enabled')) {
      updates['enabled'] = data['enabled'] == true ? 'true' : 'false';
    }
    if (data.containsKey('level_0_adjustment')) {
      updates['level_0_adjustment'] = data['level_0_adjustment'].toString();
    }
    if (data.containsKey('level_1_adjustment')) {
      updates['level_1_adjustment'] = data['level_1_adjustment'].toString();
    }
    if (data.containsKey('level_2_adjustment')) {
      updates['level_2_adjustment'] = data['level_2_adjustment'].toString();
    }
    if (data.containsKey('level_3_adjustment')) {
      updates['level_3_adjustment'] = data['level_3_adjustment'].toString();
    }
    if (data.containsKey('promote_threshold')) {
      updates['promote_threshold'] = data['promote_threshold'].toString();
    }
    if (data.containsKey('recovery_cooldown_secs')) {
      updates['recovery_cooldown_secs'] = data['recovery_cooldown_secs'].toString();
    }
    if (data.containsKey('behavioral_enabled')) {
      updates['behavioral_enabled'] = data['behavioral_enabled'] == true ? 'true' : 'false';
    }
    if (data.containsKey('cross_system_enabled')) {
      updates['cross_system_enabled'] = data['cross_system_enabled'] == true ? 'true' : 'false';
    }

    if (updates.isNotEmpty) {
      await redisService.hmset(_configKey(tenantId), updates);
      await _publishTrustUpdate(tenantId);
      await _auditLog(request, tenantId, 'config_updated', {'updates': updates});
    }

    return Response.ok(
      jsonEncode({'success': true}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/tenants/{id}/trust/stats - Get cache stats only
  Future<Response> getStats(Request request, String tenantId) async {
    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    final stats = await _getTrustStats(tenantId);

    return Response.ok(
      jsonEncode(stats),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/tenants/{id}/trust/events - Get recent trust events
  Future<Response> getEvents(Request request, String tenantId) async {
    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    // Get limit from query params (default 50, max 100)
    final limit = int.tryParse(request.url.queryParameters['limit'] ?? '50') ?? 50;
    final actualLimit = limit.clamp(1, 100);

    final eventsJson = await redisService.lrange(_eventsKey(tenantId), 0, actualLimit - 1);
    final events = eventsJson.map((e) => jsonDecode(e)).toList();

    return Response.ok(
      jsonEncode({'events': events}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/tenants/{id}/trust/lookup/{ip} - Lookup specific IP trust profile
  Future<Response> lookupIp(Request request, String tenantId, String ip) async {
    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    final ipHash = trustIpHash(ip);
    final profileData = await redisService.hgetall(_profileKey(tenantId, ipHash));

    if (profileData.isEmpty) {
      return Response.ok(
        jsonEncode({
          'found': false,
          'ip': _maskIp(ip),
        }),
        headers: {'content-type': 'application/json'},
      );
    }

    // Parse profile data
    final level = int.tryParse(profileData['level'] ?? '0') ?? 0;
    final cleanRequests = int.tryParse(profileData['clean'] ?? '0') ?? 0;
    final warnedRequests = int.tryParse(profileData['warned'] ?? '0') ?? 0;
    final blockedRequests = int.tryParse(profileData['blocked'] ?? '0') ?? 0;
    final lastViolation = int.tryParse(profileData['last_violation'] ?? '0') ?? 0;
    final lastRequest = int.tryParse(profileData['last_request'] ?? '0') ?? 0;
    final behavioral = int.tryParse(profileData['behavioral'] ?? '0') ?? 0;

    return Response.ok(
      jsonEncode({
        'found': true,
        'ip': _maskIp(ip),
        'trust_level': level,
        'trust_level_name': _levelName(level),
        'clean_requests': cleanRequests,
        'warned_requests': warnedRequests,
        'blocked_requests': blockedRequests,
        'last_violation': lastViolation,
        'last_request': lastRequest,
        'behavioral_adjustment': behavioral,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST /api/tenants/{id}/trust/reset/{ip} - Reset IP to Unknown (super-admin)
  Future<Response> resetIp(Request request, String tenantId, String ip) async {
    final superAdminCheck = checkSuperAdmin(request);
    if (superAdminCheck != null) return superAdminCheck;

    final ipHash = trustIpHash(ip);
    final key = _profileKey(tenantId, ipHash);

    // Reset all fields to initial state
    await redisService.hmset(key, {
      'level': '0',
      'clean': '0',
      'warned': '0',
      'blocked': '0',
      'last_violation': '0',
      'behavioral': '0',
    });

    await _publishProfileChange(tenantId, 'trust_profile_reset', ipHash);

    // Record trust event
    await _recordTrustEvent(tenantId, ip, -1, 0, 'admin_reset');

    await _auditLog(request, tenantId, 'ip_reset', {'ip': _maskIp(ip)});

    return Response.ok(
      jsonEncode({'success': true}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST /api/tenants/{id}/trust/set-level/{ip} - Set IP trust level (super-admin)
  Future<Response> setLevel(Request request, String tenantId, String ip) async {
    final superAdminCheck = checkSuperAdmin(request);
    if (superAdminCheck != null) return superAdminCheck;

    final body = await request.readAsString();
    final data = jsonDecode(body) as Map<String, dynamic>;

    final newLevel = data['level'] as int?;
    if (newLevel == null || newLevel < 0 || newLevel > 4) {
      return Response(400,
          body: jsonEncode({'error': 'Invalid level: must be 0-4'}),
          headers: {'content-type': 'application/json'});
    }

    final ipHash = trustIpHash(ip);
    final key = _profileKey(tenantId, ipHash);

    // Get previous level for event
    final prevData = await redisService.hgetall(key);
    final prevLevel = int.tryParse(prevData['level'] ?? '0') ?? 0;

    // Update level
    await redisService.hset(key, 'level', newLevel.toString());
    await _publishProfileChange(tenantId, 'trust_level_set', ipHash);

    // Record trust event
    await _recordTrustEvent(tenantId, ip, prevLevel, newLevel, 'admin_set');

    await _auditLog(request, tenantId, 'ip_level_set', {
      'ip': _maskIp(ip),
      'previous_level': prevLevel,
      'new_level': newLevel,
    });

    return Response.ok(
      jsonEncode({'success': true}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// Get trust stats by scanning profile keys
  Future<Map<String, dynamic>> _getTrustStats(String tenantId) async {
    // Scan for trust profile keys
    final pattern = 'fh:tenant:$tenantId:trust:*';

    // Use SCAN to get all matching keys (excluding config and events keys)
    var totalProfiles = 0;
    final levelCounts = <int, int>{0: 0, 1: 0, 2: 0, 3: 0, 4: 0};

    final keys = await redisService.scan(pattern, count: 100);

    for (final key in keys) {
      // Skip config and events keys
      if (key.endsWith(':config') || key.endsWith(':events')) continue;

      final level = await redisService.hget(key, 'level');
      if (level != null) {
        final levelInt = int.tryParse(level) ?? 0;
        levelCounts[levelInt] = (levelCounts[levelInt] ?? 0) + 1;
        totalProfiles++;
      }
    }

    return {
      'total_profiles': totalProfiles,
      'unknown_count': levelCounts[0] ?? 0,
      'establishing_count': levelCounts[1] ?? 0,
      'trusted_count': levelCounts[2] ?? 0,
      'suspect_count': levelCounts[3] ?? 0,
      'malicious_count': levelCounts[4] ?? 0,
    };
  }

  /// Record a trust level change event
  Future<void> _recordTrustEvent(
    String tenantId,
    String ip,
    int previousLevel,
    int newLevel,
    String trigger,
  ) async {
    final event = {
      'timestamp': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      'ip_masked': _maskIp(ip),
      'ip_hash': trustIpHash(ip),
      'previous_level': previousLevel,
      'previous_level_name': _levelName(previousLevel),
      'new_level': newLevel,
      'new_level_name': _levelName(newLevel),
      'trigger': trigger,
    };

    await redisService.lpush(_eventsKey(tenantId), jsonEncode(event));
    await redisService.ltrim(_eventsKey(tenantId), 0, 99); // Keep last 100 events
  }

  /// Mask IP for privacy (e.g., 192.168.1.100 -> 192.168.1.xxx)
  String _maskIp(String ip) {
    if (ip.contains(':')) {
      // IPv6 - mask last segment
      final parts = ip.split(':');
      if (parts.length > 1) {
        parts[parts.length - 1] = 'xxxx';
        return parts.join(':');
      }
    } else {
      // IPv4 - mask last octet
      final parts = ip.split('.');
      if (parts.length == 4) {
        parts[3] = 'xxx';
        return parts.join('.');
      }
    }
    return ip;
  }

  /// Get trust level name
  String _levelName(int level) {
    switch (level) {
      case 0:
        return 'Unknown';
      case 1:
        return 'Establishing';
      case 2:
        return 'Trusted';
      case 3:
        return 'Suspect';
      case 4:
        return 'Malicious';
      default:
        return 'Unknown';
    }
  }
}
