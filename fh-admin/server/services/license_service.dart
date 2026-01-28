import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:shelf/shelf.dart';

import '../redis_service.dart';

/// License status enumeration
enum LicenseStatus {
  active, // Valid license
  expired, // License expired (within 14-day grace)
  expiredNoGrace, // License expired (beyond 14-day grace)
  exceeded, // Domain limit exceeded
  unlicensed, // No license (free tier limits: 1 tenant, 1 domain, no API)
  released, // License was released (transferred to another instance)
}

/// Parsed license payload from a signed license key
/// Version 1: Original schema (max_domains only)
/// Version 2: Extended schema (max_tenants, api_access, tier)
class LicensePayload {
  final String licenseId;
  final String? customer;
  final String? email;
  final int maxDomains;
  final int issuedAt;
  final int expiresAt;
  final String type; // 'monthly' | 'yearly' | 'free'
  final int version;

  // Version 2 fields (new pricing tiers)
  final int maxTenants; // 0 = unlimited (Agency tier)
  final bool apiAccess; // false for Free/Personal tiers
  final String tier; // 'free', 'personal', 'professional', 'business', 'agency'

  LicensePayload({
    required this.licenseId,
    this.customer,
    this.email,
    required this.maxDomains,
    required this.issuedAt,
    required this.expiresAt,
    required this.type,
    required this.version,
    // Version 2 fields with defaults for backward compatibility
    this.maxTenants = 1,
    this.apiAccess = true,
    this.tier = 'professional',
  });

  factory LicensePayload.fromJson(Map<String, dynamic> json) {
    final version = json['version'] as int? ?? 1;

    // Handle v1 licenses: infer tier from max_domains
    String tier;
    int maxTenants;
    bool apiAccess;

    if (version == 1) {
      // Backward compatibility: v1 licenses get professional tier defaults
      tier = 'professional';
      maxTenants = 2;
      apiAccess = true;
    } else {
      // v2+ licenses have explicit tier fields
      tier = json['tier'] as String? ?? 'professional';
      maxTenants = json['max_tenants'] as int? ?? 1;
      apiAccess = json['api_access'] as bool? ?? true;
    }

    return LicensePayload(
      licenseId: json['license_id'] as String,
      customer: json['customer'] as String?,
      email: json['email'] as String?,
      maxDomains: json['max_domains'] as int,
      issuedAt: json['issued_at'] as int,
      expiresAt: json['expires_at'] as int,
      type: json['type'] as String? ?? 'yearly',
      version: version,
      maxTenants: maxTenants,
      apiAccess: apiAccess,
      tier: tier,
    );
  }

  Map<String, dynamic> toJson() => {
        'license_id': licenseId,
        'customer': customer,
        'email': email,
        'max_domains': maxDomains,
        'max_tenants': maxTenants,
        'api_access': apiAccess,
        'tier': tier,
        'issued_at': issuedAt,
        'expires_at': expiresAt,
        'type': type,
        'version': version,
      };

  bool get isExpired {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return now > expiresAt;
  }

  int get daysUntilExpiry {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return ((expiresAt - now) / 86400).ceil();
  }

  int get daysSinceExpiry {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return ((now - expiresAt) / 86400).ceil();
  }

  /// Check if this is an unlimited tier (Agency)
  bool get isUnlimitedTenants => maxTenants == 0;

  /// Check if this is an unlimited domains tier (Agency)
  bool get isUnlimitedDomains => maxDomains == 0;

  /// Check if this is the free tier
  bool get isFreeTier => tier == 'free';
}

/// Service for managing Yaimbo license keys
class LicenseService {
  final RedisService redisService;

  /// Grace period in days after license expiry
  static const int graceDays = 14;

  /// Default portal URL for auto-fetch
  static const String defaultPortalUrl = 'https://portal.yaimbo.example.com';

  LicenseService({required this.redisService});

  // ============================================
  // Tier Helpers
  // ============================================

  /// Check if current license is Agency tier (per-tenant billing, unlimited tenants)
  /// This checks the Redis key directly, which is set from the license payload.
  /// For unlicensed instances, this returns false (unlicensed = free tier).
  Future<bool> isAgencyTier() async {
    final tier = await redisService.get('fh:license:tier');
    return tier == 'agency';
  }

