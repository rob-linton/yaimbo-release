import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../services/database_service.dart';
import '../services/license_generation_service.dart';
import '../services/email_service.dart';
import '../models/license.dart';

/// Developer dashboard API handlers
/// These endpoints require developer authentication
class DeveloperHandlers {
  final DatabaseService db;
  final LicenseGenerationService licenseService;
  final EmailService emailService;

  DeveloperHandlers({
    required this.db,
    required this.licenseService,
    required this.emailService,
  });

  /// GET /api/dev/overview - Get dashboard overview stats
  Future<Response> overview(Request request) async {
    try {
      if (!await _checkDeveloper(request)) {
        return _errorResponse(403, 'Developer access required');
      }

      // Get license analytics
      final analytics = await db.getAnalytics();

      // Get usage analytics from phone-home
      final usage = await db.getUsageAnalytics(
        since: DateTime.now().subtract(const Duration(days: 7)),
      );

      // Get expiring licenses (next 14 days)
      final expiringLicenses = await db.getExpiringLicenses(14);

      // Get total counts
      final customerCount = await db.getCustomerCount();
      final licenseCount = await db.getLicenseCount();

      return Response.ok(
        jsonEncode({
          'licenses': {
            'total': licenseCount,
            'active': analytics['active_licenses'],
            'expired': analytics['expired_licenses'],
            'trial': analytics['trial_licenses'],
          },
          'customers': {
            'total': customerCount,
          },
          'domains': {
            'licensed': analytics['total_domains_licensed'],
            'in_use': usage['domains_in_use'],
          },
          'usage': {
            'active_instances': usage['active_instances'],
            'total_requests': usage['total_requests'],
            'total_bytes_in': usage['total_bytes_in'],
            'total_bytes_out': usage['total_bytes_out'],
          },
          'expiring_soon': expiringLicenses.length,
          'expiring_licenses': expiringLicenses,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to get overview: $e');
    }
  }

  /// GET /api/dev/licenses - List all licenses with search/filter
  Future<Response> listLicenses(Request request) async {
    try {
      if (!await _checkDeveloper(request)) {
        return _errorResponse(403, 'Developer access required');
      }

      final query = request.url.queryParameters['q'];
      final status = request.url.queryParameters['status'];
      final limitStr = request.url.queryParameters['limit'] ?? '50';
      final offsetStr = request.url.queryParameters['offset'] ?? '0';

      final limit = int.tryParse(limitStr) ?? 50;
      final offset = int.tryParse(offsetStr) ?? 0;

      final licenses = await db.searchLicensesWithCustomer(
        query: query,
        status: status,
        limit: limit,
        offset: offset,
      );

      final total = await db.getLicenseCount();

      return Response.ok(
        jsonEncode({
          'licenses': licenses,
          'total': total,
          'limit': limit,
          'offset': offset,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to list licenses: $e');
    }
  }

  /// GET /api/dev/licenses/<id> - Get license details with analytics
  Future<Response> getLicense(Request request, String id) async {
    try {
      if (!await _checkDeveloper(request)) {
        return _errorResponse(403, 'Developer access required');
      }

      final license = await db.getLicenseWithCustomer(id);
      if (license == null) {
        return _errorResponse(404, 'License not found');
      }

      // Get latest report for this license
      final latestReport = await db.getLatestReport(id);

      // Get recent reports
      final reports = await db.getReports(
        licenseId: id,
        limit: 10,
      );

      return Response.ok(
        jsonEncode({
          'license': license,
          'latest_report': latestReport?.toJson(),
          'recent_reports': reports.map((r) => r.toJson()).toList(),
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to get license: $e');
    }
  }

  /// POST /api/dev/licenses - Generate a new license manually
  Future<Response> generateLicense(Request request) async {
    try {
      if (!await _checkDeveloper(request)) {
        return _errorResponse(403, 'Developer access required');
      }

      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;

      // Validate required fields
      final email = (data['email'] as String?)?.trim().toLowerCase();
      final maxDomains = data['max_domains'] as int?;
      final type = data['type'] as String?;
      final expiresInDays = data['expires_in_days'] as int?;
      final sendEmail = data['send_email'] as bool? ?? true;

      if (email == null || email.isEmpty) {
        return _errorResponse(400, 'Customer email is required');
      }
      if (maxDomains == null || maxDomains < 1) {
        return _errorResponse(400, 'max_domains must be at least 1');
      }
      if (type == null || !['trial', 'monthly', 'yearly'].contains(type)) {
        return _errorResponse(400, 'type must be trial, monthly, or yearly');
      }

      // Calculate expiry
      final expiresAt = DateTime.now().add(Duration(
        days: expiresInDays ?? (type == 'yearly' ? 365 : (type == 'monthly' ? 30 : 14)),
      ));

      // Find or create customer
      var customer = await db.getCustomerByEmail(email);
      customer ??= await db.createCustomer(email: email);

      // Generate license key
      final licenseKey = await licenseService.generateLicense(
        customerId: customer.id,
        email: customer.email,
        maxDomains: maxDomains,
        expiresAt: expiresAt,
        type: type,
      );

      // Store license
      final license = await db.createLicense(
        customerId: customer.id,
        licenseKey: licenseKey,
        maxDomains: maxDomains,
        expiresAt: expiresAt,
        type: type,
      );

      // Optionally send email
      if (sendEmail) {
        await emailService.sendLicenseEmail(
          toEmail: customer.email,
          customerName: customer.email.split('@').first,
          licenseKey: licenseKey,
          licenseType: type,
          maxDomains: maxDomains,
          expiresAt: expiresAt,
        );
      }

      return Response.ok(
        jsonEncode({
          'success': true,
          'license': license.toJson(),
          'email_sent': sendEmail,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to generate license: $e');
    }
  }

  /// DELETE /api/dev/licenses/<id> - Revoke a license
  Future<Response> revokeLicense(Request request, String id) async {
    try {
      if (!await _checkDeveloper(request)) {
        return _errorResponse(403, 'Developer access required');
      }

      final license = await db.getLicenseById(id);
      if (license == null) {
        return _errorResponse(404, 'License not found');
      }

      if (license.status == LicenseStatus.revoked) {
        return _errorResponse(400, 'License is already revoked');
      }

      await db.revokeLicense(id);

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'License revoked',
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to revoke license: $e');
    }
  }

  /// POST /api/dev/licenses/<id>/release - Force release instance binding
  Future<Response> forceReleaseLicense(Request request, String id) async {
    try {
      if (!await _checkDeveloper(request)) {
        return _errorResponse(403, 'Developer access required');
      }

      final license = await db.getLicenseById(id);
      if (license == null) {
        return _errorResponse(404, 'License not found');
      }

      if (!license.isBound) {
        return _errorResponse(400, 'License is not bound to any instance');
      }

      await db.releaseLicenseBinding(id);

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'License binding released',
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to release license: $e');
    }
  }

  /// GET /api/dev/customers - List all customers
  Future<Response> listCustomers(Request request) async {
    try {
      if (!await _checkDeveloper(request)) {
        return _errorResponse(403, 'Developer access required');
      }

      final limitStr = request.url.queryParameters['limit'] ?? '50';
      final offsetStr = request.url.queryParameters['offset'] ?? '0';

      final limit = int.tryParse(limitStr) ?? 50;
      final offset = int.tryParse(offsetStr) ?? 0;

      final customers = await db.getAllCustomers(limit: limit, offset: offset);
      final total = await db.getCustomerCount();

      // Get license count per customer
      final customersWithLicenses = await Future.wait(
        customers.map((c) async {
          final licenses = await db.getLicensesByCustomerId(c.id);
          final activeLicenses = licenses.where((l) => l.status == LicenseStatus.active).length;
          return {
            ...c.toJson(),
            'license_count': licenses.length,
            'active_license_count': activeLicenses,
          };
        }),
      );

      return Response.ok(
        jsonEncode({
          'customers': customersWithLicenses,
          'total': total,
          'limit': limit,
          'offset': offset,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to list customers: $e');
    }
  }

  /// GET /api/dev/customers/<id> - Get customer details with licenses
  Future<Response> getCustomer(Request request, String id) async {
    try {
      if (!await _checkDeveloper(request)) {
        return _errorResponse(403, 'Developer access required');
      }

      final customer = await db.getCustomerById(id);
      if (customer == null) {
        return _errorResponse(404, 'Customer not found');
      }

      final licenses = await db.getLicensesByCustomerId(id);

      return Response.ok(
        jsonEncode({
          'customer': customer.toJson(),
          'licenses': licenses.map((l) => l.toJson()).toList(),
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to get customer: $e');
    }
  }

  /// GET /api/dev/analytics - Get detailed analytics
  Future<Response> getAnalytics(Request request) async {
    try {
      if (!await _checkDeveloper(request)) {
        return _errorResponse(403, 'Developer access required');
      }

      final periodStr = request.url.queryParameters['period'] ?? '7d';

      // Parse period
      final days = _parsePeriod(periodStr);
      final since = DateTime.now().subtract(Duration(days: days));

      // Get license analytics
      final licenseAnalytics = await db.getAnalytics();

      // Get usage analytics
      final usageAnalytics = await db.getUsageAnalytics(since: since);

      // Get recent reports for time series
      final reports = await db.getReports(since: since, limit: 500);

      // Group reports by day
      final dailyStats = <String, Map<String, dynamic>>{};
      for (final report in reports) {
        final day = report.reportedAt.toIso8601String().substring(0, 10);
        if (!dailyStats.containsKey(day)) {
          dailyStats[day] = {
            'date': day,
            'requests': 0,
            'bytes_in': 0,
            'bytes_out': 0,
            'domains': 0,
            'instances': <String>{},
          };
        }
        dailyStats[day]!['requests'] = (dailyStats[day]!['requests'] as int) + report.totalRequests;
        dailyStats[day]!['bytes_in'] = (dailyStats[day]!['bytes_in'] as int) + report.totalBytesIn;
        dailyStats[day]!['bytes_out'] = (dailyStats[day]!['bytes_out'] as int) + report.totalBytesOut;
        dailyStats[day]!['domains'] = (dailyStats[day]!['domains'] as int) + report.domainCount;
        (dailyStats[day]!['instances'] as Set<String>).add(report.instanceId);
      }

      // Convert to list and format
      final timeSeries = dailyStats.entries.map((e) {
        return {
          'date': e.value['date'],
          'requests': e.value['requests'],
          'bytes_in': e.value['bytes_in'],
          'bytes_out': e.value['bytes_out'],
          'domains': e.value['domains'],
          'instances': (e.value['instances'] as Set<String>).length,
        };
      }).toList();

      // Sort by date
      timeSeries.sort((a, b) => (a['date'] as String).compareTo(b['date'] as String));

      return Response.ok(
        jsonEncode({
          'period': periodStr,
          'licenses': licenseAnalytics,
          'usage': usageAnalytics,
          'time_series': timeSeries,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to get analytics: $e');
    }
  }

  /// GET /api/dev/analytics/<license_id> - Get per-license analytics
  Future<Response> getLicenseAnalytics(Request request, String licenseId) async {
    try {
      if (!await _checkDeveloper(request)) {
        return _errorResponse(403, 'Developer access required');
      }

      final periodStr = request.url.queryParameters['period'] ?? '7d';
      final days = _parsePeriod(periodStr);
      final since = DateTime.now().subtract(Duration(days: days));

      final license = await db.getLicenseById(licenseId);
      if (license == null) {
        return _errorResponse(404, 'License not found');
      }

      final reports = await db.getReports(
        licenseId: licenseId,
        since: since,
        limit: 500,
      );

      // Calculate totals
      var totalRequests = 0;
      var totalBytesIn = 0;
      var totalBytesOut = 0;
      final instances = <String>{};
      final domains = <String, Map<String, dynamic>>{};

      for (final report in reports) {
        totalRequests += report.totalRequests;
        totalBytesIn += report.totalBytesIn;
        totalBytesOut += report.totalBytesOut;
        instances.add(report.instanceId);

        // Aggregate domain metrics
        if (report.domains != null) {
          for (final domain in report.domains!) {
            if (!domains.containsKey(domain.name)) {
              domains[domain.name] = {
                'name': domain.name,
                'requests': 0,
                'bytes_in': 0,
                'bytes_out': 0,
              };
            }
            domains[domain.name]!['requests'] = (domains[domain.name]!['requests'] as int) + domain.requests;
            domains[domain.name]!['bytes_in'] = (domains[domain.name]!['bytes_in'] as int) + domain.bytesIn;
            domains[domain.name]!['bytes_out'] = (domains[domain.name]!['bytes_out'] as int) + domain.bytesOut;
          }
        }
      }

      return Response.ok(
        jsonEncode({
          'license_id': licenseId,
          'period': periodStr,
          'totals': {
            'requests': totalRequests,
            'bytes_in': totalBytesIn,
            'bytes_out': totalBytesOut,
            'instances': instances.length,
            'domains': domains.length,
          },
          'domains': domains.values.toList(),
          'report_count': reports.length,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to get license analytics: $e');
    }
  }

  int _parsePeriod(String period) {
    if (period.endsWith('d')) {
      return int.tryParse(period.substring(0, period.length - 1)) ?? 7;
    } else if (period.endsWith('w')) {
      return (int.tryParse(period.substring(0, period.length - 1)) ?? 1) * 7;
    } else if (period.endsWith('m')) {
      return (int.tryParse(period.substring(0, period.length - 1)) ?? 1) * 30;
    }
    return 7;
  }

  Future<bool> _checkDeveloper(Request request) async {
    final customerId = request.context['customerId'] as String?;
    if (customerId == null) return false;

    final customer = await db.getCustomerById(customerId);
    return customer?.isDeveloper ?? false;
  }

  Response _errorResponse(int status, String message) {
    return Response(status,
      body: jsonEncode({'error': message}),
      headers: {'content-type': 'application/json'},
    );
  }
}
