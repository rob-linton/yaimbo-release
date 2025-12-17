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

    // Get current counters
    final requests = await redisService.hgetall('fh:metrics:tenant:$id:requests');
    final errors = await redisService.hgetall('fh:metrics:tenant:$id:errors');
    final latency = await redisService.hgetall('fh:metrics:tenant:$id:latency');
    final connections = await redisService.get('fh:metrics:tenant:$id:connections') ?? '0';
    final websockets = await redisService.get('fh:metrics:tenant:$id:websockets') ?? '0';

    // Calculate totals
    int totalRequests = 0;
    int totalErrors = 0;
    int totalLatency = 0;
    int latencyCount = 0;

    requests.forEach((_, v) {
      totalRequests += int.tryParse(v) ?? 0;
    });

    errors.forEach((_, v) {
      totalErrors += int.tryParse(v) ?? 0;
    });

    latency.forEach((k, v) {
      if (k.endsWith(':sum')) {
        totalLatency += int.tryParse(v) ?? 0;
      } else if (k.endsWith(':count')) {
        latencyCount += int.tryParse(v) ?? 0;
      }
    });

    final avgLatency = latencyCount > 0 ? totalLatency ~/ latencyCount : 0;
    final errorRate = totalRequests > 0 ? (totalErrors / totalRequests * 100) : 0.0;

    return Response.ok(
      jsonEncode({
        'total_requests': totalRequests,
        'total_errors': totalErrors,
        'error_rate': double.parse(errorRate.toStringAsFixed(2)),
        'avg_latency_ms': avgLatency,
        'active_connections': int.tryParse(connections) ?? 0,
        'active_websockets': int.tryParse(websockets) ?? 0,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/tenants/<id>/metrics/timeseries - Get time-series data
  Future<Response> getTimeSeries(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    final params = request.url.queryParameters;
    final metric = params['metric'] ?? 'requests';
    final period = params['period'] ?? '1h';

    // Calculate time range
    final now = DateTime.now();
    Duration duration;
    switch (period) {
      case '1h':
        duration = const Duration(hours: 1);
        break;
      case '6h':
        duration = const Duration(hours: 6);
        break;
      case '24h':
        duration = const Duration(hours: 24);
        break;
      case '7d':
        duration = const Duration(days: 7);
        break;
      default:
        duration = const Duration(hours: 1);
    }

    final startTime = now.subtract(duration).millisecondsSinceEpoch ~/ 1000;
    final endTime = now.millisecondsSinceEpoch ~/ 1000;

    // Get time-series data from sorted set
    final key = 'fh:metrics:tenant:$id:ts:$metric';
    final data = await redisService.zrangebyscore(
      key,
      startTime.toString(),
      endTime.toString(),
    );

    // Parse data points
    final points = data.map((entry) {
      final parts = entry.split(':');
      if (parts.length >= 2) {
        return {
          'timestamp': int.tryParse(parts[0]) ?? 0,
          'value': int.tryParse(parts[1]) ?? 0,
        };
      }
      return null;
    }).whereType<Map<String, int>>().toList();

    return Response.ok(
      jsonEncode({
        'metric': metric,
        'period': period,
        'start_time': startTime,
        'end_time': endTime,
        'points': points,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/tenants/<id>/metrics/routes - Get per-route metrics
  Future<Response> getRouteMetrics(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    final requests = await redisService.hgetall('fh:metrics:tenant:$id:requests');

    // Group by route
    final routes = <String, int>{};
    requests.forEach((k, v) {
      final count = int.tryParse(v) ?? 0;
      routes[k] = (routes[k] ?? 0) + count;
    });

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

  /// GET /api/tenants/<id>/metrics/errors - Get recent errors
  Future<Response> getErrors(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    final entries = await redisService.lrange('fh:metrics:tenant:$id:errors:log', 0, 49);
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

  /// DELETE /api/tenants/<id>/metrics - Delete tenant metrics
  Future<Response> deleteMetrics(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    // Find all metric keys for this tenant
    final keys = await redisService.scan('fh:metrics:tenant:$id:*');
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

    // Get global counters
    final requests = await redisService.hgetall('fh:metrics:global:requests');
    final errors = await redisService.hgetall('fh:metrics:global:errors');
    final connections = await redisService.get('fh:metrics:global:connections') ?? '0';
    final websockets = await redisService.get('fh:metrics:global:websockets') ?? '0';

    int totalRequests = 0;
    int totalErrors = 0;

    requests.forEach((_, v) {
      totalRequests += int.tryParse(v) ?? 0;
    });

    errors.forEach((_, v) {
      totalErrors += int.tryParse(v) ?? 0;
    });

    // Get tenant count
    final tenants = await redisService.smembers('fh:tenants');

    return Response.ok(
      jsonEncode({
        'total_requests': totalRequests,
        'total_errors': totalErrors,
        'active_connections': int.tryParse(connections) ?? 0,
        'active_websockets': int.tryParse(websockets) ?? 0,
        'tenant_count': tenants.length,
      }),
      headers: {'content-type': 'application/json'},
    );
  }
}