  // ============================================
  // License Key Validation
  // ============================================

  /// Validate a license key signature using Ed25519
  /// Key format: base64(JSON payload).base64(signature)
  /// Returns the parsed payload if valid, null if invalid
  Future<LicensePayload?> validateLicenseKey(String licenseKey) async {
    try {
      final parts = licenseKey.split('.');
      if (parts.length != 2) {
        return null;
      }

      final payloadBase64 = parts[0];
      final signatureBase64 = parts[1];

      // Decode components
      final payloadBytes = base64Decode(payloadBase64);
      final signatureBytes = base64Decode(signatureBase64);

      // Get public key from Redis (set during setup)
      final publicKeyBase64 = await redisService.get('fh:license:public_key');
      if (publicKeyBase64 == null || publicKeyBase64.isEmpty) {
        // No public key configured - cannot validate
        return null;
      }

      final publicKeyBytes = base64Decode(publicKeyBase64);

      // Verify Ed25519 signature
      final algorithm = Ed25519();
      final publicKey = SimplePublicKey(
        publicKeyBytes,
        type: KeyPairType.ed25519,
      );
      final signature = Signature(signatureBytes, publicKey: publicKey);

      final isValid = await algorithm.verify(payloadBytes, signature: signature);

      if (!isValid) {
        return null;
      }

      // Parse and return payload
      final payloadJson = utf8.decode(payloadBytes);
      final payloadMap = jsonDecode(payloadJson) as Map<String, dynamic>;
      return LicensePayload.fromJson(payloadMap);
    } catch (e) {
      // Any parsing/crypto error means invalid key
      return null;
    }
  }

  /// Parse a license key payload without verifying signature
  /// Useful for displaying info about an invalid key
  LicensePayload? parseLicensePayload(String licenseKey) {
    try {
      final parts = licenseKey.split('.');
      if (parts.length != 2) return null;

      final payloadBytes = base64Decode(parts[0]);
      final payloadJson = utf8.decode(payloadBytes);
      final payloadMap = jsonDecode(payloadJson) as Map<String, dynamic>;
      return LicensePayload.fromJson(payloadMap);
    } catch (e) {
      return null;
    }
  }

  // ============================================
  // License Storage
  // ============================================

  /// Store a validated license key in Redis
  Future<void> storeLicense(String licenseKey, LicensePayload payload) async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    await redisService.set('fh:license:key', licenseKey);
    await redisService.set('fh:license:license_id', payload.licenseId);
    // Also set fh:license:id to match for portal sync operations
    // This ensures syncLicenseStatus() checks the correct license
    await redisService.set('fh:license:id', payload.licenseId);
    await redisService.set('fh:license:max_domains', payload.maxDomains.toString());
    await redisService.set('fh:license:expires_at', payload.expiresAt.toString());
    await redisService.set('fh:license:issued_at', payload.issuedAt.toString());
    await redisService.set('fh:license:type', payload.type);
    await redisService.set('fh:license:validated_at', now.toString());

    // Version 2 fields
    await redisService.set('fh:license:max_tenants', payload.maxTenants.toString());
    await redisService.set('fh:license:api_access', payload.apiAccess.toString());
    await redisService.set('fh:license:tier', payload.tier);
    await redisService.set('fh:license:version', payload.version.toString());

    if (payload.customer != null) {
      await redisService.set('fh:license:customer', payload.customer!);
    }
    if (payload.email != null) {
      await redisService.set('fh:license:email', payload.email!);
    }

