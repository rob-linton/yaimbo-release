import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../redis_service.dart';
import '../middleware/auth_middleware.dart';

/// Billing report data for a single tenant
class TenantBillingData {
  final String tenantId;
  final String? tenantName;
  final String? email;
  final String presetLevel;
  final String presetName;
  final int priceMonthly; // cents
  final int priceYearly; // cents
  final int bandwidthUsedBytes;
  final int peakRps;
  final int? billingCycleStart;
  final bool hasWarnings;
  final String status;

  TenantBillingData({
    required this.tenantId,
    this.tenantName,
    this.email,
    required this.presetLevel,
    required this.presetName,
    required this.priceMonthly,
    required this.priceYearly,
    required this.bandwidthUsedBytes,
    required this.peakRps,
    this.billingCycleStart,
    required this.hasWarnings,
    required this.status,
  });

  Map<String, dynamic> toJson() => {
    'tenant_id': tenantId,
    'tenant_name': tenantName,
    'email': email,
    'preset_level': presetLevel,
    'preset_name': presetName,
    'price_monthly': priceMonthly,
    'price_yearly': priceYearly,
    'bandwidth_used_bytes': bandwidthUsedBytes,
    'bandwidth_used_gb': bandwidthUsedBytes / (1024 * 1024 * 1024),
    'peak_rps': peakRps,
    'billing_cycle_start': billingCycleStart,
    'has_warnings': hasWarnings,
    'status': status,
  };
}

class BillingHandlers {
  final RedisService redisService;

  BillingHandlers({required this.redisService});

