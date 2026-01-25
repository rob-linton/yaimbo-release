import 'dart:convert';

import '../redis_service.dart';

/// Application presets available for the AI to recommend
const availablePresets = [
  'wordpress',
  'nodejs',
  'django',
  'rails',
  'laravel',
  'php',
  'java',
];

/// Builds context JSON from Redis for AI analysis.
///
/// The context includes:
/// - Tenant configuration
/// - Metrics summary
/// - WAF (CRS) configuration
/// - Recent blocks
/// - Trust system status
/// - DoS protection status
/// - Connection profiles
class AiContextBuilder {
  final RedisService redis;

  AiContextBuilder(this.redis);

  /// Build complete context for AI analysis
  Future<Map<String, dynamic>> build(String tenantId) async {
    // Gather all data in parallel for efficiency
    final results = await Future.wait([
      _getMetricsSummary(tenantId),       // 0
      _getCrsConfig(tenantId),            // 1
      _getRecentBlocks(tenantId),         // 2
      _getTrustStatus(tenantId),          // 3
      _getDosStatus(tenantId),            // 4
      _getBlockAnalysis(tenantId),        // 5
      // New data sources for complete tool coverage:
      _getBotProtectionConfig(tenantId),  // 6
      _getGlobalWhitelist(tenantId),      // 7
      _getBlocklist(tenantId),            // 8
      _getCrsAutoBlockConfig(tenantId),   // 9
      _getEnabledPhases(tenantId),        // 10
      _getTrustConfig(tenantId),          // 11
      _getRoutesAndDomains(tenantId),     // 12
      // NEW: Traffic & attack analysis data sources
      _getConnectionProfiles(tenantId),   // 13
      _getConnectionGauges(tenantId),     // 14
      _getActiveDosBlocks(tenantId),      // 15
      _getTrustEvents(tenantId),          // 16
      _getBotProtectionBlocks(tenantId),  // 17
      _getRecentErrors(tenantId),         // 18
      _getCrsPerformanceMetrics(tenantId), // 19
      _getPeakMetrics(tenantId),          // 20
      _getRouteHealthSummary(tenantId),   // 21
      _getAuditTrail(tenantId),           // 22
    ]);

    final metricsSummary = results[0] as Map<String, dynamic>;
    final wafConfig = results[1] as Map<String, dynamic>;
    final recentBlocks = results[2] as List<Map<String, dynamic>>;
    final trustSystem = results[3] as Map<String, dynamic>;
    final dosStatus = results[4] as Map<String, dynamic>;
    final blockAnalysis = results[5] as Map<String, dynamic>;
    final botProtection = results[6] as Map<String, dynamic>;
    final globalWhitelist = results[7] as Map<String, dynamic>;
    final blocklist = results[8] as Map<String, dynamic>;
    final crsAutoBlock = results[9] as Map<String, dynamic>;
    final enabledPhases = results[10] as List<String>;
    final trustConfig = results[11] as Map<String, dynamic>;
    final routesAndDomains = results[12] as Map<String, dynamic>;
    // NEW: Extract traffic & attack analysis results
    final connectionProfiles = results[13] as Map<String, dynamic>;
    final connectionGauges = results[14] as Map<String, dynamic>;
    final activeDosBlocks = results[15] as Map<String, dynamic>;
    final trustEvents = results[16] as Map<String, dynamic>;
    final botProtectionBlocks = results[17] as Map<String, dynamic>;
    final recentErrors = results[18] as List<Map<String, dynamic>>;
    final crsPerformanceMetrics = results[19] as Map<String, dynamic>;
    final peakMetrics = results[20] as Map<String, dynamic>;
    final routeHealthSummary = results[21] as Map<String, dynamic>;
    final auditTrail = results[22] as List<Map<String, dynamic>>;

    // Detect application type from blocked paths
    final appHints = _detectApplicationType(recentBlocks);

    return {
      'tenant_id': tenantId,
      'timestamp': DateTime.now().toIso8601String(),
      'metrics_summary': metricsSummary,
      'waf_config': wafConfig,
      'waf_phases': enabledPhases,
      'waf_auto_block': crsAutoBlock,
      'recent_blocks': recentBlocks.take(20).toList(),  // Reduced from 100 for token optimization
      'block_analysis': blockAnalysis,
      'trust_system': trustSystem,
      'trust_config': trustConfig,
      'dos_status': dosStatus,
      'bot_protection': botProtection,
      'global_whitelist': globalWhitelist,
      'blocklist': blocklist,
      'available_presets': availablePresets,
      'detected_application_hints': appHints,
      'routes_and_domains': routesAndDomains,

      // NEW: Traffic analysis context
      'traffic_analysis': {
        'connections': connectionProfiles,
        'real_time': connectionGauges,
        'peak': peakMetrics,
        'recent_errors': recentErrors,
      },

      // NEW: Attack intelligence context
      'attack_intelligence': {
        'dos_blocks': activeDosBlocks,
        'trust_events': trustEvents,
        'bot_blocks': botProtectionBlocks,
        'waf_performance': crsPerformanceMetrics,
      },

      // NEW: Infrastructure health context
      'infrastructure_health': {
        'routes': routeHealthSummary,
      },

      // NEW: Audit trail
      'audit_trail': auditTrail,
    };
  }

