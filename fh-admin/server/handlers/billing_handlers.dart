import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../redis_service.dart';
import '../services/billing_service.dart';
import '../middleware/auth_middleware.dart';

/// Billing API handlers for Agency tier customers.
/// All endpoints require super-admin access AND Agency license tier.
class BillingHandlers {
  final RedisService redisService;
  final BillingService billingService;

  BillingHandlers({
    required this.redisService,
    required this.billingService,
  });

  /// Check if Agency tier - returns error Response or null if OK
  Future<Response?> _checkAgencyTier() async {
    final isAgency = await billingService.isAgencyTier();
    if (!isAgency) {
      return Response(
        403,
        body: jsonEncode({
          'error': 'billing_requires_agency_tier',
          'message': 'Billing features require Agency license tier.',
        }),
        headers: {'content-type': 'application/json'},
      );
    }
    return null;
  }

  // ============================================================
  // BILLING CONFIG ENDPOINTS
  // ============================================================

  /// GET /api/billing/config - Get billing configuration
  Future<Response> getConfig(Request request) async {
    final adminCheck = checkSuperAdmin(request);
    if (adminCheck != null) return adminCheck;

    final tierCheck = await _checkAgencyTier();
    if (tierCheck != null) return tierCheck;

    final config = await billingService.getConfig();

    return Response.ok(
      jsonEncode({'config': config.toJson()}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT /api/billing/config - Update billing configuration
  Future<Response> updateConfig(Request request) async {
    final adminCheck = checkSuperAdmin(request);
    if (adminCheck != null) return adminCheck;

    final tierCheck = await _checkAgencyTier();
    if (tierCheck != null) return tierCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      final config = BillingConfig(
        enabled: json['enabled'] as bool? ?? false,
        currency: json['currency'] as String? ?? 'USD',
        bandwidthOverageEnabled:
            json['bandwidth_overage_enabled'] as bool? ?? false,
        bandwidthOveragePricePerGb:
            json['bandwidth_overage_price_per_gb'] as int? ?? 0,
        rpsOverageEnabled: json['rps_overage_enabled'] as bool? ?? false,
        rpsOveragePricePer100Rps:
            json['rps_overage_price_per_100_rps'] as int? ?? 0,
      );

      await billingService.updateConfig(config);

      return Response.ok(
        jsonEncode({'updated': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  // ============================================================
  // BILLING PRESETS ENDPOINTS
  // ============================================================

  /// GET /api/billing/presets - Get preset pricing
  Future<Response> getPresets(Request request) async {
    final adminCheck = checkSuperAdmin(request);
    if (adminCheck != null) return adminCheck;

    final tierCheck = await _checkAgencyTier();
    if (tierCheck != null) return tierCheck;

    final prices = await billingService.getPresetPrices();

    // Also get preset names from quota presets
    final presetsWithNames = <String, Map<String, dynamic>>{};
    for (final level in ['1', '2', '3', '4']) {
      final presetJson = await redisService.hget('fh:quota:presets', level);
      String name = 'Level $level';
      if (presetJson != null) {
        final presetData = jsonDecode(presetJson) as Map<String, dynamic>;
        name = presetData['name'] as String? ?? name;
      }
      presetsWithNames[level] = {
        'name': name,
        'price': prices[level] ?? 0,
      };
    }

    return Response.ok(
      jsonEncode({'presets': presetsWithNames}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT /api/billing/presets - Update preset pricing
  /// Updates price_monthly in quota presets (fh:quota:presets)
  Future<Response> updatePresets(Request request) async {
    final adminCheck = checkSuperAdmin(request);
    if (adminCheck != null) return adminCheck;

    final tierCheck = await _checkAgencyTier();
    if (tierCheck != null) return tierCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      for (final level in ['1', '2', '3', '4']) {
        if (json.containsKey(level)) {
          final price = json[level] as int?;
          if (price != null && price >= 0) {
            // Get existing preset data
            final presetJson = await redisService.hget('fh:quota:presets', level);
            if (presetJson != null) {
              final presetData = jsonDecode(presetJson) as Map<String, dynamic>;
              // Update only the price_monthly field
              presetData['price_monthly'] = price;
              await redisService.hset(
                  'fh:quota:presets', level, jsonEncode(presetData));
            }
          }
        }
      }

      return Response.ok(
        jsonEncode({'updated': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  // ============================================================
  // BILLING TENANTS ENDPOINTS
  // ============================================================

  /// GET /api/billing/tenants - List all tenants with billing data
  Future<Response> listTenants(Request request) async {
    final adminCheck = checkSuperAdmin(request);
    if (adminCheck != null) return adminCheck;

    final tierCheck = await _checkAgencyTier();
    if (tierCheck != null) return tierCheck;

    final summary = await billingService.getBillingSummary();

    return Response.ok(
      jsonEncode({
        'total_revenue': summary.totalRevenue,
        'tenant_count': summary.tenantCount,
        'average_bill': summary.averageBill,
        'currency': summary.currency,
        'tenants': summary.bills.map((b) => b.toJson()).toList(),
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/billing/tenants/:id - Get tenant billing details
  Future<Response> getTenant(Request request, String tenantId) async {
    final adminCheck = checkSuperAdmin(request);
    if (adminCheck != null) return adminCheck;

    final tierCheck = await _checkAgencyTier();
    if (tierCheck != null) return tierCheck;

    // Check tenant exists
    final exists = await redisService.sismember('fh:tenants', tenantId);
    if (!exists) {
      return Response(404, body: jsonEncode({'error': 'Tenant not found'}));
    }

    final bill = await billingService.calculateTenantBill(tenantId);

    return Response.ok(
      jsonEncode({'tenant': bill.toJson()}),
      headers: {'content-type': 'application/json'},
    );
  }

  // ============================================================
  // BILLING CALCULATION ENDPOINTS
  // ============================================================

  /// POST /api/billing/calculate - Recalculate all tenant bills
  Future<Response> calculate(Request request) async {
    final adminCheck = checkSuperAdmin(request);
    if (adminCheck != null) return adminCheck;

    final tierCheck = await _checkAgencyTier();
    if (tierCheck != null) return tierCheck;

    final summary = await billingService.getBillingSummary();

    return Response.ok(
      jsonEncode({
        'calculated': true,
        'total_revenue': summary.totalRevenue,
        'tenant_count': summary.tenantCount,
        'currency': summary.currency,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  // ============================================================
  // BILLING EXPORT ENDPOINTS
  // ============================================================

  /// GET /api/billing/export - Export billing data
  /// Query params: format=csv|json, period=current|YYYY-MM
  Future<Response> export(Request request) async {
    final adminCheck = checkSuperAdmin(request);
    if (adminCheck != null) return adminCheck;

    final tierCheck = await _checkAgencyTier();
    if (tierCheck != null) return tierCheck;

    final format = request.url.queryParameters['format'] ?? 'json';
    final period = request.url.queryParameters['period'] ?? 'current';

    BillingSummary? summary;
    String billingPeriod;

    if (period == 'current') {
      summary = await billingService.getBillingSummary();
      final now = DateTime.now();
      billingPeriod = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    } else {
      // Parse YYYY-MM format
      final parts = period.split('-');
      if (parts.length != 2) {
        return Response(400, body: jsonEncode({
          'error': 'Invalid period format. Use YYYY-MM or "current"'
        }));
      }
      final year = int.tryParse(parts[0]);
      final month = int.tryParse(parts[1]);
      if (year == null || month == null || month < 1 || month > 12) {
        return Response(400, body: jsonEncode({
          'error': 'Invalid period format. Use YYYY-MM or "current"'
        }));
      }
      summary = await billingService.getArchivedMonth(year, month);
      billingPeriod = period;
    }

    if (summary == null) {
      return Response(404, body: jsonEncode({
        'error': 'No billing data found for period: $period'
      }));
    }

    if (format == 'csv') {
      final csv = billingService.exportCsv(summary, billingPeriod);
      return Response.ok(
        csv,
        headers: {
          'content-type': 'text/csv',
          'content-disposition': 'attachment; filename="billing-$billingPeriod.csv"',
        },
      );
    } else {
      final json = billingService.exportJson(summary, billingPeriod);
      return Response.ok(
        jsonEncode(json),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  // ============================================================
  // BILLING HISTORY ENDPOINTS
  // ============================================================

  /// GET /api/billing/history - Get billing history
  Future<Response> getHistory(Request request) async {
    final adminCheck = checkSuperAdmin(request);
    if (adminCheck != null) return adminCheck;

    final tierCheck = await _checkAgencyTier();
    if (tierCheck != null) return tierCheck;

    final history = await billingService.getHistory();

    return Response.ok(
      jsonEncode({
        'history': history.map((m) => m.toJson()).toList(),
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST /api/billing/archive - Archive current month's billing
  Future<Response> archiveMonth(Request request) async {
    final adminCheck = checkSuperAdmin(request);
    if (adminCheck != null) return adminCheck;

    final tierCheck = await _checkAgencyTier();
    if (tierCheck != null) return tierCheck;

    final now = DateTime.now();
    await billingService.archiveMonth(now.year, now.month);

    return Response.ok(
      jsonEncode({
        'archived': true,
        'period': '${now.year}-${now.month.toString().padLeft(2, '0')}',
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/billing/history/:period - Get archived billing for a specific month
  Future<Response> getArchivedMonth(Request request, String period) async {
    final adminCheck = checkSuperAdmin(request);
    if (adminCheck != null) return adminCheck;

    final tierCheck = await _checkAgencyTier();
    if (tierCheck != null) return tierCheck;

    // Parse YYYY-MM format
    final parts = period.split('-');
    if (parts.length != 2) {
      return Response(400, body: jsonEncode({
        'error': 'Invalid period format. Use YYYY-MM'
      }));
    }
    final year = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    if (year == null || month == null || month < 1 || month > 12) {
      return Response(400, body: jsonEncode({
        'error': 'Invalid period format. Use YYYY-MM'
      }));
    }

    final summary = await billingService.getArchivedMonth(year, month);
    if (summary == null) {
      return Response(404, body: jsonEncode({
        'error': 'No billing data found for period: $period'
      }));
    }

    return Response.ok(
      jsonEncode({
        'period': period,
        'total_revenue': summary.totalRevenue,
        'tenant_count': summary.tenantCount,
        'average_bill': summary.averageBill,
        'currency': summary.currency,
        'tenants': summary.bills.map((b) => b.toJson()).toList(),
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  // ============================================================
  // USAGE TRENDS ENDPOINT (Tenant-accessible)
  // ============================================================

  /// GET /api/billing/trends/:tenantId - Get usage trends for a tenant
  /// Query params:
  ///   - months: Number of months to include (default: 3)
  ///
  /// Accessible by: tenant (own data) or super-admin (any tenant)
  /// Note: Does NOT require Agency tier - useful for all users
  Future<Response> getUsageTrends(Request request, String tenantId) async {
    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    // Parse months parameter (default: 3)
    final monthsStr = request.url.queryParameters['months'] ?? '3';
    final months = int.tryParse(monthsStr) ?? 3;
    final clampedMonths = months.clamp(1, 12); // Limit to 1-12 months

    final trends = await billingService.getUsageTrends(tenantId, months: clampedMonths);

    return Response.ok(
      jsonEncode(trends.toJson()),
      headers: {'content-type': 'application/json'},
    );
  }
}