  /// GET /api/billing/report - Get billing data for all tenants
  Future<Response> getReport(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      // Get all tenants
      final tenantIds = await redisService.smembers('fh:tenants');

      // Get all quota presets for pricing lookup
      final presets = await _loadPresets();

      final tenants = <TenantBillingData>[];

      for (final tenantId in tenantIds) {
        // Skip default tenant (system tenant, not billable)
        if (tenantId == 'default') continue;

        final data = await _getTenantBillingData(tenantId, presets);
        if (data != null) {
          tenants.add(data);
        }
      }

      // Sort by preset level, then tenant name
      tenants.sort((a, b) {
        final levelCompare = a.presetLevel.compareTo(b.presetLevel);
        if (levelCompare != 0) return levelCompare;
        return (a.tenantName ?? a.tenantId).compareTo(b.tenantName ?? b.tenantId);
      });

      return Response.ok(
        jsonEncode({
          'tenants': tenants.map((t) => t.toJson()).toList(),
          'generated_at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500, body: jsonEncode({'error': 'Failed to generate report: $e'}));
    }
  }

  /// GET /api/billing/summary - Get aggregated billing summary by preset level
  Future<Response> getSummary(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      // Get all tenants
      final tenantIds = await redisService.smembers('fh:tenants');

      // Get all quota presets
      final presets = await _loadPresets();

      // Aggregate by preset level
      final summary = <String, Map<String, dynamic>>{};
      int totalMonthly = 0;
      int totalYearly = 0;
      int totalTenants = 0;

      for (final tenantId in tenantIds) {
        if (tenantId == 'default') continue;

        final data = await _getTenantBillingData(tenantId, presets);
        if (data == null) continue;

        totalTenants++;
        totalMonthly += data.priceMonthly;
        totalYearly += data.priceYearly;

        final level = data.presetLevel;
        if (!summary.containsKey(level)) {
          summary[level] = {
            'level': level,
            'name': data.presetName,
            'price_monthly': data.priceMonthly,
            'price_yearly': data.priceYearly,
            'tenant_count': 0,
            'subtotal_monthly': 0,
            'subtotal_yearly': 0,
          };
        }

        summary[level]!['tenant_count'] = (summary[level]!['tenant_count'] as int) + 1;
        summary[level]!['subtotal_monthly'] = (summary[level]!['subtotal_monthly'] as int) + data.priceMonthly;
        summary[level]!['subtotal_yearly'] = (summary[level]!['subtotal_yearly'] as int) + data.priceYearly;
      }

      // Sort by level
      final sortedSummary = summary.entries.toList()
        ..sort((a, b) => a.key.compareTo(b.key));

      return Response.ok(
        jsonEncode({
          'by_preset': sortedSummary.map((e) => e.value).toList(),
          'total_tenants': totalTenants,
          'total_monthly': totalMonthly,
          'total_yearly': totalYearly,
          'generated_at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500, body: jsonEncode({'error': 'Failed to generate summary: $e'}));
    }
  }

  /// GET /api/billing/export - Export billing data as CSV
  Future<Response> exportCsv(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      final tenantIds = await redisService.smembers('fh:tenants');
      final presets = await _loadPresets();

      final tenants = <TenantBillingData>[];
      for (final tenantId in tenantIds) {
        if (tenantId == 'default') continue;
        final data = await _getTenantBillingData(tenantId, presets);
        if (data != null) tenants.add(data);
      }

      // Sort
      tenants.sort((a, b) {
        final levelCompare = a.presetLevel.compareTo(b.presetLevel);
        if (levelCompare != 0) return levelCompare;
        return (a.tenantName ?? a.tenantId).compareTo(b.tenantName ?? b.tenantId);
      });

      // Build CSV
      final buffer = StringBuffer();
      buffer.writeln('Tenant ID,Tenant Name,Email,Preset Level,Preset Name,Monthly Price,Yearly Price,Bandwidth Used (GB),Peak RPS,Status');

      for (final t in tenants) {
        final bandwidthGb = (t.bandwidthUsedBytes / (1024 * 1024 * 1024)).toStringAsFixed(2);
        final monthlyPrice = (t.priceMonthly / 100).toStringAsFixed(2);
        final yearlyPrice = (t.priceYearly / 100).toStringAsFixed(2);

        // Escape CSV fields
        final name = _escapeCsv(t.tenantName ?? '');
        final email = _escapeCsv(t.email ?? '');
        final presetName = _escapeCsv(t.presetName);

        buffer.writeln('${t.tenantId},$name,$email,${t.presetLevel},$presetName,$monthlyPrice,$yearlyPrice,$bandwidthGb,${t.peakRps},${t.status}');
      }

      final now = DateTime.now();
      final filename = 'billing-report-${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}.csv';

      return Response.ok(
        buffer.toString(),
        headers: {
          'content-type': 'text/csv',
          'content-disposition': 'attachment; filename="$filename"',
        },
      );
    } catch (e) {
      return Response(500, body: jsonEncode({'error': 'Failed to export CSV: $e'}));
    }
  }

  /// Load quota presets from Redis
  Future<Map<String, Map<String, dynamic>>> _loadPresets() async {
    final raw = await redisService.hgetall('fh:quota:presets');
    final presets = <String, Map<String, dynamic>>{};

    for (final entry in raw.entries) {
      try {
        presets[entry.key] = jsonDecode(entry.value) as Map<String, dynamic>;
      } catch (_) {
        // Skip malformed
      }
    }

    return presets;
  }

  /// Get billing data for a single tenant
  Future<TenantBillingData?> _getTenantBillingData(
    String tenantId,
    Map<String, Map<String, dynamic>> presets,
  ) async {
    // Get tenant metadata
    final metadata = await redisService.hgetall('fh:tenant:$tenantId:metadata');
    final presetLevel = metadata['quota_preset'] ?? 'custom';

    // Get preset details
    final preset = presets[presetLevel];
    final presetName = preset?['name'] as String? ??
        (presetLevel == 'custom' ? 'Custom' : 'Level $presetLevel');
    final priceMonthly = preset?['price_monthly'] as int? ?? 0;
    final priceYearly = preset?['price_yearly'] as int? ?? 0;

    // Get usage metrics
    final bytesIn = int.tryParse(await redisService.get('fh:tenant:$tenantId:metrics:bytes:in') ?? '0') ?? 0;
    final bytesOut = int.tryParse(await redisService.get('fh:tenant:$tenantId:metrics:bytes:out') ?? '0') ?? 0;
    final billingBaseIn = int.tryParse(await redisService.get('fh:tenant:$tenantId:billing_cycle_bytes_in') ?? '0') ?? 0;
    final billingBaseOut = int.tryParse(await redisService.get('fh:tenant:$tenantId:billing_cycle_bytes_out') ?? '0') ?? 0;
    final peakRps = int.tryParse(await redisService.get('fh:tenant:$tenantId:metrics:peak_rps') ?? '0') ?? 0;
    final billingCycleStart = int.tryParse(await redisService.get('fh:tenant:$tenantId:billing_cycle_start') ?? '');

    // Calculate bandwidth used this billing cycle
    final bandwidthUsed = (bytesIn - billingBaseIn) + (bytesOut - billingBaseOut);

    // Check for warnings
    final warnings = await redisService.hgetall('fh:tenant:$tenantId:quota_warning');
    final hasWarnings = warnings.isNotEmpty;

    // Determine status
    final enabled = await redisService.get('fh:tenant:$tenantId:enabled');
    final tenantStatus = await redisService.get('fh:tenant:$tenantId:status');
    String status = 'active';
    if (enabled != 'true') {
      status = 'disabled';
    } else if (hasWarnings) {
      status = 'warning';
    } else if (tenantStatus == 'suspended') {
      status = 'suspended';
    }

    return TenantBillingData(
      tenantId: tenantId,
      tenantName: metadata['company_name'],
      email: metadata['email'] ?? metadata['contact_email'],
      presetLevel: presetLevel,
      presetName: presetName,
      priceMonthly: priceMonthly,
      priceYearly: priceYearly,
      bandwidthUsedBytes: bandwidthUsed > 0 ? bandwidthUsed : 0,
      peakRps: peakRps,
      billingCycleStart: billingCycleStart,
      hasWarnings: hasWarnings,
      status: status,
    );
  }

  String _escapeCsv(String value) {
    if (value.contains(',') || value.contains('"') || value.contains('\n')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }
}
