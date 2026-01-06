import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:shelf/shelf.dart';

import '../redis_service.dart';

/// License status enumeration
enum LicenseStatus {
  trial, // Within 30-day trial period, no license required
  active, // Valid license
  expired, // License expired (within 14-day grace)
  expiredNoGrace, // License expired (beyond 14-day grace)
  exceeded, // Domain limit exceeded
  unlicensed, // No license and trial expired
  released, // License was released (transferred to another instance)
}

/// Parsed license payload from a signed license key
class LicensePayload {
  final String licenseId;
  final String? customer;
  final String? email;
  final int maxDomains;
  final int issuedAt;
  final int expiresAt;
  final String type; // 'monthly' | 'yearly'
  final int version;

  LicensePayload({
    required this.licenseId,
    this.customer,
    this.email,
    required this.maxDomains,
    required this.issuedAt,
    required this.expiresAt,
    required this.type,
    required this.version,
  });

  factory LicensePayload.fromJson(Map<String, dynamic> json) {
    return LicensePayload(
      licenseId: json['license_id'] as String,
      customer: json['customer'] as String?,
      email: json['email'] as String?,
      maxDomains: json['max_domains'] as int,
      issuedAt: json['issued_at'] as int,
      expiresAt: json['expires_at'] as int,
      type: json['type'] as String? ?? 'yearly',
      version: json['version'] as int? ?? 1,
    );
  }

  Map<String, dynamic> toJson() => {
        'license_id': licenseId,
        'customer': customer,
        'email': email,
        'max_domains': maxDomains,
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
}

/// Service for managing Yaimbo license keys
class LicenseService {
  final RedisService redisService;

  /// Trial period in days from installation
  static const int trialDays = 30;

  /// Grace period in days after license expiry
  static const int graceDays = 14;

  /// Default portal URL for auto-fetch
  static const String defaultPortalUrl = 'https://portal.yaimbo.example.com';

  LicenseService({required this.redisService});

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
    await redisService.set('fh:license:max_domains', payload.maxDomains.toString());
    await redisService.set('fh:license:expires_at', payload.expiresAt.toString());
    await redisService.set('fh:license:issued_at', payload.issuedAt.toString());
    await redisService.set('fh:license:type', payload.type);
    await redisService.set('fh:license:validated_at', now.toString());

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
  Future<void> removeLicense() async {
    final keys = [
      'fh:license:key',
      'fh:license:id',
      'fh:license:license_id',
      'fh:license:mode',
      'fh:license:portal_url',
      'fh:license:last_fetch',
      'fh:license:max_domains',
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
  // Trial Period
  // ============================================

  /// Get days remaining in trial period
  /// Returns 0 if trial has expired
  Future<int> getTrialDaysRemaining() async {
    final timestampStr = await redisService.get('fh:initialized:timestamp');
    if (timestampStr == null) {
      // Not initialized yet - full trial available
      return trialDays;
    }

    final installedAt = int.tryParse(timestampStr) ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final daysSinceInstall = (now - installedAt) ~/ 86400;

    final remaining = trialDays - daysSinceInstall;
    return remaining > 0 ? remaining : 0;
  }

  /// Check if within trial period
  Future<bool> isInTrialPeriod() async {
    final remaining = await getTrialDaysRemaining();
    return remaining > 0;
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

  /// Calculate current status based on license and trial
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

    // No valid license - check trial
    final inTrial = await isInTrialPeriod();
    if (inTrial) {
      return LicenseStatus.trial;
    }

    return LicenseStatus.unlicensed;
  }

  /// Get total domain count across all tenants
  Future<int> _getTotalDomainCount() async {
    final countStr = await redisService.get('fh:metrics:total:domains');
    return int.tryParse(countStr ?? '0') ?? 0;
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
    final trialDaysRemaining = await getTrialDaysRemaining();
    final instanceId = await getInstanceId();

    final info = <String, dynamic>{
      'status': status.name,
      'instance_id': instanceId,
      'trial_days_remaining': trialDaysRemaining,
      'trial_days_total': trialDays,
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
          'issued_at': payload.issuedAt,
          'expires_at': payload.expiresAt,
          'type': payload.type,
          'days_until_expiry': payload.daysUntilExpiry,
          'is_expired': payload.isExpired,
        };

        // Domain usage
        final totalDomains = await _getTotalDomainCount();
        info['usage'] = {
          'domains_used': totalDomains,
          'domains_limit': payload.maxDomains,
          'domains_remaining':
              payload.maxDomains > 0 ? payload.maxDomains - totalDomains : -1,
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
  Future<Response?> checkLicenseForWrites() async {
    final status = await getLicenseStatus();

    switch (status) {
      case LicenseStatus.trial:
      case LicenseStatus.active:
        return null; // Allowed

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

      case LicenseStatus.unlicensed:
        return Response(
          402,
          body: jsonEncode({
            'error': 'unlicensed',
            'message':
                'Your trial period has ended. Please purchase a license to continue.',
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
  Future<Response?> checkGlobalDomainQuota() async {
    final status = await getLicenseStatus();

    // Trial and active can add domains (up to license limit)
    if (status == LicenseStatus.trial) {
      return null; // Unlimited during trial
    }

    if (status != LicenseStatus.active) {
      return await checkLicenseForWrites();
    }

    // Check against license limit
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
}
