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
}
