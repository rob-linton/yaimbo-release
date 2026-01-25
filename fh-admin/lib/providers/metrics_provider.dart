import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/metrics_tick.dart';
import '../services/api_client.dart';
import '../services/metrics_stream_service.dart';
import '../utils/ring_buffer.dart';
import 'auth_provider.dart';

/// Special tenant ID for global metrics (aggregated across all tenants)
/// Only accessible to super admins
const globalMetricsTenantId = '__global__';

// Metrics summary data
class MetricsSummary {
  final int totalRequests;
  final int totalErrors;
  final double errorRate;
  final double avgLatencyMs;
  final int activeConnections;
  final int activeWebSockets;
  final int trackedIps;
  final Map<String, int> statusCodes;
  final Map<String, int> methods;
  final int bytesIn;
  final int bytesOut;
  final int proxyErrors;
  final int requestsDelta; // Change from previous period
  final double latencyDelta;

  const MetricsSummary({
    this.totalRequests = 0,
    this.totalErrors = 0,
    this.errorRate = 0.0,
    this.avgLatencyMs = 0.0,
    this.activeConnections = 0,
    this.activeWebSockets = 0,
    this.trackedIps = 0,
    this.statusCodes = const {},
    this.methods = const {},
    this.bytesIn = 0,
    this.bytesOut = 0,
    this.proxyErrors = 0,
    this.requestsDelta = 0,
    this.latencyDelta = 0.0,
  });

  factory MetricsSummary.fromJson(Map<String, dynamic> json) {
    final statusCodes = <String, int>{};
    if (json['status_codes'] != null) {
      (json['status_codes'] as Map<String, dynamic>).forEach((key, value) {
        statusCodes[key] = _toInt(value);
      });
    }

    final methods = <String, int>{};
    if (json['methods'] != null) {
      (json['methods'] as Map<String, dynamic>).forEach((key, value) {
        methods[key] = _toInt(value);
      });
    }

    return MetricsSummary(
      totalRequests: _toInt(json['total_requests']),
      totalErrors: _toInt(json['total_errors']),
      errorRate: _toDouble(json['error_rate']),
      avgLatencyMs: _toDouble(json['avg_latency_ms']),
      activeConnections: _toInt(json['active_connections']),
      activeWebSockets: _toInt(json['active_websockets']),
      trackedIps: _toInt(json['tracked_ips']),
      statusCodes: statusCodes,
      methods: methods,
      bytesIn: _toInt(json['bytes_in']),
      bytesOut: _toInt(json['bytes_out']),
      proxyErrors: _toInt(json['proxy_errors']),
      requestsDelta: _toInt(json['requests_delta']),
      latencyDelta: _toDouble(json['latency_delta']),
    );
  }

  // Helper to convert any value to int (handles strings from Redis)
  static int _toInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is double) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  // Helper to convert any value to double (handles strings from Redis)
  static double _toDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is double) return value;
    if (value is int) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? 0.0;
    return 0.0;
  }

  // Computed properties
  int get successfulRequests => totalRequests - totalErrors;
  double get successRate => totalRequests > 0 ? (successfulRequests / totalRequests) * 100 : 100.0;

  int get status2xx => statusCodes.entries
      .where((e) => e.key.startsWith('2'))
      .fold(0, (sum, e) => sum + e.value);
  int get status3xx => statusCodes.entries
      .where((e) => e.key.startsWith('3'))
      .fold(0, (sum, e) => sum + e.value);
  int get status4xx => statusCodes.entries
      .where((e) => e.key.startsWith('4'))
      .fold(0, (sum, e) => sum + e.value);
  int get status5xx => statusCodes.entries
      .where((e) => e.key.startsWith('5'))
      .fold(0, (sum, e) => sum + e.value);
}

// Time series data point
class TimeSeriesPoint {
  final DateTime timestamp;
  final double value;

  const TimeSeriesPoint({required this.timestamp, required this.value});

  factory TimeSeriesPoint.fromJson(Map<String, dynamic> json) {
    return TimeSeriesPoint(
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        _toInt(json['timestamp']) * 1000,
      ),
      value: _toDouble(json['value']),
    );
  }

  static int _toInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is double) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  static double _toDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is double) return value;
    if (value is int) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? 0.0;
    return 0.0;
  }
}

// Route metrics
class RouteMetrics {
  final String routeId;
  final String path;
  final int requests;
  final int errors;
  final double avgLatencyMs;

  const RouteMetrics({
    required this.routeId,
    required this.path,
    this.requests = 0,
    this.errors = 0,
    this.avgLatencyMs = 0.0,
  });

  factory RouteMetrics.fromJson(Map<String, dynamic> json) {
    return RouteMetrics(
      routeId: json['route_id'] as String? ?? json['route'] as String? ?? '',
      path: json['path'] as String? ?? '/',
      requests: _toInt(json['requests']),
      errors: _toInt(json['errors']),
      avgLatencyMs: _toDouble(json['avg_latency_ms']),
    );
  }

  static int _toInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is double) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  static double _toDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is double) return value;
    if (value is int) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? 0.0;
    return 0.0;
  }
}

// Bot metrics summary
class BotMetricsSummary {
  final int totalBlocks;
  final Map<String, int> byCategory;
  final List<BotBlockedIp> topIps;
  final List<BotBlockedPath> topPaths;

  const BotMetricsSummary({
    this.totalBlocks = 0,
    this.byCategory = const {},
    this.topIps = const [],
    this.topPaths = const [],
  });

