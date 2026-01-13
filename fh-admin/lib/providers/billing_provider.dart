import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/api_client.dart';
import 'auth_provider.dart';

/// Billing data for a single tenant
class TenantBillingData {
  final String tenantId;
  final String? tenantName;
  final String? email;
  final String presetLevel;
  final String presetName;
  final int priceMonthly; // cents
  final int priceYearly; // cents
  final int bandwidthUsedBytes;
  final double bandwidthUsedGb;
  final int peakRps;
  final int? billingCycleStart;
  final bool hasWarnings;
  final String status;

  TenantBillingData({
    required this.tenantId,
    this.tenantName,
    this.email,
    required this.presetLevel,
    required this.presetName,
    required this.priceMonthly,
    required this.priceYearly,
    required this.bandwidthUsedBytes,
    required this.bandwidthUsedGb,
    required this.peakRps,
    this.billingCycleStart,
    required this.hasWarnings,
    required this.status,
  });

  factory TenantBillingData.fromJson(Map<String, dynamic> json) {
    return TenantBillingData(
      tenantId: json['tenant_id'] as String,
      tenantName: json['tenant_name'] as String?,
      email: json['email'] as String?,
      presetLevel: json['preset_level'] as String,
      presetName: json['preset_name'] as String,
      priceMonthly: json['price_monthly'] as int,
      priceYearly: json['price_yearly'] as int,
      bandwidthUsedBytes: json['bandwidth_used_bytes'] as int,
      bandwidthUsedGb: (json['bandwidth_used_gb'] as num).toDouble(),
      peakRps: json['peak_rps'] as int,
      billingCycleStart: json['billing_cycle_start'] as int?,
      hasWarnings: json['has_warnings'] as bool,
      status: json['status'] as String,
    );
  }

  /// Format monthly price as dollars
  String get priceMonthlyFormatted {
    if (priceMonthly == 0) return 'Free';
    return '\$${(priceMonthly / 100).toStringAsFixed(2)}/mo';
  }

  /// Format yearly price as dollars
  String get priceYearlyFormatted {
    if (priceYearly == 0) return 'Free';
    return '\$${(priceYearly / 100).toStringAsFixed(2)}/yr';
  }

  /// Format bandwidth as human readable
  String get bandwidthFormatted {
    if (bandwidthUsedGb < 1) {
      return '${(bandwidthUsedBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${bandwidthUsedGb.toStringAsFixed(2)} GB';
  }
}

/// Summary data per preset level
class PresetSummary {
  final String level;
  final String name;
  final int priceMonthly;
  final int priceYearly;
  final int tenantCount;
  final int subtotalMonthly;
  final int subtotalYearly;

  PresetSummary({
    required this.level,
    required this.name,
    required this.priceMonthly,
    required this.priceYearly,
    required this.tenantCount,
    required this.subtotalMonthly,
    required this.subtotalYearly,
  });

  factory PresetSummary.fromJson(Map<String, dynamic> json) {
    return PresetSummary(
      level: json['level'] as String,
      name: json['name'] as String,
      priceMonthly: json['price_monthly'] as int,
      priceYearly: json['price_yearly'] as int,
      tenantCount: json['tenant_count'] as int,
      subtotalMonthly: json['subtotal_monthly'] as int,
      subtotalYearly: json['subtotal_yearly'] as int,
    );
  }

  String get priceMonthlyFormatted {
    if (priceMonthly == 0) return 'Free';
    return '\$${(priceMonthly / 100).toStringAsFixed(2)}';
  }

  String get subtotalMonthlyFormatted {
    if (subtotalMonthly == 0) return '\$0.00';
    return '\$${(subtotalMonthly / 100).toStringAsFixed(2)}';
  }

  String get subtotalYearlyFormatted {
    if (subtotalYearly == 0) return '\$0.00';
    return '\$${(subtotalYearly / 100).toStringAsFixed(2)}';
  }
}

/// Full billing report
class BillingReport {
  final List<TenantBillingData> tenants;
  final int generatedAt;

  BillingReport({
    required this.tenants,
    required this.generatedAt,
  });

  factory BillingReport.fromJson(Map<String, dynamic> json) {
    final tenantsJson = json['tenants'] as List<dynamic>;
    return BillingReport(
      tenants: tenantsJson
          .map((t) => TenantBillingData.fromJson(t as Map<String, dynamic>))
          .toList(),
      generatedAt: json['generated_at'] as int,
    );
  }

  DateTime get generatedAtDateTime =>
      DateTime.fromMillisecondsSinceEpoch(generatedAt * 1000);
}

/// Billing summary aggregated by preset
class BillingSummary {
  final List<PresetSummary> byPreset;
  final int totalTenants;
  final int totalMonthly;
  final int totalYearly;
  final int generatedAt;

  BillingSummary({
    required this.byPreset,
    required this.totalTenants,
    required this.totalMonthly,
    required this.totalYearly,
    required this.generatedAt,
  });

  factory BillingSummary.fromJson(Map<String, dynamic> json) {
    final presetJson = json['by_preset'] as List<dynamic>;
    return BillingSummary(
      byPreset: presetJson
          .map((p) => PresetSummary.fromJson(p as Map<String, dynamic>))
          .toList(),
      totalTenants: json['total_tenants'] as int,
      totalMonthly: json['total_monthly'] as int,
      totalYearly: json['total_yearly'] as int,
      generatedAt: json['generated_at'] as int,
    );
  }

  String get totalMonthlyFormatted {
    return '\$${(totalMonthly / 100).toStringAsFixed(2)}';
  }

  String get totalYearlyFormatted {
    return '\$${(totalYearly / 100).toStringAsFixed(2)}';
  }

  DateTime get generatedAtDateTime =>
      DateTime.fromMillisecondsSinceEpoch(generatedAt * 1000);
}

/// State for billing data
class BillingState {
  final BillingReport? report;
  final BillingSummary? summary;
  final bool isLoading;
  final String? error;

  BillingState({
    this.report,
    this.summary,
    this.isLoading = false,
    this.error,
  });

  BillingState copyWith({
    BillingReport? report,
    BillingSummary? summary,
    bool? isLoading,
    String? error,
  }) {
    return BillingState(
      report: report ?? this.report,
      summary: summary ?? this.summary,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }
}

/// Billing notifier for managing billing state
class BillingNotifier extends StateNotifier<BillingState> {
  final ApiClient _apiClient;

  BillingNotifier(this._apiClient) : super(BillingState());

  /// Load billing report
  Future<void> loadReport() async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final response = await _apiClient.get('/api/billing/report');
      final report = BillingReport.fromJson(response);
      state = state.copyWith(report: report, isLoading: false);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  /// Load billing summary
  Future<void> loadSummary() async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final response = await _apiClient.get('/api/billing/summary');
      final summary = BillingSummary.fromJson(response);
      state = state.copyWith(summary: summary, isLoading: false);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  /// Load both report and summary
  Future<void> loadAll() async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final reportFuture = _apiClient.get('/api/billing/report');
      final summaryFuture = _apiClient.get('/api/billing/summary');

      final results = await Future.wait([reportFuture, summaryFuture]);

      final report = BillingReport.fromJson(results[0]);
      final summary = BillingSummary.fromJson(results[1]);

      state = state.copyWith(
        report: report,
        summary: summary,
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  /// Get CSV export URL
  String get exportUrl => '/api/billing/export';
}

/// Provider for billing state
final billingProvider =
    StateNotifierProvider<BillingNotifier, BillingState>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return BillingNotifier(apiClient);
});
