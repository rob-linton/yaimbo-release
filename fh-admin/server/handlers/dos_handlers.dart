import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../auth_service.dart';
import '../redis_service.dart';
import '../middleware/auth_middleware.dart';

/// Handlers for DoS (Denial of Service) Protection management.
///
/// Per-tenant endpoints:
/// - GET /api/tenants/{id}/dos - Get DoS protection config
/// - PUT /api/tenants/{id}/dos - Update mode, thresholds
/// - GET /api/tenants/{id}/dos/status - Real-time attack status
/// - GET /api/tenants/{id}/dos/blocks - Get active blocks
/// - POST /api/tenants/{id}/dos/blocks - Manual block IP
/// - DELETE /api/tenants/{id}/dos/blocks/{ip} - Unblock IP
/// - POST /api/tenants/{id}/dos/reset-counters - Reset rate limit counters
/// - GET /api/tenants/{id}/metrics/dos-summary - Get DoS metrics summary
class DosHandlers {
  final RedisService redisService;
  final AuthService authService;

  DosHandlers({
    required this.redisService,
    required this.authService,
  });

  // Redis key helpers
  String _configKey(String tenantId) => 'fh:tenant:$tenantId:dos:config';
  String _blockedKey(String tenantId) => 'fh:tenant:$tenantId:dos:blocked';
  String _blockedMetaKey(String tenantId, String ip) =>
      'fh:tenant:$tenantId:dos:blocked:meta:$ip';
  String _attacksHistoryKey(String tenantId) =>
      'fh:tenant:$tenantId:dos:attacks:history';
  String _metricsBlockedCountKey(String tenantId) =>
      'fh:tenant:$tenantId:metrics:dos:blocked_count';
  String _metricsThrottledCountKey(String tenantId) =>
      'fh:tenant:$tenantId:metrics:dos:throttled_count';
  String _metricsTopOffendersKey(String tenantId) =>
      'fh:tenant:$tenantId:metrics:dos:top_offenders';
  String _metricsRecentBlocksKey(String tenantId) =>
      'fh:tenant:$tenantId:metrics:dos:recent_blocks';

