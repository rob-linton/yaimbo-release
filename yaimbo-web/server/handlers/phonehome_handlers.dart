import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../services/database_service.dart';
import '../services/license_generation_service.dart';
import '../services/stripe_service.dart';
import '../services/geoip_service.dart';
import '../models/instance_report.dart';
import '../models/attack_report.dart';
import '../models/license.dart';

/// Phone-home handlers for receiving usage data from Yaimbo instances
class PhoneHomeHandlers {
  final DatabaseService db;
  final LicenseGenerationService licenseService;
  final StripeService? stripe;
  final GeoIpService? geoipService;

  PhoneHomeHandlers({
    required this.db,
    required this.licenseService,
    this.stripe,
    this.geoipService,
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

      // Process security metrics if present
      String? attackReportId;
      final securityMetrics = data['security_metrics'] as Map<String, dynamic>?;
      if (securityMetrics != null) {
        attackReportId = await _processSecurityMetrics(
          licenseId: licenseId,
          instanceId: instanceId,
          securityMetrics: securityMetrics,
        );
      }

      return Response.ok(
        jsonEncode({
          'success': true,
          'report_id': report.id,
          'attack_report_id': attackReportId,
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

  /// Process security metrics and resolve IPs to cities using GeoIP
  Future<String?> _processSecurityMetrics({
    required String licenseId,
    required String instanceId,
    required Map<String, dynamic> securityMetrics,
  }) async {
    try {
      // Extract totals
      final botProtection = securityMetrics['bot_protection'] as Map<String, dynamic>? ?? {};
      final waf = securityMetrics['waf'] as Map<String, dynamic>? ?? {};
      final dos = securityMetrics['dos'] as Map<String, dynamic>? ?? {};

      final botBlocked = botProtection['total_blocked'] as int? ?? 0;
      final wafBlocked = waf['total_blocked'] as int? ?? 0;
      final wafWarned = waf['total_warned'] as int? ?? 0;
      final dosBlocked = dos['total_blocked'] as int? ?? 0;
      final dosThrottled = dos['total_throttled'] as int? ?? 0;

      // Extract category breakdowns
      final botByCategory = (botProtection['by_category'] as Map<String, dynamic>?)
          ?.map((k, v) => MapEntry(k, v as int));
      final wafByCategory = (waf['by_category'] as Map<String, dynamic>?)
          ?.map((k, v) => MapEntry(k, v as int));

      // Process attacker IPs with GeoIP resolution
      List<AttackOrigin>? attackOrigins;
      final attackerIps = securityMetrics['attacker_ips'] as List<dynamic>?;

      if (attackerIps != null && geoipService != null && geoipService!.isReady) {
        // Aggregate by city (IPs from the same city get combined)
        final cityAggregates = <String, Map<String, dynamic>>{};

        for (final entry in attackerIps) {
          final ipData = entry as Map<String, dynamic>;
          final ip = ipData['ip'] as String?;
          if (ip == null) continue;

          // Look up city from IP
          final geo = geoipService!.lookupCity(ip);
          if (geo == null) continue;

          // Create a unique key for this city
          final key = '${geo.country}:${geo.city}';

          if (!cityAggregates.containsKey(key)) {
            cityAggregates[key] = {
              'city': geo.city,
              'country': geo.country,
              'lat': geo.lat,
              'lon': geo.lon,
              'bot': 0,
              'waf': 0,
              'dos': 0,
            };
          }

          // Aggregate counts
          cityAggregates[key]!['bot'] =
              (cityAggregates[key]!['bot'] as int) + (ipData['bot'] as int? ?? 0);
          cityAggregates[key]!['waf'] =
              (cityAggregates[key]!['waf'] as int) + (ipData['waf'] as int? ?? 0);
          cityAggregates[key]!['dos'] =
              (cityAggregates[key]!['dos'] as int) + (ipData['dos'] as int? ?? 0);
        }

        // Convert to AttackOrigin list
        attackOrigins = cityAggregates.values.map((data) {
          return AttackOrigin(
            city: data['city'] as String,
            country: data['country'] as String,
            lat: data['lat'] as double,
            lon: data['lon'] as double,
            botCount: data['bot'] as int,
            wafCount: data['waf'] as int,
            dosCount: data['dos'] as int,
          );
        }).toList();

        // Sort by total volume (descending)
        attackOrigins.sort((a, b) => b.total.compareTo(a.total));
      }

      final periodHours = securityMetrics['period_hours'] as int? ?? 1;

      // Store the attack report
      final attackReport = await db.createAttackReport(
        licenseId: licenseId,
        instanceId: instanceId,
        periodHours: periodHours,
        botBlocked: botBlocked,
        wafBlocked: wafBlocked,
        wafWarned: wafWarned,
        dosBlocked: dosBlocked,
        dosThrottled: dosThrottled,
        botByCategory: botByCategory,
        wafByCategory: wafByCategory,
        attackOrigins: attackOrigins,
      );

      return attackReport.id;
    } catch (e) {
      // Log error but don't fail the main report
      // ignore: avoid_print
      print('[PhoneHome] Failed to process security metrics: $e');
      return null;
    }
  }

  Response _errorResponse(int status, String message) {
    return Response(status,
      body: jsonEncode({'error': message}),
      headers: {'content-type': 'application/json'},
    );
  }
}