  factory BotMetricsSummary.fromJson(Map<String, dynamic> json) {
    final byCategory = <String, int>{};
    if (json['by_category'] != null) {
      (json['by_category'] as Map<String, dynamic>).forEach((key, value) {
        byCategory[key] = _toInt(value);
      });
    }

    final topIps = <BotBlockedIp>[];
    if (json['top_ips'] != null) {
      for (final item in json['top_ips'] as List) {
        topIps.add(BotBlockedIp.fromJson(item as Map<String, dynamic>));
      }
    }

    final topPaths = <BotBlockedPath>[];
    if (json['top_paths'] != null) {
      for (final item in json['top_paths'] as List) {
        topPaths.add(BotBlockedPath.fromJson(item as Map<String, dynamic>));
      }
    }

    return BotMetricsSummary(
      totalBlocks: _toInt(json['total_blocks']),
      byCategory: byCategory,
      topIps: topIps,
      topPaths: topPaths,
    );
  }

  static int _toInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is double) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }
}

class BotBlockedIp {
  final String ip;
  final int count;

  const BotBlockedIp({required this.ip, required this.count});

  factory BotBlockedIp.fromJson(Map<String, dynamic> json) {
    return BotBlockedIp(
      ip: json['ip'] as String? ?? '',
      count: _toInt(json['count']),
    );
  }

  static int _toInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is double) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }
}

class BotBlockedPath {
  final String path;
  final int count;

  const BotBlockedPath({required this.path, required this.count});

  factory BotBlockedPath.fromJson(Map<String, dynamic> json) {
    return BotBlockedPath(
      path: json['path'] as String? ?? '',
      count: _toInt(json['count']),
    );
  }

  static int _toInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is double) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }
}

// WAF/CRS metrics summary
class WafMetricsSummary {
  final int totalBlocked;
  final int totalWarned;
  final Map<String, int> byCategory;
  final List<WafTopRule> topRules;
  final List<WafBlockedIp> topIps;
  final List<WafBlockedPath> topPaths;

  const WafMetricsSummary({
    this.totalBlocked = 0,
    this.totalWarned = 0,
    this.byCategory = const {},
    this.topRules = const [],
    this.topIps = const [],
    this.topPaths = const [],
  });

  factory WafMetricsSummary.fromJson(Map<String, dynamic> json) {
    final byCategory = <String, int>{};
    if (json['by_category'] != null) {
      (json['by_category'] as Map<String, dynamic>).forEach((key, value) {
        byCategory[key] = _toInt(value);
      });
    }

    final topRules = <WafTopRule>[];
    if (json['top_rules'] != null) {
      for (final item in json['top_rules'] as List) {
        if (item is List && item.length == 2) {
          topRules.add(WafTopRule(ruleId: item[0] as String, count: (item[1] as num).toInt()));
        } else if (item is Map<String, dynamic>) {
          topRules.add(WafTopRule.fromJson(item));
        }
      }
    }

    final topIps = <WafBlockedIp>[];
    if (json['top_ips'] != null) {
      for (final item in json['top_ips'] as List) {
        if (item is List && item.length == 2) {
          topIps.add(WafBlockedIp(ip: item[0] as String, count: (item[1] as num).toInt()));
        } else if (item is Map<String, dynamic>) {
          topIps.add(WafBlockedIp.fromJson(item));
        }
      }
    }

    final topPaths = <WafBlockedPath>[];
    if (json['top_paths'] != null) {
      for (final item in json['top_paths'] as List) {
        if (item is List && item.length == 2) {
          topPaths.add(WafBlockedPath(path: item[0] as String, count: (item[1] as num).toInt()));
        } else if (item is Map<String, dynamic>) {
          topPaths.add(WafBlockedPath.fromJson(item));
        }
      }
    }

    return WafMetricsSummary(
      totalBlocked: _toInt(json['total_blocked']),
      totalWarned: _toInt(json['total_warned']),
      byCategory: byCategory,
      topRules: topRules,
      topIps: topIps,
      topPaths: topPaths,
    );
  }

  /// Total WAF events (blocked + warned)
  int get totalEvents => totalBlocked + totalWarned;

  static int _toInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is double) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }
}

class WafTopRule {
  final String ruleId;
  final int count;

  const WafTopRule({required this.ruleId, required this.count});

  factory WafTopRule.fromJson(Map<String, dynamic> json) {
    return WafTopRule(
      ruleId: json['rule_id'] as String? ?? json['ruleId'] as String? ?? '',
      count: _toInt(json['count']),
    );
  }

  static int _toInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is double) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }
}

class WafBlockedIp {
  final String ip;
  final int count;

  const WafBlockedIp({required this.ip, required this.count});

  factory WafBlockedIp.fromJson(Map<String, dynamic> json) {
    return WafBlockedIp(
      ip: json['ip'] as String? ?? '',
      count: _toInt(json['count']),
    );
  }

  static int _toInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is double) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }
}

class WafBlockedPath {
  final String path;
  final int count;

  const WafBlockedPath({required this.path, required this.count});

  factory WafBlockedPath.fromJson(Map<String, dynamic> json) {
    return WafBlockedPath(
      path: json['path'] as String? ?? '',
      count: _toInt(json['count']),
    );
  }

  static int _toInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is double) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }
}

// Recent error
class RecentError {
  final DateTime timestamp;
  final String routeId;
  final String path;
  final int statusCode;
  final String message;
  final String? upstream;

  const RecentError({
    required this.timestamp,
    required this.routeId,
    required this.path,
    required this.statusCode,
    required this.message,
    this.upstream,
  });

  factory RecentError.fromJson(Map<String, dynamic> json) {
    // fh-client uses: ts, status, error, route_id, path, upstream
    return RecentError(
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        _toInt(json['ts']) * 1000,
      ),
      routeId: json['route_id'] as String? ?? '',
      path: json['path'] as String? ?? '',
      statusCode: _toInt(json['status']),
      message: json['error'] as String? ?? '',
      upstream: json['upstream'] as String?,
    );
  }

  static int _toInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is double) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }
}

