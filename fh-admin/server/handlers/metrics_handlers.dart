import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../auth_service.dart';
import '../redis_service.dart';
import '../middleware/auth_middleware.dart';

class MetricsHandlers {
  final RedisService redisService;
  final AuthService authService;

  MetricsHandlers({
    required this.redisService,
    required this.authService,
  });

  /// Check if an IPv4 address is within a CIDR range
  /// Returns true if the IP is within the range, false otherwise
  bool _isIpInCidr(String ip, String cidr) {
    try {
      // Parse CIDR notation (e.g., "192.168.1.0/24")
      final parts = cidr.split('/');
      if (parts.length != 2) return false;

      final networkAddr = parts[0];
      final prefixLength = int.tryParse(parts[1]);
      if (prefixLength == null || prefixLength < 0 || prefixLength > 32) return false;

      // Parse IP addresses into 32-bit integers
      final ipInt = _ipToInt(ip);
      final networkInt = _ipToInt(networkAddr);
      if (ipInt == null || networkInt == null) return false;

      // Create mask from prefix length
      final mask = prefixLength == 0 ? 0 : (~0 << (32 - prefixLength)) & 0xFFFFFFFF;

      // Check if IP is in the network range
      return (ipInt & mask) == (networkInt & mask);
    } catch (_) {
      return false;
    }
  }

  /// Convert IPv4 address string to 32-bit integer
  int? _ipToInt(String ip) {
    final parts = ip.split('.');
    if (parts.length != 4) return null;

    int result = 0;
    for (final part in parts) {
      final octet = int.tryParse(part);
      if (octet == null || octet < 0 || octet > 255) return null;
      result = (result << 8) | octet;
    }
    return result;
  }

  /// Check if an IP is whitelisted (exact match or within a CIDR range)
  bool _isIpWhitelisted(String ip, Set<String> whitelistedIps, List<String> whitelistedCidrs) {
    // Check exact IP match first (fast)
    if (whitelistedIps.contains(ip)) return true;

    // Check CIDR ranges
    for (final cidr in whitelistedCidrs) {
      if (_isIpInCidr(ip, cidr)) return true;
    }

    return false;
  }

  /// Calculate sort value based on sort parameter
  int _getSortValue({
    required String sortBy,
    required double requestScore,
    required int botBlockCount,
    required int? lastSeen,
  }) {
    switch (sortBy) {
      case 'recent':
        // Use last_seen timestamp (most recent first)
        // If no lastSeen, use 0 to sort these to the bottom
        return lastSeen ?? 0;
      case 'errors':
        return requestScore.toInt();
      case 'botBlocks':
        return botBlockCount;
      case 'requests':
      default:
        return requestScore.toInt();
    }
  }

