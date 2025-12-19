import 'dart:async';

import '../redis_service.dart';
import '../auth_service.dart';

/// Real-time metrics tick sent to WebSocket clients
class MetricsTick {
  final int timestamp;
  final double rps; // requests per second (delta-based)
  final double eps; // errors per second
  final int connections;
  final int websockets;
  final double avgLatencyMs;
  final double avgConnections; // computed: rps × (avgLatencyMs / 1000)
  final Map<String, int> statusCodes;
  final int bytesIn;
  final int bytesOut;
  final double liveRps;      // Direct RPS gauge from fh-client (Tier 0)
  final String metricsHealth; // "ok", "degraded", "overloaded"

  MetricsTick({
    required this.timestamp,
    required this.rps,
    required this.eps,
    required this.connections,
    required this.websockets,
    required this.avgLatencyMs,
    required this.avgConnections,
    required this.statusCodes,
    required this.bytesIn,
    required this.bytesOut,
    required this.liveRps,
    required this.metricsHealth,
  });

  /// Best available RPS value: prefers delta-based when healthy,
  /// falls back to liveRps when metrics are degraded or delta shows 0
  double get displayRps => (rps == 0 && liveRps > 0) ? liveRps : rps;

  /// Whether metrics collection is degraded (detailed metrics may be incomplete)
  bool get isDegraded => metricsHealth != 'ok';

  Map<String, dynamic> toJson() => {
        'type': 'tick',
        'ts': timestamp,
        'rps': rps,
        'eps': eps,
        'connections': connections,
        'websockets': websockets,
        'latency_ms': avgLatencyMs,
        'avg_connections': avgConnections,
        'status_codes': statusCodes,
        'bytes_in': bytesIn,
        'bytes_out': bytesOut,
        'live_rps': liveRps,
        'metrics_health': metricsHealth,
      };
}

/// Snapshot of previous metrics for delta calculation
class _MetricsSnapshot {
  final int totalRequests;
  final int totalErrors;
  final int latencySum;
  final int latencyCount;
  final Map<String, int> statusCodes;
  final int bytesIn;
  final int bytesOut;
  final int liveRps;        // Direct RPS gauge from fh-client
  final String healthStatus; // "ok", "degraded", or "overloaded"

  _MetricsSnapshot({
    required this.totalRequests,
    required this.totalErrors,
    required this.latencySum,
    required this.latencyCount,
    required this.statusCodes,
    required this.bytesIn,
    required this.bytesOut,
    required this.liveRps,
    required this.healthStatus,
  });
}

/// Manages real-time metrics streaming with per-tenant polling
class MetricsStreamService {
  final RedisService redisService;
  final AuthService authService;

  /// Per-tenant stream controllers for broadcasting
  final Map<String, StreamController<MetricsTick>> _tenantControllers = {};

  /// Per-tenant subscriber counts (reference counting)
  final Map<String, int> _subscriberCounts = {};

  /// Per-tenant polling timers
  final Map<String, Timer> _pollTimers = {};

  /// Per-tenant last snapshots for rate calculation
  final Map<String, _MetricsSnapshot> _lastSnapshots = {};

  /// Per-tenant last tick timestamp (to detect stale data)
  final Map<String, int> _lastTickTimes = {};

  /// Per-tenant last known avg latency (for when no new requests in interval)
  final Map<String, double> _lastAvgLatency = {};

  MetricsStreamService({
    required this.redisService,
    required this.authService,
  });

  /// Special tenant ID for global metrics (aggregated across all tenants)
  static const globalTenantId = '__global__';

  /// Subscribe to real-time metrics for a tenant
  /// Returns a stream of MetricsTick events
  Stream<MetricsTick> subscribe(String tenantId, AuthSession session) {
    // Validate access - global metrics require super admin
    if (tenantId == globalTenantId) {
      if (!session.isSuperAdmin) {
        throw Exception('Access denied: global metrics require super admin');
      }
    } else if (!session.isSuperAdmin && session.tenantId != tenantId) {
      throw Exception('Access denied to tenant $tenantId');
    }

    // Create controller if needed
    if (!_tenantControllers.containsKey(tenantId)) {
      _tenantControllers[tenantId] = StreamController<MetricsTick>.broadcast(
        onCancel: () => _onLastUnsubscribe(tenantId),
      );
    }

    // Increment subscriber count
    _subscriberCounts[tenantId] = (_subscriberCounts[tenantId] ?? 0) + 1;

    // Start polling if this is the first subscriber
    if (_subscriberCounts[tenantId] == 1) {
      _startPolling(tenantId);
    }

    return _tenantControllers[tenantId]!.stream;
  }

  /// Called when a subscriber disconnects
  void unsubscribe(String tenantId) {
    final count = _subscriberCounts[tenantId] ?? 0;
    if (count <= 1) {
      _subscriberCounts.remove(tenantId);
      _stopPolling(tenantId);
    } else {
      _subscriberCounts[tenantId] = count - 1;
    }
  }

