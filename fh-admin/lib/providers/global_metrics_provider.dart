import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/api_client.dart';
import 'auth_provider.dart';

// Global metrics summary data (super-admin only)
class GlobalMetricsSummary {
  final int totalRequests;
  final int totalErrors;
  final double errorRate;
  final int activeConnections;
  final int activeWebSockets;
  final int trackedIps;
  final Map<String, int> statusCodes;
  final int bytesIn;
  final int bytesOut;
  final int tenantCount;
  final List<TenantMetricsSummary> tenants;

  const GlobalMetricsSummary({
    this.totalRequests = 0,
    this.totalErrors = 0,
    this.errorRate = 0.0,
    this.activeConnections = 0,
    this.activeWebSockets = 0,
    this.trackedIps = 0,
    this.statusCodes = const {},
    this.bytesIn = 0,
    this.bytesOut = 0,
    this.tenantCount = 0,
    this.tenants = const [],
  });

  factory GlobalMetricsSummary.fromJson(Map<String, dynamic> json) {
    final statusCodes = <String, int>{};
    if (json['status_codes'] != null) {
      (json['status_codes'] as Map<String, dynamic>).forEach((key, value) {
        statusCodes[key] = _toInt(value);
      });
    }

    final tenants = <TenantMetricsSummary>[];
    if (json['tenants'] != null) {
      for (final item in json['tenants'] as List) {
        tenants.add(TenantMetricsSummary.fromJson(item as Map<String, dynamic>));
      }
    }

    return GlobalMetricsSummary(
      totalRequests: _toInt(json['total_requests']),
      totalErrors: _toInt(json['total_errors']),
      errorRate: _toDouble(json['error_rate']),
      activeConnections: _toInt(json['active_connections']),
      activeWebSockets: _toInt(json['active_websockets']),
      trackedIps: _toInt(json['tracked_ips']),
      statusCodes: statusCodes,
      bytesIn: _toInt(json['bytes_in']),
      bytesOut: _toInt(json['bytes_out']),
      tenantCount: _toInt(json['tenant_count']),
      tenants: tenants,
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

  // Computed properties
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

// Per-tenant metrics summary within global view
class TenantMetricsSummary {
  final String tenantId;
  final int requests;
  final int errors;
  final int connections;
  final int websockets;
  final int trackedIps;

  const TenantMetricsSummary({
    required this.tenantId,
    this.requests = 0,
    this.errors = 0,
    this.connections = 0,
    this.websockets = 0,
    this.trackedIps = 0,
  });

  factory TenantMetricsSummary.fromJson(Map<String, dynamic> json) {
    return TenantMetricsSummary(
      tenantId: json['tenant_id'] as String? ?? '',
      requests: _toInt(json['requests']),
      errors: _toInt(json['errors']),
      connections: _toInt(json['connections']),
      websockets: _toInt(json['websockets']),
      trackedIps: _toInt(json['tracked_ips']),
    );
  }

  static int _toInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is double) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  double get errorRate => requests > 0 ? (errors / requests * 100) : 0.0;
}

// Global metrics state
class GlobalMetricsState {
  final GlobalMetricsSummary? summary;
  final bool isLoading;
  final String? error;
  final DateTime? lastUpdated;

  const GlobalMetricsState({
    this.summary,
    this.isLoading = false,
    this.error,
    this.lastUpdated,
  });

  GlobalMetricsState copyWith({
    GlobalMetricsSummary? summary,
    bool? isLoading,
    String? error,
    DateTime? lastUpdated,
  }) {
    return GlobalMetricsState(
      summary: summary ?? this.summary,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      lastUpdated: lastUpdated ?? this.lastUpdated,
    );
  }
}

class GlobalMetricsNotifier extends StateNotifier<GlobalMetricsState> {
  final ApiClient apiClient;
  Timer? _refreshTimer;

  GlobalMetricsNotifier(this.apiClient) : super(const GlobalMetricsState());

  Future<void> loadMetrics({bool silent = false}) async {
    if (!silent) {
      state = state.copyWith(isLoading: true, error: null);
    }

    try {
      final result = await apiClient.getGlobalMetrics();
      final summary = GlobalMetricsSummary.fromJson(result);

      state = state.copyWith(
        summary: summary,
        isLoading: false,
        lastUpdated: DateTime.now(),
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  void startAutoRefresh({Duration interval = const Duration(seconds: 30)}) {
    stopAutoRefresh();
    _refreshTimer = Timer.periodic(interval, (_) {
      loadMetrics(silent: true);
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

final globalMetricsProvider = StateNotifierProvider<GlobalMetricsNotifier, GlobalMetricsState>(
  (ref) {
    final apiClient = ref.watch(apiClientProvider);
    return GlobalMetricsNotifier(apiClient);
  },
);