  /// GET `/api/tenants/{id}/metrics/summary` - Get metrics summary
  Future<Response> getSummary(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    // Aggregate connection/websocket gauges from per-instance keys
    // fh-client writes: fh:tenant:{id}:metrics:instance:{uuid}:connections (with 30s TTL)
    final gauges = await _aggregateInstanceGauges('fh:tenant:$id:metrics:instance:*');

    // Get latency from two separate STRING keys
    // Note: fh-client stores latency in MICROSECONDS for sub-ms precision
    final latencySum = await redisService.get('fh:tenant:$id:metrics:latency:sum') ?? '0';
    final latencyCountStr = await redisService.get('fh:tenant:$id:metrics:latency:count') ?? '0';
    final totalLatencyUs = int.tryParse(latencySum) ?? 0;
    final latencyCount = int.tryParse(latencyCountStr) ?? 0;

    // Get total request count from single counter key
    // fh-client writes: fh:tenant:{id}:metrics:requests (single cumulative counter)
    final totalRequestsStr = await redisService.get('fh:tenant:$id:metrics:requests') ?? '0';
    final totalRequests = int.tryParse(totalRequestsStr) ?? 0;

    // Get full status code distribution (1xx, 2xx, 3xx, 4xx, 5xx)
    final statusCodes = <String, int>{};
    for (final bucket in ['1xx', '2xx', '3xx', '4xx', '5xx']) {
      final count = await redisService.get('fh:tenant:$id:metrics:status:$bucket') ?? '0';
      statusCodes[bucket] = int.tryParse(count) ?? 0;
    }
    final totalErrors = statusCodes['5xx'] ?? 0;

    // Note: HTTP method tracking is not implemented in fh-client
    // Return empty map - UI should hide this section
    final methods = <String, int>{};

    // Get bytes in/out
    final bytesIn = await redisService.get('fh:tenant:$id:metrics:bytes:in') ?? '0';
    final bytesOut = await redisService.get('fh:tenant:$id:metrics:bytes:out') ?? '0';

    // Get proxy errors (distinct from upstream 5xx)
    final proxyErrors = await redisService.get('fh:tenant:$id:metrics:errors:proxy') ?? '0';

    // Get tracked IPs count from connection profiles
    final trackedIps = await redisService.zcard('fh:tenant:$id:metrics:ips:requests');

    // Convert latency from microseconds to milliseconds
    final avgLatencyMs = latencyCount > 0 ? totalLatencyUs / latencyCount / 1000.0 : 0.0;
    final errorRate = totalRequests > 0 ? (totalErrors / totalRequests * 100) : 0.0;

    // Calculate deltas by comparing to previous snapshot
    final prevRequestsStr = await redisService.get('fh:tenant:$id:metrics:prev:requests') ?? '0';
    final prevLatencyStr = await redisService.get('fh:tenant:$id:metrics:prev:latency') ?? '0';
    final prevRequests = int.tryParse(prevRequestsStr) ?? 0;
    final prevLatency = double.tryParse(prevLatencyStr) ?? 0.0;

    final requestsDelta = totalRequests - prevRequests;
    final latencyDelta = avgLatencyMs - prevLatency;

    // Store current values as "previous" for next delta calculation
    await redisService.set('fh:tenant:$id:metrics:prev:requests', totalRequests.toString());
    await redisService.set('fh:tenant:$id:metrics:prev:latency', avgLatencyMs.toString());

    return Response.ok(
      jsonEncode({
        'total_requests': totalRequests,
        'total_errors': totalErrors,
        'error_rate': double.parse(errorRate.toStringAsFixed(2)),
        'avg_latency_ms': double.parse(avgLatencyMs.toStringAsFixed(2)),
        'active_connections': gauges['connections'],
        'active_websockets': gauges['websockets'],
        'status_codes': statusCodes,
        'methods': methods,
        'bytes_in': int.tryParse(bytesIn) ?? 0,
        'bytes_out': int.tryParse(bytesOut) ?? 0,
        'proxy_errors': int.tryParse(proxyErrors) ?? 0,
        'tracked_ips': trackedIps,
        'requests_delta': requestsDelta,
        'latency_delta': double.parse(latencyDelta.toStringAsFixed(2)),
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/tenants/{id}/metrics/timeseries - Get time-series data
  Future<Response> getTimeSeries(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    final params = request.url.queryParameters;
    final metric = params['metric'] ?? 'requests';
    final period = params['period'] ?? '1h';

    // Calculate time range and bucket type
    final now = DateTime.now();
    final nowSecs = now.millisecondsSinceEpoch ~/ 1000;
    Duration duration;
    String bucket;  // s = per-second, m = per-minute, h = per-hour
    int bucketDivisor;  // Convert unix seconds to bucket timestamp

    switch (period) {
      case '1h':
        duration = const Duration(hours: 1);
        bucket = 'm';  // per-minute for 1h view
        bucketDivisor = 60;
        break;
      case '6h':
        duration = const Duration(hours: 6);
        bucket = 'm';  // per-minute for 6h view
        bucketDivisor = 60;
        break;
      case '24h':
        duration = const Duration(hours: 24);
        bucket = 'h';  // per-hour for 24h view
        bucketDivisor = 3600;
        break;
      case '7d':
        duration = const Duration(days: 7);
        bucket = 'h';  // per-hour for 7d view
        bucketDivisor = 3600;
        break;
      default:
        duration = const Duration(hours: 1);
        bucket = 'm';
        bucketDivisor = 60;
    }

    final startTime = now.subtract(duration).millisecondsSinceEpoch ~/ 1000;
    final endTime = nowSecs;

    // Map metric name to fh-client's key prefix (req = requests, err = errors, lat = latency)
    final metricPrefix = switch (metric) {
      'errors' => 'err',
      'latency' => 'lat',
      _ => 'req',
    };

    // Scan for time-series keys (fh-client uses STRING keys with timestamp in name)
    // Key pattern: fh:tenant:{id}:metrics:ts:{req|err}:{s|m|h}:{timestamp}
    final pattern = 'fh:tenant:$id:metrics:ts:$metricPrefix:$bucket:*';
    final keys = await redisService.scan(pattern);

    // Extract timestamp from key name, filter by range, get values
    final points = <Map<String, int>>[];
    final startBucket = startTime ~/ bucketDivisor;
    final endBucket = endTime ~/ bucketDivisor;

    for (final key in keys) {
      // Extract bucket timestamp from end of key
      final parts = key.split(':');
      final bucketTs = int.tryParse(parts.last) ?? 0;

      // Filter to requested time range
      if (bucketTs >= startBucket && bucketTs <= endBucket) {
        final value = await redisService.get(key) ?? '0';
        points.add({
          'timestamp': bucketTs * bucketDivisor,  // Convert back to unix seconds
          'value': int.tryParse(value) ?? 0,
        });
      }
    }

    // Sort by timestamp ascending
    points.sort((a, b) => a['timestamp']!.compareTo(b['timestamp']!));

    return Response.ok(
      jsonEncode({
        'metric': metric,
        'period': period,
        'start_time': startTime,
        'end_time': endTime,
        'data': points,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/tenants/{id}/metrics/routes - Get per-route metrics
  ///
  /// Aggregates route data from connection profiles. Each IP's profile tracks
  /// top routes, and we sum counts across all IPs to get overall top routes.
  Future<Response> getRouteMetrics(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    // Scan for all connection profile keys
    final profileKeys = await redisService.scan('fh:tenant:$id:metrics:ips:profile:*');

    // Aggregate routes across all connection profiles
    // Key: "route_id\x00path" (using null byte separator to handle paths with colons)
    final routeCounts = <String, int>{};

    for (final key in profileKeys) {
      final profileJson = await redisService.get(key);
      if (profileJson != null) {
        try {
          final profile = jsonDecode(profileJson) as Map<String, dynamic>;
          final topRoutes = profile['top_routes'] as List<dynamic>? ?? [];
          for (final route in topRoutes) {
            if (route is Map<String, dynamic>) {
              final routeId = route['route_id']?.toString() ?? 'unknown';
              final path = route['path']?.toString() ?? '/';
              final count = (route['count'] as num?)?.toInt() ?? 0;
              final routeKey = '$routeId\x00$path';
              routeCounts[routeKey] = (routeCounts[routeKey] ?? 0) + count;
            }
          }
        } catch (_) {
          // Skip invalid profile JSON
        }
      }
    }

    // Sort by count descending, take top 10
    final sorted = routeCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final routes = sorted.take(10).map((e) {
      final parts = e.key.split('\x00');
      return {
        'route': parts[0],
        'path': parts.length > 1 ? parts[1] : '/',
        'requests': e.value,
      };
    }).toList();

    return Response.ok(
      jsonEncode({
        'routes': routes,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/tenants/{id}/metrics/errors - Get recent errors
  Future<Response> getErrors(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    // fh-client stores recent errors in a LIST with key: fh:tenant:{id}:metrics:errors:recent
    // It keeps max 10 entries (LTRIM 0 9 after each LPUSH)
    final entries = await redisService.lrange('fh:tenant:$id:metrics:errors:recent', 0, 9);
    final errors = entries.map((e) {
      try {
        return jsonDecode(e);
      } catch (_) {
        return {'raw': e};
      }
    }).toList();

    return Response.ok(
      jsonEncode({'errors': errors}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/tenants/{id}/metrics/connections - Get per-IP connection profiles
  ///
  /// Query params:
  /// - limit: Number of IPs to return (default 50, max 200)
  /// - offset: Number of IPs to skip for pagination (default 0)
  /// - sort: Sort by 'requests', 'errors', 'botBlocks', or 'recent' (default: recent)
  Future<Response> getConnections(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    final params = request.url.queryParameters;
    final limit = (int.tryParse(params['limit'] ?? '50') ?? 50).clamp(1, 200);
    final offset = (int.tryParse(params['offset'] ?? '0') ?? 0).clamp(0, 10000);
    final sortBy = params['sort'] ?? 'recent';

    // Get top IPs from sorted set (by requests or errors)
    final zsetKey = sortBy == 'errors'
        ? 'fh:tenant:$id:metrics:ips:errors'
        : 'fh:tenant:$id:metrics:ips:requests';

    final topIps = await redisService.zrevrangeWithScores(zsetKey, 0, limit - 1);

    // ALSO get bot-blocked IPs - these may not appear in requests/errors
    // if they were blocked before making any successful requests
    final botBlockedIps = await redisService.zrevrangeWithScores(
        'fh:tenant:$id:metrics:bot:top_ips', 0, limit - 1);

    // ALSO get CRS/WAF-blocked IPs
    final crsBlockedIps = await redisService.zrevrangeWithScores(
        'fh:tenant:$id:metrics:crs:top_ips', 0, limit - 1);

    // ALSO get DoS-blocked IPs
    final dosBlockedIps = await redisService.zrevrangeWithScores(
        'fh:tenant:$id:metrics:dos:top_offenders', 0, limit - 1);

    // Build a merged set of IPs to process
    // Map: IP -> (requestScore, botBlockScore, crsBlockScore, dosBlockScore)
    final ipScores = <String, (double, double, double, double)>{};

    // Add IPs from main ZSET
    for (final (ip, score) in topIps) {
      ipScores[ip] = (score, 0.0, 0.0, 0.0);
    }

    // Add/update IPs from bot blocks ZSET
    for (final (ip, botScore) in botBlockedIps) {
      if (ipScores.containsKey(ip)) {
        // IP exists - update bot score
        final existing = ipScores[ip]!;
        ipScores[ip] = (existing.$1, botScore, existing.$3, existing.$4);
      } else {
        // IP only in bot blocks - add with 0 request score
        ipScores[ip] = (0.0, botScore, 0.0, 0.0);
      }
    }

    // Add/update IPs from CRS blocks ZSET
    for (final (ip, crsScore) in crsBlockedIps) {
      if (ipScores.containsKey(ip)) {
        // IP exists - update CRS score
        final existing = ipScores[ip]!;
        ipScores[ip] = (existing.$1, existing.$2, crsScore, existing.$4);
      } else {
        // IP only in CRS blocks - add with 0 request/bot scores
        ipScores[ip] = (0.0, 0.0, crsScore, 0.0);
      }
    }

    // Add/update IPs from DoS blocks ZSET
    for (final (ip, dosScore) in dosBlockedIps) {
      if (ipScores.containsKey(ip)) {
        // IP exists - update DoS score
        final existing = ipScores[ip]!;
        ipScores[ip] = (existing.$1, existing.$2, existing.$3, dosScore);
      } else {
        // IP only in DoS blocks - add with 0 request/bot/crs scores
        ipScores[ip] = (0.0, 0.0, 0.0, dosScore);
      }
    }

    // Get total tracked IPs count (including bot-blocked-only IPs)
    // Use the merged count since it includes both regular and bot-blocked-only IPs
    final totalTracked = ipScores.length;

    // Get bot protection auto-block configuration for threshold info
    final autoBlockConfig = await redisService.hgetall(
        'fh:tenant:$id:bot_protection:auto_block_config');
    // Support legacy 'enabled' field by converting to mode
    String autoBlockMode = autoBlockConfig['mode'] ?? 'off';
    if (!autoBlockConfig.containsKey('mode') && autoBlockConfig['enabled'] == 'true') {
      autoBlockMode = 'block';  // Legacy: enabled=true means block mode
    }
    final autoBlockThreshold = int.tryParse(autoBlockConfig['threshold'] ?? '25') ?? 25;

    // Get CRS auto-block configuration for WAF threshold info
    final crsAutoBlockConfig = await redisService.hgetall(
        'fh:tenant:$id:crs:auto_block_config');
    final crsAutoBlockMode = crsAutoBlockConfig['mode'] ?? 'off';
    // Default threshold is 5 (lower than bot protection) since WAF violations are more serious
    final crsAutoBlockThreshold = int.tryParse(crsAutoBlockConfig['threshold'] ?? '5') ?? 5;

    // Fetch blocklist to check block status for each IP
    final blockedIps = await redisService.smembers('fh:tenant:$id:blocklist');
    final blockedSet = blockedIps.toSet();

    // Fetch global whitelist to check whitelist status (includes CIDR support)
    final whitelistEntries = await redisService.smembers('fh:tenant:$id:whitelist');
    // Whitelist entries are prefixed with "ip:" or "cidr:"
    final whitelistedIps = <String>{};
    final whitelistedCidrs = <String>[];
    for (final entry in whitelistEntries) {
      if (entry.startsWith('ip:')) {
        whitelistedIps.add(entry.substring(3));
      } else if (entry.startsWith('cidr:')) {
        whitelistedCidrs.add(entry.substring(5));
      }
    }

    // Get DoS auto-block configuration
    final dosAutoBlockConfig = await redisService.hgetall(
        'fh:tenant:$id:dos:config');
    final dosAutoBlockMode = dosAutoBlockConfig['mode'] ?? 'off';
    final dosAutoBlockThreshold = int.tryParse(dosAutoBlockConfig['auto_block_threshold'] ?? '5') ?? 5;

    // Get DoS blocked IPs set
    final dosBlockedSet = (await redisService.smembers('fh:tenant:$id:dos:blocked')).toSet();

    // Fetch full profile for each IP
    final connections = <Map<String, dynamic>>[];
    for (final entry in ipScores.entries) {
      final ip = entry.key;
      final scores = entry.value;
      final requestScore = scores.$1;
      final botBlockScore = scores.$2;
      final crsBlockScore = scores.$3;
      final dosBlockScore = scores.$4;
      final botBlockCount = botBlockScore.toInt();
      final crsBlockCount = crsBlockScore.toInt();
      final dosBlockCount = dosBlockScore.toInt();

      // Check if this IP only appears in bot/CRS/DoS blocks (no regular requests)
      final botBlockedOnly = requestScore == 0.0 && (botBlockScore > 0 || crsBlockScore > 0 || dosBlockScore > 0);

      final profileKey = 'fh:tenant:$id:metrics:ips:profile:$ip';
      final profileJson = await redisService.get(profileKey);

      Map<String, dynamic> profile;
      if (profileJson != null) {
        try {
          profile = jsonDecode(profileJson) as Map<String, dynamic>;
          // Add the IP and scores to the profile
          profile['ip'] = ip;
          // Set sort value based on sortBy parameter
          profile['_sort_value'] = _getSortValue(
            sortBy: sortBy,
            requestScore: requestScore,
            botBlockCount: botBlockCount,
            lastSeen: profile['last_seen'] as int?,
          );
        } catch (_) {
          // If profile JSON is invalid, create minimal entry
          profile = {
            'ip': ip,
            'requests': requestScore.toInt(),
            'errors_4xx': 0,
            'errors_5xx': 0,
            '_sort_value': _getSortValue(
              sortBy: sortBy,
              requestScore: requestScore,
              botBlockCount: botBlockCount,
              lastSeen: null,
            ),
          };
        }
      } else {
        // No profile found - create minimal entry
        // For bot-blocked-only IPs, this is expected
        profile = {
          'ip': ip,
          'requests': requestScore.toInt(),
          'errors_4xx': 0,
          'errors_5xx': 0,
          '_sort_value': _getSortValue(
            sortBy: sortBy,
            requestScore: requestScore,
            botBlockCount: botBlockCount,
            lastSeen: null,
          ),
        };
      }

      // Mark if this IP only appears in bot/CRS blocks
      profile['bot_blocked_only'] = botBlockedOnly;

      // Add block status to the profile
      final isBlocked = blockedSet.contains(ip);
      profile['is_blocked'] = isBlocked;

      if (isBlocked) {
        // Fetch block metadata
        final meta = await redisService.hgetall('fh:tenant:$id:blocklist:meta:$ip');
        profile['block_reason'] = meta['reason'];
        profile['blocked_at'] = int.tryParse(meta['blocked_at'] ?? '0');
        profile['auto_blocked'] = meta['auto_blocked'] == 'true';
        // Check if this was a CRS auto-block (vs bot auto-block)
        profile['crs_auto_blocked'] = meta['auto_blocked'] == 'true' && meta['trigger_source'] == 'crs';
        final expiresAt = meta['expires_at'];
        if (expiresAt != null) {
          profile['expires_at'] = int.tryParse(expiresAt);
        }
      }

      // Add bot block count
      profile['bot_block_count'] = botBlockCount;

      // Add CRS block count
      profile['crs_block_count'] = crsBlockCount;

      // If IP has CRS blocks, try to get last rule/category from recent blocks
      if (crsBlockCount > 0) {
        final recentBlocks = await redisService.lrange(
            'fh:tenant:$id:crs:recent_blocks', 0, 49);
        for (final blockJson in recentBlocks) {
          try {
            final block = jsonDecode(blockJson) as Map<String, dynamic>;
            if (block['ip'] == ip) {
              profile['last_crs_rule'] = block['rule_id'];
              profile['last_crs_category'] = block['category'];
              break;
            }
          } catch (_) {
            // Skip invalid JSON
          }
        }
      }

      // Add DoS block count and status
      profile['dos_block_count'] = dosBlockCount;
      profile['is_dos_blocked'] = dosBlockedSet.contains(ip);

      // If IP is DoS blocked, get metadata
      if (dosBlockedSet.contains(ip)) {
        final dosMeta = await redisService.hgetall('fh:tenant:$id:dos:blocked:meta:$ip');
        profile['dos_block_reason'] = dosMeta['reason'];
        profile['dos_blocked_at'] = int.tryParse(dosMeta['blocked_at'] ?? '0');
        profile['dos_penalty_level'] = int.tryParse(dosMeta['penalty_level'] ?? '0');
        final dosExpiresAt = dosMeta['expires_at'];
        if (dosExpiresAt != null) {
          profile['dos_expires_at'] = int.tryParse(dosExpiresAt);
        }
      }

      // Add whitelist status
      profile['is_whitelisted'] = _isIpWhitelisted(ip, whitelistedIps, whitelistedCidrs);

      connections.add(profile);
    }

    // Sort connections based on sortBy parameter
    // When not sorting by botBlocks, use bot_block_count as secondary sort
    // to ensure IPs with bot activity don't get buried
    connections.sort((a, b) {
      final aVal = a['_sort_value'] as int? ?? 0;
      final bVal = b['_sort_value'] as int? ?? 0;
      final comparison = bVal.compareTo(aVal); // Descending order
      if (comparison != 0) return comparison;
      // Tie-breaker: higher bot_block_count first
      final aBotBlocks = a['bot_block_count'] as int? ?? 0;
      final bBotBlocks = b['bot_block_count'] as int? ?? 0;
      return bBotBlocks.compareTo(aBotBlocks);
    });

    // Ensure IPs with significant security activity are always included
    // Split into two groups: high security activity (bot, CRS, or DoS blocks) and others
    final highSecurityActivity = connections.where((c) {
      final botBlocks = c['bot_block_count'] as int? ?? 0;
      final crsBlocks = c['crs_block_count'] as int? ?? 0;
      final dosBlocks = c['dos_block_count'] as int? ?? 0;
      return botBlocks >= 10 || crsBlocks >= 5 || dosBlocks >= 5;
    }).toList();
    final others = connections.where((c) {
      final botBlocks = c['bot_block_count'] as int? ?? 0;
      final crsBlocks = c['crs_block_count'] as int? ?? 0;
      final dosBlocks = c['dos_block_count'] as int? ?? 0;
      return botBlocks < 10 && crsBlocks < 5 && dosBlocks < 5;
    }).toList();

    // Take high security activity IPs first, then fill with others
    final mergedConnections = <Map<String, dynamic>>[];
    mergedConnections.addAll(highSecurityActivity);
    // Add others that aren't already in high security list
    for (final conn in others) {
      if (!mergedConnections.any((c) => c['ip'] == conn['ip'])) {
        mergedConnections.add(conn);
      }
    }

    // Apply pagination: offset and limit
    final totalFiltered = mergedConnections.length;
    final paginatedConnections = mergedConnections.skip(offset).take(limit).toList();
    final hasMore = offset + paginatedConnections.length < totalFiltered;

    return Response.ok(
      jsonEncode({
        'connections': paginatedConnections,
        'total_tracked': totalTracked,
        'total_filtered': totalFiltered,
        'sort_by': sortBy,
        'limit': limit,
        'offset': offset,
        'has_more': hasMore,
        'auto_block_mode': autoBlockMode,
        'auto_block_threshold': autoBlockThreshold,
        'crs_auto_block_mode': crsAutoBlockMode,
        'crs_auto_block_threshold': crsAutoBlockThreshold,
        'dos_auto_block_mode': dosAutoBlockMode,
        'dos_auto_block_threshold': dosAutoBlockThreshold,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST /api/tenants/{id}/connections/{ip}/block - Block an IP address
  ///
  /// Request body (optional):
  /// - reason: Human-readable reason for the block
  Future<Response> blockIp(Request request, String tenantId, String ip) async {
    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    // Parse optional reason from body
    String reason = 'Manually blocked';
    try {
      final body = await request.readAsString();
      if (body.isNotEmpty) {
        final json = jsonDecode(body) as Map<String, dynamic>;
        reason = json['reason'] as String? ?? reason;
      }
    } catch (_) {}

    final session = getSession(request);
    final blockedBy = session?.tenantId ?? 'super-admin';

    // Add to blocklist SET
    await redisService.sadd('fh:tenant:$tenantId:blocklist', ip);

    // Store metadata in a HASH
    await redisService.hmset('fh:tenant:$tenantId:blocklist:meta:$ip', {
      'reason': reason,
      'blocked_at': (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString(),
      'blocked_by': blockedBy,
      'auto_expire': 'true',
      'requests_blocked': '0',
    });

    // Notify fh-client instances via pub/sub
    await redisService.publish('fh:routes:updates', jsonEncode({
      'action': 'ip_blocked',
      'tenant_id': tenantId,
      'ip': ip,
    }));

    return Response.ok(
      jsonEncode({'blocked': true, 'ip': ip}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// DELETE /api/tenants/{id}/connections/{ip}/block - Unblock an IP address
  Future<Response> unblockIp(Request request, String tenantId, String ip) async {
    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    // Remove from blocklist SET
    await redisService.srem('fh:tenant:$tenantId:blocklist', ip);

    // Remove metadata
    await redisService.del('fh:tenant:$tenantId:blocklist:meta:$ip');

    // Notify fh-client instances via pub/sub
    await redisService.publish('fh:routes:updates', jsonEncode({
      'action': 'ip_unblocked',
      'tenant_id': tenantId,
      'ip': ip,
    }));

    return Response.ok(
      jsonEncode({'unblocked': true, 'ip': ip}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/tenants/{id}/connections/blocked - Get all blocked IPs
  Future<Response> getBlockedIps(Request request, String tenantId) async {
    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    // Get all blocked IPs
    final blockedIps = await redisService.smembers('fh:tenant:$tenantId:blocklist');

    final blocks = <Map<String, dynamic>>[];
    for (final ip in blockedIps) {
      final meta = await redisService.hgetall('fh:tenant:$tenantId:blocklist:meta:$ip');
      blocks.add({
        'ip': ip,
        'reason': meta['reason'] ?? 'Unknown',
        'blocked_at': int.tryParse(meta['blocked_at'] ?? '0') ?? 0,
        'blocked_by': meta['blocked_by'] ?? 'unknown',
        'auto_expire': meta['auto_expire'] == 'true',
        'requests_blocked': int.tryParse(meta['requests_blocked'] ?? '0') ?? 0,
      });
    }

    return Response.ok(
      jsonEncode({'blocked': blocks, 'count': blocks.length}),
      headers: {'content-type': 'application/json'},
    );
  }

  // ===== PERMANENT BLOCKS =====

  /// GET /api/tenants/{id}/blocks/permanent - Get all permanently blocked IPs
  Future<Response> getPermanentBlocks(Request request, String tenantId) async {
    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    // Get all permanently blocked IPs
    final blockedIps = await redisService.smembers('fh:tenant:$tenantId:blocks:permanent');

    final blocks = <Map<String, dynamic>>[];
    for (final ip in blockedIps) {
      final meta = await redisService.hgetall('fh:tenant:$tenantId:blocks:permanent:meta:$ip');
      blocks.add({
        'ip': ip,
        'reason': meta['reason'] ?? 'Unknown',
        'blocked_at': int.tryParse(meta['blocked_at'] ?? '0') ?? 0,
        'blocked_by': meta['blocked_by'] ?? 'unknown',
        'requests_blocked': int.tryParse(meta['requests_blocked'] ?? '0') ?? 0,
      });
    }

    // Sort by blocked_at descending (newest first)
    blocks.sort((a, b) => (b['blocked_at'] as int).compareTo(a['blocked_at'] as int));

    return Response.ok(
      jsonEncode({'blocks': blocks, 'count': blocks.length}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST /api/tenants/{id}/blocks/permanent - Add a permanent IP block
  ///
  /// Request body:
  /// - ip: IP address to block (required)
  /// - reason: Human-readable reason (optional)
  Future<Response> addPermanentBlock(Request request, String tenantId) async {
    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    // Parse request body
    String? ip;
    String reason = 'Permanently blocked';
    try {
      final body = await request.readAsString();
      if (body.isNotEmpty) {
        final json = jsonDecode(body) as Map<String, dynamic>;
        ip = json['ip'] as String?;
        reason = json['reason'] as String? ?? reason;
      }
    } catch (_) {}

    if (ip == null || ip.isEmpty) {
      return Response(400,
          body: jsonEncode({'error': 'ip is required'}),
          headers: {'content-type': 'application/json'});
    }

    final session = getSession(request);
    final blockedBy = session?.tenantId ?? 'super-admin';

    // Add to permanent blocks SET
    await redisService.sadd('fh:tenant:$tenantId:blocks:permanent', ip);

    // Store metadata in a HASH
    await redisService.hmset('fh:tenant:$tenantId:blocks:permanent:meta:$ip', {
      'reason': reason,
      'blocked_at': (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString(),
      'blocked_by': blockedBy,
      'requests_blocked': '0',
    });

    // Notify fh-client instances via pub/sub (include reason for rule type detection)
    await redisService.publish('fh:routes:updates', jsonEncode({
      'action': 'permanent_block_added',
      'tenant_id': tenantId,
      'ip': ip,
      'reason': reason,
    }));

    return Response.ok(
      jsonEncode({'blocked': true, 'ip': ip, 'permanent': true}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// DELETE /api/tenants/{id}/blocks/permanent/{ip} - Remove a permanent IP block
  Future<Response> removePermanentBlock(Request request, String tenantId, String ip) async {
    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    // Get the reason first for rule type detection in pub/sub
    final meta = await redisService.hgetall('fh:tenant:$tenantId:blocks:permanent:meta:$ip');
    final reason = meta['reason'] ?? '';

    // Remove from permanent blocks SET
    await redisService.srem('fh:tenant:$tenantId:blocks:permanent', ip);

    // Remove metadata
    await redisService.del('fh:tenant:$tenantId:blocks:permanent:meta:$ip');

    // Notify fh-client instances via pub/sub (include reason for rule type detection)
    await redisService.publish('fh:routes:updates', jsonEncode({
      'action': 'permanent_block_removed',
      'tenant_id': tenantId,
      'ip': ip,
      'reason': reason,
    }));

    return Response.ok(
      jsonEncode({'unblocked': true, 'ip': ip}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// DELETE /api/tenants/{id}/metrics - Delete tenant metrics
  Future<Response> deleteMetrics(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    // Find all metric keys for this tenant (correct path: fh:tenant:{id}:metrics:*)
    final keys = await redisService.scan('fh:tenant:$id:metrics:*');
    if (keys.isNotEmpty) {
      await redisService.delMultiple(keys);
    }

    return Response.ok(
      jsonEncode({'deleted': true, 'keys_deleted': keys.length}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/metrics/global - Get global metrics summary (super-admin only)
  Future<Response> getGlobalSummary(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    // Get global counters (fh-client uses fh:metrics:total:* keys as STRING counters)
    final requestsStr = await redisService.get('fh:metrics:total:requests') ?? '0';
    final errorsStr = await redisService.get('fh:metrics:total:errors') ?? '0';

    // Aggregate global connection gauges from per-instance keys
    final globalGauges = await _aggregateInstanceGauges('fh:metrics:instance:*');

    final totalRequests = int.tryParse(requestsStr) ?? 0;
    final totalErrors = int.tryParse(errorsStr) ?? 0;

    // Get global status code distribution
    final statusCodes = <String, int>{};
    for (final bucket in ['1xx', '2xx', '3xx', '4xx', '5xx']) {
      final count = await redisService.get('fh:metrics:total:status:$bucket') ?? '0';
      statusCodes[bucket] = int.tryParse(count) ?? 0;
    }

    // Get global bytes in/out
    final bytesIn = await redisService.get('fh:metrics:total:bytes:in') ?? '0';
    final bytesOut = await redisService.get('fh:metrics:total:bytes:out') ?? '0';

    // Get tenant count and per-tenant summary
    final tenantIds = await redisService.smembers('fh:tenants');
    final tenantMetrics = <Map<String, dynamic>>[];
    int globalTrackedIps = 0;

    for (final tenantId in tenantIds) {
      // Get each tenant's quick summary
      final tenantRequests = await _getTenantTotalRequests(tenantId);
      final tenantGauges = await _aggregateInstanceGauges('fh:tenant:$tenantId:metrics:instance:*');
      final tenant5xx = await redisService.get('fh:tenant:$tenantId:metrics:status:5xx') ?? '0';
      final tenantTrackedIps = await redisService.zcard('fh:tenant:$tenantId:metrics:ips:requests');
      globalTrackedIps += tenantTrackedIps;

      tenantMetrics.add({
        'tenant_id': tenantId,
        'requests': tenantRequests,
        'errors': int.tryParse(tenant5xx) ?? 0,
        'connections': tenantGauges['connections'],
        'websockets': tenantGauges['websockets'],
        'tracked_ips': tenantTrackedIps,
      });
    }

    // Sort by requests descending
    tenantMetrics.sort((a, b) => (b['requests'] as int).compareTo(a['requests'] as int));

    final errorRate = totalRequests > 0 ? (totalErrors / totalRequests * 100) : 0.0;

    return Response.ok(
      jsonEncode({
        'total_requests': totalRequests,
        'total_errors': totalErrors,
        'error_rate': double.parse(errorRate.toStringAsFixed(2)),
        'active_connections': globalGauges['connections'],
        'active_websockets': globalGauges['websockets'],
        'tracked_ips': globalTrackedIps,
        'status_codes': statusCodes,
        'bytes_in': int.tryParse(bytesIn) ?? 0,
        'bytes_out': int.tryParse(bytesOut) ?? 0,
        'tenant_count': tenantIds.length,
        'tenants': tenantMetrics,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// Helper to get total requests for a tenant from single counter key
  Future<int> _getTenantTotalRequests(String tenantId) async {
    final count = await redisService.get('fh:tenant:$tenantId:metrics:requests') ?? '0';
    return int.tryParse(count) ?? 0;
  }

  /// GET /api/metrics/instances - Get active fh-client instances (super-admin only)
  ///
  /// Returns all active fh-client instances with their connection counts and heartbeat status.
  /// Instances are detected via their heartbeat keys (30s TTL, auto-expire when instance stops).
  Future<Response> getInstances(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    // Scan for all instance heartbeat keys
    // Pattern: fh:metrics:instance:*:heartbeat
    final heartbeatKeys = await redisService.scan('fh:metrics:instance:*:heartbeat');

    final instances = <Map<String, dynamic>>[];
    int totalConnections = 0;
    int totalWebsockets = 0;

    for (final heartbeatKey in heartbeatKeys) {
      // Extract instance UUID from key: fh:metrics:instance:{uuid}:heartbeat
      final parts = heartbeatKey.split(':');
      if (parts.length < 4) continue;
      final instanceId = parts[3];

      // Get heartbeat timestamp
      final heartbeatStr = await redisService.get(heartbeatKey);
      final heartbeat = int.tryParse(heartbeatStr ?? '0') ?? 0;

      // Get connection and websocket counts for this instance
      final connectionsStr = await redisService.get('fh:metrics:instance:$instanceId:connections');
      final websocketsStr = await redisService.get('fh:metrics:instance:$instanceId:websockets');
      final connections = int.tryParse(connectionsStr ?? '0') ?? 0;
      final websockets = int.tryParse(websocketsStr ?? '0') ?? 0;

      totalConnections += connections;
      totalWebsockets += websockets;

      // Calculate time since last heartbeat
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final secondsSinceHeartbeat = heartbeat > 0 ? now - heartbeat : -1;

      // Determine instance status based on heartbeat age
      // Heartbeats are sent every 100ms with 30s TTL
      // If heartbeat > 5s old, instance may be struggling
      // If heartbeat > 15s old, instance is likely unhealthy
      String status;
      if (secondsSinceHeartbeat < 0) {
        status = 'unknown';
      } else if (secondsSinceHeartbeat <= 5) {
        status = 'healthy';
      } else if (secondsSinceHeartbeat <= 15) {
        status = 'degraded';
      } else {
        status = 'unhealthy';
      }

      instances.add({
        'instance_id': instanceId,
        'connections': connections,
        'websockets': websockets,
        'last_heartbeat': heartbeat,
        'seconds_since_heartbeat': secondsSinceHeartbeat,
        'status': status,
      });
    }

    // Sort by connections descending (busiest instances first)
    instances.sort((a, b) => (b['connections'] as int).compareTo(a['connections'] as int));

    return Response.ok(
      jsonEncode({
        'instances': instances,
        'count': instances.length,
        'total_connections': totalConnections,
        'total_websockets': totalWebsockets,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// Aggregate connection/websocket gauges from per-instance keys
  /// fh-client writes per-instance gauges with 30s TTL, we need to sum all instances
  Future<Map<String, int>> _aggregateInstanceGauges(String pattern) async {
    final connKeys = await redisService.scan('$pattern:connections');
    if (connKeys.isEmpty) {
      return {'connections': 0, 'websockets': 0};
    }

    final wsKeys = connKeys.map((k) => k.replaceAll(':connections', ':websockets')).toList();
    final connValues = await redisService.mget(connKeys);
    final wsValues = await redisService.mget(wsKeys);

    int totalConnections = 0;
    int totalWebsockets = 0;

    for (final v in connValues) {
      totalConnections += int.tryParse(v ?? '0') ?? 0;
    }
    for (final v in wsValues) {
      totalWebsockets += int.tryParse(v ?? '0') ?? 0;
    }

    return {'connections': totalConnections, 'websockets': totalWebsockets};
  }
}
