import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../services/license_generation_service.dart';
import '../services/database_service.dart';
import '../models/license.dart';

/// License API handlers
class LicenseHandlers {
  final LicenseGenerationService licenseService;
  final DatabaseService db;

  LicenseHandlers({
    required this.licenseService,
    required this.db,
  });

  /// GET /api/licenses/:id/download - Download license key by ID
  /// Used by fh-admin for auto-fetch activation
  /// Requires: JWT authentication, customer must own the license
  Future<Response> download(Request request, String id) async {
    try {
      // Verify authentication
      final customerId = request.context['customerId'] as String?;
      if (customerId == null) {
        return Response(401,
          body: jsonEncode({'error': 'Authentication required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final license = await db.getLicenseById(id);

      if (license == null) {
        return Response.notFound(
          jsonEncode({'error': 'License not found'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Verify customer owns this license
      if (license.customerId != customerId) {
        return Response(403,
          body: jsonEncode({'error': 'Access denied - you do not own this license'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Check instance binding if X-Instance-ID header is provided
      final instanceId = request.headers['x-instance-id'];
      if (instanceId != null && license.boundInstanceId != null) {
        if (license.boundInstanceId != instanceId) {
          return Response(409,
            body: jsonEncode({
              'error': 'license_bound_to_other_instance',
              'bound_to': license.boundInstanceId,
              'bound_at': license.boundAt?.toIso8601String(),
            }),
            headers: {'content-type': 'application/json'},
          );
        }
      }

      // Return license data
      return Response.ok(
        jsonEncode({
          'license_id': license.id,
          'license_key': license.licenseKey,
          'status': license.status.name,
          'max_domains': license.maxDomains,
          'issued_at': license.issuedAt.toIso8601String(),
          'expires_at': license.expiresAt.toIso8601String(),
          'type': license.type,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Internal server error: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// GET /api/licenses/:id/status - Check license status
  /// Used by fh-admin for auto-refresh to detect renewals
  /// Requires: JWT authentication, customer must own the license
  Future<Response> status(Request request, String id) async {
    try {
      // Verify authentication
      final customerId = request.context['customerId'] as String?;
      if (customerId == null) {
        return Response(401,
          body: jsonEncode({'error': 'Authentication required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final license = await db.getLicenseById(id);

      if (license == null) {
        return Response.notFound(
          jsonEncode({'error': 'License not found'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Verify customer owns this license
      if (license.customerId != customerId) {
        return Response(403,
          body: jsonEncode({'error': 'Access denied - you do not own this license'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Calculate actual status based on expiry
      String actualStatus = license.status.name;
      if (license.status == LicenseStatus.active && license.isExpired) {
        actualStatus = 'expired';
      }

      return Response.ok(
        jsonEncode({
          'license_id': id,
          'status': actualStatus,
          'expires_at': license.expiresAt.toIso8601String(),
          'days_until_expiry': license.daysUntilExpiry,
          'is_bound': license.isBound,
          'bound_instance_id': license.boundInstanceId,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Internal server error: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// POST /api/licenses/:id/activate - Activate license by ID
  /// Binds license to instance
  /// Requires: JWT authentication, customer must own the license
  Future<Response> activate(Request request, String id) async {
    try {
      // Verify authentication
      final customerId = request.context['customerId'] as String?;
      if (customerId == null) {
        return Response(401,
          body: jsonEncode({'error': 'Authentication required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;
      final instanceId = data['instance_id'] as String?;

      if (instanceId == null || instanceId.isEmpty) {
        return Response(400,
          body: jsonEncode({'error': 'instance_id is required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final license = await db.getLicenseById(id);

      if (license == null) {
        return Response.notFound(
          jsonEncode({'error': 'License not found'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Verify customer owns this license
      if (license.customerId != customerId) {
        return Response(403,
          body: jsonEncode({'error': 'Access denied - you do not own this license'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Check if license is already bound to a different instance
      if (license.boundInstanceId != null && license.boundInstanceId != instanceId) {
        return Response(409,
          body: jsonEncode({
            'error': 'license_bound_to_other_instance',
            'message': 'This license is already activated on another instance',
            'bound_to': license.boundInstanceId,
            'bound_at': license.boundAt?.toIso8601String(),
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      // Check license status
      if (license.status == LicenseStatus.revoked) {
        return Response(403,
          body: jsonEncode({
            'error': 'license_revoked',
            'message': 'This license has been revoked',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      // Bind license to instance if not already bound
      if (license.boundInstanceId == null) {
        await db.bindLicenseToInstance(id, instanceId);
      }

      // Return the license key
      return Response.ok(
        jsonEncode({
          'license_id': license.id,
          'license_key': license.licenseKey,
          'status': license.status.name,
          'max_domains': license.maxDomains,
          'issued_at': license.issuedAt.toIso8601String(),
          'expires_at': license.expiresAt.toIso8601String(),
          'type': license.type,
          'bound_at': DateTime.now().toIso8601String(),
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Internal server error: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// POST /api/licenses/:id/release - Release instance binding
  /// Allows license to be transferred to a new instance
  /// Requires: JWT authentication, customer must own the license
  Future<Response> release(Request request, String id) async {
    try {
      // Verify authentication
      final customerId = request.context['customerId'] as String?;
      if (customerId == null) {
        return Response(401,
          body: jsonEncode({'error': 'Authentication required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final license = await db.getLicenseById(id);

      if (license == null) {
        return Response.notFound(
          jsonEncode({'error': 'License not found'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Verify customer owns this license
      if (license.customerId != customerId) {
        return Response(403,
          body: jsonEncode({'error': 'Access denied - you do not own this license'}),
          headers: {'content-type': 'application/json'},
        );
      }

      if (!license.isBound) {
        return Response(400,
          body: jsonEncode({
            'error': 'not_bound',
            'message': 'This license is not bound to any instance',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      await db.releaseLicenseBinding(id);

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'License binding released. License can now be activated on a new instance.',
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Internal server error: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// POST /api/licenses/lookup - Find licenses for authenticated customer
  /// Used by fh-admin for email-based activation
  /// Requires: JWT authentication - returns only licenses owned by the authenticated customer
  Future<Response> lookupByEmail(Request request) async {
    try {
      // Verify authentication
      final customerId = request.context['customerId'] as String?;
      if (customerId == null) {
        return Response(401,
          body: jsonEncode({'error': 'Authentication required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Get customer to verify they exist
      final customer = await db.getCustomerById(customerId);
      if (customer == null) {
        return Response(401,
          body: jsonEncode({'error': 'Invalid customer'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Get all licenses for the authenticated customer (not arbitrary email)
      final licenses = await db.getLicensesByCustomerId(customerId);

      if (licenses.isEmpty) {
        return Response.notFound(
          jsonEncode({'error': 'No licenses found for this account'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Return summary (not full keys) for selection
      return Response.ok(
        jsonEncode({
          'count': licenses.length,
          'licenses': licenses.map((l) => <String, dynamic>{
            'id': l.id,
            'tier': l.tier,
            'type': l.type,
            'status': l.status.name,
            'max_domains': l.maxDomains,
            'max_tenants': l.maxTenants,
            'expires_at': l.expiresAt.toIso8601String(),
            'is_expired': l.isExpired,
            'bound_instance_id': l.boundInstanceId,
            'is_bound': l.isBound,
          }).toList(),
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Internal server error: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// POST /api/licenses/verify - Verify a license key
  /// Public endpoint for offline verification
  Future<Response> verify(Request request) async {
    try {
      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;
      final licenseKey = data['license_key'] as String?;

      if (licenseKey == null || licenseKey.isEmpty) {
        return Response(400,
          body: jsonEncode({'error': 'license_key is required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final result = await licenseService.validateLicense(licenseKey);
      return Response.ok(
        jsonEncode(result.toJson()),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400,
        body: jsonEncode({'error': 'Invalid request: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }
}