  /// Build focused context based on screen type for the AI drawer.
  /// This reduces token usage by only including context relevant to the current screen.
  Future<Map<String, dynamic>> buildFocused(
    String tenantId, {
    Map<String, dynamic>? screenContext,
  }) async {
    // If no screen context, return minimal context
    if (screenContext == null) {
      return await _buildMinimalContext(tenantId);
    }

    final screenType = screenContext['screen_type'] as String?;
    final focusData = screenContext['focus_data'] as Map<String, dynamic>? ?? {};

    switch (screenType) {
      case 'dos_protection':
        return await _buildDosContext(tenantId, focusData);
      case 'owasp_rules':
        return await _buildWafContext(tenantId, focusData);
      case 'routes':
      case 'route_detail':
      case 'route_editor':
        return await _buildRoutesContext(tenantId, focusData);
      case 'domains':
      case 'domain_detail':
        return await _buildDomainsContext(tenantId, focusData);
      case 'bot_protection':
        return await _buildBotContext(tenantId, focusData);
      case 'trust':
        return await _buildTrustContext(tenantId, focusData);
      case 'connections':
      case 'block_rules':
        return await _buildConnectionsContext(tenantId, focusData);
      case 'metrics':
      case 'metrics_wall':
        return await _buildMetricsContext(tenantId, focusData);
      case 'dashboard':
        return await _buildDashboardContext(tenantId, focusData);
      default:
        // For unknown screen types, return minimal context
        return await _buildMinimalContext(tenantId);
    }
  }

  /// Build minimal context for general queries
  Future<Map<String, dynamic>> _buildMinimalContext(String tenantId) async {
    final metrics = await _getMetricsSummary(tenantId);
    final wafConfig = await _getCrsConfig(tenantId);

    return {
      'tenant_id': tenantId,
      'timestamp': DateTime.now().toIso8601String(),
      'context_type': 'minimal',
      'metrics_summary': metrics,
      'waf_config': wafConfig,
    };
  }

  /// Build DoS protection focused context
  Future<Map<String, dynamic>> _buildDosContext(
    String tenantId,
    Map<String, dynamic> focusData,
  ) async {
    final results = await Future.wait([
      _getDosStatus(tenantId),
      _getActiveDosBlocks(tenantId),
      _getMetricsSummary(tenantId),
      _getConnectionProfiles(tenantId),
    ]);

    return {
      'tenant_id': tenantId,
      'timestamp': DateTime.now().toIso8601String(),
      'context_type': 'dos_protection',
      'focus_data': focusData,
      'dos_status': results[0],
      'active_blocks': results[1],
      'metrics_summary': results[2],
      'connection_profiles': results[3],
    };
  }

  /// Build WAF/OWASP focused context
  Future<Map<String, dynamic>> _buildWafContext(
    String tenantId,
    Map<String, dynamic> focusData,
  ) async {
    final results = await Future.wait([
      _getCrsConfig(tenantId),
      _getRecentBlocks(tenantId),
      _getBlockAnalysis(tenantId),
      _getCrsAutoBlockConfig(tenantId),
      _getEnabledPhases(tenantId),
      _getCrsPerformanceMetrics(tenantId),
    ]);

    final recentBlocks = results[1] as List<Map<String, dynamic>>;
    final appHints = _detectApplicationType(recentBlocks);

    return {
      'tenant_id': tenantId,
      'timestamp': DateTime.now().toIso8601String(),
      'context_type': 'waf',
      'focus_data': focusData,
      'waf_config': results[0],
      'recent_blocks': recentBlocks.take(30).toList(),
      'block_analysis': results[2],
      'waf_auto_block': results[3],
      'waf_phases': results[4],
      'waf_performance': results[5],
      'detected_application_hints': appHints,
      'available_presets': availablePresets,
    };
  }

  /// Build routes focused context
  Future<Map<String, dynamic>> _buildRoutesContext(
    String tenantId,
    Map<String, dynamic> focusData,
  ) async {
    final results = await Future.wait([
      _getRoutesAndDomains(tenantId),
      _getRouteHealthSummary(tenantId),
      _getMetricsSummary(tenantId),
    ]);

    return {
      'tenant_id': tenantId,
      'timestamp': DateTime.now().toIso8601String(),
      'context_type': 'routes',
      'focus_data': focusData,
      'routes_and_domains': results[0],
      'route_health': results[1],
      'metrics_summary': results[2],
    };
  }

  /// Build domains focused context
  Future<Map<String, dynamic>> _buildDomainsContext(
    String tenantId,
    Map<String, dynamic> focusData,
  ) async {
    final routesAndDomains = await _getRoutesAndDomains(tenantId);

    return {
      'tenant_id': tenantId,
      'timestamp': DateTime.now().toIso8601String(),
      'context_type': 'domains',
      'focus_data': focusData,
      'routes_and_domains': routesAndDomains,
    };
  }

  /// Build bot protection focused context
  Future<Map<String, dynamic>> _buildBotContext(
    String tenantId,
    Map<String, dynamic> focusData,
  ) async {
    final results = await Future.wait([
      _getBotProtectionConfig(tenantId),
      _getBotProtectionBlocks(tenantId),
      _getMetricsSummary(tenantId),
    ]);

    return {
      'tenant_id': tenantId,
      'timestamp': DateTime.now().toIso8601String(),
      'context_type': 'bot_protection',
      'focus_data': focusData,
      'bot_protection': results[0],
      'bot_blocks': results[1],
      'metrics_summary': results[2],
    };
  }

  /// Build trust system focused context
  Future<Map<String, dynamic>> _buildTrustContext(
    String tenantId,
    Map<String, dynamic> focusData,
  ) async {
    final results = await Future.wait([
      _getTrustStatus(tenantId),
      _getTrustConfig(tenantId),
      _getTrustEvents(tenantId),
    ]);

    return {
      'tenant_id': tenantId,
      'timestamp': DateTime.now().toIso8601String(),
      'context_type': 'trust',
      'focus_data': focusData,
      'trust_system': results[0],
      'trust_config': results[1],
      'trust_events': results[2],
    };
  }