// Time period for metrics
enum MetricsPeriod {
  oneHour('1h', '1 Hour'),
  sixHours('6h', '6 Hours'),
  twentyFourHours('24h', '24 Hours'),
  sevenDays('7d', '7 Days');

  final String value;
  final String label;
  const MetricsPeriod(this.value, this.label);
}

// Metrics state
class MetricsState {
  final MetricsSummary? summary;
  final List<TimeSeriesPoint> requestsTimeSeries;
  final List<TimeSeriesPoint> latencyTimeSeries;
  final List<RouteMetrics> routeMetrics;
  final List<RecentError> recentErrors;
  final BotMetricsSummary? botMetrics;
  final WafMetricsSummary? wafMetrics;
  final MetricsPeriod selectedPeriod;
  final bool isLoading;
  final String? error;
  final DateTime? lastUpdated;

  // Real-time streaming state
  final MetricsConnectionState connectionState;
  final MetricsTick? latestTick;
  final bool isStale;

  const MetricsState({
    this.summary,
    this.requestsTimeSeries = const [],
    this.latencyTimeSeries = const [],
    this.routeMetrics = const [],
    this.recentErrors = const [],
    this.botMetrics,
    this.wafMetrics,
    this.selectedPeriod = MetricsPeriod.oneHour,
    this.isLoading = false,
    this.error,
    this.lastUpdated,
    // Real-time defaults
    this.connectionState = MetricsConnectionState.disconnected,
    this.latestTick,
    this.isStale = true,
  });

  MetricsState copyWith({
    MetricsSummary? summary,
    List<TimeSeriesPoint>? requestsTimeSeries,
    List<TimeSeriesPoint>? latencyTimeSeries,
    List<RouteMetrics>? routeMetrics,
    List<RecentError>? recentErrors,
    BotMetricsSummary? botMetrics,
    WafMetricsSummary? wafMetrics,
    MetricsPeriod? selectedPeriod,
    bool? isLoading,
    String? error,
    DateTime? lastUpdated,
    // Real-time fields
    MetricsConnectionState? connectionState,
    MetricsTick? latestTick,
    bool? isStale,
  }) {
    return MetricsState(
      summary: summary ?? this.summary,
      requestsTimeSeries: requestsTimeSeries ?? this.requestsTimeSeries,
      latencyTimeSeries: latencyTimeSeries ?? this.latencyTimeSeries,
      routeMetrics: routeMetrics ?? this.routeMetrics,
      recentErrors: recentErrors ?? this.recentErrors,
      botMetrics: botMetrics ?? this.botMetrics,
      wafMetrics: wafMetrics ?? this.wafMetrics,
      selectedPeriod: selectedPeriod ?? this.selectedPeriod,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      lastUpdated: lastUpdated ?? this.lastUpdated,
      connectionState: connectionState ?? this.connectionState,
      latestTick: latestTick ?? this.latestTick,
      isStale: isStale ?? this.isStale,
    );
  }
}

class MetricsNotifier extends StateNotifier<MetricsState> {
  final ApiClient apiClient;
  final String tenantId;
  Timer? _refreshTimer;

  MetricsNotifier(this.apiClient, this.tenantId) : super(const MetricsState());

