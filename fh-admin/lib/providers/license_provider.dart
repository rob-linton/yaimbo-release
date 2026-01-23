import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/api_client.dart';
import 'auth_provider.dart';

/// License status types matching backend LicenseStatus enum
enum LicenseStatusType {
  active,
  expired,
  expiredNoGrace,
  exceeded,
  unlicensed,
  released;

  static LicenseStatusType fromString(String? value) {
    switch (value) {
      case 'active':
        return LicenseStatusType.active;
      case 'expired':
        return LicenseStatusType.expired;
      case 'expiredNoGrace':
        return LicenseStatusType.expiredNoGrace;
      case 'exceeded':
        return LicenseStatusType.exceeded;
      case 'unlicensed':
        return LicenseStatusType.unlicensed;
      case 'released':
        return LicenseStatusType.released;
      default:
        return LicenseStatusType.unlicensed;
    }
  }

  String get displayName {
    switch (this) {
      case LicenseStatusType.active:
        return 'Active';
      case LicenseStatusType.expired:
        return 'Expired (Grace)';
      case LicenseStatusType.expiredNoGrace:
        return 'Expired';
      case LicenseStatusType.exceeded:
        return 'Limit Exceeded';
      case LicenseStatusType.unlicensed:
        return 'Free Tier';
      case LicenseStatusType.released:
        return 'Released';
    }
  }

  bool get isWarning => this == expired;
  bool get isError =>
      this == expiredNoGrace ||
      this == exceeded ||
      this == unlicensed ||
      this == released;
  bool get isOk => this == active;
}

/// License details from the license key payload
class LicenseDetails {
  final String? licenseId;
  final String? customer;
  final String? email;
  final String? type;
  final int? issuedAt;
  final int? expiresAt;
  final int? validatedAt;

  const LicenseDetails({
    this.licenseId,
    this.customer,
    this.email,
    this.type,
    this.issuedAt,
    this.expiresAt,
    this.validatedAt,
  });

  factory LicenseDetails.fromJson(Map<String, dynamic> json) {
    return LicenseDetails(
      licenseId: json['license_id'] as String?,
      customer: json['customer'] as String?,
      email: json['email'] as String?,
      type: json['type'] as String?,
      issuedAt: json['issued_at'] as int?,
      expiresAt: json['expires_at'] as int?,
      validatedAt: json['validated_at'] as int?,
    );
  }

