import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/tenant.dart';
import '../services/api_client.dart';
import 'auth_provider.dart';

// Route list state (for a specific tenant)
class RouteListState {
  final String tenantId;
  final List<TenantRoute> routes;
  final bool isLoading;
  final String? error;

  const RouteListState({
    required this.tenantId,
    this.routes = const [],
    this.isLoading = false,
    this.error,
  });

  RouteListState copyWith({
    String? tenantId,
    List<TenantRoute>? routes,
    bool? isLoading,
    String? error,
  }) {
    return RouteListState(
      tenantId: tenantId ?? this.tenantId,
      routes: routes ?? this.routes,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }
}

// Route list notifier
class RouteListNotifier extends StateNotifier<RouteListState> {
  final ApiClient apiClient;

  RouteListNotifier(this.apiClient, String tenantId)
      : super(RouteListState(tenantId: tenantId));

  Future<void> loadRoutes() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.listRoutes(state.tenantId);
      print('[DEBUG] RouteListNotifier.loadRoutes - API result: $result');
      final routesJson = result['routes'] as List<dynamic>? ?? [];
      print('[DEBUG] RouteListNotifier.loadRoutes - routesJson: $routesJson');
      final routes = routesJson
          .map((r) {
            print('[DEBUG] RouteListNotifier.loadRoutes - parsing route: $r');
            final route = TenantRoute.fromJson(r as Map<String, dynamic>);
            print('[DEBUG] RouteListNotifier.loadRoutes - parsed route upstreams: ${route.upstreams}');
            return route;
          })
          .toList();

      // Sort by priority (higher first)
      routes.sort((a, b) => b.priority.compareTo(a.priority));

