import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../redis_service.dart';
import '../services/billing_service.dart';
import '../services/yaimbo_email_service.dart';
import '../middleware/auth_middleware.dart';

/// Billing API handlers for Agency tier customers.
/// All endpoints require super-admin access AND Agency license tier.
class BillingHandlers {
  final RedisService redisService;
  final BillingService billingService;
  final YaimboEmailService? emailService;

  BillingHandlers({
    required this.redisService,
    required this.billingService,
    this.emailService,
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
  // INVOICE CONFIG ENDPOINTS
  // ============================================================

  /// GET /api/billing/invoice-config - Get invoice configuration
  Future<Response> getInvoiceConfig(Request request) async {
    final adminCheck = checkSuperAdmin(request);
    if (adminCheck != null) return adminCheck;

    final tierCheck = await _checkAgencyTier();
    if (tierCheck != null) return tierCheck;

    final config = await redisService.hgetall('fh:billing:invoice_config');

    return Response.ok(
      jsonEncode({
        'config': {
          'company_name': config['company_name'] ?? '',
          'company_address': config['company_address'] ?? '',
          'company_email': config['company_email'] ?? '',
          'company_phone': config['company_phone'] ?? '',
          'tax_id': config['tax_id'] ?? '',
          'logo_url': config['logo_url'] ?? '',
          'invoice_prefix': config['invoice_prefix'] ?? 'INV-',
          'payment_terms': config['payment_terms'] ?? 'Due on receipt',
          'bank_name': config['bank_name'] ?? '',
          'bank_account': config['bank_account'] ?? '',
          'bank_routing': config['bank_routing'] ?? '',
          'payment_instructions': config['payment_instructions'] ?? '',
          'footer_notes': config['footer_notes'] ?? '',
          'auto_send_emails': config['auto_send_emails'] == 'true',
        },
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT /api/billing/invoice-config - Update invoice configuration
  Future<Response> updateInvoiceConfig(Request request) async {
    final adminCheck = checkSuperAdmin(request);
    if (adminCheck != null) return adminCheck;

    final tierCheck = await _checkAgencyTier();
    if (tierCheck != null) return tierCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      // Build the config map from request
      final configMap = <String, String>{};

      // String fields
      final stringFields = [
        'company_name', 'company_address', 'company_email', 'company_phone',
        'tax_id', 'logo_url', 'invoice_prefix', 'payment_terms',
        'bank_name', 'bank_account', 'bank_routing',
        'payment_instructions', 'footer_notes',
      ];
      for (final field in stringFields) {
        if (json.containsKey(field)) {
          configMap[field] = (json[field] as String?) ?? '';
        }
      }

      // Boolean fields (store as string)
      if (json.containsKey('auto_send_emails')) {
        configMap['auto_send_emails'] = (json['auto_send_emails'] == true).toString();
      }

      // Update Redis
      if (configMap.isNotEmpty) {
        for (final entry in configMap.entries) {
          await redisService.hset('fh:billing:invoice_config', entry.key, entry.value);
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

  // ============================================================
  // INVOICE EMAIL ENDPOINTS
  // ============================================================

  /// POST /api/billing/tenants/:id/send-invoice - Send invoice email to tenant
  /// Query params: period=current|YYYY-MM (default: current)
  Future<Response> sendInvoice(Request request, String tenantId) async {
    final adminCheck = checkSuperAdmin(request);
    if (adminCheck != null) return adminCheck;

    final tierCheck = await _checkAgencyTier();
    if (tierCheck != null) return tierCheck;

    if (emailService == null) {
      return Response(503, body: jsonEncode({
        'error': 'Email service not available. Please link your Yaimbo account.',
      }), headers: {'content-type': 'application/json'});
    }

    // Check if email relay is available
    if (!await emailService!.isAvailable()) {
      return Response(503, body: jsonEncode({
        'error': 'Email relay not available. Please link your Yaimbo account.',
      }), headers: {'content-type': 'application/json'});
    }

    // Check tenant exists
    final exists = await redisService.sismember('fh:tenants', tenantId);
    if (!exists) {
      return Response(404, body: jsonEncode({'error': 'Tenant not found'}),
          headers: {'content-type': 'application/json'});
    }

    // Get tenant email
    final tenantEmail = await redisService.hget('fh:tenant:$tenantId:metadata', 'contact_email');
    if (tenantEmail == null || tenantEmail.isEmpty) {
      return Response(400, body: jsonEncode({
        'error': 'Tenant does not have a contact email configured.',
      }), headers: {'content-type': 'application/json'});
    }

    // Get billing data
    final period = request.url.queryParameters['period'] ?? 'current';
    TenantBill? bill;
    String billingPeriod;

    if (period == 'current') {
      bill = await billingService.calculateTenantBill(tenantId);
      final now = DateTime.now();
      billingPeriod = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    } else {
      // Parse YYYY-MM format
      final parts = period.split('-');
      if (parts.length != 2) {
        return Response(400, body: jsonEncode({
          'error': 'Invalid period format. Use YYYY-MM or "current"'
        }), headers: {'content-type': 'application/json'});
      }
      final year = int.tryParse(parts[0]);
      final month = int.tryParse(parts[1]);
      if (year == null || month == null || month < 1 || month > 12) {
        return Response(400, body: jsonEncode({
          'error': 'Invalid period format. Use YYYY-MM or "current"'
        }), headers: {'content-type': 'application/json'});
      }
      final archived = await billingService.getArchivedMonth(year, month);
      if (archived == null) {
        return Response(404, body: jsonEncode({
          'error': 'No billing data found for period: $period'
        }), headers: {'content-type': 'application/json'});
      }
      bill = archived.bills.where((b) => b.tenantId == tenantId).firstOrNull;
      billingPeriod = period;
    }

    if (bill == null) {
      return Response(404, body: jsonEncode({
        'error': 'No billing data found for tenant in period: $period'
      }), headers: {'content-type': 'application/json'});
    }

    // Get invoice config
    final invoiceConfig = await redisService.hgetall('fh:billing:invoice_config');
    final companyName = invoiceConfig['company_name'] ?? 'Your Company';
    final invoicePrefix = invoiceConfig['invoice_prefix'] ?? 'INV-';

    // Build invoice number
    final invoiceNumber = '$invoicePrefix$billingPeriod-$tenantId';

    // Build period display
    final periodParts = billingPeriod.split('-');
    final periodDisplay = _formatPeriodDisplay(
      int.parse(periodParts[0]),
      int.parse(periodParts[1]),
    );

    // Get billing config for currency and overage rates
    final billingConfig = await billingService.getConfig();
    final currency = billingConfig.currency;

    // Build line items
    final lineItems = _buildLineItems(bill, billingConfig);

    // Send email
    final result = await emailService!.sendBillingInvoice(
      toEmail: tenantEmail,
      tenantId: tenantId,
      invoiceNumber: invoiceNumber,
      period: billingPeriod,
      periodDisplay: periodDisplay,
      totalAmountCents: bill.totalCharge,
      currency: currency,
      lineItems: lineItems,
      companyName: companyName,
      companyAddress: invoiceConfig['company_address'],
      companyEmail: invoiceConfig['company_email'],
      paymentTerms: invoiceConfig['payment_terms'],
      paymentInstructions: invoiceConfig['payment_instructions'],
      footerNotes: invoiceConfig['footer_notes'],
    );

    if (!result.success) {
      return Response(500, body: jsonEncode({
        'error': result.error ?? 'Failed to send invoice email',
      }), headers: {'content-type': 'application/json'});
    }

    return Response.ok(
      jsonEncode({
        'sent': true,
        'tenant_id': tenantId,
        'email': tenantEmail,
        'invoice_number': invoiceNumber,
        'period': billingPeriod,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST /api/billing/send-all-invoices - Send invoices to all tenants
  /// Query params: period=current|YYYY-MM (default: current)
  Future<Response> sendAllInvoices(Request request) async {
    final adminCheck = checkSuperAdmin(request);
    if (adminCheck != null) return adminCheck;

    final tierCheck = await _checkAgencyTier();
    if (tierCheck != null) return tierCheck;

    if (emailService == null) {
      return Response(503, body: jsonEncode({
        'error': 'Email service not available. Please link your Yaimbo account.',
      }), headers: {'content-type': 'application/json'});
    }

    if (!await emailService!.isAvailable()) {
      return Response(503, body: jsonEncode({
        'error': 'Email relay not available. Please link your Yaimbo account.',
      }), headers: {'content-type': 'application/json'});
    }

    final period = request.url.queryParameters['period'] ?? 'current';
    BillingSummary? summary;
    String billingPeriod;

    if (period == 'current') {
      summary = await billingService.getBillingSummary();
      final now = DateTime.now();
      billingPeriod = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    } else {
      final parts = period.split('-');
      if (parts.length != 2) {
        return Response(400, body: jsonEncode({
          'error': 'Invalid period format. Use YYYY-MM or "current"'
        }), headers: {'content-type': 'application/json'});
      }
      final year = int.tryParse(parts[0]);
      final month = int.tryParse(parts[1]);
      if (year == null || month == null || month < 1 || month > 12) {
        return Response(400, body: jsonEncode({
          'error': 'Invalid period format. Use YYYY-MM or "current"'
        }), headers: {'content-type': 'application/json'});
      }
      summary = await billingService.getArchivedMonth(year, month);
      billingPeriod = period;
    }

    if (summary == null) {
      return Response(404, body: jsonEncode({
        'error': 'No billing data found for period: $period'
      }), headers: {'content-type': 'application/json'});
    }

    // Get invoice config
    final invoiceConfig = await redisService.hgetall('fh:billing:invoice_config');
    final companyName = invoiceConfig['company_name'] ?? 'Your Company';
    final invoicePrefix = invoiceConfig['invoice_prefix'] ?? 'INV-';

    // Get billing config for currency and rates
    final billingConfig = await billingService.getConfig();

    // Build period display
    final periodParts = billingPeriod.split('-');
    final periodDisplay = _formatPeriodDisplay(
      int.parse(periodParts[0]),
      int.parse(periodParts[1]),
    );

    int sent = 0;
    int failed = 0;
    int skipped = 0;
    final failures = <Map<String, String>>[];

    for (final bill in summary.bills) {
      // Skip default tenant
      if (bill.tenantId == 'default') {
        skipped++;
        continue;
      }

      // Get tenant email
      final tenantEmail = await redisService.hget(
        'fh:tenant:${bill.tenantId}:metadata',
        'contact_email',
      );

      if (tenantEmail == null || tenantEmail.isEmpty) {
        skipped++;
        continue;
      }

      final invoiceNumber = '$invoicePrefix$billingPeriod-${bill.tenantId}';
      final lineItems = _buildLineItems(bill, billingConfig);

      final result = await emailService!.sendBillingInvoice(
        toEmail: tenantEmail,
        tenantId: bill.tenantId,
        invoiceNumber: invoiceNumber,
        period: billingPeriod,
        periodDisplay: periodDisplay,
        totalAmountCents: bill.totalCharge,
        currency: billingConfig.currency,
        lineItems: lineItems,
        companyName: companyName,
        companyAddress: invoiceConfig['company_address'],
        companyEmail: invoiceConfig['company_email'],
        paymentTerms: invoiceConfig['payment_terms'],
        paymentInstructions: invoiceConfig['payment_instructions'],
        footerNotes: invoiceConfig['footer_notes'],
      );

      if (result.success) {
        sent++;
      } else {
        failed++;
        failures.add({
          'tenant_id': bill.tenantId,
          'error': result.error ?? 'Unknown error',
        });
      }
    }

    return Response.ok(
      jsonEncode({
        'sent': sent,
        'failed': failed,
        'skipped': skipped,
        'period': billingPeriod,
        if (failures.isNotEmpty) 'failures': failures,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  // Helper to format period display
  String _formatPeriodDisplay(int year, int month) {
    const months = [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December',
    ];
    return '${months[month - 1]} $year';
  }

  // Helper to build line items for invoice
  List<Map<String, dynamic>> _buildLineItems(TenantBill bill, BillingConfig config) {
    final items = <Map<String, dynamic>>[];
    final currency = config.currency;

    // Base plan
    items.add({
      'description': '${bill.presetName} Plan',
      'quantity': '1',
      'rate': _formatCents(bill.presetPrice, currency),
      'amount': _formatCents(bill.presetPrice, currency),
    });

    // Bandwidth overage
    if (bill.bandwidthOverageCharge > 0) {
      items.add({
        'description': 'Bandwidth Overage',
        'quantity': '${bill.bandwidthOverageGb} GB',
        'rate': '${_formatCents(config.bandwidthOveragePricePerGb, currency)}/GB',
        'amount': _formatCents(bill.bandwidthOverageCharge, currency),
      });
    }

    // RPS overage
    if (bill.rpsOverageCharge > 0) {
      items.add({
        'description': 'RPS Overage',
        'quantity': '${bill.rpsOverage} RPS',
        'rate': '${_formatCents(config.rpsOveragePricePer100Rps, currency)}/100 RPS',
        'amount': _formatCents(bill.rpsOverageCharge, currency),
      });
    }

    return items;
  }

  // Helper to format cents as currency
  String _formatCents(int cents, String currency) {
    final amount = (cents / 100).toStringAsFixed(2);
    switch (currency.toUpperCase()) {
      case 'USD':
        return '\$$amount';
      case 'EUR':
        return '\u20AC$amount';
      case 'GBP':
        return '\u00A3$amount';
      default:
        return '$amount $currency';
    }
  }
}