  Future<void> loadAllMetrics({bool silent = false}) async {
    // Only show loading state on initial load or manual refresh, not auto-refresh
    if (!silent) {
      state = state.copyWith(isLoading: true, error: null);
    }

    try {
      // Load all metrics in parallel
      final results = await Future.wait([
        apiClient.getMetricsSummary(tenantId),
        apiClient.getMetricsTimeSeries(tenantId, period: state.selectedPeriod.value),
        apiClient.getMetricsTimeSeries(tenantId, metric: 'latency', period: state.selectedPeriod.value),
        apiClient.getRouteMetrics(tenantId),
        apiClient.getRecentErrors(tenantId),
        apiClient.getBotMetricsSummary(tenantId),
        apiClient.getWafMetricsSummary(tenantId),
      ]);

      final summary = MetricsSummary.fromJson(results[0]);

      final requestsSeries = <TimeSeriesPoint>[];
      if (results[1]['data'] != null) {
        for (final item in results[1]['data'] as List) {
          requestsSeries.add(TimeSeriesPoint.fromJson(item as Map<String, dynamic>));
        }
      }

      final latencySeries = <TimeSeriesPoint>[];
      if (results[2]['data'] != null) {
        for (final item in results[2]['data'] as List) {
          latencySeries.add(TimeSeriesPoint.fromJson(item as Map<String, dynamic>));
        }
      }

      final routes = <RouteMetrics>[];
      if (results[3]['routes'] != null) {
        for (final item in results[3]['routes'] as List) {
          routes.add(RouteMetrics.fromJson(item as Map<String, dynamic>));
        }
      }

      final errors = <RecentError>[];
      if (results[4]['errors'] != null) {
        for (final item in results[4]['errors'] as List) {
          errors.add(RecentError.fromJson(item as Map<String, dynamic>));
        }
      }

      final botMetrics = BotMetricsSummary.fromJson(results[5]);
      final wafMetrics = WafMetricsSummary.fromJson(results[6]);

      state = state.copyWith(
        summary: summary,
        requestsTimeSeries: requestsSeries,
        latencyTimeSeries: latencySeries,
        routeMetrics: routes,
        recentErrors: errors,
        botMetrics: botMetrics,
        wafMetrics: wafMetrics,
        isLoading: false,
        lastUpdated: DateTime.now(),
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  void setPeriod(MetricsPeriod period) {
    if (period != state.selectedPeriod) {
      state = state.copyWith(selectedPeriod: period);
      loadAllMetrics();
    }
  }

  Future<int> resetMetrics() async {
    try {
      final result = await apiClient.deleteMetrics(tenantId);
      final keysDeleted = result['keys_deleted'] as int? ?? 0;
      // Reload metrics after reset
      await loadAllMetrics();
      return keysDeleted;
    } catch (e) {
      state = state.copyWith(error: 'Failed to reset metrics: $e');
      return -1;
    }
  }

  void startAutoRefresh({Duration interval = const Duration(seconds: 30)}) {
    stopAutoRefresh();
    _refreshTimer = Timer.periodic(interval, (_) {
      loadAllMetrics(silent: true);  // Don't show loading state during auto-refresh
    });
  }

  void stopAutoRefresh() {
    _refreshTimer?.cancel();
    _refreshTimer = null;
  }

  @override
  void dispose() {
    stopAutoRefresh();
    super.dispose();
  }
}

final metricsProvider = StateNotifierProvider.family<MetricsNotifier, MetricsState, String>(
  (ref, tenantId) {
    final apiClient = ref.watch(apiClientProvider);
    return MetricsNotifier(apiClient, tenantId);
  },
);

// Provider for formatted numbers
String formatNumber(num value) {
  if (value >= 1000000) {
    return '${(value / 1000000).toStringAsFixed(1)}M';
  } else if (value >= 1000) {
    return '${(value / 1000).toStringAsFixed(1)}K';
  }
  return value.toStringAsFixed(value is double ? 1 : 0);
}

String formatDuration(double ms) {
  if (ms >= 1000) {
    return '${(ms / 1000).toStringAsFixed(1)}s';
  }
  // Show 2 decimal places for sub-millisecond latencies
  if (ms < 1 && ms > 0) {
    return '${ms.toStringAsFixed(2)}ms';
  }
  return '${ms.toStringAsFixed(0)}ms';
}

String formatBytes(int bytes) {
  if (bytes >= 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  } else if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  } else if (bytes >= 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  return '$bytes B';
}

// Real-time metrics state for WebSocket streaming
class RealTimeMetricsState {
  final MetricsConnectionState connectionState;
  final RingBuffer<MetricsTick> tickBuffer;
  final MetricsTick? latestTick;
  final bool isStale;
  final DateTime? lastTickTime;

  RealTimeMetricsState({
    this.connectionState = MetricsConnectionState.disconnected,
    RingBuffer<MetricsTick>? tickBuffer,
    this.latestTick,
    this.isStale = true,
    this.lastTickTime,
  }) : tickBuffer = tickBuffer ?? RingBuffer<MetricsTick>(900); // 15 minutes of history

  RealTimeMetricsState copyWith({
    MetricsConnectionState? connectionState,
    RingBuffer<MetricsTick>? tickBuffer,
    MetricsTick? latestTick,
    bool? isStale,
    DateTime? lastTickTime,
  }) {
    return RealTimeMetricsState(
      connectionState: connectionState ?? this.connectionState,
      tickBuffer: tickBuffer ?? this.tickBuffer,
      latestTick: latestTick ?? this.latestTick,
      isStale: isStale ?? this.isStale,
      lastTickTime: lastTickTime ?? this.lastTickTime,
    );
  }

  // Convenience getters for chart data
  List<double> get rpsHistory => tickBuffer.extractDoubles((t) => t.displayRps);
  List<double> get epsHistory => tickBuffer.extractDoubles((t) => t.eps);
  List<double> get latencyHistory => tickBuffer.extractDoubles((t) => t.avgLatencyMs);
  List<double> get connectionsHistory => tickBuffer.extractDoubles((t) => t.connections.toDouble());
  List<double> get websocketsHistory => tickBuffer.extractDoubles((t) => t.websockets.toDouble());
}

class RealTimeMetricsNotifier extends StateNotifier<RealTimeMetricsState> {
  final String baseUrl;
  final String token;
  final String tenantId;

  MetricsStreamService? _streamService;
  StreamSubscription<MetricsTick>? _tickSubscription;
  StreamSubscription<MetricsConnectionState>? _stateSubscription;
  Timer? _staleCheckTimer;
  bool _disposed = false; // Our own flag to prevent race conditions

  RealTimeMetricsNotifier({
    required this.baseUrl,
    required this.token,
    required this.tenantId,
  }) : super(RealTimeMetricsState());

  /// Connect to the WebSocket and start receiving real-time metrics
  void connect() {
    if (_streamService != null) {
      return; // Already connected
    }

    _streamService = MetricsStreamService(
      baseUrl: baseUrl,
      token: token,
    );

    // Listen to connection state changes
    _stateSubscription = _streamService!.connectionStateStream.listen((connState) {
      // Use our own _disposed flag - more reliable than mounted for race conditions
      if (_disposed) return;
      state = state.copyWith(connectionState: connState);
    });

    // Connect and subscribe to metrics ticks
    _tickSubscription = _streamService!.connect(tenantId).listen(_onTick);

    // Start stale check timer
    _startStaleCheckTimer();
  }

  void _onTick(MetricsTick tick) {
    // Use our own _disposed flag - more reliable than mounted for race conditions
    if (_disposed) return;

    // Add tick to the ring buffer
    state.tickBuffer.add(tick);

    // Update state with latest tick
    state = state.copyWith(
      latestTick: tick,
      isStale: false,
      lastTickTime: DateTime.now(),
    );
  }

  void _startStaleCheckTimer() {
    _staleCheckTimer?.cancel();
    _staleCheckTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      // Use our own _disposed flag - more reliable than mounted for race conditions
      if (_disposed) return;

      if (state.lastTickTime != null) {
        final elapsed = DateTime.now().difference(state.lastTickTime!);
        final shouldBeStale = elapsed > MetricsStreamService.staleThreshold;
        if (shouldBeStale != state.isStale) {
          state = state.copyWith(isStale: shouldBeStale);
        }
      }
    });
  }

  /// Disconnect from the WebSocket
  void disconnect() {
    // Set disposed flag FIRST to prevent any queued stream callbacks from updating state
    // This is critical because stream events may already be queued in the microtask queue
    _disposed = true;

    _tickSubscription?.cancel();
    _tickSubscription = null;
    _stateSubscription?.cancel();
    _stateSubscription = null;
    _staleCheckTimer?.cancel();
    _staleCheckTimer = null;
    _streamService?.disconnect();
    _streamService = null;

    // Don't update state here - we're already disposed
  }

  /// Manually trigger a reconnection attempt
  void reconnect() {
    _streamService?.reconnect();
  }

  @override
  void dispose() {
    // Set disposed flag FIRST to prevent any pending callbacks from updating state
    _disposed = true;
    // Then cancel subscriptions
    _tickSubscription?.cancel();
    _tickSubscription = null;
    _stateSubscription?.cancel();
    _stateSubscription = null;
    _staleCheckTimer?.cancel();
    _staleCheckTimer = null;
    _streamService?.disconnect();
    _streamService = null;
    super.dispose();
  }
}

/// Provider for real-time metrics streaming
///
/// This provider uses autoDispose.family to automatically manage lifecycle:
/// - Auto-connects when first listener subscribes
/// - Auto-disconnects when all listeners are gone
/// - No manual connect()/disconnect() needed in widgets
///
/// Usage:
/// ```dart
/// final metricsState = ref.watch(realTimeMetricsProvider(tenantId));
/// // Connection is automatic - no need to call connect()
/// ```
final realTimeMetricsProvider = StateNotifierProvider.autoDispose.family<
    RealTimeMetricsNotifier, RealTimeMetricsState, String>(
  (ref, tenantId) {
    final apiClient = ref.watch(apiClientProvider);

    final notifier = RealTimeMetricsNotifier(
      baseUrl: apiClient.baseUrl,
      token: apiClient.token ?? '',
      tenantId: tenantId,
    );

    // Auto-connect when provider is created (first listener subscribes)
    notifier.connect();

    // Auto-disconnect when provider is disposed (no more listeners)
    ref.onDispose(() {
      notifier.disconnect();
    });

    return notifier;
  },
);

// Connection profile model for per-IP behavioral tracking
class ConnectionProfile {
  final String ip;
  final int requests;
  final int errors4xx;
  final int errors5xx;
  final int status2xx;
  final int status3xx;
  final int status4xx;
  final int status5xx;
  final int bytesIn;
  final int bytesOut;
  final String userAgent;
  final bool uaConsistent;
  final int uniqueUaCount;
  final bool isKnownBot;
  final int headerFingerprint;
  final double requestsPerMinute;
  final bool burstDetected;
  final List<Map<String, dynamic>> topRoutes;
  final int uniquePaths;
  final bool robotsTxtAccessed;
  final bool sitemapAccessed;
  final List<Map<String, dynamic>> topParams;
  final int uniqueParams;
  final List<String> headersSeen;
  final int headerCount;
  final bool unusualHeaders;
  final DateTime? firstSeen;
  final DateTime? lastSeen;
  // Block status
  final bool isBlocked;
  final String? blockReason;
  final DateTime? blockedAt;
  // Bot protection block tracking
  final int botBlockCount;
  final bool autoBlocked;
  final DateTime? expiresAt;
  // True if this IP only appears in bot blocks (no regular requests)
  final bool botBlockedOnly;
  // True if this IP is in the bot protection whitelist
  final bool isWhitelisted;
  // CRS/WAF block tracking
  final int crsBlockCount;
  final bool crsAutoBlocked;
  final String? lastCrsRule;
  final String? lastCrsCategory;
  // DoS protection block tracking
  final int dosBlockCount;
  final bool isDosBlocked;
  final String? dosBlockReason;
  final DateTime? dosBlockedAt;
  final int dosPenaltyLevel;
  final DateTime? dosExpiresAt;