  /// Build connections focused context
  Future<Map<String, dynamic>> _buildConnectionsContext(
    String tenantId,
    Map<String, dynamic> focusData,
  ) async {
    final results = await Future.wait([
      _getConnectionProfiles(tenantId),
      _getConnectionGauges(tenantId),
      _getBlocklist(tenantId),
      _getGlobalWhitelist(tenantId),
    ]);

    return {
      'tenant_id': tenantId,
      'timestamp': DateTime.now().toIso8601String(),
      'context_type': 'connections',
      'focus_data': focusData,
      'connections': results[0],
      'real_time': results[1],
      'blocklist': results[2],
      'global_whitelist': results[3],
    };
  }

  /// Build metrics focused context
  Future<Map<String, dynamic>> _buildMetricsContext(
    String tenantId,
    Map<String, dynamic> focusData,
  ) async {
    final results = await Future.wait([
      _getMetricsSummary(tenantId),
      _getPeakMetrics(tenantId),
      _getRecentErrors(tenantId),
      _getConnectionGauges(tenantId),
    ]);

    return {
      'tenant_id': tenantId,
      'timestamp': DateTime.now().toIso8601String(),
      'context_type': 'metrics',
      'focus_data': focusData,
      'metrics_summary': results[0],
      'peak_metrics': results[1],
      'recent_errors': results[2],
      'real_time': results[3],
    };
  }

  /// Build dashboard focused context
  Future<Map<String, dynamic>> _buildDashboardContext(
    String tenantId,
    Map<String, dynamic> focusData,
  ) async {
    final results = await Future.wait([
      _getMetricsSummary(tenantId),
      _getCrsConfig(tenantId),
      _getDosStatus(tenantId),
      _getRouteHealthSummary(tenantId),
    ]);

    return {
      'tenant_id': tenantId,
      'timestamp': DateTime.now().toIso8601String(),
      'context_type': 'dashboard',
      'focus_data': focusData,
      'metrics_summary': results[0],
      'waf_config': results[1],
      'dos_status': results[2],
      'route_health': results[3],
    };
  }

  /// Get metrics summary for the tenant
  Future<Map<String, dynamic>> _getMetricsSummary(String tenantId) async {
    // Get total requests
    final totalRequestsStr =
        await redis.get('fh:tenant:$tenantId:metrics:requests') ?? '0';
    final totalRequests = int.tryParse(totalRequestsStr) ?? 0;

    // Get status codes
    final statusCodes = <String, int>{};
    for (final bucket in ['1xx', '2xx', '3xx', '4xx', '5xx']) {
      final count =
          await redis.get('fh:tenant:$tenantId:metrics:status:$bucket') ?? '0';
      statusCodes[bucket] = int.tryParse(count) ?? 0;
    }
    final totalErrors = statusCodes['5xx'] ?? 0;
    final errorRate = totalRequests > 0
        ? (totalErrors / totalRequests * 100)
        : 0.0;

    // Get latency
    final latencySum =
        await redis.get('fh:tenant:$tenantId:metrics:latency:sum') ?? '0';
    final latencyCount =
        await redis.get('fh:tenant:$tenantId:metrics:latency:count') ?? '0';
    final totalLatencyUs = int.tryParse(latencySum) ?? 0;
    final latencyCountInt = int.tryParse(latencyCount) ?? 0;
    final avgLatencyMs = latencyCountInt > 0
        ? totalLatencyUs / latencyCountInt / 1000.0
        : 0.0;

    // Get bytes
    final bytesIn =
        await redis.get('fh:tenant:$tenantId:metrics:bytes:in') ?? '0';
    final bytesOut =
        await redis.get('fh:tenant:$tenantId:metrics:bytes:out') ?? '0';

    return {
      'total_requests_24h': totalRequests,
      'error_rate': double.parse(errorRate.toStringAsFixed(2)),
      'avg_latency_ms': double.parse(avgLatencyMs.toStringAsFixed(2)),
      'status_distribution': statusCodes,
      'bytes_in': int.tryParse(bytesIn) ?? 0,
      'bytes_out': int.tryParse(bytesOut) ?? 0,
    };
  }

  /// Get CRS/WAF configuration
  Future<Map<String, dynamic>> _getCrsConfig(String tenantId) async {
    final enabled =
        await redis.get('fh:tenant:$tenantId:crs:enabled') ?? 'false';
    final mode =
        await redis.get('fh:tenant:$tenantId:crs:mode') ?? 'warn';
    final paranoiaLevel =
        await redis.get('fh:tenant:$tenantId:crs:paranoia_level') ?? '1';
    final anomalyThreshold =
        await redis.get('fh:tenant:$tenantId:crs:anomaly_threshold') ?? '5';
    final performanceTier =
        await redis.get('fh:tenant:$tenantId:crs:performance_tier') ?? 'balanced';
    final appliedPreset =
        await redis.get('fh:tenant:$tenantId:crs:preset');

    // Get enabled categories
    final enabledCategories =
        await redis.smembers('fh:tenant:$tenantId:crs:categories');

    // Get exclusions and inclusions
    final exclusions =
        await redis.smembers('fh:tenant:$tenantId:crs:exclusions');
    final inclusions =
        await redis.smembers('fh:tenant:$tenantId:crs:inclusions');

    // Get whitelist paths
    final whitelist =
        await redis.smembers('fh:tenant:$tenantId:crs:whitelist');

    return {
      'enabled': enabled == 'true',
      'mode': mode,
      'paranoia_level': int.tryParse(paranoiaLevel) ?? 1,
      'anomaly_threshold': int.tryParse(anomalyThreshold) ?? 5,
      'performance_tier': performanceTier,
      'applied_preset': appliedPreset,
      'enabled_categories': enabledCategories.toList(),
      'exclusions': exclusions.toList(),
      'inclusions': inclusions.toList(),
      'whitelist_paths': whitelist.toList(),
    };
  }

