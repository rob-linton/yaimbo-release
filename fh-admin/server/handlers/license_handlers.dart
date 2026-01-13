import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../redis_service.dart';
import '../middleware/auth_middleware.dart';
import '../services/license_service.dart';
import '../services/license_fetch_service.dart';
import '../services/phone_home_service.dart';

/// Handles license management API endpoints
class LicenseHandlers {
  final RedisService redisService;
  final LicenseService licenseService;
  final LicenseFetchService? licenseFetchService;
  final PhoneHomeService? phoneHomeService;

  LicenseHandlers({
    required this.redisService,
    required this.licenseService,
    this.licenseFetchService,
    this.phoneHomeService,
  });

  /// GET `/api/admin/license` - Get license status and details
  Future<Response> getLicense(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      final status = await licenseService.getLicenseStatus();

      // Get stored license info from Redis
      final licenseKey = await redisService.get('fh:license:key');
      final maxDomains =
          await redisService.get('fh:license:max_domains') ?? '0';
      final expiresAt = await redisService.get('fh:license:expires_at');
      final issuedAt = await redisService.get('fh:license:issued_at');
      final customer = await redisService.get('fh:license:customer');
      final email = await redisService.get('fh:license:email');
      final licenseId = await redisService.get('fh:license:license_id');
      final licenseType = await redisService.get('fh:license:type');
      final validatedAt = await redisService.get('fh:license:validated_at');

      // Get global domain count
      final totalDomains =
          int.tryParse(await redisService.get('fh:metrics:total:domains') ?? '0') ?? 0;

      // Get tenant count (excluding default)
      final allTenants = await redisService.smembers('fh:tenants');
      final totalTenants = allTenants.where((t) => t != 'default').length;

      // Get tier info from Redis
      final tier = await redisService.get('fh:license:tier');
      final maxTenants = await redisService.get('fh:license:max_tenants') ?? '1';
      final apiAccessStr = await redisService.get('fh:license:api_access') ?? 'false';

      // Get instance ID
      final instanceId = await redisService.get('fh:instance:id');

      // Calculate grace days remaining from payload if expired
      int graceDays = 0;
      if (licenseKey != null && licenseKey.isNotEmpty) {
        final payload = licenseService.parseLicensePayload(licenseKey);
        if (payload != null && payload.isExpired) {
          graceDays = LicenseService.graceDays - payload.daysSinceExpiry;
          if (graceDays < 0) graceDays = 0;
        }
      }

      // Determine effective tier and access (unlicensed = free tier)
      final hasLicense = licenseKey != null && licenseKey.isNotEmpty;
      final effectiveTier = hasLicense ? (tier ?? 'professional') : 'free';
      final effectiveMaxTenants = hasLicense ? (int.tryParse(maxTenants) ?? 1) : 1;
      final effectiveApiAccess = hasLicense && apiAccessStr == 'true';
      final isAgencyTier = effectiveTier == 'agency';

      // Build response
      final response = <String, dynamic>{
        'status': status.name,
        'has_license': hasLicense,
        'grace_days_remaining': graceDays,
        'max_domains': int.tryParse(maxDomains) ?? 0,
        'current_domains': totalDomains,
        'max_tenants': effectiveMaxTenants,
        'current_tenants': totalTenants,
        'tier': effectiveTier,
        'api_access': effectiveApiAccess,
        'per_tenant_billing': isAgencyTier,
        'instance_id': instanceId,
      };

      // Add license details if present
      if (hasLicense) {
        response['license'] = {
          'license_id': licenseId,
          'customer': customer,
          'email': email,
          'type': licenseType,
          'issued_at': issuedAt != null ? int.tryParse(issuedAt) : null,
          'expires_at': expiresAt != null ? int.tryParse(expiresAt) : null,
          'validated_at':
              validatedAt != null ? int.tryParse(validatedAt) : null,
        };
      }

      // Add status message
      response['message'] = _getStatusMessage(status, graceDays);

      return Response.ok(
        jsonEncode(response),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to get license status: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// PUT `/api/admin/license` - Upload license key manually (fallback)
  Future<Response> uploadLicense(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final licenseKey = json['license_key'] as String?;

      if (licenseKey == null || licenseKey.isEmpty) {
        return Response(
          400,
          body: jsonEncode({'error': 'license_key is required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Validate the license key signature and parse payload
      final payload = await licenseService.validateLicenseKey(licenseKey);
      if (payload == null) {
        return Response(
          400,
          body: jsonEncode({
            'error': 'Invalid license key',
            'message':
                'The license key signature is invalid or the format is incorrect. Please check that you entered the complete key.',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      // Check if license has expired (allow upload but warn)
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final isExpired = payload.expiresAt < now;

      // Store the license
      await licenseService.storeLicense(licenseKey, payload);

      // Refresh the status
      await licenseService.refreshStatus();

      // Notify fh-client instances
      await redisService.publish(
        'fh:routes:updates',
        jsonEncode({'action': 'license_updated'}),
      );

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': isExpired
              ? 'License uploaded but has expired. Please renew your license.'
              : 'License uploaded and validated successfully.',
          'license': {
            'license_id': payload.licenseId,
            'customer': payload.customer,
            'email': payload.email,
            'max_domains': payload.maxDomains,
            'expires_at': payload.expiresAt,
            'is_expired': isExpired,
          },
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(
        400,
        body: jsonEncode({'error': 'Failed to upload license: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// DELETE `/api/admin/license` - Remove license (revert to trial/unlicensed)
  Future<Response> removeLicense(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      // Check if there's a license to remove
      final hasLicense = await redisService.get('fh:license:key');
      if (hasLicense == null || hasLicense.isEmpty) {
        return Response(
          404,
          body: jsonEncode({'error': 'No license to remove'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Remove the license
      await licenseService.removeLicense();

      // Refresh the status
      await licenseService.refreshStatus();

      // Notify fh-client instances
      await redisService.publish(
        'fh:routes:updates',
        jsonEncode({'action': 'license_updated'}),
      );

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'License removed. Operating in free tier mode (1 tenant, 1 domain, no API access).',
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to remove license: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// GET `/api/admin/phone-home` - Get phone-home settings
  Future<Response> getPhoneHomeSettings(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      final enabled =
          await redisService.get('fh:config:phone_home:enabled') ?? 'false';
      final url = await redisService.get('fh:config:phone_home:url') ??
          'https://portal.yaimbo.example.com/api/phone-home';
      final lastReport =
          await redisService.get('fh:config:phone_home:last_report');

      return Response.ok(
        jsonEncode({
          'enabled': enabled == 'true',
          'url': url,
          'last_report':
              lastReport != null ? int.tryParse(lastReport) : null,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to get phone-home settings: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// PUT `/api/admin/phone-home` - Update phone-home settings
  Future<Response> updatePhoneHomeSettings(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      if (json.containsKey('enabled')) {
        await redisService.set(
          'fh:config:phone_home:enabled',
          json['enabled'] == true ? 'true' : 'false',
        );
      }

      if (json.containsKey('url')) {
        final url = json['url'] as String?;
        if (url != null && url.isNotEmpty) {
          await redisService.set('fh:config:phone_home:url', url);
        }
      }

      return Response.ok(
        jsonEncode({'updated': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(
        400,
        body: jsonEncode({'error': 'Failed to update phone-home settings: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// POST `/api/admin/phone-home/report` - Manually trigger a phone-home report
  Future<Response> triggerPhoneHomeReport(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    if (phoneHomeService == null) {
      return Response(
        503,
        body: jsonEncode({'error': 'Phone-home service not available'}),
        headers: {'content-type': 'application/json'},
      );
    }

    try {
      // Check if phone-home is enabled
      final enabled =
          await redisService.get('fh:config:phone_home:enabled') ?? 'false';
      if (enabled != 'true') {
        return Response(
          400,
          body: jsonEncode({
            'error': 'Phone-home is disabled',
            'hint': 'Enable phone-home in settings first',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      // Trigger the report
      final success = await phoneHomeService!.sendReport();

      if (success) {
        final lastReport =
            await redisService.get('fh:config:phone_home:last_report');
        return Response.ok(
          jsonEncode({
            'success': true,
            'message': 'Phone-home report sent successfully',
            'timestamp': lastReport != null ? int.tryParse(lastReport) : null,
          }),
          headers: {'content-type': 'application/json'},
        );
      } else {
        return Response(
          500,
          body: jsonEncode({
            'success': false,
            'error': 'Failed to send phone-home report',
          }),
          headers: {'content-type': 'application/json'},
        );
      }
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to trigger phone-home report: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// GET `/api/admin/license/public-key` - Get the configured public key
  /// This endpoint is useful for debugging and verification
  Future<Response> getPublicKeyEndpoint(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    final publicKey = await licenseService.getPublicKey();

    return Response.ok(
      jsonEncode({
        'public_key': publicKey,
        'configured': publicKey != null && publicKey.isNotEmpty,
        'algorithm': 'Ed25519',
        'encoding': 'base64',
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// Helper to generate status message
  String _getStatusMessage(LicenseStatus status, int graceDays) {
    switch (status) {
      case LicenseStatus.active:
        return 'License is active and valid.';
      case LicenseStatus.expired:
        return 'License has expired. $graceDays grace days remaining. Renew to avoid feature restrictions.';
      case LicenseStatus.expiredNoGrace:
        return 'License has expired. Some features are restricted. Please renew your license.';
      case LicenseStatus.exceeded:
        return 'Domain quota exceeded. Remove domains or upgrade your license.';
      case LicenseStatus.unlicensed:
        return 'Operating in free tier mode (1 tenant, 1 domain, no API access). Upgrade to unlock more features.';
      case LicenseStatus.released:
        return 'License was released from this instance. Please activate a new license.';
    }
  }

  // ============================================
  // Portal Auto-Fetch Endpoints
  // ============================================

  /// POST `/api/admin/license/activate` - Activate license by ID from portal
  Future<Response> activateLicense(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    if (licenseFetchService == null) {
      return Response(
        501,
        body: jsonEncode({'error': 'License fetch service not configured'}),
        headers: {'content-type': 'application/json'},
      );
    }

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final licenseId = json['license_id'] as String?;
      final portalUrl = json['portal_url'] as String?;
      final token = json['token'] as String?; // Portal JWT token for authentication

      if (licenseId == null || licenseId.isEmpty) {
        return Response(
          400,
          body: jsonEncode({'error': 'license_id is required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Activate and store the license (token required for portal authentication)
      final result = await licenseFetchService!.activateAndStore(
        licenseId,
        portalUrl: portalUrl,
        token: token,
      );

      if (result.success) {
        // Notify fh-client instances
        await redisService.publish(
          'fh:routes:updates',
          jsonEncode({'action': 'license_updated'}),
        );

        return Response.ok(
          jsonEncode({
            'success': true,
            'message': 'License activated successfully',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      // Handle specific error cases
      if (result.alreadyBound) {
        return Response(
          409,
          body: jsonEncode({
            'error': 'license_bound',
            'message': result.error ?? 'License is bound to another instance',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      return Response(
        result.statusCode ?? 400,
        body: jsonEncode({
          'error': 'activation_failed',
          'message': result.error ?? 'Failed to activate license',
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(
        400,
        body: jsonEncode({'error': 'Failed to activate license: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// POST `/api/admin/license/lookup` - Lookup licenses by email and password
  /// Authenticates with portal using credentials, returns licenses and token
  Future<Response> lookupByEmail(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    if (licenseFetchService == null) {
      return Response(
        501,
        body: jsonEncode({'error': 'License fetch service not configured'}),
        headers: {'content-type': 'application/json'},
      );
    }

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final email = json['email'] as String?;
      final password = json['password'] as String?;

      if (email == null || email.isEmpty) {
        return Response(
          400,
          body: jsonEncode({'error': 'email is required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      if (password == null || password.isEmpty) {
        return Response(
          400,
          body: jsonEncode({'error': 'password is required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Authenticate and look up licenses
      final result = await licenseFetchService!.lookupByEmail(email, password);

      if (result.success) {
        return Response.ok(
          jsonEncode({
            'success': true,
            'count': result.count,
            'licenses': result.licenses,
            'token': result.token,
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      return Response(
        result.statusCode ?? 400,
        body: jsonEncode({
          'error': 'lookup_failed',
          'message': result.error ?? 'Failed to lookup licenses',
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(
        400,
        body: jsonEncode({'error': 'Failed to lookup licenses: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// POST `/api/admin/license/lookup-linked` - Lookup licenses using stored portal credentials
  /// Uses the stored email and JWT token from account linking
  Future<Response> lookupLinked(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    if (licenseFetchService == null) {
      return Response(
        501,
        body: jsonEncode({'error': 'License fetch service not configured'}),
        headers: {'content-type': 'application/json'},
      );
    }

    try {
      // Lookup using stored credentials
      final result = await licenseFetchService!.lookupWithStoredCredentials();

      if (result.success) {
        return Response.ok(
          jsonEncode({
            'success': true,
            'count': result.count,
            'licenses': result.licenses,
            'token': result.token,
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      return Response(
        result.statusCode ?? 400,
        body: jsonEncode({
          'error': 'lookup_failed',
          'message': result.error ?? 'Failed to lookup licenses',
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(
        400,
        body: jsonEncode({'error': 'Failed to lookup licenses: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// POST `/api/admin/license/refresh` - Force refresh license from portal
  /// Also syncs status to detect if license was released from portal
  Future<Response> refreshLicense(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    if (licenseFetchService == null) {
      return Response(
        501,
        body: jsonEncode({'error': 'License fetch service not configured'}),
        headers: {'content-type': 'application/json'},
      );
    }

    try {
      // Check if we have a license ID stored
      final licenseId = await licenseFetchService!.getLicenseId();
      if (licenseId == null) {
        return Response(
          400,
          body: jsonEncode({
            'error': 'no_license_id',
            'message': 'No license ID stored. Use activate endpoint first.',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      // First, sync status with portal to check if license was released
      final isStillBound = await licenseFetchService!.syncLicenseStatus();
      if (!isStillBound) {
        // License was released from portal - notify and return
        await redisService.publish(
          'fh:routes:updates',
          jsonEncode({'action': 'license_released'}),
        );

        return Response.ok(
          jsonEncode({
            'success': true,
            'released': true,
            'message': 'License was released from the portal. Operating in free tier mode.',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      // Refresh the license
      final result = await licenseFetchService!.refreshLicense();

      if (result == null) {
        return Response(
          400,
          body: jsonEncode({
            'error': 'refresh_failed',
            'message': 'License is not in auto-fetch mode',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      if (result.success) {
        // Notify fh-client instances
        await redisService.publish(
          'fh:routes:updates',
          jsonEncode({'action': 'license_updated'}),
        );

        return Response.ok(
          jsonEncode({
            'success': true,
            'message': 'License refreshed successfully',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      return Response(
        result.statusCode ?? 400,
        body: jsonEncode({
          'error': 'refresh_failed',
          'message': result.error ?? 'Failed to refresh license',
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(
        400,
        body: jsonEncode({'error': 'Failed to refresh license: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// POST `/api/admin/license/release` - Release license (for transfer)
  Future<Response> releaseLicenseFromInstance(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    if (licenseFetchService == null) {
      return Response(
        501,
        body: jsonEncode({'error': 'License fetch service not configured'}),
        headers: {'content-type': 'application/json'},
      );
    }

    try {
      final success = await licenseFetchService!.releaseLicense();

      if (success) {
        // Notify fh-client instances
        await redisService.publish(
          'fh:routes:updates',
          jsonEncode({'action': 'license_released'}),
        );

        return Response.ok(
          jsonEncode({
            'success': true,
            'message': 'License released. You can now activate it on another instance.',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      return Response(
        400,
        body: jsonEncode({
          'error': 'release_failed',
          'message': 'Failed to release license',
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(
        400,
        body: jsonEncode({'error': 'Failed to release license: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// GET `/api/admin/license/portal-email` - Get the stored account email for UI pre-population
  Future<Response> getPortalEmail(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    if (licenseFetchService == null) {
      return Response(
        501,
        body: jsonEncode({'error': 'License fetch service not configured'}),
        headers: {'content-type': 'application/json'},
      );
    }

    try {
      final email = await licenseFetchService!.getAccountEmail();

      return Response.ok(
        jsonEncode({'email': email}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(
        500,
        body: jsonEncode({'error': 'Failed to get account email: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }
}