  /// Add an entry to the tenant's audit log for DoS changes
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
      'action': 'dos_$action',
      'timestamp': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      'actor': actor,
      ...details,
    };
    await redisService.lpush('fh:tenant:$tenantId:audit', jsonEncode(entry));
    await redisService.ltrim('fh:tenant:$tenantId:audit', 0, 99);
  }

  /// Publish DoS config update to fh-client via pub/sub
  Future<void> _publishDosUpdate(String action, String tenantId,
      {String? ip, String? reason, int? durationSecs}) async {
    final message = {
      'action': action,
      'tenant_id': tenantId,
      if (ip != null) 'ip': ip,
      if (reason != null) 'reason': reason,
      if (durationSecs != null) 'duration_secs': durationSecs,
    };
    await redisService.publish('fh:routes:updates', jsonEncode(message));
  }

  /// GET /api/tenants/{id}/dos - Get DoS protection config
  Future<Response> getConfig(Request request, String tenantId) async {
    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    // Load config from Redis
    final configMap = await redisService.hgetall(_configKey(tenantId));

    // Build response with defaults
    final config = {
      'enabled': configMap['enabled'] == 'true',
      'mode': configMap['mode'] ?? 'block',
      'ip_burst_limit': int.tryParse(configMap['ip_burst_limit'] ?? '') ?? 100,
      'ip_sustained_limit':
          int.tryParse(configMap['ip_sustained_limit'] ?? '') ?? 1000,
      'tenant_limit': int.tryParse(configMap['tenant_limit'] ?? '') ?? 10000,
      'adaptive_enabled': configMap['adaptive_enabled'] != 'false',
      'slowloris_enabled': configMap['slowloris_enabled'] != 'false',
      'slowloris_threshold':
          int.tryParse(configMap['slowloris_threshold'] ?? '') ?? 5,
      'ddos_detection_enabled': configMap['ddos_detection_enabled'] != 'false',
      'auto_block_threshold':
          int.tryParse(configMap['auto_block_threshold'] ?? '') ?? 5,
      'auto_block_duration_secs':
          int.tryParse(configMap['auto_block_duration_secs'] ?? '') ?? 3600,
    };

    return Response.ok(
      jsonEncode(config),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT /api/tenants/{id}/dos - Update DoS protection config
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
    if (data.containsKey('mode')) {
      final mode = data['mode'] as String;
      if (!['off', 'warn', 'throttle', 'block'].contains(mode)) {
        return Response(400,
            body: jsonEncode({'error': 'Invalid mode: $mode'}),
            headers: {'content-type': 'application/json'});
      }
      updates['mode'] = mode;
    }
    if (data.containsKey('ip_burst_limit')) {
      updates['ip_burst_limit'] = data['ip_burst_limit'].toString();
    }
    if (data.containsKey('ip_sustained_limit')) {
      updates['ip_sustained_limit'] = data['ip_sustained_limit'].toString();
    }
    if (data.containsKey('tenant_limit')) {
      updates['tenant_limit'] = data['tenant_limit'].toString();
    }
    if (data.containsKey('adaptive_enabled')) {
      updates['adaptive_enabled'] =
          data['adaptive_enabled'] == true ? 'true' : 'false';
    }
    if (data.containsKey('slowloris_enabled')) {
      updates['slowloris_enabled'] =
          data['slowloris_enabled'] == true ? 'true' : 'false';
    }
    if (data.containsKey('slowloris_threshold')) {
      updates['slowloris_threshold'] = data['slowloris_threshold'].toString();
    }
    if (data.containsKey('ddos_detection_enabled')) {
      updates['ddos_detection_enabled'] =
          data['ddos_detection_enabled'] == true ? 'true' : 'false';
    }
    if (data.containsKey('auto_block_threshold')) {
      updates['auto_block_threshold'] = data['auto_block_threshold'].toString();
    }
    if (data.containsKey('auto_block_duration_secs')) {
      updates['auto_block_duration_secs'] =
          data['auto_block_duration_secs'].toString();
    }

    if (updates.isEmpty) {
      return Response(400,
          body: jsonEncode({'error': 'No valid fields to update'}),
          headers: {'content-type': 'application/json'});
    }

    // Save to Redis
    await redisService.hmset(_configKey(tenantId), updates);

    // Audit log
    await _auditLog(request, tenantId, 'config_updated', {'updates': updates});

    // Notify fh-client
    await _publishDosUpdate('dos_config_updated', tenantId);

    return Response.ok(
      jsonEncode({'success': true, 'updated': updates.keys.toList()}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/tenants/{id}/dos/status - Get real-time attack status
  Future<Response> getStatus(Request request, String tenantId) async {
    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    // Get blocked count
    final blockedIps = await redisService.smembers(_blockedKey(tenantId));

    // Get metrics
    final blockedCount =
        int.tryParse(await redisService.get(_metricsBlockedCountKey(tenantId)) ?? '0') ?? 0;
    final throttledCount =
        int.tryParse(await redisService.get(_metricsThrottledCountKey(tenantId)) ?? '0') ?? 0;

    // Get top offenders (last 10)
    final topOffendersRaw = await redisService.zrevrangeWithScores(
        _metricsTopOffendersKey(tenantId), 0, 9);
    final topOffenders = <Map<String, dynamic>>[];
    for (final (ip, score) in topOffendersRaw) {
      topOffenders.add({'ip': ip, 'count': score.toInt()});
    }

    // Calculate threat level based on metrics
    String threatLevel;
    if (blockedIps.length > 50 || blockedCount > 10000) {
      threatLevel = 'critical';
    } else if (blockedIps.length > 20 || blockedCount > 5000) {
      threatLevel = 'high';
    } else if (blockedIps.length > 5 || blockedCount > 1000) {
      threatLevel = 'medium';
    } else if (throttledCount > 100) {
      threatLevel = 'low';
    } else {
      threatLevel = 'normal';
    }

    return Response.ok(
      jsonEncode({
        'threat_level': threatLevel,
        'blocked_ips_count': blockedIps.length,
        'total_blocked': blockedCount,
        'total_throttled': throttledCount,
        'top_offenders': topOffenders,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/tenants/{id}/dos/blocks - Get active blocks
  Future<Response> getBlocks(Request request, String tenantId) async {
    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    final blockedIps = await redisService.smembers(_blockedKey(tenantId));

    final blocks = <Map<String, dynamic>>[];
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    for (final ip in blockedIps) {
      final meta =
          await redisService.hgetall(_blockedMetaKey(tenantId, ip));
      if (meta.isNotEmpty) {
        final expiresAt = int.tryParse(meta['expires_at'] ?? '') ?? 0;
        if (expiresAt > now) {
          blocks.add({
            'ip': ip,
            'reason': meta['reason'] ?? 'Unknown',
            'blocked_at': int.tryParse(meta['blocked_at'] ?? '') ?? 0,
            'expires_at': expiresAt,
            'penalty_level': int.tryParse(meta['penalty_level'] ?? '') ?? 0,
            'remaining_secs': expiresAt - now,
          });
        }
      }
    }

    // Sort by expires_at descending
    blocks.sort(
        (a, b) => (b['expires_at'] as int).compareTo(a['expires_at'] as int));

    return Response.ok(
      jsonEncode({'blocks': blocks, 'count': blocks.length}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST /api/tenants/{id}/dos/blocks - Manual block IP
  Future<Response> blockIp(Request request, String tenantId) async {
    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    final body = await request.readAsString();
    final data = jsonDecode(body) as Map<String, dynamic>;

    final ip = data['ip'] as String?;
    if (ip == null || ip.isEmpty) {
      return Response(400,
          body: jsonEncode({'error': 'IP address is required'}),
          headers: {'content-type': 'application/json'});
    }

    final reason = data['reason'] as String? ?? 'Manual block';
    final durationSecs = data['duration_secs'] as int? ?? 3600;

    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final expiresAt = now + durationSecs;

    // Add to blocked set
    await redisService.sadd(_blockedKey(tenantId), ip);

    // Store metadata
    await redisService.hmset(_blockedMetaKey(tenantId, ip), {
      'reason': reason,
      'blocked_at': now.toString(),
      'expires_at': expiresAt.toString(),
      'penalty_level': '0',
    });

    // Set expiry on metadata key
    await redisService.expire(
        _blockedMetaKey(tenantId, ip), durationSecs + 60);

    // Audit log
    await _auditLog(request, tenantId, 'ip_blocked', {
      'ip': ip,
      'reason': reason,
      'duration_secs': durationSecs,
    });

    // Notify fh-client
    await _publishDosUpdate('dos_ip_blocked', tenantId,
        ip: ip, reason: reason, durationSecs: durationSecs);

    return Response.ok(
      jsonEncode({
        'success': true,
        'ip': ip,
        'expires_at': expiresAt,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// DELETE /api/tenants/{id}/dos/blocks/{ip} - Unblock IP
  Future<Response> unblockIp(
      Request request, String tenantId, String ip) async {
    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    // Decode URL-encoded IP (e.g., :: becomes %3A%3A)
    final decodedIp = Uri.decodeComponent(ip);

    // Remove from blocked set
    await redisService.srem(_blockedKey(tenantId), decodedIp);

    // Remove metadata
    await redisService.del(_blockedMetaKey(tenantId, decodedIp));

    // Audit log
    await _auditLog(request, tenantId, 'ip_unblocked', {'ip': decodedIp});

    // Notify fh-client
    await _publishDosUpdate('dos_ip_unblocked', tenantId, ip: decodedIp);

    return Response.ok(
      jsonEncode({'success': true, 'ip': decodedIp}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST /api/tenants/{id}/dos/reset-counters - Reset rate limit counters
  Future<Response> resetCounters(Request request, String tenantId) async {
    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    // Note: The actual rate limit counters are in fh-client's memory.
    // This resets the metrics counters in Redis.
    await redisService.del(_metricsBlockedCountKey(tenantId));
    await redisService.del(_metricsThrottledCountKey(tenantId));
    await redisService.del(_metricsTopOffendersKey(tenantId));
    await redisService.del(_metricsRecentBlocksKey(tenantId));

    // Clear blocked IPs set
    final blockedIps = await redisService.smembers(_blockedKey(tenantId));
    for (final ip in blockedIps) {
      await redisService.del(_blockedMetaKey(tenantId, ip));
    }
    await redisService.del(_blockedKey(tenantId));

    // Audit log
    await _auditLog(request, tenantId, 'counters_reset', {});

    // Notify fh-client to invalidate its DoS cache
    await _publishDosUpdate('dos_config_updated', tenantId);

    return Response.ok(
      jsonEncode({'success': true, 'message': 'DoS counters reset'}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/tenants/{id}/dos/attacks - Get attack history
  Future<Response> getAttackHistory(Request request, String tenantId) async {
    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    final history =
        await redisService.lrange(_attacksHistoryKey(tenantId), 0, 99);

    final attacks = history
        .map((entry) {
          try {
            return jsonDecode(entry) as Map<String, dynamic>;
          } catch (_) {
            return null;
          }
        })
        .where((e) => e != null)
        .cast<Map<String, dynamic>>()
        .toList();

    return Response.ok(
      jsonEncode({'attacks': attacks, 'count': attacks.length}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/tenants/{id}/metrics/dos-summary - Get DoS metrics summary
  Future<Response> getMetricsSummary(Request request, String tenantId) async {
    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    // Get all metrics
    final blockedCount =
        int.tryParse(await redisService.get(_metricsBlockedCountKey(tenantId)) ?? '0') ?? 0;
    final throttledCount =
        int.tryParse(await redisService.get(_metricsThrottledCountKey(tenantId)) ?? '0') ?? 0;

    // Get blocked IPs count
    final blockedIps = await redisService.smembers(_blockedKey(tenantId));

    // Get top offenders
    final topOffendersRaw = await redisService.zrevrangeWithScores(
        _metricsTopOffendersKey(tenantId), 0, 9);
    final topOffenders = <Map<String, dynamic>>[];
    for (final (ip, score) in topOffendersRaw) {
      topOffenders.add({'ip': ip, 'count': score.toInt()});
    }

    // Get recent blocks
    final recentBlocks =
        await redisService.lrange(_metricsRecentBlocksKey(tenantId), 0, 9);
    final recentBlocksList = recentBlocks
        .map((entry) {
          try {
            return jsonDecode(entry) as Map<String, dynamic>;
          } catch (_) {
            return null;
          }
        })
        .where((e) => e != null)
        .cast<Map<String, dynamic>>()
        .toList();

    // Get config for mode display
    final configMap = await redisService.hgetall(_configKey(tenantId));

    return Response.ok(
      jsonEncode({
        'mode': configMap['mode'] ?? 'block',
        'enabled': configMap['enabled'] == 'true',
        'total_blocked': blockedCount,
        'total_throttled': throttledCount,
        'active_blocks': blockedIps.length,
        'top_offenders': topOffenders,
        'recent_blocks': recentBlocksList,
      }),
      headers: {'content-type': 'application/json'},
    );
  }
}
