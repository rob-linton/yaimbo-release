import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/api_client.dart';
import 'auth_provider.dart';

/// Represents a plan definition with pricing
class PlanDefinition {
  final String id;
  final String name;
  final String description;
  final Map<String, int> quotas;
  final int priceMonthly; // cents, 0 = free, -1 = custom
  final int? priceYearly; // cents, optional
  final List<String> features;
  final bool selectable;
  final int displayOrder;
  final String? badge;

  const PlanDefinition({
    required this.id,
    required this.name,
    required this.description,
    this.quotas = const {},
    this.priceMonthly = 0,
    this.priceYearly,
    this.features = const [],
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

    final featuresRaw = json['features'] as List<dynamic>?;
    final features = featuresRaw?.cast<String>() ?? [];

    return PlanDefinition(
      id: json['id'] as String,
      name: json['name'] as String,
      description: json['description'] as String? ?? '',
      quotas: quotas,
      priceMonthly: json['price_monthly'] as int? ?? 0,
      priceYearly: json['price_yearly'] as int?,
      features: features,
      selectable: json['selectable'] as bool? ?? true,
      displayOrder: json['display_order'] as int? ?? 0,
      badge: json['badge'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'quotas': quotas,
        'price_monthly': priceMonthly,
        if (priceYearly != null) 'price_yearly': priceYearly,
        'features': features,
        'selectable': selectable,
        'display_order': displayOrder,
        if (badge != null) 'badge': badge,
      };

  /// Format price for display
  String get formattedPrice {
    if (priceMonthly == 0) return 'Free';
    if (priceMonthly < 0) return 'Contact Us';
    return '\$${(priceMonthly / 100).toStringAsFixed(0)}/mo';
  }

  /// Format yearly price for display
  String? get formattedYearlyPrice {
    if (priceYearly == null) return null;
    return '\$${(priceYearly! / 100).toStringAsFixed(0)}/yr';
  }

  PlanDefinition copyWith({
    String? id,
    String? name,
    String? description,
    Map<String, int>? quotas,
    int? priceMonthly,
    int? priceYearly,
    List<String>? features,
    bool? selectable,
    int? displayOrder,
    String? badge,
  }) {
    return PlanDefinition(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      quotas: quotas ?? this.quotas,
      priceMonthly: priceMonthly ?? this.priceMonthly,
      priceYearly: priceYearly ?? this.priceYearly,
      features: features ?? this.features,
      selectable: selectable ?? this.selectable,
      displayOrder: displayOrder ?? this.displayOrder,
      badge: badge ?? this.badge,
    );
  }
}

/// Represents a tenant's current plan
class TenantPlan {
  final String planId;
  final String planName;
  final String? planDescription;
  final int? priceMonthly;
  final int? priceYearly;
  final bool isCustom;
  final int? planChangedAt;
  final Map<String, int> quotas;
  final int? billingCycleStart;
  final int? billingCycleEnd;
  final int? lastQuotaBreach;
  final double bandwidthUsedGb;
  final int peakRps;
  final int routesCount;
  final int domainsCount;
  final int apikeysCount;

  const TenantPlan({
    required this.planId,
    required this.planName,
    this.planDescription,
    this.priceMonthly,
    this.priceYearly,
    this.isCustom = false,
    this.planChangedAt,
    this.quotas = const {},
    this.billingCycleStart,
    this.billingCycleEnd,
    this.lastQuotaBreach,
    this.bandwidthUsedGb = 0.0,
    this.peakRps = 0,
    this.routesCount = 0,
    this.domainsCount = 0,
    this.apikeysCount = 0,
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
      priceMonthly: json['price_monthly'] as int?,
      priceYearly: json['price_yearly'] as int?,
      isCustom: json['is_custom'] as bool? ?? false,
      planChangedAt: json['plan_changed_at'] as int?,
      quotas: quotas,
      billingCycleStart: json['billing_cycle_start'] as int?,
      billingCycleEnd: json['billing_cycle_end'] as int?,
      lastQuotaBreach: json['last_quota_breach'] as int?,
      bandwidthUsedGb: (json['bandwidth_used_gb'] as num?)?.toDouble() ?? 0.0,
      peakRps: json['peak_rps'] as int? ?? 0,
      routesCount: json['routes_count'] as int? ?? 0,
      domainsCount: json['domains_count'] as int? ?? 0,
      apikeysCount: json['apikeys_count'] as int? ?? 0,
    );
  }

  /// Get billing cycle start as DateTime
  DateTime? get billingCycleStartDate => billingCycleStart != null
      ? DateTime.fromMillisecondsSinceEpoch(billingCycleStart! * 1000)
      : null;

  /// Get billing cycle end as DateTime
  DateTime? get billingCycleEndDate => billingCycleEnd != null
      ? DateTime.fromMillisecondsSinceEpoch(billingCycleEnd! * 1000)
      : null;

  /// Get last quota breach as DateTime
  DateTime? get lastQuotaBreachDate => lastQuotaBreach != null
      ? DateTime.fromMillisecondsSinceEpoch(lastQuotaBreach! * 1000)
      : null;

  /// Days until downgrade is allowed (0 if allowed now)
  int get daysUntilDowngradeAllowed {
    if (lastQuotaBreach == null) return 0;
    final breachDate = lastQuotaBreachDate!;
    final daysSinceBreach = DateTime.now().difference(breachDate).inDays;
    return daysSinceBreach >= 30 ? 0 : 30 - daysSinceBreach;
  }

  /// Whether downgrade is currently blocked
  bool get isDowngradeBlocked => daysUntilDowngradeAllowed > 0;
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

// ============================================================================
// Plans Management (Super-Admin)
// ============================================================================

/// State for super-admin plan management
class PlansManagementState {
  final List<PlanDefinition> plans;
  final bool isLoading;
  final bool hasLoaded;
  final String? error;

  const PlansManagementState({
    this.plans = const [],
    this.isLoading = false,
    this.hasLoaded = false,
    this.error,
  });

  PlansManagementState copyWith({
    List<PlanDefinition>? plans,
    bool? isLoading,
    bool? hasLoaded,
    String? error,
  }) {
    return PlansManagementState(
      plans: plans ?? this.plans,
      isLoading: isLoading ?? this.isLoading,
      hasLoaded: hasLoaded ?? this.hasLoaded,
      error: error,
    );
  }
}

/// Notifier for super-admin plan management
class PlansManagementNotifier extends StateNotifier<PlansManagementState> {
  final ApiClient apiClient;

  PlansManagementNotifier(this.apiClient) : super(const PlansManagementState());

  Future<void> loadPlans() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.listPlans();
      final plansList = (result['plans'] as List<dynamic>?)
              ?.map((p) => PlanDefinition.fromJson(p as Map<String, dynamic>))
              .toList() ??
          [];

      state = state.copyWith(
        plans: plansList,
        isLoading: false,
        hasLoaded: true,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        hasLoaded: true,
        error: e.toString(),
      );
    }
  }

  Future<PlanDefinition?> createPlan(PlanDefinition plan) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.createPlan(plan.toJson());
      final newPlan = PlanDefinition.fromJson(result);

      // Add to list and sort by display order
      final updatedPlans = [...state.plans, newPlan];
      updatedPlans.sort((a, b) => a.displayOrder.compareTo(b.displayOrder));

      state = state.copyWith(
        plans: updatedPlans,
        isLoading: false,
      );

      return newPlan;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
      return null;
    }
  }

