import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/tenant.dart';
import '../services/api_client.dart';
import 'auth_provider.dart';

// Tenant list state
class TenantListState {
  final List<String> tenantIds;
  final bool isLoading;
  final String? error;
  final String searchQuery;
  final TenantStatus statusFilter;

  const TenantListState({
    this.tenantIds = const [],
    this.isLoading = false,
    this.error,
    this.searchQuery = '',
    this.statusFilter = TenantStatus.all,
  });

  TenantListState copyWith({
    List<String>? tenantIds,
    bool? isLoading,
    String? error,
    String? searchQuery,
    TenantStatus? statusFilter,
  }) {
    return TenantListState(
      tenantIds: tenantIds ?? this.tenantIds,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      searchQuery: searchQuery ?? this.searchQuery,
      statusFilter: statusFilter ?? this.statusFilter,
    );
  }

  List<String> get filteredTenantIds {
    var filtered = tenantIds;
    if (searchQuery.isNotEmpty) {
      filtered = filtered
          .where((id) => id.toLowerCase().contains(searchQuery.toLowerCase()))
          .toList();
    }
    return filtered;
  }
}

// Tenant list notifier
class TenantListNotifier extends StateNotifier<TenantListState> {
  final ApiClient apiClient;

  TenantListNotifier(this.apiClient) : super(const TenantListState());

  Future<void> loadTenants() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.listTenants();
      final tenants = (result['tenants'] as List<dynamic>).cast<String>();
      state = state.copyWith(tenantIds: tenants, isLoading: false);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  void setStatusFilter(TenantStatus status) {
    state = state.copyWith(statusFilter: status);
  }

  Future<bool> deleteTenant(String id) async {
    try {
      await apiClient.deleteTenant(id);
      state = state.copyWith(
        tenantIds: state.tenantIds.where((t) => t != id).toList(),
      );
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }
}

final tenantListProvider =
    StateNotifierProvider<TenantListNotifier, TenantListState>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return TenantListNotifier(apiClient);
});

// Individual tenant state
class TenantDetailState {
  final Tenant? tenant;
  final bool isLoading;
  final String? error;

  const TenantDetailState({
    this.tenant,
    this.isLoading = false,
    this.error,
  });

  TenantDetailState copyWith({
    Tenant? tenant,
    bool? isLoading,
    String? error,
  }) {
    return TenantDetailState(
      tenant: tenant ?? this.tenant,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }
}

// Tenant detail notifier
class TenantDetailNotifier extends StateNotifier<TenantDetailState> {
  final ApiClient apiClient;
  final String tenantId;

  TenantDetailNotifier(this.apiClient, this.tenantId)
      : super(const TenantDetailState());

  Future<void> loadTenant() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.getTenant(tenantId);
      final tenant = Tenant.fromJson(result);
      state = state.copyWith(tenant: tenant, isLoading: false);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<bool> updateTenant(Map<String, dynamic> data) async {
    try {
      await apiClient.updateTenant(tenantId, data);
      await loadTenant(); // Reload to get updated data
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  Future<bool> setEnabled(bool enabled) async {
    return updateTenant({'enabled': enabled});
  }

  Future<bool> setStatus(String status) async {
    return updateTenant({'status': status});
  }

  Future<bool> updateMetadata(Map<String, String> metadata) async {
    return updateTenant({'metadata': metadata});
  }
}

final tenantDetailProvider = StateNotifierProvider.family<TenantDetailNotifier,
    TenantDetailState, String>((ref, tenantId) {
  final apiClient = ref.watch(apiClientProvider);
  return TenantDetailNotifier(apiClient, tenantId);
});

// Tenant creation state
class TenantCreateState {
  final bool isLoading;
  final String? error;
  final String? createdTenantId;

  const TenantCreateState({
    this.isLoading = false,
    this.error,
    this.createdTenantId,
  });

  TenantCreateState copyWith({
    bool? isLoading,
    String? error,
    String? createdTenantId,
  }) {
    return TenantCreateState(
      isLoading: isLoading ?? this.isLoading,
      error: error,
      createdTenantId: createdTenantId ?? this.createdTenantId,
    );
  }
}

class TenantCreateNotifier extends StateNotifier<TenantCreateState> {
  final ApiClient apiClient;

  TenantCreateNotifier(this.apiClient) : super(const TenantCreateState());

  Future<bool> createTenant({
    required String id,
    String? password,
    String? quotaPreset,
    Map<String, String>? metadata,
  }) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final data = <String, dynamic>{
        'id': id,
        if (password != null) 'password': password,
        if (quotaPreset != null) 'quota_preset': quotaPreset,
        if (metadata != null) 'metadata': metadata,
      };

      await apiClient.createTenant(data);
      state = state.copyWith(isLoading: false, createdTenantId: id);
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return false;
    }
  }

  void reset() {
    state = const TenantCreateState();
  }
}

final tenantCreateProvider =
    StateNotifierProvider<TenantCreateNotifier, TenantCreateState>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return TenantCreateNotifier(apiClient);
});
