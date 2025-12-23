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
  });

  /// RPS value for display (delta-based, always accurate)
  double get displayRps => rps;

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

  _MetricsSnapshot({
    required this.totalRequests,
    required this.totalErrors,
    required this.latencySum,
    required this.latencyCount,
    required this.statusCodes,
    required this.bytesIn,
    required this.bytesOut,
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

    // ignore: avoid_print
    print('[MetricsStream] Started polling for tenant: $tenantId');
  }

  void _stopPolling(String tenantId) {
    _pollTimers[tenantId]?.cancel();
    _pollTimers.remove(tenantId);
    // ignore: avoid_print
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
        // Note: fh-client stores latency in MICROSECONDS for sub-ms precision
        final latencySumDelta =
            currentSnapshot.latencySum - previousSnapshot.latencySum;
        final latencyCountDelta =
            currentSnapshot.latencyCount - previousSnapshot.latencyCount;

        if (latencyCountDelta > 0) {
          // Convert from microseconds to milliseconds
          avgLatency = latencySumDelta / latencyCountDelta / 1000.0;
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
      );

      // Update last snapshot
      _lastSnapshots[tenantId] = currentSnapshot;
      _lastTickTimes[tenantId] = tick.timestamp;

      // Broadcast to all subscribers
      controller.add(tick);
    } catch (e) {
      // ignore: avoid_print
      print('[MetricsStream] Error polling tenant $tenantId: $e');
    }
  }

  /// Fetch cumulative counters using MGET for efficiency
  Future<_MetricsSnapshot> _fetchSnapshot(String tenantId) async {
    final prefix = 'fh:tenant:$tenantId:metrics';

    // Build list of predictable keys
    final keys = [
      '$prefix:requests',       // 0: Total requests (dedicated counter)
      '$prefix:latency:sum',    // 1
      '$prefix:latency:count',  // 2
      '$prefix:errors:proxy',   // 3
      '$prefix:status:1xx',     // 4
      '$prefix:status:2xx',     // 5
      '$prefix:status:3xx',     // 6
      '$prefix:status:4xx',     // 7
      '$prefix:status:5xx',     // 8
      '$prefix:bytes:in',       // 9
      '$prefix:bytes:out',      // 10
    ];

    final values = await redisService.mget(keys);

    int parseOrZero(String? v) => int.tryParse(v ?? '') ?? 0;

    final status1xx = parseOrZero(values[4]);
    final status2xx = parseOrZero(values[5]);
    final status3xx = parseOrZero(values[6]);
    final status4xx = parseOrZero(values[7]);
    final status5xx = parseOrZero(values[8]);

    return _MetricsSnapshot(
      totalRequests: parseOrZero(values[0]),  // Read directly from requests key
      totalErrors: status4xx + status5xx + parseOrZero(values[3]),
      latencySum: parseOrZero(values[1]),
      latencyCount: parseOrZero(values[2]),
      statusCodes: {
        '1xx': status1xx,
        '2xx': status2xx,
        '3xx': status3xx,
        '4xx': status4xx,
        '5xx': status5xx,
      },
      bytesIn: parseOrZero(values[9]),
      bytesOut: parseOrZero(values[10]),
    );
  }

  /// Fetch current gauge values (connections, websockets) by aggregating all instances
  ///
  /// In multi-instance deployments, each fh-client instance writes its own gauge keys:
  ///   fh:tenant:{id}:metrics:instance:{uuid}:connections
  ///   fh:tenant:{id}:metrics:instance:{uuid}:websockets
  ///
  /// This method uses SCAN to find all instance keys and sums them up.
  /// Keys auto-expire after 30s when instances shut down.
  Future<Map<String, int>> _fetchGauges(String tenantId) async {
    return _fetchAggregatedGauges('fh:tenant:$tenantId:metrics:instance:*');
  }

  /// Aggregate gauge values from per-instance keys
  ///
  /// Uses SCAN to find all instance keys matching the pattern, then MGET to fetch
  /// all values, and finally sums them up.
  Future<Map<String, int>> _fetchAggregatedGauges(String instancePattern) async {
    // Find all connection keys for this pattern
    final connKeys = await redisService.scan('$instancePattern:connections');

    if (connKeys.isEmpty) {
      return {'connections': 0, 'websockets': 0};
    }

    // Build WebSocket keys from connection keys
    final wsKeys = connKeys.map((k) => k.replaceAll(':connections', ':websockets')).toList();

    // Fetch all values in two MGET calls
    final connValues = await redisService.mget(connKeys);
    final wsValues = await redisService.mget(wsKeys);

    int parseOrZero(String? v) => int.tryParse(v ?? '') ?? 0;

    // Sum all instance values
    int totalConnections = 0;
    int totalWebsockets = 0;

    for (final v in connValues) {
      totalConnections += parseOrZero(v);
    }
    for (final v in wsValues) {
      totalWebsockets += parseOrZero(v);
    }

    return {
      'connections': totalConnections,
      'websockets': totalWebsockets,
    };
  }

  /// Fetch cumulative counters for global metrics (aggregated across all tenants)
  Future<_MetricsSnapshot> _fetchGlobalSnapshot() async {
    final keys = [
      'fh:metrics:total:requests',      // 0: Total requests (dedicated counter)
      'fh:metrics:total:status:1xx',    // 1
      'fh:metrics:total:status:2xx',    // 2
      'fh:metrics:total:status:3xx',    // 3
      'fh:metrics:total:status:4xx',    // 4
      'fh:metrics:total:status:5xx',    // 5
      'fh:metrics:total:bytes:in',      // 6
      'fh:metrics:total:bytes:out',     // 7
      'fh:metrics:total:latency:sum',   // 8
      'fh:metrics:total:latency:count', // 9
      'fh:metrics:total:errors',        // 10
    ];

    final values = await redisService.mget(keys);
    int parseOrZero(String? v) => int.tryParse(v ?? '') ?? 0;

    final status1xx = parseOrZero(values[1]);
    final status2xx = parseOrZero(values[2]);
    final status3xx = parseOrZero(values[3]);
    final status4xx = parseOrZero(values[4]);
    final status5xx = parseOrZero(values[5]);
    final proxyErrors = parseOrZero(values[10]);

    return _MetricsSnapshot(
      totalRequests: parseOrZero(values[0]),  // Read directly from requests key
      totalErrors: status4xx + status5xx + proxyErrors,
      latencySum: parseOrZero(values[8]),
      latencyCount: parseOrZero(values[9]),
      statusCodes: {
        '1xx': status1xx,
        '2xx': status2xx,
        '3xx': status3xx,
        '4xx': status4xx,
        '5xx': status5xx,
      },
      bytesIn: parseOrZero(values[6]),
      bytesOut: parseOrZero(values[7]),
    );
  }

  /// Fetch global gauge values (connections, websockets) by aggregating all instances
  ///
  /// In multi-instance deployments, each fh-client instance writes its own gauge keys:
  ///   fh:metrics:instance:{uuid}:connections
  ///   fh:metrics:instance:{uuid}:websockets
  ///
  /// This method uses SCAN to find all instance keys and sums them up.
  /// Keys auto-expire after 30s when instances shut down.
  Future<Map<String, int>> _fetchGlobalGauges() async {
    return _fetchAggregatedGauges('fh:metrics:instance:*');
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
