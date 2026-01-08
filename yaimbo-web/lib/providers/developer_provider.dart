import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/api_service.dart';
import 'auth_provider.dart';

/// Developer dashboard state
class DeveloperState {
  final bool isLoading;
  final String? error;
  final DeveloperOverview? overview;
  final List<Map<String, dynamic>> licenses;
  final List<Map<String, dynamic>> customers;
  final Map<String, dynamic>? analytics;
  final int totalLicenses;
  final int totalCustomers;

  const DeveloperState({
    this.isLoading = false,
    this.error,
    this.overview,
    this.licenses = const [],
    this.customers = const [],
    this.analytics,
    this.totalLicenses = 0,
    this.totalCustomers = 0,
  });

  DeveloperState copyWith({
    bool? isLoading,
    String? error,
    DeveloperOverview? overview,
    List<Map<String, dynamic>>? licenses,
    List<Map<String, dynamic>>? customers,
    Map<String, dynamic>? analytics,
    int? totalLicenses,
    int? totalCustomers,
  }) {
    return DeveloperState(
      isLoading: isLoading ?? this.isLoading,
      error: error,
      overview: overview ?? this.overview,
      licenses: licenses ?? this.licenses,
      customers: customers ?? this.customers,
      analytics: analytics ?? this.analytics,
      totalLicenses: totalLicenses ?? this.totalLicenses,
      totalCustomers: totalCustomers ?? this.totalCustomers,
    );
  }
}

/// Developer overview data
class DeveloperOverview {
  final int totalLicenses;
  final int activeLicenses;
  final int expiredLicenses;
  final int trialLicenses;
  final int totalCustomers;
  final int domainsLicensed;
  final int domainsInUse;
  final int activeInstances;
  final int totalRequests;
  final int totalBytesIn;
  final int totalBytesOut;
  final int expiringSoon;
  final List<Map<String, dynamic>> expiringLicenses;

  DeveloperOverview({
    required this.totalLicenses,
    required this.activeLicenses,
    required this.expiredLicenses,
    required this.trialLicenses,
    required this.totalCustomers,
    required this.domainsLicensed,
    required this.domainsInUse,
    required this.activeInstances,
    required this.totalRequests,
    required this.totalBytesIn,
    required this.totalBytesOut,
    required this.expiringSoon,
    required this.expiringLicenses,
  });

  factory DeveloperOverview.fromJson(Map<String, dynamic> json) {
    final licenses = json['licenses'] as Map<String, dynamic>? ?? {};
    final customers = json['customers'] as Map<String, dynamic>? ?? {};
    final domains = json['domains'] as Map<String, dynamic>? ?? {};
    final usage = json['usage'] as Map<String, dynamic>? ?? {};
    final expiringList = json['expiring_licenses'] as List<dynamic>? ?? [];

    return DeveloperOverview(
      totalLicenses: _parseInt(licenses['total']),
      activeLicenses: _parseInt(licenses['active']),
      expiredLicenses: _parseInt(licenses['expired']),
      trialLicenses: _parseInt(licenses['trial']),
      totalCustomers: _parseInt(customers['total']),
      domainsLicensed: _parseInt(domains['licensed']),
      domainsInUse: _parseInt(domains['in_use']),
      activeInstances: _parseInt(usage['active_instances']),
      totalRequests: _parseInt(usage['total_requests']),
      totalBytesIn: _parseInt(usage['total_bytes_in']),
      totalBytesOut: _parseInt(usage['total_bytes_out']),
      expiringSoon: _parseInt(json['expiring_soon']),
      expiringLicenses: expiringList.map((e) => e as Map<String, dynamic>).toList(),
    );
  }

  /// Safely parse an int from either int or String
  static int _parseInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }
}

/// Developer state notifier
class DeveloperStateNotifier extends StateNotifier<DeveloperState> {
  final ApiService _api;

  DeveloperStateNotifier(this._api) : super(const DeveloperState());

