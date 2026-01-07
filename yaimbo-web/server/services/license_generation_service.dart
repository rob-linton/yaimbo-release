import 'package:uuid/uuid.dart';

import 'crypto_service.dart';

/// Service for generating and managing license keys
class LicenseGenerationService {
  final CryptoService _cryptoService;
  final String _privateKey;
  final String _publicKey;

  LicenseGenerationService({
    required String privateKey,
    required String publicKey,
  })  : _privateKey = privateKey,
        _publicKey = publicKey,
        _cryptoService = CryptoService();

  /// Get the public key (safe to share with clients for verification)
  String get publicKey => _publicKey;

  /// Generate a new license key (v2 with tier support)
  /// Note: maxTenants, apiAccess, and tier have defaults for backward compatibility
  /// with legacy callers. New code should use the tier-specific generators instead.
  Future<String> generateLicense({
    required String customerId,
    String? customerName,
    String? email,
    required int maxDomains,
    int maxTenants = 2, // Default: professional tier
    bool apiAccess = true, // Default: professional tier
    String tier = 'professional', // Default for v1 -> v2 migration
    required DateTime expiresAt,
    required String type,
  }) async {
    final now = DateTime.now();
    final payload = LicensePayload(
      licenseId: const Uuid().v4(),
      customerId: customerId,
      customerName: customerName,
      email: email,
      maxDomains: maxDomains,
      maxTenants: maxTenants,
      apiAccess: apiAccess,
      tier: tier,
      issuedAt: now.millisecondsSinceEpoch ~/ 1000,
      expiresAt: expiresAt.millisecondsSinceEpoch ~/ 1000,
      type: type,
      version: 2,
    );

    return await _cryptoService.createLicenseKey(_privateKey, payload.toJson());
  }

  // ============================================================
  // Tier-specific license generators
  // ============================================================

  /// Generate a Free tier license (forever free, 1 tenant, 1 domain, no API)
  /// Note: Free tier doesn't expire, but we set a far future date
  Future<String> generateFreeLicense({
    required String customerId,
    String? customerName,
    String? email,
  }) async {
    // Free licenses "never" expire (100 years)
    final expiresAt = DateTime.now().add(const Duration(days: 36500));
    return generateLicense(
      customerId: customerId,
      customerName: customerName,
      email: email,
      maxDomains: 1,
      maxTenants: 1,
      apiAccess: false,
      tier: 'free',
      expiresAt: expiresAt,
      type: 'free',
    );
  }

  /// Generate a Personal tier license ($10/mo or $99/yr)
  /// 1 tenant, 3 domains, no API access
  Future<String> generatePersonalLicense({
    required String customerId,
    String? customerName,
    String? email,
    required bool yearly,
  }) async {
    final expiresAt = yearly
        ? DateTime.now().add(const Duration(days: 365))
        : DateTime.now().add(const Duration(days: 30));
    return generateLicense(
      customerId: customerId,
      customerName: customerName,
      email: email,
      maxDomains: 3,
      maxTenants: 1,
      apiAccess: false,
      tier: 'personal',
      expiresAt: expiresAt,
      type: yearly ? 'yearly' : 'monthly',
    );
  }

  /// Generate a Professional tier license ($50/mo or $499/yr)
  /// 2 tenants, 10 domains, full API access
  Future<String> generateProfessionalLicense({
    required String customerId,
    String? customerName,
    String? email,
    required bool yearly,
  }) async {
    final expiresAt = yearly
        ? DateTime.now().add(const Duration(days: 365))
        : DateTime.now().add(const Duration(days: 30));
    return generateLicense(
      customerId: customerId,
      customerName: customerName,
      email: email,
      maxDomains: 10,
      maxTenants: 2,
      apiAccess: true,
      tier: 'professional',
      expiresAt: expiresAt,
      type: yearly ? 'yearly' : 'monthly',
    );
  }