  Future<PlanDefinition?> updatePlan(String planId, Map<String, dynamic> updates) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.updatePlan(planId, updates);
      final updatedPlan = PlanDefinition.fromJson(result);

      // Update in list
      final updatedPlans = state.plans.map((p) {
        return p.id == planId ? updatedPlan : p;
      }).toList();
      updatedPlans.sort((a, b) => a.displayOrder.compareTo(b.displayOrder));

      state = state.copyWith(
        plans: updatedPlans,
        isLoading: false,
      );

      return updatedPlan;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
      return null;
    }
  }

  Future<bool> deletePlan(String planId) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      await apiClient.deletePlan(planId);

      // Remove from list
      final updatedPlans = state.plans.where((p) => p.id != planId).toList();

      state = state.copyWith(
        plans: updatedPlans,
        isLoading: false,
      );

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

/// Provider for super-admin plan management
final plansManagementProvider =
    StateNotifierProvider<PlansManagementNotifier, PlansManagementState>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return PlansManagementNotifier(apiClient);
});

// ============================================================================
// Super-Admin Tenant Plan Management (per-tenant)
// ============================================================================

/// State for super-admin viewing/managing a specific tenant's plan
class SuperAdminPlanState {
  final TenantPlan? tenantPlan;
  final List<PlanDefinition> availablePlans;
  final bool isLoading;
  final bool hasLoaded;
  final String? error;

  const SuperAdminPlanState({
    this.tenantPlan,
    this.availablePlans = const [],
    this.isLoading = false,
    this.hasLoaded = false,
    this.error,
  });

  SuperAdminPlanState copyWith({
    TenantPlan? tenantPlan,
    List<PlanDefinition>? availablePlans,
    bool? isLoading,
    bool? hasLoaded,
    String? error,
    bool clearTenantPlan = false,
  }) {
    return SuperAdminPlanState(
      tenantPlan: clearTenantPlan ? null : (tenantPlan ?? this.tenantPlan),
      availablePlans: availablePlans ?? this.availablePlans,
      isLoading: isLoading ?? this.isLoading,
      hasLoaded: hasLoaded ?? this.hasLoaded,
      error: error,
    );
  }
}

/// Notifier for super-admin to view/manage any tenant's plan
class SuperAdminPlanNotifier extends StateNotifier<SuperAdminPlanState> {
  final ApiClient apiClient;
  final String tenantId;

  SuperAdminPlanNotifier(this.apiClient, this.tenantId)
      : super(const SuperAdminPlanState());

  Future<void> load() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      // Load tenant's current plan and available plans in parallel
      final results = await Future.wait([
        apiClient.getTenantPlan(tenantId),
        apiClient.listPlans(),
      ]);

      final planResult = results[0];
      final plansResult = results[1];

      final plansList = (plansResult['plans'] as List<dynamic>?)
              ?.map((p) => PlanDefinition.fromJson(p as Map<String, dynamic>))
              .toList() ??
          [];

      state = state.copyWith(
        tenantPlan: TenantPlan.fromJson(planResult),
        availablePlans: plansList,
        isLoading: false,
        hasLoaded: true,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        hasLoaded: true,
        error: e.toString(),
      );
    }
  }

  Future<bool> changePlan(String planId) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      await apiClient.updateTenantPlan(tenantId, planId);
      // Reload to get updated plan info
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

/// Provider for super-admin to view/manage any tenant's plan (family provider)
final superAdminPlanProvider = StateNotifierProvider.family<
    SuperAdminPlanNotifier, SuperAdminPlanState, String>((ref, tenantId) {
  final apiClient = ref.watch(apiClientProvider);
  return SuperAdminPlanNotifier(apiClient, tenantId);
});