  DateTime? get expiresAtDateTime {
    if (expiresAt == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(expiresAt! * 1000);
  }

  DateTime? get issuedAtDateTime {
    if (issuedAt == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(issuedAt! * 1000);
  }

  int get daysUntilExpiry {
    final expiry = expiresAtDateTime;
    if (expiry == null) return 0;
    return expiry.difference(DateTime.now()).inDays;
  }
}

/// Result of license activation lookup
enum LicenseActivationResultType {
  activated,      // Single license was auto-activated
  multipleLicenses, // Multiple licenses to choose from
  noLicenses,     // No unbound licenses available
  error,          // Error occurred
}

class LicenseActivationResult {
  final LicenseActivationResultType type;
  final Map<String, dynamic>? activatedLicense;
  final List<Map<String, dynamic>>? licenses;
  final String? token; // JWT token for subsequent activation
  final String? message;

  const LicenseActivationResult._({
    required this.type,
    this.activatedLicense,
    this.licenses,
    this.token,
    this.message,
  });

  factory LicenseActivationResult.activated(Map<String, dynamic> license) {
    return LicenseActivationResult._(
      type: LicenseActivationResultType.activated,
      activatedLicense: license,
    );
  }

  factory LicenseActivationResult.multipleLicenses(
    List<Map<String, dynamic>> licenses,
    String? token,
  ) {
    return LicenseActivationResult._(
      type: LicenseActivationResultType.multipleLicenses,
      licenses: licenses,
      token: token,
    );
  }

  factory LicenseActivationResult.noLicenses(String message) {
    return LicenseActivationResult._(
      type: LicenseActivationResultType.noLicenses,
      message: message,
    );
  }

  factory LicenseActivationResult.error(String message) {
    return LicenseActivationResult._(
      type: LicenseActivationResultType.error,
      message: message,
    );
  }

  bool get isActivated => type == LicenseActivationResultType.activated;
  bool get hasMultipleLicenses => type == LicenseActivationResultType.multipleLicenses;
  bool get hasNoLicenses => type == LicenseActivationResultType.noLicenses;
  bool get isError => type == LicenseActivationResultType.error;
}

/// Main license state
class LicenseState {
  final LicenseStatusType status;
  final bool hasLicense;
  final int graceDaysRemaining;
  final int maxDomains;
  final int currentDomains;
  final int maxTenants;
  final int currentTenants;
  final String? tier; // 'free'|'personal'|'professional'|'business'|'agency'
  final bool apiAccess;
  final bool perTenantBilling; // true for Agency tier only
  final String? message;
  final LicenseDetails? license;
  final bool isLoading;
  final String? error;
  final String? instanceId; // This instance's unique ID

  // Phone-home settings
  final bool phoneHomeEnabled;
  final String? phoneHomeUrl;
  final int? phoneHomeLastReport;

  const LicenseState({
    this.status = LicenseStatusType.unlicensed,
    this.hasLicense = false,
    this.graceDaysRemaining = 0,
    this.maxDomains = 0,
    this.currentDomains = 0,
    this.maxTenants = 1,
    this.currentTenants = 0,
    this.tier,
    this.apiAccess = false,
    this.perTenantBilling = false,
    this.message,
    this.license,
    this.isLoading = false,
    this.error,
    this.instanceId,
    this.phoneHomeEnabled = false,
    this.phoneHomeUrl,
    this.phoneHomeLastReport,
  });

  /// Check if current license tier has API access
  bool get hasApiAccess =>
      apiAccess || ['professional', 'business', 'agency'].contains(tier);

  /// Check if Agency tier (per-tenant billing, unlimited tenants)
  bool get isAgencyTier => tier == 'agency';

  /// Check if Free or Personal tier (no tenant licensing features)
  bool get isFreeTier => tier == null || tier == 'free' || tier == 'personal';

  /// Check if tenant licensing features are available (Professional+)
  bool get hasTenantLicensing =>
      tier != null && !['free', 'personal'].contains(tier);

  /// Check if per-tenant quota system is available (Agency tier only)
  /// Non-Agency tiers use only global license limits (max_tenants, max_domains)
  bool get hasQuotaSystem => isAgencyTier;

  LicenseState copyWith({
    LicenseStatusType? status,
    bool? hasLicense,
    int? graceDaysRemaining,
    int? maxDomains,
    int? currentDomains,
    int? maxTenants,
    int? currentTenants,
    String? tier,
    bool? apiAccess,
    bool? perTenantBilling,
    String? message,
    LicenseDetails? license,
    bool? isLoading,
    String? error,
    String? instanceId,
    bool? phoneHomeEnabled,
    String? phoneHomeUrl,
    int? phoneHomeLastReport,
  }) {
    return LicenseState(
      status: status ?? this.status,
      hasLicense: hasLicense ?? this.hasLicense,
      graceDaysRemaining: graceDaysRemaining ?? this.graceDaysRemaining,
      maxDomains: maxDomains ?? this.maxDomains,
      currentDomains: currentDomains ?? this.currentDomains,
      maxTenants: maxTenants ?? this.maxTenants,
      currentTenants: currentTenants ?? this.currentTenants,
      tier: tier ?? this.tier,
      apiAccess: apiAccess ?? this.apiAccess,
      perTenantBilling: perTenantBilling ?? this.perTenantBilling,
      message: message,
      license: license ?? this.license,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      instanceId: instanceId ?? this.instanceId,
      phoneHomeEnabled: phoneHomeEnabled ?? this.phoneHomeEnabled,
      phoneHomeUrl: phoneHomeUrl ?? this.phoneHomeUrl,
      phoneHomeLastReport: phoneHomeLastReport ?? this.phoneHomeLastReport,
    );
  }
}

/// License state notifier
class LicenseNotifier extends StateNotifier<LicenseState> {
  final ApiClient apiClient;

  LicenseNotifier(this.apiClient) : super(const LicenseState());

  /// Set tier from session response (for non-super-admin users)
  /// This is used when the full license endpoint is not accessible
  void setTierFromSession(String tier) {
    state = state.copyWith(
      tier: tier,
      isLoading: false,
      // Infer status from tier - if we have a tier, license is active
      status: LicenseStatusType.active,
      hasLicense: tier != 'free',
    );
  }

  /// Load license status from /api/admin/license
  Future<void> loadLicenseStatus() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.getLicenseStatus();

      LicenseDetails? licenseDetails;
      if (result['license'] != null) {
        licenseDetails =
            LicenseDetails.fromJson(result['license'] as Map<String, dynamic>);
      }

      state = state.copyWith(
        status: LicenseStatusType.fromString(result['status'] as String?),
        hasLicense: result['has_license'] as bool? ?? false,
        graceDaysRemaining: result['grace_days_remaining'] as int? ?? 0,
        maxDomains: result['max_domains'] as int? ?? 0,
        currentDomains: result['current_domains'] as int? ?? 0,
        maxTenants: result['max_tenants'] as int? ?? 1,
        currentTenants: result['current_tenants'] as int? ?? 0,
        tier: result['tier'] as String?,
        apiAccess: result['api_access'] as bool? ?? false,
        perTenantBilling: result['per_tenant_billing'] as bool? ?? false,
        message: result['message'] as String?,
        license: licenseDetails,
        isLoading: false,
        instanceId: result['instance_id'] as String?,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  /// Upload license key via PUT /api/admin/license
  Future<bool> uploadLicense(String licenseKey) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      await apiClient.uploadLicense(licenseKey);
      await loadLicenseStatus(); // Refresh status
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return false;
    }
  }

  /// Remove license via DELETE /api/admin/license
  Future<bool> removeLicense() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      await apiClient.removeLicense();
      await loadLicenseStatus(); // Refresh status
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return false;
    }
  }

  /// Activate license by ID via POST /api/admin/license/activate
  /// Token is the portal JWT token for authentication (from lookupByEmail)
  Future<bool> activateLicenseById(String licenseId, {String? portalUrl, String? token}) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      await apiClient.activateLicense(licenseId, portalUrl: portalUrl, token: token);
      await loadLicenseStatus(); // Refresh status
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return false;
    }
  }

  /// Force refresh license from portal via POST /api/admin/license/refresh
  Future<bool> refreshLicense() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      await apiClient.refreshLicense();
      await loadLicenseStatus(); // Refresh status
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return false;
    }
  }

  /// Lookup licenses by email and password via POST /api/admin/license/lookup
  /// Returns map with 'licenses' list and 'token' for subsequent calls
  Future<Map<String, dynamic>> lookupLicensesByEmail(String email, String password) async {
    final result = await apiClient.lookupLicensesByEmail(email, password);
    if (result['success'] == true) {
      final licenses = (result['licenses'] as List<dynamic>?)
              ?.map((l) => l as Map<String, dynamic>)
              .toList() ??
          [];
      return {
        'licenses': licenses,
        'token': result['token'] as String?,
      };
    }
    throw Exception(result['error'] ?? 'Failed to lookup licenses');
  }

  /// Lookup and activate a license using stored portal credentials
  /// Returns:
  /// - 'activated': true if single unbound license was auto-activated
  /// - 'licenses': list of unbound licenses for picker (if multiple)
  /// - 'error': error message (if no licenses or auth failed)
  Future<LicenseActivationResult> lookupAndActivate() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      // Lookup licenses using stored credentials
      final result = await apiClient.lookupLinkedLicenses();

      if (result['success'] != true) {
        final message = result['message'] as String? ?? 'Failed to lookup licenses';
        state = state.copyWith(isLoading: false, error: message);
        return LicenseActivationResult.error(message);
      }

      final token = result['token'] as String?;
      final allLicenses = (result['licenses'] as List<dynamic>?)
              ?.map((l) => l as Map<String, dynamic>)
              .toList() ??
          [];

      // Filter to unbound licenses only (is_bound == false or not set)
      final unboundLicenses = allLicenses.where((license) {
        final isBound = license['is_bound'] as bool? ?? false;
        return !isBound;
      }).toList();

      if (unboundLicenses.isEmpty) {
        state = state.copyWith(isLoading: false);
        return LicenseActivationResult.noLicenses(
          'No available licenses. All your licenses are already activated on other instances, or you need to purchase one at yaimbo.example.com',
        );
      }

      if (unboundLicenses.length == 1) {
        // Auto-activate the single unbound license
        final license = unboundLicenses.first;
        final licenseId = license['id'] as String?;

        if (licenseId == null) {
          state = state.copyWith(isLoading: false, error: 'Invalid license data');
          return LicenseActivationResult.error('Invalid license data');
        }

        final success = await activateLicenseById(licenseId, token: token);
        if (success) {
          return LicenseActivationResult.activated(license);
        } else {
          return LicenseActivationResult.error(state.error ?? 'Activation failed');
        }
      }

      // Multiple unbound licenses - return for picker
      state = state.copyWith(isLoading: false);
      return LicenseActivationResult.multipleLicenses(unboundLicenses, token);

    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return LicenseActivationResult.error(e.toString());
    }
  }

  /// Load phone-home settings from /api/admin/phone-home
  Future<void> loadPhoneHomeSettings() async {
    try {
      final result = await apiClient.getPhoneHomeSettings();
      state = state.copyWith(
        phoneHomeEnabled: result['enabled'] as bool? ?? false,
        phoneHomeUrl: result['url'] as String?,
        phoneHomeLastReport: result['last_report'] as int?,
      );
    } catch (e) {
      // Non-critical, don't set error state
    }
  }

  /// Update phone-home settings via PUT /api/admin/phone-home
  Future<bool> updatePhoneHome({bool? enabled, String? url}) async {
    try {
      await apiClient.updatePhoneHomeSettings(enabled: enabled, url: url);
      await loadPhoneHomeSettings();
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  /// Load all license data (status + phone-home)
  Future<void> loadAll() async {
    await Future.wait([
      loadLicenseStatus(),
      loadPhoneHomeSettings(),
    ]);
  }
}

/// License provider
final licenseProvider =
    StateNotifierProvider<LicenseNotifier, LicenseState>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return LicenseNotifier(apiClient);
});