  void _onLastUnsubscribe(String tenantId) {
    // Cleanup when no more listeners
    if (_subscriberCounts[tenantId] == 0) {
      _tenantControllers.remove(tenantId)?.close();
      _lastSnapshots.remove(tenantId);
      _lastTickTimes.remove(tenantId);
      _lastAvgLatency.remove(tenantId);
    }
  }

  void _startPolling(String tenantId) {
    // Cancel existing timer if any
    _pollTimers[tenantId]?.cancel();

    // Take initial snapshot for rate calculation
    final isGlobal = tenantId == globalTenantId;
    (isGlobal ? _fetchGlobalSnapshot() : _fetchSnapshot(tenantId)).then((snapshot) {
      _lastSnapshots[tenantId] = snapshot;
    });

    // Start 1-second polling
    _pollTimers[tenantId] = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _pollTenant(tenantId),
    );

    print('[MetricsStream] Started polling for tenant: $tenantId');
  }

  void _stopPolling(String tenantId) {
    _pollTimers[tenantId]?.cancel();
    _pollTimers.remove(tenantId);
    print('[MetricsStream] Stopped polling for tenant: $tenantId');
  }

  Future<void> _pollTenant(String tenantId) async {
    try {
      final controller = _tenantControllers[tenantId];
      if (controller == null || controller.isClosed) {
        _stopPolling(tenantId);
        return;
      }

      final isGlobal = tenantId == globalTenantId;
      final currentSnapshot = isGlobal
          ? await _fetchGlobalSnapshot()
          : await _fetchSnapshot(tenantId);
      final previousSnapshot = _lastSnapshots[tenantId];

      // Calculate rates (delta per second)
      double rps = 0;
      double eps = 0;
      double avgLatency = 0;

      if (previousSnapshot != null) {
        final requestDelta =
            currentSnapshot.totalRequests - previousSnapshot.totalRequests;
        final errorDelta =
            currentSnapshot.totalErrors - previousSnapshot.totalErrors;

        // Clamp to 0 - negative deltas can occur when metrics are reset/cleared
        // (e.g., start-test.sh clears Redis, causing current < previous)
        rps = requestDelta > 0 ? requestDelta.toDouble() : 0;
        eps = errorDelta > 0 ? errorDelta.toDouble() : 0;

        // Calculate current average latency (delta-based, like RPS)
        final latencySumDelta =
            currentSnapshot.latencySum - previousSnapshot.latencySum;
        final latencyCountDelta =
            currentSnapshot.latencyCount - previousSnapshot.latencyCount;

        if (latencyCountDelta > 0) {
          avgLatency = latencySumDelta / latencyCountDelta;
          _lastAvgLatency[tenantId] = avgLatency;
        } else {
          // No new requests - use last known value for UI continuity
          avgLatency = _lastAvgLatency[tenantId] ?? 0;
        }
      }

      // Fetch gauges (current values, not deltas)
      final gauges = isGlobal
          ? await _fetchGlobalGauges()
          : await _fetchGauges(tenantId);

      // Compute average connections using Little's Law: L = λ × W
      // avgConnections = rps × (avgLatency in seconds)
      final avgConnections = rps * (avgLatency / 1000.0);

      final tick = MetricsTick(
        timestamp: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        rps: rps,
        eps: eps,
        connections: gauges['connections'] ?? 0,
        websockets: gauges['websockets'] ?? 0,
        avgLatencyMs: avgLatency,
        avgConnections: avgConnections,
        statusCodes: currentSnapshot.statusCodes,
        bytesIn: currentSnapshot.bytesIn,
        bytesOut: currentSnapshot.bytesOut,
        liveRps: currentSnapshot.liveRps.toDouble(),
        metricsHealth: currentSnapshot.healthStatus,
      );

      // Update last snapshot
      _lastSnapshots[tenantId] = currentSnapshot;
      _lastTickTimes[tenantId] = tick.timestamp;

      // Broadcast to all subscribers
      controller.add(tick);
    } catch (e) {
      print('[MetricsStream] Error polling tenant $tenantId: $e');
    }
  }

  /// Fetch cumulative counters using MGET for efficiency
  Future<_MetricsSnapshot> _fetchSnapshot(String tenantId) async {
    final prefix = 'fh:tenant:$tenantId:metrics';

    // Build list of predictable keys
    final keys = [
      '$prefix:latency:sum',
      '$prefix:latency:count',
      '$prefix:errors:proxy',
      '$prefix:status:1xx',
      '$prefix:status:2xx',
      '$prefix:status:3xx',
      '$prefix:status:4xx',
      '$prefix:status:5xx',
      '$prefix:bytes:in',
      '$prefix:bytes:out',
      '$prefix:live:rps',      // Tier 0: Direct RPS gauge
      'fh:metrics:health',     // Tier 0: Health indicator (global)
    ];

    final values = await redisService.mget(keys);

    int parseOrZero(String? v) => int.tryParse(v ?? '') ?? 0;

    // Calculate total requests from status codes
    final status1xx = parseOrZero(values[3]);
    final status2xx = parseOrZero(values[4]);
    final status3xx = parseOrZero(values[5]);
    final status4xx = parseOrZero(values[6]);
    final status5xx = parseOrZero(values[7]);

    final totalRequests = status1xx + status2xx + status3xx + status4xx + status5xx;
    final totalErrors = status4xx + status5xx + parseOrZero(values[2]);

    return _MetricsSnapshot(
      totalRequests: totalRequests,
      totalErrors: totalErrors,
      latencySum: parseOrZero(values[0]),
      latencyCount: parseOrZero(values[1]),
      statusCodes: {
        '1xx': status1xx,
        '2xx': status2xx,
        '3xx': status3xx,
        '4xx': status4xx,
        '5xx': status5xx,
      },
      bytesIn: parseOrZero(values[8]),
      bytesOut: parseOrZero(values[9]),
      liveRps: parseOrZero(values[10]),
      healthStatus: values[11] ?? 'unknown',
    );
  }

  /// Fetch current gauge values (connections, websockets)
  Future<Map<String, int>> _fetchGauges(String tenantId) async {
    final prefix = 'fh:tenant:$tenantId:metrics';

    final keys = [
      '$prefix:connections',
      '$prefix:websockets',
    ];

    final values = await redisService.mget(keys);

    int parseOrZero(String? v) => int.tryParse(v ?? '') ?? 0;

    return {
      'connections': parseOrZero(values[0]),
      'websockets': parseOrZero(values[1]),
    };
  }

  /// Fetch cumulative counters for global metrics (aggregated across all tenants)
  Future<_MetricsSnapshot> _fetchGlobalSnapshot() async {
    final keys = [
      'fh:metrics:total:status:1xx',
      'fh:metrics:total:status:2xx',
      'fh:metrics:total:status:3xx',
      'fh:metrics:total:status:4xx',
      'fh:metrics:total:status:5xx',
      'fh:metrics:total:bytes:in',
      'fh:metrics:total:bytes:out',
      'fh:metrics:total:latency:sum',
      'fh:metrics:total:latency:count',
      'fh:metrics:total:errors',
      'fh:metrics:live:rps',    // Tier 0: Direct RPS gauge
      'fh:metrics:health',      // Tier 0: Health indicator
    ];

    final values = await redisService.mget(keys);
    int parseOrZero(String? v) => int.tryParse(v ?? '') ?? 0;

    final status1xx = parseOrZero(values[0]);
    final status2xx = parseOrZero(values[1]);
    final status3xx = parseOrZero(values[2]);
    final status4xx = parseOrZero(values[3]);
    final status5xx = parseOrZero(values[4]);
    final proxyErrors = parseOrZero(values[9]);

    return _MetricsSnapshot(
      totalRequests: status1xx + status2xx + status3xx + status4xx + status5xx,
      totalErrors: status4xx + status5xx + proxyErrors,
      latencySum: parseOrZero(values[7]),
      latencyCount: parseOrZero(values[8]),
      statusCodes: {
        '1xx': status1xx,
        '2xx': status2xx,
        '3xx': status3xx,
        '4xx': status4xx,
        '5xx': status5xx,
      },
      bytesIn: parseOrZero(values[5]),
      bytesOut: parseOrZero(values[6]),
      liveRps: parseOrZero(values[10]),
      healthStatus: values[11] ?? 'unknown',
    );
  }

  /// Fetch global gauge values (connections, websockets)
  Future<Map<String, int>> _fetchGlobalGauges() async {
    final values = await redisService.mget([
      'fh:metrics:total:connections',
      'fh:metrics:total:websockets',
    ]);
    int parseOrZero(String? v) => int.tryParse(v ?? '') ?? 0;
    return {
      'connections': parseOrZero(values[0]),
      'websockets': parseOrZero(values[1]),
    };
  }

  /// Get the last tick timestamp for a tenant (for stale detection)
  int? getLastTickTime(String tenantId) => _lastTickTimes[tenantId];

  /// Check if a tenant has active subscribers
  bool hasSubscribers(String tenantId) =>
      (_subscriberCounts[tenantId] ?? 0) > 0;

  /// Cleanup all resources
  void dispose() {
    for (final timer in _pollTimers.values) {
      timer.cancel();
    }
    _pollTimers.clear();

    for (final controller in _tenantControllers.values) {
      controller.close();
    }
    _tenantControllers.clear();

    _subscriberCounts.clear();
    _lastSnapshots.clear();
    _lastTickTimes.clear();
    _lastAvgLatency.clear();
  }
}
