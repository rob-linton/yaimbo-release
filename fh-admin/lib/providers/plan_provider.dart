import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/api_client.dart';
import 'auth_provider.dart';

/// Represents a plan definition
class PlanDefinition {
  final String id;
  final String name;
  final String description;
  final Map<String, int> quotas;
  final bool selectable;
  final int displayOrder;
  final String? badge;

  const PlanDefinition({
    required this.id,
    required this.name,
    required this.description,
    this.quotas = const {},
    this.selectable = true,
    this.displayOrder = 0,
    this.badge,
  });

  factory PlanDefinition.fromJson(Map<String, dynamic> json) {
    final quotasRaw = json['quotas'] as Map<String, dynamic>?;
    final quotas = <String, int>{};
    quotasRaw?.forEach((key, value) {
      quotas[key] = value is int ? value : int.tryParse(value.toString()) ?? 0;
    });

    return PlanDefinition(
      id: json['id'] as String,
      name: json['name'] as String,
      description: json['description'] as String? ?? '',
      quotas: quotas,
      selectable: json['selectable'] as bool? ?? true,
      displayOrder: json['display_order'] as int? ?? 0,
      badge: json['badge'] as String?,
    );
  }
}

/// Represents a tenant's current plan
class TenantPlan {
  final String planId;
  final String planName;
  final String? planDescription;
  final bool isCustom;
  final int? planChangedAt;
  final Map<String, int> quotas;

  const TenantPlan({
    required this.planId,
    required this.planName,
    this.planDescription,
    this.isCustom = false,
    this.planChangedAt,
    this.quotas = const {},
  });

  factory TenantPlan.fromJson(Map<String, dynamic> json) {
    final quotasRaw = json['quotas'] as Map<String, dynamic>?;
    final quotas = <String, int>{};
    quotasRaw?.forEach((key, value) {
      quotas[key] = value is int ? value : int.tryParse(value.toString()) ?? 0;
    });

    return TenantPlan(
      planId: json['plan_id'] as String? ?? 'custom',
      planName: json['plan_name'] as String? ?? 'Custom',
      planDescription: json['plan_description'] as String?,
      isCustom: json['is_custom'] as bool? ?? false,
      planChangedAt: json['plan_changed_at'] as int?,
      quotas: quotas,
    );
  }
}

/// State for plan management
class PlanState {
  final List<PlanDefinition> availablePlans;
  final TenantPlan? currentPlan;
  final bool isLoading;
  final String? error;

  const PlanState({
    this.availablePlans = const [],
    this.currentPlan,
    this.isLoading = false,
    this.error,
  });

  PlanState copyWith({
    List<PlanDefinition>? availablePlans,
    TenantPlan? currentPlan,
    bool? isLoading,
    String? error,
  }) {
    return PlanState(
      availablePlans: availablePlans ?? this.availablePlans,
      currentPlan: currentPlan ?? this.currentPlan,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }
}

/// Notifier for managing tenant plans
class PlanNotifier extends StateNotifier<PlanState> {
  final ApiClient apiClient;
  final String? tenantId;

  PlanNotifier(this.apiClient, this.tenantId) : super(const PlanState()) {
    load();
  }

  Future<void> load() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      // Load available plans
      final plansResult = await apiClient.listPlans();
      final plansList = (plansResult['plans'] as List<dynamic>?)
              ?.map((p) => PlanDefinition.fromJson(p as Map<String, dynamic>))
              .toList() ??
          [];

      // Load current plan if tenant is set
      TenantPlan? currentPlan;
      if (tenantId != null) {
        final planResult = await apiClient.getTenantPlan(tenantId!);
        currentPlan = TenantPlan.fromJson(planResult);
      }

      state = state.copyWith(
        availablePlans: plansList,
        currentPlan: currentPlan,
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
    }
  }

  Future<bool> changePlan(String planId) async {
    if (tenantId == null) return false;

    state = state.copyWith(isLoading: true, error: null);

    try {
      await apiClient.updateTenantPlan(tenantId!, planId);
      await load();
      return true;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
      return false;
    }
  }

  void clearError() {
    state = state.copyWith(error: null);
  }
}

/// Provider for plan state
final planProvider = StateNotifierProvider<PlanNotifier, PlanState>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  final tenantId = ref.watch(currentTenantIdProvider);
  return PlanNotifier(apiClient, tenantId);
});

/// Provider for available plans only (useful for display)
final availablePlansProvider = Provider<List<PlanDefinition>>((ref) {
  return ref.watch(planProvider).availablePlans.where((p) => p.selectable).toList();
});
