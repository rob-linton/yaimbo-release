import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/api_client.dart';
import 'auth_provider.dart';

// Metrics summary data
class MetricsSummary {
  final int totalRequests;
  final int totalErrors;
  final double errorRate;
  final double avgLatencyMs;
  final int activeConnections;
  final int activeWebSockets;
  final Map<String, int> statusCodes;
  final int requestsDelta; // Change from previous period
  final double latencyDelta;

  const MetricsSummary({
    this.totalRequests = 0,
    this.totalErrors = 0,
    this.errorRate = 0.0,
    this.avgLatencyMs = 0.0,
    this.activeConnections = 0,
    this.activeWebSockets = 0,
    this.statusCodes = const {},
    this.requestsDelta = 0,
    this.latencyDelta = 0.0,
  });

  factory MetricsSummary.fromJson(Map<String, dynamic> json) {
    final statusCodes = <String, int>{};
    if (json['status_codes'] != null) {
      (json['status_codes'] as Map<String, dynamic>).forEach((key, value) {
        statusCodes[key] = value as int;
      });
    }

    return MetricsSummary(
      totalRequests: json['total_requests'] as int? ?? 0,
      totalErrors: json['total_errors'] as int? ?? 0,
      errorRate: (json['error_rate'] as num?)?.toDouble() ?? 0.0,
      avgLatencyMs: (json['avg_latency_ms'] as num?)?.toDouble() ?? 0.0,
      activeConnections: json['active_connections'] as int? ?? 0,
      activeWebSockets: json['active_websockets'] as int? ?? 0,
      statusCodes: statusCodes,
      requestsDelta: json['requests_delta'] as int? ?? 0,
      latencyDelta: (json['latency_delta'] as num?)?.toDouble() ?? 0.0,
    );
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
        (json['timestamp'] as int) * 1000,
      ),
      value: (json['value'] as num).toDouble(),
    );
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
      routeId: json['route_id'] as String? ?? '',
      path: json['path'] as String? ?? '/',
      requests: json['requests'] as int? ?? 0,
      errors: json['errors'] as int? ?? 0,
      avgLatencyMs: (json['avg_latency_ms'] as num?)?.toDouble() ?? 0.0,
    );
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
    return RecentError(
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        (json['timestamp'] as int? ?? 0) * 1000,
      ),
      routeId: json['route_id'] as String? ?? '',
      path: json['path'] as String? ?? '',
      statusCode: json['status_code'] as int? ?? 0,
      message: json['message'] as String? ?? '',
      upstream: json['upstream'] as String?,
    );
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
  final MetricsPeriod selectedPeriod;
  final bool isLoading;
  final String? error;
  final DateTime? lastUpdated;

  const MetricsState({
    this.summary,
    this.requestsTimeSeries = const [],
    this.latencyTimeSeries = const [],
    this.routeMetrics = const [],
    this.recentErrors = const [],
    this.selectedPeriod = MetricsPeriod.oneHour,
    this.isLoading = false,
    this.error,
    this.lastUpdated,
  });

  MetricsState copyWith({
    MetricsSummary? summary,
    List<TimeSeriesPoint>? requestsTimeSeries,
    List<TimeSeriesPoint>? latencyTimeSeries,
    List<RouteMetrics>? routeMetrics,
    List<RecentError>? recentErrors,
    MetricsPeriod? selectedPeriod,
    bool? isLoading,
    String? error,
    DateTime? lastUpdated,
  }) {
    return MetricsState(
      summary: summary ?? this.summary,
      requestsTimeSeries: requestsTimeSeries ?? this.requestsTimeSeries,
      latencyTimeSeries: latencyTimeSeries ?? this.latencyTimeSeries,
      routeMetrics: routeMetrics ?? this.routeMetrics,
      recentErrors: recentErrors ?? this.recentErrors,
      selectedPeriod: selectedPeriod ?? this.selectedPeriod,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      lastUpdated: lastUpdated ?? this.lastUpdated,
    );
  }
}

class MetricsNotifier extends StateNotifier<MetricsState> {
  final ApiClient apiClient;
  final String tenantId;
  Timer? _refreshTimer;

  MetricsNotifier(this.apiClient, this.tenantId) : super(const MetricsState());

  Future<void> loadAllMetrics() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      // Load all metrics in parallel
      final results = await Future.wait([
        apiClient.getMetricsSummary(tenantId),
        apiClient.getMetricsTimeSeries(tenantId, period: state.selectedPeriod.value),
        apiClient.getMetricsTimeSeries(tenantId, metric: 'latency', period: state.selectedPeriod.value),
        apiClient.getRouteMetrics(tenantId),
        apiClient.getRecentErrors(tenantId),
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

      state = state.copyWith(
        summary: summary,
        requestsTimeSeries: requestsSeries,
        latencyTimeSeries: latencySeries,
        routeMetrics: routes,
        recentErrors: errors,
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

  void startAutoRefresh({Duration interval = const Duration(seconds: 30)}) {
    stopAutoRefresh();
    _refreshTimer = Timer.periodic(interval, (_) {
      loadAllMetrics();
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
  return '${ms.toStringAsFixed(0)}ms';
}
