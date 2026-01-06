import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../redis_service.dart';
import '../middleware/auth_middleware.dart';
import '../services/license_service.dart';

/// Handles license management API endpoints
class LicenseHandlers {
  final RedisService redisService;
  final LicenseService licenseService;

  LicenseHandlers({
    required this.redisService,
    required this.licenseService,
  });

  /// GET `/api/admin/license` - Get license status and details
  Future<Response> getLicense(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      final status = await licenseService.getLicenseStatus();
      final trialDays = await licenseService.getTrialDaysRemaining();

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

      // Calculate grace days remaining from payload if expired
      int graceDays = 0;
      if (licenseKey != null && licenseKey.isNotEmpty) {
        final payload = licenseService.parseLicensePayload(licenseKey);
        if (payload != null && payload.isExpired) {
          graceDays = LicenseService.graceDays - payload.daysSinceExpiry;
          if (graceDays < 0) graceDays = 0;
        }
      }

      // Calculate if license is within trial
      final isInTrial = status == LicenseStatus.trial;

      // Build response
      final response = <String, dynamic>{
        'status': status.name,
        'has_license': licenseKey != null && licenseKey.isNotEmpty,
        'is_trial': isInTrial,
        'trial_days_remaining': trialDays,
        'grace_days_remaining': graceDays,
        'max_domains': int.tryParse(maxDomains) ?? 0,
        'current_domains': totalDomains,
      };

      // Add license details if present
      if (licenseKey != null && licenseKey.isNotEmpty) {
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
      response['message'] = _getStatusMessage(status, trialDays, graceDays);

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

      // Check if still in trial
      final trialDays = await licenseService.getTrialDaysRemaining();
      final isInTrial = trialDays > 0;

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': isInTrial
              ? 'License removed. You have $trialDays days remaining in your trial.'
              : 'License removed. Please upload a valid license to continue using all features.',
          'is_trial': isInTrial,
          'trial_days_remaining': trialDays,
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

  /// GET `/api/admin/license/trial` - Get trial status and days remaining
  Future<Response> getTrialStatus(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      final trialDays = await licenseService.getTrialDaysRemaining();
      final initializedAt =
          await redisService.get('fh:initialized:timestamp');
      final hasLicense = await redisService.get('fh:license:key');

      // Calculate trial dates
      int? trialStartTimestamp;
      int? trialEndTimestamp;
      if (initializedAt != null) {
        trialStartTimestamp = int.tryParse(initializedAt);
        if (trialStartTimestamp != null) {
          trialEndTimestamp =
              trialStartTimestamp + (LicenseService.trialDays * 24 * 60 * 60);
        }
      }

      return Response.ok(
        jsonEncode({
          'is_in_trial':
              trialDays > 0 && (hasLicense == null || hasLicense.isEmpty),
          'trial_days_remaining': trialDays,
          'trial_days_total': LicenseService.trialDays,
          'trial_start': trialStartTimestamp,
          'trial_end': trialEndTimestamp,
          'has_license': hasLicense != null && hasLicense.isNotEmpty,
          'message': _getTrialMessage(
              trialDays, hasLicense != null && hasLicense.isNotEmpty),
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to get trial status: $e'}),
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
  String _getStatusMessage(
      LicenseStatus status, int trialDays, int graceDays) {
    switch (status) {
      case LicenseStatus.trial:
        return 'Trial period active. $trialDays days remaining.';
      case LicenseStatus.active:
        return 'License is active and valid.';
      case LicenseStatus.expired:
        return 'License has expired. $graceDays grace days remaining. Renew to avoid feature restrictions.';
      case LicenseStatus.expiredNoGrace:
        return 'License has expired. Some features are restricted. Please renew your license.';
      case LicenseStatus.exceeded:
        return 'Domain quota exceeded. Remove domains or upgrade your license.';
      case LicenseStatus.unlicensed:
        return 'No valid license. Trial has ended. Please purchase a license.';
      case LicenseStatus.released:
        return 'License was released from this instance. Please activate a new license.';
    }
  }

  /// Helper to generate trial message
  String _getTrialMessage(int trialDays, bool hasLicense) {
    if (hasLicense) {
      return 'You have an active license. Trial status is not applicable.';
    }
    if (trialDays > 0) {
      if (trialDays > 14) {
        return 'Welcome to Yaimbo! You have $trialDays days remaining in your free trial.';
      } else if (trialDays > 7) {
        return 'Your trial is ending soon. $trialDays days remaining.';
      } else if (trialDays > 1) {
        return 'Your trial expires in $trialDays days. Consider purchasing a license.';
      } else {
        return 'Your trial expires tomorrow! Purchase a license to continue.';
      }
    }
    return 'Your trial has ended. Please purchase a license to unlock all features.';
  }
}