  /// Get recent blocks from CRS
  Future<List<Map<String, dynamic>>> _getRecentBlocks(String tenantId) async {
    final blocks =
        await redis.lrange('fh:tenant:$tenantId:crs:recent_blocks', 0, 99);

    return blocks.map((b) {
      try {
        return jsonDecode(b) as Map<String, dynamic>;
      } catch (_) {
        return <String, dynamic>{'raw': b};
      }
    }).toList();
  }

  /// Get trust system status
  Future<Map<String, dynamic>> _getTrustStatus(String tenantId) async {
    final configMap = await redis.hgetall('fh:tenant:$tenantId:trust:config');
    final enabled = configMap['enabled'] == 'true';

    // Get trust level distribution by scanning profiles
    final stats = await _getTrustStats(tenantId);

    return {
      'enabled': enabled,
      'stats': stats,
    };
  }

  /// Get detailed trust system configuration
  Future<Map<String, dynamic>> _getTrustConfig(String tenantId) async {
    final config = await redis.hgetall('fh:tenant:$tenantId:trust:config');
    return {
      'enabled': config['enabled'] == 'true',
      'level_0_adjustment': int.tryParse(config['level_0_adjustment'] ?? '') ?? 3,
      'level_1_adjustment': int.tryParse(config['level_1_adjustment'] ?? '') ?? 0,
      'level_2_adjustment': int.tryParse(config['level_2_adjustment'] ?? '') ?? 5,
      'level_3_adjustment': int.tryParse(config['level_3_adjustment'] ?? '') ?? -2,
      'promote_threshold': int.tryParse(config['promote_threshold'] ?? '') ?? 100,
      'recovery_cooldown_secs': int.tryParse(config['recovery_cooldown_secs'] ?? '') ?? 1800,
      'behavioral_enabled': config['behavioral_enabled'] == 'true',
      'cross_system_enabled': config['cross_system_enabled'] == 'true',
    };
  }

  /// Get trust level distribution stats
  Future<Map<String, dynamic>> _getTrustStats(String tenantId) async {
    // Scan for trust profile keys
    final profileKeys =
        await redis.scan('fh:tenant:$tenantId:trust:*', count: 1000);

    // Filter out config and events keys
    final actualProfiles = profileKeys.where((k) =>
        !k.endsWith(':config') && !k.endsWith(':events')).toList();

    final byLevel = <String, int>{
      'unknown': 0,
      'establishing': 0,
      'trusted': 0,
      'suspect': 0,
      'malicious': 0,
    };

    for (final key in actualProfiles) {
      final profile = await redis.hgetall(key);
      final level = int.tryParse(profile['level'] ?? '0') ?? 0;
      switch (level) {
        case 0:
          byLevel['unknown'] = (byLevel['unknown'] ?? 0) + 1;
          break;
        case 1:
          byLevel['establishing'] = (byLevel['establishing'] ?? 0) + 1;
          break;
        case 2:
          byLevel['trusted'] = (byLevel['trusted'] ?? 0) + 1;
          break;
        case 3:
          byLevel['suspect'] = (byLevel['suspect'] ?? 0) + 1;
          break;
        case 4:
          byLevel['malicious'] = (byLevel['malicious'] ?? 0) + 1;
          break;
      }
    }

    return {
      'total_profiles': actualProfiles.length,
      'by_level': byLevel,
    };
  }

  /// Get DoS protection status with full configuration
  Future<Map<String, dynamic>> _getDosStatus(String tenantId) async {
    final configMap = await redis.hgetall('fh:tenant:$tenantId:dos:config');

    final mode = configMap['mode'] ?? 'block';
    final ipBurstLimit =
        int.tryParse(configMap['ip_burst_limit'] ?? '') ?? 100;
    final ipSustainedLimit =
        int.tryParse(configMap['ip_sustained_limit'] ?? '') ?? 1000;
    final tenantLimit =
        int.tryParse(configMap['tenant_limit'] ?? '') ?? 10000;

    // Get blocked IPs count
    final blockedIps = await redis.scard('fh:tenant:$tenantId:dos:blocked');

    // Determine threat level based on recent blocks
    final blockedCount =
        await redis.get('fh:tenant:$tenantId:metrics:dos:blocked_count') ?? '0';
    final blockedCountInt = int.tryParse(blockedCount) ?? 0;

    String threatLevel;
    if (blockedCountInt > 1000) {
      threatLevel = 'high';
    } else if (blockedCountInt > 100) {
      threatLevel = 'medium';
    } else {
      threatLevel = 'low';
    }

    return {
      'threat_level': threatLevel,
      'blocked_ips': blockedIps,
      'config': {
        'enabled': configMap['enabled'] != 'false',
        'mode': mode,
        'ip_burst_limit': ipBurstLimit,
        'ip_sustained_limit': ipSustainedLimit,
        'tenant_limit': tenantLimit,
        'adaptive_enabled': configMap['adaptive_enabled'] == 'true',
        'slowloris_enabled': configMap['slowloris_enabled'] == 'true',
        'ddos_detection_enabled': configMap['ddos_detection_enabled'] == 'true',
        'auto_block_threshold': int.tryParse(configMap['auto_block_threshold'] ?? '') ?? 5,
        'auto_block_duration_secs': int.tryParse(configMap['auto_block_duration_secs'] ?? '') ?? 3600,
      },
    };
  }

