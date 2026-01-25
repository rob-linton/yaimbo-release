import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/api_client.dart';
import 'auth_provider.dart';

/// State for the pending actions badge on the AI Assistant sidebar item.
/// This tracks actions from automated monitoring that need user attention.
class PendingActionsBadgeState {
  /// Total count of pending actions across all tenants (for super-admin).
  /// For tenant users, this is just their tenant's count.
  final int count;

  /// Per-tenant counts for more granular tracking.
  final Map<String, int> tenantCounts;

  /// Whether we're currently loading the count.
  final bool isLoading;

  /// Last time the count was refreshed.
  final DateTime? lastRefresh;

  /// Error message if the last fetch failed.
  final String? error;

  const PendingActionsBadgeState({
    this.count = 0,
    this.tenantCounts = const {},
    this.isLoading = false,
    this.lastRefresh,
    this.error,
  });

  PendingActionsBadgeState copyWith({
    int? count,
    Map<String, int>? tenantCounts,
    bool? isLoading,
    DateTime? lastRefresh,
    String? error,
  }) {
    return PendingActionsBadgeState(
      count: count ?? this.count,
      tenantCounts: tenantCounts ?? this.tenantCounts,
      isLoading: isLoading ?? this.isLoading,
      lastRefresh: lastRefresh ?? this.lastRefresh,
      error: error,
    );
  }

  /// Whether to show the badge (count > 0).
  bool get showBadge => count > 0;

  /// Badge text to display (shows count, or 9+ for large numbers).
  String get badgeText => count > 9 ? '9+' : count.toString();

  /// Get count for a specific tenant.
  int getCountForTenant(String tenantId) => tenantCounts[tenantId] ?? 0;
}

/// Notifier for managing pending actions badge state.
class PendingActionsBadgeNotifier extends StateNotifier<PendingActionsBadgeState> {
  final ApiClient _apiClient;
  final AuthState _authState;
  Timer? _refreshTimer;

  PendingActionsBadgeNotifier(this._apiClient, this._authState)
      : super(const PendingActionsBadgeState()) {
    // Initial fetch
    refresh();

    // Set up periodic refresh every 60 seconds
    _refreshTimer = Timer.periodic(
      const Duration(seconds: 60),
      (_) => refresh(),
    );
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  /// Refreshes the pending actions count from the server.
  /// TODO: When alert_actions backend is implemented, this will fetch from
  /// the new endpoint that tracks pending actions from automated monitoring.
  Future<void> refresh() async {
    if (!_authState.isAuthenticated) return;

    state = state.copyWith(isLoading: true, error: null);

    try {
      // For now, we maintain local state only.
      // When Phase 6 is implemented, this will fetch from:
      // GET /api/tenants/:id/ai-assistant/alerts/pending-count
      // or aggregate from proactive status endpoints.

      // Calculate total from tenant counts
      final total = state.tenantCounts.values.fold<int>(0, (sum, c) => sum + c);

      state = state.copyWith(
        count: total,
        isLoading: false,
        lastRefresh: DateTime.now(),
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
    }
  }

  /// Sets the count for a specific tenant.
  void setTenantCount(String tenantId, int count) {
    final newCounts = Map<String, int>.from(state.tenantCounts);
    if (count > 0) {
      newCounts[tenantId] = count;
    } else {
      newCounts.remove(tenantId);
    }
    final total = newCounts.values.fold<int>(0, (sum, c) => sum + c);
    state = state.copyWith(count: total, tenantCounts: newCounts);
  }

  /// Manually increment the count for a tenant.
  void incrementForTenant(String tenantId, [int amount = 1]) {
    final current = state.tenantCounts[tenantId] ?? 0;
    setTenantCount(tenantId, current + amount);
  }

  /// Manually decrement the count for a tenant.
  void decrementForTenant(String tenantId, [int amount = 1]) {
    final current = state.tenantCounts[tenantId] ?? 0;
    setTenantCount(tenantId, (current - amount).clamp(0, 999));
  }

  /// Clears the count for a tenant.
  void clearForTenant(String tenantId) {
    setTenantCount(tenantId, 0);
  }

  /// Clears all counts.
  void clearAll() {
    state = state.copyWith(count: 0, tenantCounts: {});
  }
}

/// Provider for pending actions badge state.
final pendingActionsBadgeProvider =
    StateNotifierProvider<PendingActionsBadgeNotifier, PendingActionsBadgeState>(
        (ref) {
  final apiClient = ref.watch(apiClientProvider);
  final authState = ref.watch(authProvider);
  return PendingActionsBadgeNotifier(apiClient, authState);
});

/// Convenience provider for just the count.
final pendingActionsCountProvider = Provider<int>((ref) {
  return ref.watch(pendingActionsBadgeProvider).count;
});

/// Convenience provider for whether to show the badge.
final showPendingActionsBadgeProvider = Provider<bool>((ref) {
  return ref.watch(pendingActionsBadgeProvider).showBadge;
});