  const ConnectionProfile({
    required this.ip,
    this.requests = 0,
    this.errors4xx = 0,
    this.errors5xx = 0,
    this.status2xx = 0,
    this.status3xx = 0,
    this.status4xx = 0,
    this.status5xx = 0,
    this.bytesIn = 0,
    this.bytesOut = 0,
    this.userAgent = '',
    this.uaConsistent = true,
    this.uniqueUaCount = 1,
    this.isKnownBot = false,
    this.headerFingerprint = 0,
    this.requestsPerMinute = 0.0,
    this.burstDetected = false,
    this.topRoutes = const [],
    this.uniquePaths = 0,
    this.robotsTxtAccessed = false,
    this.sitemapAccessed = false,
    this.topParams = const [],
    this.uniqueParams = 0,
    this.headersSeen = const [],
    this.headerCount = 0,
    this.unusualHeaders = false,
    this.firstSeen,
    this.lastSeen,
    this.isBlocked = false,
    this.blockReason,
    this.blockedAt,
    this.botBlockCount = 0,
    this.autoBlocked = false,
    this.expiresAt,
    this.botBlockedOnly = false,
    this.isWhitelisted = false,
    this.crsBlockCount = 0,
    this.crsAutoBlocked = false,
    this.lastCrsRule,
    this.lastCrsCategory,
    this.dosBlockCount = 0,
    this.isDosBlocked = false,
    this.dosBlockReason,
    this.dosBlockedAt,
    this.dosPenaltyLevel = 0,
    this.dosExpiresAt,
  });