  /// Get bot protection configuration
  Future<Map<String, dynamic>> _getBotProtectionConfig(String tenantId) async {
    final enabledCategories =
        await redis.smembers('fh:tenant:$tenantId:bot_protection:categories');
    final whitelist =
        await redis.smembers('fh:tenant:$tenantId:bot_protection:whitelist');
    final autoBlockConfig =
        await redis.hgetall('fh:tenant:$tenantId:bot_protection:auto_block_config');

    return {
      'enabled_categories': enabledCategories.toList(),
      'whitelist': whitelist.toList(),
      'auto_block': {
        'mode': autoBlockConfig['mode'] ?? 'off',
        'threshold': int.tryParse(autoBlockConfig['threshold'] ?? '') ?? 25,
        'duration_hours': int.tryParse(autoBlockConfig['duration_hours'] ?? '') ?? 24,
        'reset_mode': autoBlockConfig['reset_mode'] ?? 'daily',
      },
    };
  }

  /// Get global whitelist entries
  Future<Map<String, dynamic>> _getGlobalWhitelist(String tenantId) async {
    final entries = await redis.smembers('fh:tenant:$tenantId:whitelist');
    return {
      'entries': entries.toList(),
      'count': entries.length,
    };
  }

  /// Get blocklist (permanent and session blocks)
  Future<Map<String, dynamic>> _getBlocklist(String tenantId) async {
    final allBlocked = await redis.smembers('fh:tenant:$tenantId:blocklist');
    final sessionBlocks = <String>[];
    final permanentBlocks = <String>[];

    for (final ip in allBlocked) {
      final meta = await redis.hgetall('fh:tenant:$tenantId:blocklist:meta:$ip');
      if (meta['auto_expire'] == 'true') {
        sessionBlocks.add(ip);
      } else {
        permanentBlocks.add(ip);
      }
    }

    return {
      'permanent': permanentBlocks,
      'session': sessionBlocks,
      'total': allBlocked.length,
    };
  }

  /// Get CRS auto-block configuration
  Future<Map<String, dynamic>> _getCrsAutoBlockConfig(String tenantId) async {
    final config =
        await redis.hgetall('fh:tenant:$tenantId:crs:auto_block_config');
    return {
      'mode': config['mode'] ?? 'off',
      'threshold': int.tryParse(config['threshold'] ?? '') ?? 5,
      'duration_hours': int.tryParse(config['duration_hours'] ?? '') ?? 24,
      'reset_mode': config['reset_mode'] ?? 'daily',
    };
  }

  /// Get enabled WAF phases
  Future<List<String>> _getEnabledPhases(String tenantId) async {
    final phases =
        await redis.smembers('fh:tenant:$tenantId:crs:enabled_phases');
    // Default to phases 1 and 2 if none set
    return phases.isEmpty ? ['1', '2'] : phases.toList();
  }

  /// Analyze block patterns
  Future<Map<String, dynamic>> _getBlockAnalysis(String tenantId) async {
    // Get recent blocks
    final blocks = await _getRecentBlocks(tenantId);

    // Aggregate by rule, path, IP
    final ruleCount = <String, int>{};
    final pathCount = <String, int>{};
    final ipCount = <String, int>{};

    for (final block in blocks) {
      final ruleId = block['rule_id']?.toString();
      final path = block['path']?.toString();
      final ip = block['ip']?.toString();

      if (ruleId != null) {
        ruleCount[ruleId] = (ruleCount[ruleId] ?? 0) + 1;
      }
      if (path != null) {
        pathCount[path] = (pathCount[path] ?? 0) + 1;
      }
      if (ip != null) {
        // Mask last octet for privacy
        final maskedIp = _maskIp(ip);
        ipCount[maskedIp] = (ipCount[maskedIp] ?? 0) + 1;
      }
    }

    return {
      'top_rules': _topN(ruleCount, 5),  // Reduced from 10 for token optimization
      'top_paths': _topN(pathCount, 5),
      'top_ips': _topN(ipCount, 5),
    };
  }

  /// Get top N items from a count map
  List<Map<String, dynamic>> _topN(Map<String, int> counts, int n) {
    final sorted = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return sorted.take(n).map((e) => {
      'key': e.key,
      'count': e.value,
    }).toList();
  }

  /// Mask the last octet of an IP address for privacy
  String _maskIp(String ip) {
    final parts = ip.split('.');
    if (parts.length == 4) {
      return '${parts[0]}.${parts[1]}.${parts[2]}.x';
    }
    // IPv6 - just show first two groups
    if (ip.contains(':')) {
      final groups = ip.split(':');
      if (groups.length >= 2) {
        return '${groups[0]}:${groups[1]}:...';
      }
    }
    return ip;
  }