      state = state.copyWith(routes: routes, isLoading: false);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<bool> createRoute(Map<String, dynamic> data) async {
    try {
      print('[DEBUG] RouteListNotifier.createRoute - data to send: $data');
      print('[DEBUG] RouteListNotifier.createRoute - upstreams: ${data['upstreams']}');
      await apiClient.createRoute(state.tenantId, data);
      await loadRoutes(); // Reload to get updated list
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  Future<bool> updateRoute(String routeId, Map<String, dynamic> data) async {
    try {
      print('[DEBUG] RouteListNotifier.updateRoute - routeId: $routeId');
      print('[DEBUG] RouteListNotifier.updateRoute - data to send: $data');
      print('[DEBUG] RouteListNotifier.updateRoute - upstreams: ${data['upstreams']}');
      await apiClient.updateRoute(state.tenantId, routeId, data);
      await loadRoutes(); // Reload to get updated list
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  Future<bool> deleteRoute(String routeId) async {
    try {
      await apiClient.deleteRoute(state.tenantId, routeId);
      state = state.copyWith(
        routes: state.routes.where((r) => r.id != routeId).toList(),
      );
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  Future<bool> toggleRouteEnabled(String routeId, bool enabled) async {
    return updateRoute(routeId, {'enabled': enabled});
  }

  Future<bool> reorderRoutes(List<String> routeIds) async {
    try {
      await apiClient.reorderRoutes(state.tenantId, routeIds);
      await loadRoutes();
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }
}

final routeListProvider = StateNotifierProvider.family<RouteListNotifier,
    RouteListState, String>((ref, tenantId) {
  final apiClient = ref.watch(apiClientProvider);
  return RouteListNotifier(apiClient, tenantId);
});

// Route editor state
class RouteEditorState {
  final TenantRoute? route;
  final bool isNew;
  final bool isLoading;
  final String? error;
  final bool isDirty;

  // Form fields
  final String id;
  final String host;
  final String pathPrefix;
  final List<Upstream> upstreams;
  final String? healthCheckPath;
  final int? healthCheckInterval;
  final int priority;
  final bool enabled;

  const RouteEditorState({
    this.route,
    this.isNew = true,
    this.isLoading = false,
    this.error,
    this.isDirty = false,
    this.id = '',
    this.host = '*',
    this.pathPrefix = '/',
    this.upstreams = const [],
    this.healthCheckPath,
    this.healthCheckInterval,
    this.priority = 0,
    this.enabled = true,
  });

  RouteEditorState copyWith({
    TenantRoute? route,
    bool? isNew,
    bool? isLoading,
    String? error,
    bool? isDirty,
    String? id,
    String? host,
    String? pathPrefix,
    List<Upstream>? upstreams,
    String? healthCheckPath,
    int? healthCheckInterval,
    int? priority,
    bool? enabled,
  }) {
    return RouteEditorState(
      route: route ?? this.route,
      isNew: isNew ?? this.isNew,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      isDirty: isDirty ?? this.isDirty,
      id: id ?? this.id,
      host: host ?? this.host,
      pathPrefix: pathPrefix ?? this.pathPrefix,
      upstreams: upstreams ?? this.upstreams,
      healthCheckPath: healthCheckPath ?? this.healthCheckPath,
      healthCheckInterval: healthCheckInterval ?? this.healthCheckInterval,
      priority: priority ?? this.priority,
      enabled: enabled ?? this.enabled,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'host': host,
        'path_prefix': pathPrefix,
        'upstreams': upstreams.map((u) => u.toJson()).toList(),
        if (healthCheckPath != null && healthCheckPath!.isNotEmpty)
          'health_check_path': healthCheckPath,
        if (healthCheckInterval != null)
          'health_check_interval': healthCheckInterval,
        'priority': priority,
        'enabled': enabled,
      };

  bool get isValid =>
      id.isNotEmpty &&
      host.isNotEmpty &&
      pathPrefix.isNotEmpty &&
      upstreams.isNotEmpty;

  String get displayPath => '$host$pathPrefix';
}

class RouteEditorNotifier extends StateNotifier<RouteEditorState> {
  RouteEditorNotifier() : super(const RouteEditorState());

  void initNewRoute() {
    state = const RouteEditorState(
      isNew: true,
      id: '',
      host: '*',
      pathPrefix: '/',
      upstreams: [],
      priority: 0,
      enabled: true,
    );
  }

  void initEditRoute(TenantRoute route) {
    state = RouteEditorState(
      route: route,
      isNew: false,
      id: route.id,
      host: route.host,
      pathPrefix: route.pathPrefix,
      upstreams: route.upstreams,
      healthCheckPath: route.healthCheckPath,
      healthCheckInterval: route.healthCheckInterval,
      priority: route.priority,
      enabled: route.enabled,
    );
  }

  void setId(String value) {
    state = state.copyWith(id: value, isDirty: true);
  }

  void setHost(String value) {
    state = state.copyWith(host: value, isDirty: true);
  }

  void setPathPrefix(String value) {
    state = state.copyWith(pathPrefix: value, isDirty: true);
  }

  void setUpstreams(List<Upstream> value) {
    state = state.copyWith(upstreams: value, isDirty: true);
  }

  void addUpstream(String url, {int weight = 100}) {
    final newUpstreams = [
      ...state.upstreams,
      Upstream(url: url, weight: weight),
    ];
    state = state.copyWith(upstreams: newUpstreams, isDirty: true);
  }

  void removeUpstream(int index) {
    final newUpstreams = [...state.upstreams];
    newUpstreams.removeAt(index);
    state = state.copyWith(upstreams: newUpstreams, isDirty: true);
  }

  void updateUpstream(int index, {String? url, int? weight}) {
    final newUpstreams = [...state.upstreams];
    newUpstreams[index] = newUpstreams[index].copyWith(
      url: url,
      weight: weight,
    );
    state = state.copyWith(upstreams: newUpstreams, isDirty: true);
  }

  void setHealthCheckPath(String? value) {
    state = state.copyWith(healthCheckPath: value, isDirty: true);
  }

  void setHealthCheckInterval(int? value) {
    state = state.copyWith(healthCheckInterval: value, isDirty: true);
  }

  void setPriority(int value) {
    state = state.copyWith(priority: value, isDirty: true);
  }

  void setEnabled(bool value) {
    state = state.copyWith(enabled: value, isDirty: true);
  }

  void reset() {
    state = const RouteEditorState();
  }
}

final routeEditorProvider =
    StateNotifierProvider<RouteEditorNotifier, RouteEditorState>((ref) {
  return RouteEditorNotifier();
});

// Route health state (for a specific tenant)
class RouteHealthState {
  final String tenantId;
  /// Map of route_id -> health data
  final Map<String, RouteHealthData> healthByRoute;
  final bool isLoading;
  final String? error;
  final DateTime? lastUpdated;

  const RouteHealthState({
    required this.tenantId,
    this.healthByRoute = const {},
    this.isLoading = false,
    this.error,
    this.lastUpdated,
  });

  RouteHealthState copyWith({
    String? tenantId,
    Map<String, RouteHealthData>? healthByRoute,
    bool? isLoading,
    String? error,
    DateTime? lastUpdated,
  }) {
    return RouteHealthState(
      tenantId: tenantId ?? this.tenantId,
      healthByRoute: healthByRoute ?? this.healthByRoute,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      lastUpdated: lastUpdated ?? this.lastUpdated,
    );
  }
}

/// Health data for a single route
class RouteHealthData {
  final String routeId;
  final String overallStatus;
  final List<UpstreamHealthData> upstreams;
  final int syncedAt;

  const RouteHealthData({
    required this.routeId,
    required this.overallStatus,
    this.upstreams = const [],
    this.syncedAt = 0,
  });

  factory RouteHealthData.fromJson(Map<String, dynamic> json) {
    return RouteHealthData(
      routeId: json['route_id'] as String? ?? '',
      overallStatus: json['overall_status'] as String? ?? 'unknown',
      upstreams: (json['upstreams'] as List<dynamic>?)
              ?.map((u) => UpstreamHealthData.fromJson(u as Map<String, dynamic>))
              .toList() ??
          [],
      syncedAt: json['synced_at'] as int? ?? 0,
    );
  }
}

/// Health data for a single upstream
class UpstreamHealthData {
  final String url;
  final String status;
  final int consecutiveFailures;
  final int? lastCheckSecsAgo;
  final int? lastFailureSecsAgo;

  const UpstreamHealthData({
    required this.url,
    required this.status,
    this.consecutiveFailures = 0,
    this.lastCheckSecsAgo,
    this.lastFailureSecsAgo,
  });

  factory UpstreamHealthData.fromJson(Map<String, dynamic> json) {
    return UpstreamHealthData(
      url: json['url'] as String? ?? '',
      status: json['status'] as String? ?? 'unknown',
      consecutiveFailures: json['consecutive_failures'] as int? ?? 0,
      lastCheckSecsAgo: json['last_check_secs_ago'] as int?,
      lastFailureSecsAgo: json['last_failure_secs_ago'] as int?,
    );
  }
}

/// Notifier for route health data with auto-refresh
class RouteHealthNotifier extends StateNotifier<RouteHealthState> {
  final ApiClient apiClient;

  RouteHealthNotifier(this.apiClient, String tenantId)
      : super(RouteHealthState(tenantId: tenantId));

  /// Load health data for all routes
  Future<void> loadHealth() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.getRoutesHealth(state.tenantId);
      final healthList = result['health'] as List<dynamic>? ?? [];

      final healthByRoute = <String, RouteHealthData>{};
      for (final h in healthList) {
        final data = RouteHealthData.fromJson(h as Map<String, dynamic>);
        healthByRoute[data.routeId] = data;
      }

      state = state.copyWith(
        healthByRoute: healthByRoute,
        isLoading: false,
        lastUpdated: DateTime.now(),
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  /// Get health for a specific route (returns null if not loaded)
  RouteHealthData? getRouteHealth(String routeId) {
    return state.healthByRoute[routeId];
  }
}

/// Provider for route health data (auto-refreshing)
final routeHealthProvider = StateNotifierProvider.family<RouteHealthNotifier,
    RouteHealthState, String>((ref, tenantId) {
  final apiClient = ref.watch(apiClientProvider);
  return RouteHealthNotifier(apiClient, tenantId);
});