  /// Generate a Business tier license ($150/mo or $1,499/yr)
  /// 5 tenants, 50 domains, full API access
  Future<String> generateBusinessLicense({
    required String customerId,
    String? customerName,
    String? email,
    required bool yearly,
  }) async {
    final expiresAt = yearly
        ? DateTime.now().add(const Duration(days: 365))
        : DateTime.now().add(const Duration(days: 30));
    return generateLicense(
      customerId: customerId,
      customerName: customerName,
      email: email,
      maxDomains: 50,
      maxTenants: 5,
      apiAccess: true,
      tier: 'business',
      expiresAt: expiresAt,
      type: yearly ? 'yearly' : 'monthly',
    );
  }

  /// Generate an Agency tier license ($100/mo or $1,000/yr per tenant)
  /// Unlimited tenants (0), unlimited domains (0), full API access
  /// Note: Agency is usage-based, metered via Stripe
  Future<String> generateAgencyLicense({
    required String customerId,
    String? customerName,
    String? email,
    required bool yearly,
  }) async {
    final expiresAt = yearly
        ? DateTime.now().add(const Duration(days: 365))
        : DateTime.now().add(const Duration(days: 30));
    return generateLicense(
      customerId: customerId,
      customerName: customerName,
      email: email,
      maxDomains: 0, // Unlimited
      maxTenants: 0, // Unlimited (usage-based billing)
      apiAccess: true,
      tier: 'agency',
      expiresAt: expiresAt,
      type: yearly ? 'yearly' : 'monthly',
    );
  }

  // ============================================================
  // Legacy generators (for backward compatibility)
  // ============================================================

  /// Generate a monthly license (30 days from now)
  /// @deprecated Use tier-specific generators instead
  Future<String> generateMonthlyLicense({
    required String customerId,
    String? customerName,
    String? email,
    required int maxDomains,
  }) async {
    // Legacy: default to professional tier
    return generateProfessionalLicense(
      customerId: customerId,
      customerName: customerName,
      email: email,
      yearly: false,
    );
  }

  /// Generate a yearly license (365 days from now)
  /// @deprecated Use tier-specific generators instead
  Future<String> generateYearlyLicense({
    required String customerId,
    String? customerName,
    String? email,
    required int maxDomains,
  }) async {
    // Legacy: default to professional tier
    return generateProfessionalLicense(
      customerId: customerId,
      customerName: customerName,
      email: email,
      yearly: true,
    );
  }

  /// Generate a trial license (30 days, limited domains)
  /// Note: With new pricing, trial is replaced by Free tier
  /// @deprecated Use generateFreeLicense instead
  Future<String> generateTrialLicense({
    required String customerId,
    String? email,
    int maxDomains = 5,
  }) async {
    // Legacy trial now generates a Free tier license
    return generateFreeLicense(
      customerId: customerId,
      email: email,
    );
  }

  /// Verify and parse a license key
  Future<LicensePayload?> verifyLicense(String licenseKey) async {
    final payload = await _cryptoService.parseLicenseKey(_publicKey, licenseKey);
    if (payload == null) return null;
    return LicensePayload.fromJson(payload);
  }

  /// Check if a license key is valid and not expired
  Future<LicenseValidationResult> validateLicense(String licenseKey) async {
    final payload = await verifyLicense(licenseKey);

    if (payload == null) {
      return LicenseValidationResult(
        isValid: false,
        error: 'Invalid license key signature',
      );
    }

    if (payload.isExpired) {
      return LicenseValidationResult(
        isValid: false,
        error: 'License has expired',
        payload: payload,
      );
    }

    return LicenseValidationResult(
      isValid: true,
      payload: payload,
    );
  }
}

/// Result of license validation
class LicenseValidationResult {
  final bool isValid;
  final String? error;
  final LicensePayload? payload;

  LicenseValidationResult({
    required this.isValid,
    this.error,
    this.payload,
  });

  Map<String, dynamic> toJson() => {
        'valid': isValid,
        if (error != null) 'error': error,
        if (payload != null) ...{
          'license_id': payload!.licenseId,
          'customer_id': payload!.customerId,
          'max_domains': payload!.maxDomains,
          'max_tenants': payload!.maxTenants,
          'api_access': payload!.apiAccess,
          'tier': payload!.tier,
          'expires_at': payload!.expiresAt,
          'days_remaining': payload!.daysUntilExpiry,
          'type': payload!.type,
          'version': payload!.version,
        },
      };
}
