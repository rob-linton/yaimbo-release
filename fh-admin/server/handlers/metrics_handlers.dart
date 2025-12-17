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

  /// GET /api/tenants/<id>/metrics/summary - Get metrics summary
  Future<Response> getSummary(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    // Get connection/websocket gauges (correct key paths matching fh-client)
    final connections = await redisService.get('fh:tenant:$id:metrics:connections') ?? '0';
    final websockets = await redisService.get('fh:tenant:$id:metrics:websockets') ?? '0';

    // Get latency from two separate STRING keys
    final latencySum = await redisService.get('fh:tenant:$id:metrics:latency:sum') ?? '0';
    final latencyCountStr = await redisService.get('fh:tenant:$id:metrics:latency:count') ?? '0';
    final totalLatency = int.tryParse(latencySum) ?? 0;
    final latencyCount = int.tryParse(latencyCountStr) ?? 0;

    // Get request counts by scanning per-route keys
    final requestKeys = await redisService.scan('fh:tenant:$id:metrics:requests:*');
    int totalRequests = 0;
    for (final key in requestKeys) {
      final count = await redisService.get(key) ?? '0';
      totalRequests += int.tryParse(count) ?? 0;
    }

    // Get full status code distribution (1xx, 2xx, 3xx, 4xx, 5xx)
    final statusCodes = <String, int>{};
    for (final bucket in ['1xx', '2xx', '3xx', '4xx', '5xx']) {
      final count = await redisService.get('fh:tenant:$id:metrics:status:$bucket') ?? '0';
      statusCodes[bucket] = int.tryParse(count) ?? 0;
    }
    final totalErrors = statusCodes['5xx'] ?? 0;

    // Get method distribution
    final methods = <String, int>{};
    for (final method in ['GET', 'POST', 'PUT', 'DELETE', 'PATCH', 'OPTIONS', 'HEAD']) {
      final count = await redisService.get('fh:tenant:$id:metrics:method:$method') ?? '0';
      methods[method] = int.tryParse(count) ?? 0;
    }

    // Get bytes in/out
    final bytesIn = await redisService.get('fh:tenant:$id:metrics:bytes:in') ?? '0';
    final bytesOut = await redisService.get('fh:tenant:$id:metrics:bytes:out') ?? '0';

    // Get proxy errors (distinct from upstream 5xx)
    final proxyErrors = await redisService.get('fh:tenant:$id:metrics:errors:proxy') ?? '0';

    final avgLatency = latencyCount > 0 ? totalLatency ~/ latencyCount : 0;
    final errorRate = totalRequests > 0 ? (totalErrors / totalRequests * 100) : 0.0;

    // Calculate deltas by comparing to previous snapshot
    final prevRequestsStr = await redisService.get('fh:tenant:$id:metrics:prev:requests') ?? '0';
    final prevLatencyStr = await redisService.get('fh:tenant:$id:metrics:prev:latency') ?? '0';
    final prevRequests = int.tryParse(prevRequestsStr) ?? 0;
    final prevLatency = int.tryParse(prevLatencyStr) ?? 0;

    final requestsDelta = totalRequests - prevRequests;
    final latencyDelta = avgLatency - prevLatency;

    // Store current values as "previous" for next delta calculation
    await redisService.set('fh:tenant:$id:metrics:prev:requests', totalRequests.toString());
    await redisService.set('fh:tenant:$id:metrics:prev:latency', avgLatency.toString());

    return Response.ok(
      jsonEncode({
        'total_requests': totalRequests,
        'total_errors': totalErrors,
        'error_rate': double.parse(errorRate.toStringAsFixed(2)),
        'avg_latency_ms': avgLatency,
        'active_connections': int.tryParse(connections) ?? 0,
        'active_websockets': int.tryParse(websockets) ?? 0,
        'status_codes': statusCodes,
        'methods': methods,
        'bytes_in': int.tryParse(bytesIn) ?? 0,
        'bytes_out': int.tryParse(bytesOut) ?? 0,
        'proxy_errors': int.tryParse(proxyErrors) ?? 0,
        'requests_delta': requestsDelta,
        'latency_delta': latencyDelta,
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
  Future<Response> getRouteMetrics(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    // Scan for per-route request keys (fh-client uses separate STRING key per route)
    // Key pattern: fh:tenant:{id}:metrics:requests:{route_id}
    final keys = await redisService.scan('fh:tenant:$id:metrics:requests:*');

    // Extract route ID from key and get count
    final routes = <String, int>{};
    for (final key in keys) {
      // Extract route_id from end of key (after "requests:")
      final parts = key.split(':');
      final routeId = parts.last;
      final count = await redisService.get(key) ?? '0';
      routes[routeId] = int.tryParse(count) ?? 0;
    }

    // Sort by count descending
    final sorted = routes.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return Response.ok(
      jsonEncode({
        'routes': sorted.map((e) => {'route': e.key, 'requests': e.value}).toList(),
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
    final connections = await redisService.get('fh:metrics:total:connections') ?? '0';
    final websockets = await redisService.get('fh:metrics:total:websockets') ?? '0';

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

    for (final tenantId in tenantIds) {
      // Get each tenant's quick summary
      final tenantRequests = await _getTenantTotalRequests(tenantId);
      final tenantConn = await redisService.get('fh:tenant:$tenantId:metrics:connections') ?? '0';
      final tenantWs = await redisService.get('fh:tenant:$tenantId:metrics:websockets') ?? '0';
      final tenant5xx = await redisService.get('fh:tenant:$tenantId:metrics:status:5xx') ?? '0';

      tenantMetrics.add({
        'tenant_id': tenantId,
        'requests': tenantRequests,
        'errors': int.tryParse(tenant5xx) ?? 0,
        'connections': int.tryParse(tenantConn) ?? 0,
        'websockets': int.tryParse(tenantWs) ?? 0,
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
        'active_connections': int.tryParse(connections) ?? 0,
        'active_websockets': int.tryParse(websockets) ?? 0,
        'status_codes': statusCodes,
        'bytes_in': int.tryParse(bytesIn) ?? 0,
        'bytes_out': int.tryParse(bytesOut) ?? 0,
        'tenant_count': tenantIds.length,
        'tenants': tenantMetrics,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// Helper to get total requests for a tenant by summing per-route keys
  Future<int> _getTenantTotalRequests(String tenantId) async {
    final keys = await redisService.scan('fh:tenant:$tenantId:metrics:requests:*');
    int total = 0;
    for (final key in keys) {
      final count = await redisService.get(key) ?? '0';
      total += int.tryParse(count) ?? 0;
    }
    return total;
  }
}