  /// Load developer dashboard overview
  Future<void> loadOverview() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final data = await _api.getDeveloperOverview();
      final overview = DeveloperOverview.fromJson(data);
      state = state.copyWith(
        isLoading: false,
        overview: overview,
      );
    } on ApiException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: 'Failed to load overview: $e');
    }
  }

  /// Load licenses list
  Future<void> loadLicenses({String? query, String? status, int limit = 50, int offset = 0}) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final data = await _api.getDeveloperLicenses(
        query: query,
        status: status,
        limit: limit,
        offset: offset,
      );
      final licenses = (data['licenses'] as List<dynamic>)
          .map((e) => e as Map<String, dynamic>)
          .toList();
      final total = data['total'] as int? ?? 0;

      state = state.copyWith(
        isLoading: false,
        licenses: licenses,
        totalLicenses: total,
      );
    } on ApiException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: 'Failed to load licenses: $e');
    }
  }

  /// Load customers list
  Future<void> loadCustomers({int limit = 50, int offset = 0}) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final data = await _api.getDeveloperCustomers(limit: limit, offset: offset);
      final customers = (data['customers'] as List<dynamic>)
          .map((e) => e as Map<String, dynamic>)
          .toList();
      final total = data['total'] as int? ?? 0;

      state = state.copyWith(
        isLoading: false,
        customers: customers,
        totalCustomers: total,
      );
    } on ApiException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: 'Failed to load customers: $e');
    }
  }

  /// Load analytics
  Future<void> loadAnalytics({String period = '7d'}) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final data = await _api.getDeveloperAnalytics(period: period);
      state = state.copyWith(
        isLoading: false,
        analytics: data,
      );
    } on ApiException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: 'Failed to load analytics: $e');
    }
  }

  /// Generate a new license
  /// Uses tier system: free, personal, professional, business, agency
  Future<Map<String, dynamic>?> generateLicense({
    required String email,
    required String tier,
    required String licenseType,
    int? expiresInDays,
    bool sendEmail = true,
  }) async {
    try {
      return await _api.generateLicense(
        email: email,
        tier: tier,
        licenseType: licenseType,
        expiresInDays: expiresInDays,
        sendEmail: sendEmail,
      );
    } on ApiException catch (e) {
      state = state.copyWith(error: e.message);
      return null;
    } catch (e) {
      state = state.copyWith(error: 'Failed to generate license: $e');
      return null;
    }
  }

  /// Revoke a license
  Future<bool> revokeLicense(String licenseId) async {
    try {
      await _api.revokeLicense(licenseId);
      await loadLicenses(); // Refresh list
      return true;
    } on ApiException catch (e) {
      state = state.copyWith(error: e.message);
      return false;
    } catch (e) {
      state = state.copyWith(error: 'Failed to revoke license: $e');
      return false;
    }
  }

  /// Force release license binding
  Future<bool> forceReleaseLicense(String licenseId) async {
    try {
      await _api.forceReleaseLicense(licenseId);
      await loadLicenses(); // Refresh list
      return true;
    } on ApiException catch (e) {
      state = state.copyWith(error: e.message);
      return false;
    } catch (e) {
      state = state.copyWith(error: 'Failed to release license: $e');
      return false;
    }
  }

  /// Update a license
  Future<bool> updateLicense(String licenseId, Map<String, dynamic> updates) async {
    try {
      await _api.updateLicense(licenseId, updates);
      await loadLicenses(); // Refresh list
      return true;
    } on ApiException catch (e) {
      state = state.copyWith(error: e.message);
      return false;
    } catch (e) {
      state = state.copyWith(error: 'Failed to update license: $e');
      return false;
    }
  }

  /// Clear error
  void clearError() {
    state = state.copyWith(error: null);
  }
}

/// Developer state provider
final developerStateProvider = StateNotifierProvider<DeveloperStateNotifier, DeveloperState>(
  (ref) {
    final api = ref.watch(apiServiceProvider);
    return DeveloperStateNotifier(api);
  },
);