  factory ConnectionProfile.fromJson(Map<String, dynamic> json) {
    return ConnectionProfile(
      ip: json['ip'] as String? ?? '',
      requests: _toInt(json['requests']),
      errors4xx: _toInt(json['errors_4xx']),
      errors5xx: _toInt(json['errors_5xx']),
      status2xx: _toInt(json['status_2xx']),
      status3xx: _toInt(json['status_3xx']),
      status4xx: _toInt(json['status_4xx']),
      status5xx: _toInt(json['status_5xx']),
      bytesIn: _toInt(json['bytes_in']),
      bytesOut: _toInt(json['bytes_out']),
      userAgent: json['user_agent'] as String? ?? '',
      uaConsistent: json['ua_consistent'] as bool? ?? true,
      uniqueUaCount: _toInt(json['unique_ua_count']),
      isKnownBot: json['is_known_bot'] as bool? ?? false,
      headerFingerprint: _toInt(json['header_fingerprint']),
      requestsPerMinute: _toDouble(json['requests_per_minute']),
      burstDetected: json['burst_detected'] as bool? ?? false,
      topRoutes: _toRoutesList(json['top_routes']),
      uniquePaths: _toInt(json['unique_paths']),
      robotsTxtAccessed: json['robots_txt_accessed'] as bool? ?? false,
      sitemapAccessed: json['sitemap_accessed'] as bool? ?? false,
      topParams: _toParamsList(json['top_params']),
      uniqueParams: _toInt(json['unique_params']),
      headersSeen: _toStringList(json['headers_seen']),
      headerCount: _toInt(json['header_count']),
      unusualHeaders: json['unusual_headers'] as bool? ?? false,
      firstSeen: _toDateTime(json['first_seen']),
      lastSeen: _toDateTime(json['last_seen']),
      isBlocked: json['is_blocked'] as bool? ?? false,
      blockReason: json['block_reason'] as String?,
      blockedAt: _toDateTime(json['blocked_at']),
      botBlockCount: _toInt(json['bot_block_count']),
      autoBlocked: json['auto_blocked'] as bool? ?? false,
      expiresAt: _toDateTime(json['expires_at']),
      botBlockedOnly: json['bot_blocked_only'] as bool? ?? false,
      isWhitelisted: json['is_whitelisted'] as bool? ?? false,
      crsBlockCount: _toInt(json['crs_block_count']),
      crsAutoBlocked: json['crs_auto_blocked'] as bool? ?? false,
      lastCrsRule: json['last_crs_rule'] as String?,
      lastCrsCategory: json['last_crs_category'] as String?,
      dosBlockCount: _toInt(json['dos_block_count']),
      isDosBlocked: json['is_dos_blocked'] as bool? ?? false,
      dosBlockReason: json['dos_block_reason'] as String?,
      dosBlockedAt: _toDateTime(json['dos_blocked_at']),
      dosPenaltyLevel: _toInt(json['dos_penalty_level']),
      dosExpiresAt: _toDateTime(json['dos_expires_at']),
    );
  }

  /// Create a copy with updated fields
  ///
  /// For nullable fields (blockReason, blockedAt, expiresAt), use the `clearXxx` flags
  /// to explicitly set them to null. The `??` operator alone cannot distinguish
  /// between "not provided" and "explicitly null".
  ConnectionProfile copyWith({
    bool? isBlocked,
    String? blockReason,
    DateTime? blockedAt,
    bool clearBlockReason = false,
    bool clearBlockedAt = false,
    int? botBlockCount,
    bool? autoBlocked,
    DateTime? expiresAt,
    bool clearExpiresAt = false,
    bool? botBlockedOnly,
  }) {
    return ConnectionProfile(
      ip: ip,
      requests: requests,
      errors4xx: errors4xx,
      errors5xx: errors5xx,
      status2xx: status2xx,
      status3xx: status3xx,
      status4xx: status4xx,
      status5xx: status5xx,
      bytesIn: bytesIn,
      bytesOut: bytesOut,
      userAgent: userAgent,
      uaConsistent: uaConsistent,
      uniqueUaCount: uniqueUaCount,
      isKnownBot: isKnownBot,
      headerFingerprint: headerFingerprint,
      requestsPerMinute: requestsPerMinute,
      burstDetected: burstDetected,
      topRoutes: topRoutes,
      uniquePaths: uniquePaths,
      robotsTxtAccessed: robotsTxtAccessed,
      sitemapAccessed: sitemapAccessed,
      topParams: topParams,
      uniqueParams: uniqueParams,
      headersSeen: headersSeen,
      headerCount: headerCount,
      unusualHeaders: unusualHeaders,
      firstSeen: firstSeen,
      lastSeen: lastSeen,
      isBlocked: isBlocked ?? this.isBlocked,
      blockReason: clearBlockReason ? null : (blockReason ?? this.blockReason),
      blockedAt: clearBlockedAt ? null : (blockedAt ?? this.blockedAt),
      botBlockCount: botBlockCount ?? this.botBlockCount,
      autoBlocked: autoBlocked ?? this.autoBlocked,
      expiresAt: clearExpiresAt ? null : (expiresAt ?? this.expiresAt),
      botBlockedOnly: botBlockedOnly ?? this.botBlockedOnly,
      isWhitelisted: isWhitelisted,
      crsBlockCount: crsBlockCount,
      crsAutoBlocked: crsAutoBlocked,
      lastCrsRule: lastCrsRule,
      lastCrsCategory: lastCrsCategory,
      dosBlockCount: dosBlockCount,
      isDosBlocked: isDosBlocked,
      dosBlockReason: dosBlockReason,
      dosBlockedAt: dosBlockedAt,
      dosPenaltyLevel: dosPenaltyLevel,
      dosExpiresAt: dosExpiresAt,
    );
  }