  /// Detect application type from blocked paths
  Map<String, dynamic> _detectApplicationType(List<Map<String, dynamic>> blocks) {
    final paths = blocks
        .map((b) => b['path']?.toString())
        .whereType<String>()
        .toList();

    if (paths.isEmpty) {
      return {'confidence': 0};
    }

    final indicators = {
      'wordpress': [
        '/wp-admin/',
        '/wp-json/',
        '/wp-content/',
        '/wp-includes/',
        '/xmlrpc.php',
      ],
      'nodejs': [
        '/api/',
        '/graphql',
        '/socket.io/',
        '/.next/',
      ],
      'django': [
        '/admin/',
        '/static/',
        '/__debug__/',
        '/media/',
      ],
      'rails': [
        '/rails/',
        '/assets/',
        '/cable',
        '/sidekiq/',
      ],
      'laravel': [
        '/api/',
        '/storage/',
        '/vendor/',
        '/_debugbar/',
      ],
      'php': [
        '.php',
        '/phpmyadmin/',
        '/wp-', // Generic PHP sites often targeted
      ],
    };

    for (final entry in indicators.entries) {
      final matches = paths.where((p) =>
          entry.value.any((indicator) => p.contains(indicator))).length;

      if (matches > paths.length * 0.1) {
        // >10% of paths match
        return {
          '${entry.key}_indicators': entry.value,
          'confidence': (matches / paths.length).toStringAsFixed(2),
          'detected_type': entry.key,
        };
      }
    }

    return {'confidence': 0};
  }

  /// Get a specific rule's details
  Future<Map<String, dynamic>?> getRuleDetails(String ruleId) async {
    // Find which category contains this rule
    final categories = await redis.smembers('fh:crs:categories');

    for (final cat in categories) {
      final ruleJson = await redis.hget('fh:crs:rules:$cat', ruleId);
      if (ruleJson != null) {
        try {
          final rule = jsonDecode(ruleJson) as Map<String, dynamic>;
          rule['category'] = cat;
          return rule;
        } catch (_) {
          return null;
        }
      }
    }
    return null;
  }

  /// Analyze patterns for likely false positives
  Future<Map<String, dynamic>> analyzeFalsePositives(
    String tenantId, {
    int hours = 24,
  }) async {
    final blocks = await _getRecentBlocks(tenantId);

    // Look for patterns suggesting false positives:
    // 1. Same path blocked many times
    // 2. Blocks from trusted IPs
    // 3. Common FP-prone rules

    final fpIndicators = <Map<String, dynamic>>[];

    // Path analysis
    final pathCount = <String, int>{};
    for (final block in blocks) {
      final path = block['path']?.toString();
      if (path != null) {
        pathCount[path] = (pathCount[path] ?? 0) + 1;
      }
    }

    // Paths with >10 blocks are likely FP candidates
    for (final entry in pathCount.entries) {
      if (entry.value > 10) {
        fpIndicators.add({
          'type': 'high_volume_path',
          'path': entry.key,
          'count': entry.value,
          'suggestion': 'Consider whitelisting this path or excluding specific rules',
        });
      }
    }

    // Known FP-prone rules (common CRS false positives)
    const fpProneRules = {
      '942100': 'SQL Injection via libinjection - common FP on form data',
      '941100': 'XSS via libinjection - common FP on HTML content',
      '920350': 'Host header validation - common FP behind proxies',
      '942430': 'SQL comment sequence - common FP on JSON data',
    };

    final ruleCount = <String, int>{};
    for (final block in blocks) {
      final ruleId = block['rule_id']?.toString();
      if (ruleId != null && fpProneRules.containsKey(ruleId)) {
        ruleCount[ruleId] = (ruleCount[ruleId] ?? 0) + 1;
      }
    }

    for (final entry in ruleCount.entries) {
      if (entry.value > 5) {
        fpIndicators.add({
          'type': 'fp_prone_rule',
          'rule_id': entry.key,
          'count': entry.value,
          'description': fpProneRules[entry.key],
          'suggestion': 'Consider excluding this rule if blocking legitimate traffic',
        });
      }
    }

    return {
      'analyzed_blocks': blocks.length,
      'false_positive_indicators': fpIndicators,
      'estimated_fp_rate': fpIndicators.isEmpty
          ? 'low'
          : (fpIndicators.length > 3 ? 'high' : 'medium'),
    };
  }

  /// Get routes and domains configuration for AI context
  Future<Map<String, dynamic>> _getRoutesAndDomains(String tenantId) async {
    // Fetch routes from Redis HASH
    final routesHash = await redis.hgetall('fh:tenant:$tenantId:routes');
    final routes = <Map<String, dynamic>>[];

    for (final entry in routesHash.entries) {
      try {
        final routeData = jsonDecode(entry.value) as Map<String, dynamic>;
        // Fetch health status for this route
        final healthKey = 'fh:tenant:$tenantId:routes:${entry.key}:health';
        final healthJson = await redis.get(healthKey);
        Map<String, dynamic>? health;
        if (healthJson != null) {
          try {
            health = jsonDecode(healthJson) as Map<String, dynamic>;
          } catch (_) {}
        }

        routes.add({
          'id': entry.key,
          'host': routeData['host'],
          'path_prefix': routeData['path_prefix'],
          'upstreams': routeData['upstreams'] ?? (routeData['upstream'] != null
              ? [{'url': routeData['upstream'], 'weight': 100}]
              : []),
          'priority': routeData['priority'] ?? 0,
          'enabled': routeData['enabled'] ?? true,
          'health_check_path': routeData['health_check_path'],
          'health_status': health?['overall_status'],
        });
      } catch (_) {}
    }

    // Sort by priority (highest first)
    routes.sort((a, b) => (b['priority'] as int).compareTo(a['priority'] as int));

    // Fetch domains
    final domainList = await redis.smembers('fh:tenant:$tenantId:domains');
    final verifiedDomains = await redis.smembers('fh:tenant:$tenantId:domains:verified');

    final domains = <Map<String, dynamic>>[];
    for (final domain in domainList.take(50)) {  // Limit for token optimization
      final tlsMode = await redis.get('fh:domain:$domain:tls:mode');
      final tlsStatus = await redis.get('fh:domain:$domain:tls:status');
      final expiresAt = await redis.get('fh:domain:$domain:tls:expires_at');

      domains.add({
        'name': domain,
        'verified': verifiedDomains.contains(domain),
        'tls_mode': tlsMode ?? 'off',
        'tls_status': tlsStatus ?? 'not_configured',
        'cert_expires_at': expiresAt != null ? int.tryParse(expiresAt) : null,
      });
    }

    return {
      'routes': routes.take(30).toList(),  // Token optimization
      'domains': domains,
      'route_count': routes.length,
      'domain_count': domainList.length,
    };
  }

