import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../services/database_service.dart';
import '../services/license_generation_service.dart';
import '../services/stripe_service.dart';
import '../models/instance_report.dart';
import '../models/license.dart';

/// Phone-home handlers for receiving usage data from Yaimbo instances
class PhoneHomeHandlers {
  final DatabaseService db;
  final LicenseGenerationService licenseService;
  final StripeService? stripe;

  PhoneHomeHandlers({
    required this.db,
    required this.licenseService,
    this.stripe,
  });

  /// POST /api/phone-home - Receive usage report from Yaimbo instance
  ///
  /// This endpoint is called by fh-admin when phone-home is enabled.
  /// It receives usage metrics and stores them for analytics.
  Future<Response> receiveReport(Request request) async {
    try {
      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;

      // Extract required fields
      final licenseKey = data['license_key'] as String?;
      final instanceId = data['instance_id'] as String?;

      if (licenseKey == null || licenseKey.isEmpty) {
        return _errorResponse(400, 'license_key is required');
      }
      if (instanceId == null || instanceId.isEmpty) {
        return _errorResponse(400, 'instance_id is required');
      }

      // Verify license key
      final validation = await licenseService.validateLicense(licenseKey);
      if (!validation.isValid) {
        return _errorResponse(401, 'Invalid or expired license key');
      }

      final payload = validation.payload!;

      // Find license in database by the license_id from payload
      // Note: We need to find the license by customer_id since the license_id
      // in the payload is the UUID embedded in the key, not the DB record ID
      final licenses = await db.getLicensesByCustomerId(payload.customerId);

      // Find the license that matches this key
      License? matchedLicense;
      for (final license in licenses) {
        // Verify this is the right license by checking the key
        final keyValidation = await licenseService.verifyLicense(license.licenseKey);
        if (keyValidation?.licenseId == payload.licenseId) {
          matchedLicense = license;
          break;
        }
      }

      if (matchedLicense == null) {
        return _errorResponse(404, 'License not found in database');
      }

      final licenseId = matchedLicense.id;

      // Extract metrics
      final domainCount = data['domain_count'] as int? ?? 0;
      final tenantCount = data['tenant_count'] as int? ?? 0;
      final totalRequests = data['total_requests'] as int? ?? 0;
      final totalBytesIn = data['total_bytes_in'] as int? ?? 0;
      final totalBytesOut = data['total_bytes_out'] as int? ?? 0;

      // Parse domain metrics if provided
      List<DomainMetrics>? domains;
      final domainsData = data['domains'] as List<dynamic>?;
      if (domainsData != null) {
        domains = domainsData.map((d) {
          final domainMap = d as Map<String, dynamic>;
          return DomainMetrics(
            name: domainMap['name'] as String,
            requests: domainMap['requests'] as int? ?? 0,
            bytesIn: domainMap['bytes_in'] as int? ?? 0,
            bytesOut: domainMap['bytes_out'] as int? ?? 0,
          );
        }).toList();
      }

      // Store the report
      final report = await db.createInstanceReport(
        licenseId: licenseId,
        instanceId: instanceId,
        domainCount: domainCount,
        totalRequests: totalRequests,
        totalBytesIn: totalBytesIn,
        totalBytesOut: totalBytesOut,
        domains: domains,
      );

      // For Agency tier with metered billing, report tenant usage to Stripe
      bool usageReported = false;
      if (matchedLicense.tier == 'agency' && stripe != null && tenantCount > 0) {
        // Get the customer's Stripe ID for meter event reporting
        final customerRecord = await db.getCustomerById(matchedLicense.customerId);
        if (customerRecord?.stripeCustomerId != null) {
          try {
            await stripe!.reportMeterUsage(
              stripeCustomerId: customerRecord!.stripeCustomerId!,
              quantity: tenantCount,
            );
            usageReported = true;
          } catch (e) {
            // Log but don't fail the report - usage will be reported on next phone-home
            // In production, this should use a proper logging framework
          }
        }
      }

      return Response.ok(
        jsonEncode({
          'success': true,
          'report_id': report.id,
          'received_at': report.reportedAt.toIso8601String(),
          'usage_reported': usageReported,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to process report: $e');
    }
  }

  /// GET /api/phone-home/status - Check phone-home endpoint status
  ///
  /// Yaimbo instances can call this to verify connectivity before sending reports.
  Future<Response> status(Request request) async {
    return Response.ok(
      jsonEncode({
        'status': 'ok',
        'endpoint': '/api/phone-home',
        'version': 1,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  Response _errorResponse(int status, String message) {
    return Response(status,
      body: jsonEncode({'error': message}),
      headers: {'content-type': 'application/json'},
    );
  }
}