  static int _toInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is double) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  static double _toDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is double) return value;
    if (value is int) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? 0.0;
    return 0.0;
  }

  static List<Map<String, dynamic>> _toRoutesList(dynamic value) {
    if (value == null) return [];
    if (value is! List) return [];
    return value.map((e) => e as Map<String, dynamic>).toList();
  }

  static List<Map<String, dynamic>> _toParamsList(dynamic value) {
    if (value == null) return [];
    if (value is! List) return [];
    return value.map((e) => e as Map<String, dynamic>).toList();
  }

  static List<String> _toStringList(dynamic value) {
    if (value == null) return [];
    if (value is! List) return [];
    return value.map((e) => e.toString()).toList();
  }

  static DateTime? _toDateTime(dynamic value) {
    if (value == null) return null;
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value * 1000);
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  // Computed properties
  int get totalErrors => errors4xx + errors5xx;
  double get errorRate => requests > 0 ? (totalErrors / requests) * 100 : 0.0;

  // Bot detection heuristics - header fingerprint bitfield
  // Bit 0: Accept-Language, Bit 1: Accept-Encoding, Bit 2: Referer
  // Bit 3: Cookie, Bit 4: DNT, Bit 5: Sec-Fetch-*, Bit 6: Origin
  bool get hasAcceptLanguage => (headerFingerprint & 0x01) != 0;
  bool get hasAcceptEncoding => (headerFingerprint & 0x02) != 0;
  bool get hasReferer => (headerFingerprint & 0x04) != 0;
  bool get hasCookie => (headerFingerprint & 0x08) != 0;
  bool get hasDNT => (headerFingerprint & 0x10) != 0;
  bool get hasSecFetch => (headerFingerprint & 0x20) != 0;
  bool get hasOrigin => (headerFingerprint & 0x40) != 0;

  // Browser score - count of typical browser headers present (out of 7)
  int get browserHeaderScore {
    int score = 0;
    if (hasAcceptLanguage) score++;
    if (hasAcceptEncoding) score++;
    if (hasReferer) score++;
    if (hasCookie) score++;
    if (hasDNT) score++;
    if (hasSecFetch) score++;
    if (hasOrigin) score++;
    return score;
  }

  // Suspicion indicators
  bool get isSuspiciousUA => !uaConsistent || uniqueUaCount > 1;
  bool get isSuspiciousBehavior => !hasAcceptLanguage || burstDetected || errorRate > 10;
  bool get isLikelyBot => isKnownBot || isSuspiciousBehavior || isSuspiciousUA;
}

// Connections state for per-IP metrics
class ConnectionsState {
  final List<ConnectionProfile> connections;
  final int totalTracked;
  final int totalFiltered;  // Total after filtering (for pagination)
  final String sortBy;
  final bool isLoading;
  final bool isLoadingMore;  // Loading more for infinite scroll
  final bool hasMore;  // Whether more data is available
  final String? error;
  // Bot protection auto-block configuration
  final String autoBlockMode;  // 'off', 'warn', or 'block'
  final int autoBlockThreshold;
  // CRS/WAF auto-block configuration
  final String crsAutoBlockMode;  // 'off', 'warn', or 'block'
  final int crsAutoBlockThreshold;
  // DoS protection auto-block configuration
  final String dosAutoBlockMode;  // 'off', 'warn', 'throttle', or 'block'
  final int dosAutoBlockThreshold;

  const ConnectionsState({
    this.connections = const [],
    this.totalTracked = 0,
    this.totalFiltered = 0,
    this.sortBy = 'recent',
    this.isLoading = false,
    this.isLoadingMore = false,
    this.hasMore = false,
    this.error,
    this.autoBlockMode = 'off',
    this.autoBlockThreshold = 25,
    this.crsAutoBlockMode = 'off',
    this.crsAutoBlockThreshold = 5,
    this.dosAutoBlockMode = 'off',
    this.dosAutoBlockThreshold = 5,
  });

  /// Whether bot auto-blocking is active (warn or block mode)
  bool get autoBlockEnabled => autoBlockMode != 'off';

  /// Whether bot auto-block is in warn-only mode (monitor but don't block)
  bool get isWarnMode => autoBlockMode == 'warn';

  /// Whether bot auto-block is actively blocking
  bool get isBlockMode => autoBlockMode == 'block';

  /// Whether CRS auto-blocking is active (warn or block mode)
  bool get crsAutoBlockEnabled => crsAutoBlockMode != 'off';

  /// Whether CRS auto-block is in warn-only mode
  bool get isCrsWarnMode => crsAutoBlockMode == 'warn';

  /// Whether CRS auto-block is actively blocking
  bool get isCrsBlockMode => crsAutoBlockMode == 'block';

  /// Whether DoS auto-blocking is active (warn, throttle, or block mode)
  bool get dosAutoBlockEnabled => dosAutoBlockMode != 'off';

  /// Whether DoS auto-block is in warn-only mode
  bool get isDosWarnMode => dosAutoBlockMode == 'warn';

  /// Whether DoS auto-block is in throttle mode
  bool get isDosThrottleMode => dosAutoBlockMode == 'throttle';

  /// Whether DoS auto-block is actively blocking
  bool get isDosBlockMode => dosAutoBlockMode == 'block';

  ConnectionsState copyWith({
    List<ConnectionProfile>? connections,
    int? totalTracked,
    int? totalFiltered,
    String? sortBy,
    bool? isLoading,
    bool? isLoadingMore,
    bool? hasMore,
    String? error,
    String? autoBlockMode,
    int? autoBlockThreshold,
    String? crsAutoBlockMode,
    int? crsAutoBlockThreshold,
    String? dosAutoBlockMode,
    int? dosAutoBlockThreshold,
  }) {
    return ConnectionsState(
      connections: connections ?? this.connections,
      totalTracked: totalTracked ?? this.totalTracked,
      totalFiltered: totalFiltered ?? this.totalFiltered,
      sortBy: sortBy ?? this.sortBy,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      hasMore: hasMore ?? this.hasMore,
      error: error,
      autoBlockMode: autoBlockMode ?? this.autoBlockMode,
      autoBlockThreshold: autoBlockThreshold ?? this.autoBlockThreshold,
      crsAutoBlockMode: crsAutoBlockMode ?? this.crsAutoBlockMode,
      crsAutoBlockThreshold: crsAutoBlockThreshold ?? this.crsAutoBlockThreshold,
      dosAutoBlockMode: dosAutoBlockMode ?? this.dosAutoBlockMode,
      dosAutoBlockThreshold: dosAutoBlockThreshold ?? this.dosAutoBlockThreshold,
    );
  }
}