  // ========== NEW TRAFFIC & ATTACK ANALYSIS METHODS ==========

  /// Get per-IP behavioral intelligence (top connections by requests/errors)
  Future<Map<String, dynamic>> _getConnectionProfiles(String tenantId) async {
    // Top IPs by request count
    final topByRequests = await redis.zrevrangeWithScores(
        'fh:tenant:$tenantId:metrics:ips:requests', 0, 9);

    // Top IPs by error count
    final topByErrors = await redis.zrevrangeWithScores(
        'fh:tenant:$tenantId:metrics:ips:errors', 0, 9);

    // Convert to maps for lookup
    final requestsMap = <String, double>{};
    for (final (ip, score) in topByRequests) {
      requestsMap[ip] = score;
    }
    final errorsMap = <String, double>{};
    for (final (ip, score) in topByErrors) {
      errorsMap[ip] = score;
    }

    // Fetch behavioral profiles for top IPs
    final profiles = <Map<String, dynamic>>[];
    final seenIps = <String>{};

    // Process all IPs from both lists
    final allIps = {...requestsMap.keys, ...errorsMap.keys};
    for (final ip in allIps) {
      if (seenIps.contains(ip)) continue;
      seenIps.add(ip);
      if (profiles.length >= 10) break;

      final profileJson = await redis.get(
          'fh:tenant:$tenantId:metrics:ips:profile:$ip');
      Map<String, dynamic>? profile;
      if (profileJson != null) {
        try {
          profile = jsonDecode(profileJson) as Map<String, dynamic>;
        } catch (_) {}
      }

      profiles.add({
        'ip': _maskIp(ip),
        'requests': requestsMap[ip]?.toInt() ?? 0,
        'errors': errorsMap[ip]?.toInt() ?? 0,
        if (profile != null) 'profile': profile,
      });
    }

    final totalUniqueIps = await redis.zcard(
        'fh:tenant:$tenantId:metrics:ips:requests');

    return {
      'top_connections': profiles,
      'total_unique_ips': totalUniqueIps,
    };
  }

  /// Get real-time connection counts (aggregated from all instances)
  Future<Map<String, dynamic>> _getConnectionGauges(String tenantId) async {
    // Scan for all instance connection gauges
    final pattern = 'fh:tenant:$tenantId:metrics:instance:*:connections';
    final keys = await redis.scan(pattern, count: 100);

    int totalConnections = 0;
    int totalWebsockets = 0;

    for (final key in keys) {
      final value = await redis.get(key);
      if (value != null) {
        totalConnections += int.tryParse(value) ?? 0;
      }
      // Also get websockets for same instance
      final wsKey = key.replaceAll(':connections', ':websockets');
      final wsValue = await redis.get(wsKey);
      if (wsValue != null) {
        totalWebsockets += int.tryParse(wsValue) ?? 0;
      }
    }

    return {
      'active_connections': totalConnections,
      'active_websockets': totalWebsockets,
      'instance_count': keys.length,
    };
  }

  /// Get active DoS blocks with metadata and attack history
  Future<Map<String, dynamic>> _getActiveDosBlocks(String tenantId) async {
    final blockedIps = await redis.smembers('fh:tenant:$tenantId:dos:blocked');
    final blocks = <Map<String, dynamic>>[];

    for (final ip in blockedIps.take(20)) {
      final meta = await redis.hgetall('fh:tenant:$tenantId:dos:blocked:meta:$ip');
      blocks.add({
        'ip': _maskIp(ip),
        'reason': meta['reason'] ?? 'unknown',
        'blocked_at': meta['blocked_at'] != null
            ? int.tryParse(meta['blocked_at']!)
            : null,
        'expires_at': meta['expires_at'] != null
            ? int.tryParse(meta['expires_at']!)
            : null,
        'penalty_level': meta['penalty_level'] != null
            ? int.tryParse(meta['penalty_level']!)
            : 0,
      });
    }

    // Get attack history
    final attacksJson = await redis.lrange(
        'fh:tenant:$tenantId:dos:attacks:history', 0, 14);
    final attacks = attacksJson.map((j) {
      try {
        final data = jsonDecode(j) as Map<String, dynamic>;
        if (data['ip'] != null) data['ip'] = _maskIp(data['ip'] as String);
        return data;
      } catch (_) {
        return null;
      }
    }).whereType<Map<String, dynamic>>().toList();

    return {
      'active_blocks': blocks,
      'block_count': blockedIps.length,
      'recent_attacks': attacks,
    };
  }