    // Refresh status after storing
    await refreshStatus();
  }

  /// Remove license from Redis (revert to trial/unlicensed)
  /// Note: portal_url is preserved as it's configuration, not license state
  Future<void> removeLicense() async {
    final keys = [
      'fh:license:key',
      'fh:license:id',
      'fh:license:license_id',
      'fh:license:mode',
      // 'fh:license:portal_url' - preserved for re-activation
      'fh:license:last_fetch',
      'fh:license:max_domains',
      'fh:license:max_tenants',
      'fh:license:api_access',
      'fh:license:tier',
      'fh:license:version',
      'fh:license:expires_at',
      'fh:license:issued_at',
      'fh:license:type',
      'fh:license:customer',
      'fh:license:email',
      'fh:license:validated_at',
      'fh:license:bound_at',
    ];

    for (final key in keys) {
      await redisService.del(key);
    }

    // Clear email sent flags
    for (final days in [14, 7, 3, 1]) {
      await redisService.del('fh:license:email_sent:$days');
    }
    await redisService.del('fh:license:email_sent:expired');

    // Refresh status
    await refreshStatus();
  }

  /// Get stored license key
  Future<String?> getLicenseKey() async {
    return await redisService.get('fh:license:key');
  }

  /// Set public key for license validation
  Future<void> setPublicKey(String publicKeyBase64) async {
    await redisService.set('fh:license:public_key', publicKeyBase64);
  }

  /// Get public key
  Future<String?> getPublicKey() async {
    return await redisService.get('fh:license:public_key');
  }

  // ============================================
  // Instance ID Management
  // ============================================

  /// Get or create the instance ID
  Future<String> getInstanceId() async {
    var instanceId = await redisService.get('fh:instance:id');
    if (instanceId == null || instanceId.isEmpty) {
      // Generate new instance ID (UUID v4)
      instanceId = _generateUuid();
      await redisService.set('fh:instance:id', instanceId);
    }
    return instanceId;
  }

  String _generateUuid() {
    // Simple UUID v4 generation
    final random = DateTime.now().millisecondsSinceEpoch;
    return '${_hex(random)}-${_hex(random ~/ 1000)}-4${_hex(random ~/ 10000).substring(1)}-${_hex(random ~/ 100000)}-${_hex(random)}${_hex(random ~/ 10)}';
  }

  String _hex(int value) {
    return (value.abs() % 65536).toRadixString(16).padLeft(4, '0');
  }

  // ============================================
  // License Status
  // ============================================

  /// Refresh and store the current license status
  Future<LicenseStatus> refreshStatus() async {
    final status = await _calculateStatus();
    await redisService.set('fh:license:status', status.name);

    // Publish update to fh-client
    await _publishLicenseUpdate();

    return status;
  }

  /// Get the current license status from Redis
  Future<LicenseStatus> getLicenseStatus() async {
    final statusStr = await redisService.get('fh:license:status');
    if (statusStr == null) {
      // First time - calculate and store
      return await refreshStatus();
    }

    return LicenseStatus.values.firstWhere(
      (s) => s.name == statusStr,
      orElse: () => LicenseStatus.unlicensed,
    );
  }

  /// Calculate current status based on license
  /// No license = unlicensed (free tier limits: 1 tenant, 1 domain, no API, forever)
  Future<LicenseStatus> _calculateStatus() async {
    // Check if we have a license
    final licenseKey = await getLicenseKey();

    if (licenseKey != null && licenseKey.isNotEmpty) {
      final payload = await validateLicenseKey(licenseKey);

      if (payload != null) {
        // Valid signature - check expiry
        if (!payload.isExpired) {
          // Check domain limit
          final totalDomains = await _getTotalDomainCount();
          if (totalDomains > payload.maxDomains && payload.maxDomains > 0) {
            return LicenseStatus.exceeded;
          }
          return LicenseStatus.active;
        }

        // Expired - check grace period
        if (payload.daysSinceExpiry <= graceDays) {
          return LicenseStatus.expired;
        }

        return LicenseStatus.expiredNoGrace;
      }
    }

    // No valid license = unlicensed (free tier limits forever)
    return LicenseStatus.unlicensed;
  }

  /// Get total domain count across all tenants
  Future<int> _getTotalDomainCount() async {
    final countStr = await redisService.get('fh:metrics:total:domains');
    return int.tryParse(countStr ?? '0') ?? 0;
  }

  /// Get total tenant count (excluding default tenant)
  Future<int> _getTotalTenantCount() async {
    final tenants = await redisService.smembers('fh:tenants');
    // Exclude the 'default' tenant from count
    return tenants.where((t) => t != 'default').length;
  }

  /// Publish license update to fh-client via pub/sub
  Future<void> _publishLicenseUpdate() async {
    try {
      await redisService.publish(
        'fh:routes:updates',
        jsonEncode({'action': 'license_updated'}),
      );
    } catch (e) {
      // Non-critical - fh-client will refresh on next request
    }
  }

  // ============================================
  // License Information
  // ============================================

  /// Get full license information for API response
  Future<Map<String, dynamic>> getLicenseInfo() async {
    final status = await getLicenseStatus();
    final instanceId = await getInstanceId();

    final info = <String, dynamic>{
      'status': status.name,
      'instance_id': instanceId,
      'grace_days': graceDays,
    };

    // Add license details if present
    final licenseKey = await getLicenseKey();
    if (licenseKey != null && licenseKey.isNotEmpty) {
      final payload = parseLicensePayload(licenseKey);
      if (payload != null) {
        info['license'] = {
          'license_id': payload.licenseId,
          'customer': payload.customer,
          'email': payload.email,
          'max_domains': payload.maxDomains,
          'max_tenants': payload.maxTenants,
          'api_access': payload.apiAccess,
          'tier': payload.tier,
          'version': payload.version,
          'issued_at': payload.issuedAt,
          'expires_at': payload.expiresAt,
          'type': payload.type,
          'days_until_expiry': payload.daysUntilExpiry,
          'is_expired': payload.isExpired,
        };

        // Domain and tenant usage
        final totalDomains = await _getTotalDomainCount();
        final totalTenants = await _getTotalTenantCount();
        info['usage'] = {
          'domains_used': totalDomains,
          'domains_limit': payload.maxDomains,
          'domains_remaining':
              payload.maxDomains > 0 ? payload.maxDomains - totalDomains : -1,
          'tenants_used': totalTenants,
          'tenants_limit': payload.maxTenants,
          'tenants_remaining':
              payload.maxTenants > 0 ? payload.maxTenants - totalTenants : -1,
        };
      }
    }

    // License mode and portal info
    final mode = await redisService.get('fh:license:mode');
    final portalUrl = await redisService.get('fh:license:portal_url');
    final lastFetch = await redisService.get('fh:license:last_fetch');

    info['activation'] = {
      'mode': mode ?? 'none',
      'portal_url': portalUrl ?? defaultPortalUrl,
      'last_fetch': lastFetch != null ? int.tryParse(lastFetch) : null,
    };

    return info;
  }

  // ============================================
  // Feature Checks
  // ============================================

  /// Check if a feature is allowed based on license status
  /// Returns null if allowed, or error Response if not
  /// Note: unlicensed users can still write (with free tier limits)
  Future<Response?> checkLicenseForWrites() async {
    final status = await getLicenseStatus();

    switch (status) {
      case LicenseStatus.active:
      case LicenseStatus.unlicensed:
        return null; // Allowed (unlicensed has free tier limits enforced elsewhere)

      case LicenseStatus.expired:
        return Response(
          402,
          body: jsonEncode({
            'error': 'license_expired',
            'message':
                'Your Yaimbo license has expired. Please renew to add new domains or routes.',
            'grace_days_remaining': graceDays -
                ((await _getExpiredPayload())?.daysSinceExpiry ?? 0),
          }),
          headers: {'content-type': 'application/json'},
        );

      case LicenseStatus.expiredNoGrace:
        return Response(
          402,
          body: jsonEncode({
            'error': 'license_expired',
            'message':
                'Your Yaimbo license has expired. Please renew to continue.',
          }),
          headers: {'content-type': 'application/json'},
        );

      case LicenseStatus.exceeded:
        return Response(
          402,
          body: jsonEncode({
            'error': 'domain_limit_exceeded',
            'message':
                'You have reached your domain limit. Please upgrade your license.',
          }),
          headers: {'content-type': 'application/json'},
        );

      case LicenseStatus.released:
        return Response(
          402,
          body: jsonEncode({
            'error': 'license_released',
            'message':
                'This license has been transferred to another instance. Please re-activate.',
          }),
          headers: {'content-type': 'application/json'},
        );
    }
  }

  Future<LicensePayload?> _getExpiredPayload() async {
    final key = await getLicenseKey();
    if (key == null) return null;
    return parseLicensePayload(key);
  }

  /// Check global domain quota against license
  /// Unlicensed = free tier limit (1 domain)
  Future<Response?> checkGlobalDomainQuota() async {
    final status = await getLicenseStatus();

    // Check write permission first (blocks expired, released, etc.)
    if (status != LicenseStatus.active && status != LicenseStatus.unlicensed) {
      return await checkLicenseForWrites();
    }

    // Unlicensed = free tier limit (1 domain)
    if (status == LicenseStatus.unlicensed) {
      final totalDomains = await _getTotalDomainCount();
      if (totalDomains >= 1) {
        return Response(
          402,
          body: jsonEncode({
            'error': 'domain_limit_exceeded',
            'message':
                'Free tier is limited to 1 domain. Please upgrade to add more domains.',
            'current': totalDomains,
            'limit': 1,
          }),
          headers: {'content-type': 'application/json'},
        );
      }
      return null;
    }

    // Active license - check against license limit
    final licenseKey = await getLicenseKey();
    if (licenseKey == null) return null;

    final payload = parseLicensePayload(licenseKey);
    if (payload == null || payload.maxDomains == 0) {
      return null; // Unlimited
    }

    final totalDomains = await _getTotalDomainCount();
    if (totalDomains >= payload.maxDomains) {
      return Response(
        402,
        body: jsonEncode({
          'error': 'domain_limit_exceeded',
          'message':
              'You have reached your license limit of ${payload.maxDomains} domains. Please upgrade.',
          'current': totalDomains,
          'limit': payload.maxDomains,
        }),
        headers: {'content-type': 'application/json'},
      );
    }

    return null;
  }

  // ============================================
  // Activation Mode
  // ============================================

  /// Set license activation mode
  Future<void> setActivationMode(String mode, {String? portalUrl}) async {
    await redisService.set('fh:license:mode', mode);
    if (portalUrl != null) {
      await redisService.set('fh:license:portal_url', portalUrl);
    }
  }

  /// Update last fetch timestamp
  Future<void> updateLastFetch() async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await redisService.set('fh:license:last_fetch', now.toString());
  }

  // ============================================
  // Header Injection Status
  // ============================================

  /// Get the header value to inject for expired/unlicensed state
  /// Returns null if no header should be injected
  Future<String?> getHeaderInjectionValue() async {
    final status = await getLicenseStatus();

    switch (status) {
      case LicenseStatus.expiredNoGrace:
        return 'expired';
      case LicenseStatus.unlicensed:
        return 'unlicensed';
      case LicenseStatus.exceeded:
        return 'exceeded';
      default:
        return null; // No header injection
    }
  }

  // ============================================
  // Tenant and API Access Quota Checks (v2)
  // ============================================

  /// Check global tenant quota against license
  /// Unlicensed (Free tier) = cannot create any tenants (default only)
  /// Returns null if allowed, or error Response if not
  Future<Response?> checkGlobalTenantQuota() async {
    final status = await getLicenseStatus();

    // Check write permission first (blocks expired, released, etc.)
    if (status != LicenseStatus.active && status != LicenseStatus.unlicensed) {
      return await checkLicenseForWrites();
    }

    // Unlicensed = Free tier: Cannot create ANY tenants (default only)
    if (status == LicenseStatus.unlicensed) {
      return Response(
        403,
        body: jsonEncode({
          'error': 'free_tier_no_tenants',
          'message':
              'Free tier cannot create additional tenants. Upgrade to Personal or higher to add tenants.',
        }),
        headers: {'content-type': 'application/json'},
      );
    }

    // Check against license limit
    final licenseKey = await getLicenseKey();
    if (licenseKey == null) return null;

    final payload = parseLicensePayload(licenseKey);
    if (payload == null || payload.maxTenants == 0) {
      return null; // Unlimited (Agency tier)
    }

    final totalTenants = await _getTotalTenantCount();
    if (totalTenants >= payload.maxTenants) {
      return Response(
        402,
        body: jsonEncode({
          'error': 'tenant_limit_exceeded',
          'message':
              'You have reached your license limit of ${payload.maxTenants} tenants. Please upgrade.',
          'current': totalTenants,
          'limit': payload.maxTenants,
        }),
        headers: {'content-type': 'application/json'},
      );
    }

    return null;
  }

  /// Check if API access is allowed for the current license
  /// Unlicensed = no API access (free tier)
  /// Returns null if allowed, or error Response if not
  Future<Response?> checkApiAccess() async {
    final status = await getLicenseStatus();

    // Unlicensed = no API access (free tier)
    if (status == LicenseStatus.unlicensed) {
      return Response(
        403,
        body: jsonEncode({
          'error': 'api_access_denied',
          'message':
              'API access is not available on the free tier. Please upgrade to Professional or higher.',
        }),
        headers: {'content-type': 'application/json'},
      );
    }

    if (status != LicenseStatus.active) {
      return await checkLicenseForWrites();
    }

    // Check against license
    final licenseKey = await getLicenseKey();
    if (licenseKey == null) {
      return Response(
        403,
        body: jsonEncode({
          'error': 'api_access_denied',
          'message': 'API access requires a valid license.',
        }),
        headers: {'content-type': 'application/json'},
      );
    }

    final payload = parseLicensePayload(licenseKey);
    if (payload == null) {
      return Response(
        403,
        body: jsonEncode({
          'error': 'api_access_denied',
          'message': 'Invalid license. API access denied.',
        }),
        headers: {'content-type': 'application/json'},
      );
    }

    if (!payload.apiAccess) {
      return Response(
        403,
        body: jsonEncode({
          'error': 'api_access_denied',
          'message':
              'API access is not included in your ${payload.tier} plan. Please upgrade to Professional or higher.',
          'tier': payload.tier,
        }),
        headers: {'content-type': 'application/json'},
      );
    }

    return null;
  }

  /// Get the current license tier
  /// Returns 'free' if no license (unlicensed)
  Future<String> getCurrentTier() async {
    final status = await getLicenseStatus();

    if (status != LicenseStatus.active) {
      return 'free'; // Unlicensed/expired = free tier
    }

    final licenseKey = await getLicenseKey();
    if (licenseKey == null) {
      // Fall back to directly stored tier (for testing/simple setups)
      final storedTier = await redisService.get('fh:license:tier');
      return storedTier ?? 'free';
    }

    final payload = parseLicensePayload(licenseKey);
    return payload?.tier ?? 'free';
  }

  /// Check if the current license has API access
  Future<bool> hasApiAccess() async {
    final response = await checkApiAccess();
    return response == null;
  }

  /// Get the max tenants allowed by the license
  /// Returns 1 for unlicensed/free, 0 for unlimited (Agency)
  Future<int> getMaxTenants() async {
    final status = await getLicenseStatus();

    if (status != LicenseStatus.active) {
      return 1; // Unlicensed/expired = free tier limits
    }

    final licenseKey = await getLicenseKey();
    if (licenseKey == null) return 1;

    final payload = parseLicensePayload(licenseKey);
    return payload?.maxTenants ?? 1;
  }

  /// Check if tenant login should be blocked based on license status
  /// Returns an error message if blocked, or null if allowed
  /// Used to block tenant logins when license is expired/unlicensed
  /// Super-admin login is always allowed
  String? getTenantLoginBlockReason(LicenseStatus status) {
    switch (status) {
      case LicenseStatus.active:
        return null; // Allowed

      case LicenseStatus.unlicensed:
        return 'Your Yaimbo installation is unlicensed. '
            'Please contact your administrator to activate a license. '
            'Note: Your websites and security protections continue to operate normally.';

      case LicenseStatus.expired:
        return 'Your Yaimbo license has expired and is in the grace period. '
            'Please contact your administrator to renew the license. '
            'Note: Your websites and security protections continue to operate normally.';

      case LicenseStatus.expiredNoGrace:
        return 'Your Yaimbo license has expired. '
            'Please contact your administrator to renew the license. '
            'Note: Your websites and security protections continue to operate normally.';

      case LicenseStatus.exceeded:
        return 'Your Yaimbo license limit has been exceeded. '
            'Please contact your administrator to upgrade the license. '
            'Note: Your websites and security protections continue to operate normally.';

      case LicenseStatus.released:
        return 'Your Yaimbo license has been transferred to another instance. '
            'Please contact your administrator to re-activate. '
            'Note: Your websites and security protections continue to operate normally.';
    }
  }
}