class ConnectionsNotifier extends StateNotifier<ConnectionsState> {
  final ApiClient apiClient;
  final String tenantId;
  Timer? _refreshTimer;
  bool _isRefreshing = false;

  ConnectionsNotifier(this.apiClient, this.tenantId) : super(const ConnectionsState());

  /// Load connections with support for silent refresh and pagination
  ///
  /// - [limit]: Number of connections to fetch
  /// - [sortBy]: Sort order ('recent', 'requests', 'errors', 'botBlocks')
  /// - [silent]: If true, don't show loading indicator (for auto-refresh)
  /// - [append]: If true, append to existing list (for infinite scroll)
  Future<void> loadConnections({
    int limit = 50,
    String? sortBy,
    bool silent = false,
    bool append = false,
  }) async {
    final sort = sortBy ?? state.sortBy;
    final offset = append ? state.connections.length : 0;

    // Update state based on load type
    if (!silent) {
      if (append) {
        state = state.copyWith(isLoadingMore: true, error: null);
      } else {
        state = state.copyWith(isLoading: true, error: null, sortBy: sort);
      }
    }

    try {
      final result = await apiClient.getConnections(
        tenantId,
        limit: limit,
        offset: offset,
        sortBy: sort,
      );

      final newConnections = <ConnectionProfile>[];
      if (result['connections'] != null) {
        for (final item in result['connections'] as List) {
          newConnections.add(ConnectionProfile.fromJson(item as Map<String, dynamic>));
        }
      }

      // Merge or replace connections
      final connections = append
          ? [...state.connections, ...newConnections]
          : newConnections;

      state = state.copyWith(
        connections: connections,
        totalTracked: result['total_tracked'] as int? ?? 0,
        totalFiltered: result['total_filtered'] as int? ?? 0,
        hasMore: result['has_more'] as bool? ?? false,
        autoBlockMode: result['auto_block_mode'] as String? ?? 'off',
        autoBlockThreshold: result['auto_block_threshold'] as int? ?? 25,
        crsAutoBlockMode: result['crs_auto_block_mode'] as String? ?? 'off',
        crsAutoBlockThreshold: result['crs_auto_block_threshold'] as int? ?? 5,
        dosAutoBlockMode: result['dos_auto_block_mode'] as String? ?? 'off',
        dosAutoBlockThreshold: result['dos_auto_block_threshold'] as int? ?? 5,
        isLoading: false,
        isLoadingMore: false,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        isLoadingMore: false,
        error: e.toString(),
      );
    }
  }

  /// Load more connections for infinite scroll
  Future<void> loadMore() async {
    // Skip if already loading or no more data
    if (state.isLoadingMore || !state.hasMore || _isRefreshing) return;
    await loadConnections(append: true);
  }

  /// Start auto-refresh polling
  void startAutoRefresh({Duration interval = const Duration(seconds: 3)}) {
    stopAutoRefresh();
    _refreshTimer = Timer.periodic(interval, (_) => _silentRefresh());
  }

  /// Stop auto-refresh polling
  void stopAutoRefresh() {
    _refreshTimer?.cancel();
    _refreshTimer = null;
  }

  /// Silent refresh - fetch current data without UI flash
  Future<void> _silentRefresh() async {
    // Skip if already loading more (user scrolling) or another refresh in progress
    if (state.isLoadingMore || _isRefreshing) return;

    _isRefreshing = true;
    try {
      // Refresh the same count we already have to preserve scroll position
      final currentCount = state.connections.length;
      await loadConnections(
        limit: currentCount > 0 ? currentCount : 50,
        silent: true,
      );
    } finally {
      _isRefreshing = false;
    }
  }

  void setSortBy(String sortBy) {
    if (sortBy != state.sortBy) {
      loadConnections(sortBy: sortBy);
    }
  }

  @override
  void dispose() {
    stopAutoRefresh();
    super.dispose();
  }

  /// Block an IP with optional reason
  Future<bool> blockIp(String ip, {String? reason}) async {
    try {
      await apiClient.blockIp(tenantId, ip, reason: reason);

      // Update local state
      final connections = state.connections.map((c) {
        if (c.ip == ip) {
          return c.copyWith(
            isBlocked: true,
            blockReason: reason,
            blockedAt: DateTime.now(),
          );
        }
        return c;
      }).toList();

      state = state.copyWith(connections: connections);
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  /// Unblock an IP
  Future<bool> unblockIp(String ip) async {
    try {
      await apiClient.unblockIp(tenantId, ip);

      // Update local state - use clearXxx flags to null out the fields
      final connections = state.connections.map((c) {
        if (c.ip == ip) {
          return c.copyWith(
            isBlocked: false,
            clearBlockReason: true,
            clearBlockedAt: true,
          );
        }
        return c;
      }).toList();

      state = state.copyWith(connections: connections);
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }
}

final connectionsProvider = StateNotifierProvider.family<ConnectionsNotifier, ConnectionsState, String>(
  (ref, tenantId) {
    final apiClient = ref.watch(apiClientProvider);
    return ConnectionsNotifier(apiClient, tenantId);
  },
);