  /// Get trust level transition events
  Future<Map<String, dynamic>> _getTrustEvents(String tenantId) async {
    final eventsJson = await redis.lrange(
        'fh:tenant:$tenantId:trust:events', 0, 14);

    final events = eventsJson.map((j) {
      try {
        return jsonDecode(j) as Map<String, dynamic>;
      } catch (_) {
        return null;
      }
    }).whereType<Map<String, dynamic>>().toList();

    // Count by transition type
    final promotions = events
        .where((e) =>
            (e['new_level'] as int? ?? 0) > (e['previous_level'] as int? ?? 0))
        .length;
    final demotions = events
        .where((e) =>
            (e['new_level'] as int? ?? 0) < (e['previous_level'] as int? ?? 0))
        .length;

    return {
      'recent_events': events,
      'promotions': promotions,
      'demotions': demotions,
    };
  }

  /// Get recent bot protection blocks
  Future<Map<String, dynamic>> _getBotProtectionBlocks(String tenantId) async {
    final blocksJson = await redis.lrange(
        'fh:tenant:$tenantId:bot_protection:recent_blocks', 0, 14);

    final blocks = blocksJson.map((j) {
      try {
        final data = jsonDecode(j) as Map<String, dynamic>;
        if (data['ip'] != null) data['ip'] = _maskIp(data['ip'] as String);
        return data;
      } catch (_) {
        return null;
      }
    }).whereType<Map<String, dynamic>>().toList();

    final totalBlocked = await redis.get(
            'fh:tenant:$tenantId:metrics:bot:total_blocked') ??
        '0';

    return {
      'recent_blocks': blocks,
      'total_blocked': int.tryParse(totalBlocked) ?? 0,
    };
  }

  /// Get recent error details
  Future<List<Map<String, dynamic>>> _getRecentErrors(String tenantId) async {
    final errorsJson = await redis.lrange(
        'fh:tenant:$tenantId:metrics:errors:recent', 0, 9);

    return errorsJson.map((j) {
      try {
        final data = jsonDecode(j) as Map<String, dynamic>;
        if (data['ip'] != null) data['ip'] = _maskIp(data['ip'] as String);
        return data;
      } catch (_) {
        return null;
      }
    }).whereType<Map<String, dynamic>>().toList();
  }

  /// Get CRS/WAF performance metrics (top triggered/warned rules)
  Future<Map<String, dynamic>> _getCrsPerformanceMetrics(String tenantId) async {
    // Top triggered rules
    final topRulesRaw = await redis.zrevrangeWithScores(
        'fh:tenant:$tenantId:metrics:crs:top_rules', 0, 9);

    // Top warned rules (for tuning)
    final topWarnedRaw = await redis.zrevrangeWithScores(
        'fh:tenant:$tenantId:metrics:crs:warned:top_rules', 0, 9);

    // Score statistics
    final scoreSum = await redis.get(
            'fh:tenant:$tenantId:metrics:crs:score:sum') ??
        '0';
    final scoreCount = await redis.get(
            'fh:tenant:$tenantId:metrics:crs:score:count') ??
        '0';

    final count = int.tryParse(scoreCount) ?? 0;
    final sum = int.tryParse(scoreSum) ?? 0;
    final avgScore = count > 0 ? (sum / count).toStringAsFixed(1) : '0';

    // Convert tuples to maps
    final topRules = <Map<String, dynamic>>[];
    for (final (ruleId, score) in topRulesRaw) {
      topRules.add({
        'rule_id': ruleId,
        'count': score.toInt(),
      });
    }

    final topWarned = <Map<String, dynamic>>[];
    for (final (ruleId, score) in topWarnedRaw) {
      topWarned.add({
        'rule_id': ruleId,
        'count': score.toInt(),
      });
    }

    return {
      'top_triggered_rules': topRules,
      'top_warned_rules': topWarned,
      'average_score': avgScore,
      'total_evaluations': count,
    };
  }

  /// Get peak metrics for capacity planning
  Future<Map<String, dynamic>> _getPeakMetrics(String tenantId) async {
    final peakRps =
        await redis.get('fh:tenant:$tenantId:metrics:peak_rps') ?? '0';

    return {
      'peak_rps': int.tryParse(peakRps) ?? 0,
    };
  }

  /// Get route health summary (upstream status)
  Future<Map<String, dynamic>> _getRouteHealthSummary(String tenantId) async {
    final routesHash = await redis.hgetall('fh:tenant:$tenantId:routes');

    int healthy = 0;
    int degraded = 0;
    int unhealthy = 0;
    final issues = <Map<String, dynamic>>[];

    for (final entry in routesHash.entries) {
      final healthJson = await redis.get(
          'fh:tenant:$tenantId:routes:${entry.key}:health');
      if (healthJson == null) continue;

      try {
        final health = jsonDecode(healthJson) as Map<String, dynamic>;
        final status = health['overall_status'] as String?;

        if (status == 'healthy') {
          healthy++;
        } else if (status == 'degraded') {
          degraded++;
          issues.add({
            'route_id': entry.key,
            'status': status,
            'upstreams': health['upstreams'],
          });
        } else {
          unhealthy++;
          issues.add({
            'route_id': entry.key,
            'status': status ?? 'unknown',
            'upstreams': health['upstreams'],
          });
        }
      } catch (_) {}
    }

    return {
      'healthy': healthy,
      'degraded': degraded,
      'unhealthy': unhealthy,
      'issues': issues.take(5).toList(),
    };
  }

  /// Get audit trail (recent configuration changes)
  Future<List<Map<String, dynamic>>> _getAuditTrail(String tenantId) async {
    final auditJson = await redis.lrange('fh:tenant:$tenantId:audit', 0, 14);

    return auditJson.map((j) {
      try {
        return jsonDecode(j) as Map<String, dynamic>;
      } catch (_) {
        return null;
      }
    }).whereType<Map<String, dynamic>>().toList();
  }
}
