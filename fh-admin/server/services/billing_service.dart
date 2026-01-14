import 'dart:convert';

import '../redis_service.dart';

/// Service for calculating tenant billing based on quota presets and usage.
/// Only available to Agency tier license holders.
class BillingService {
  final RedisService redisService;

  BillingService({required this.redisService});

  /// Check if billing features are available (Agency tier only)
  Future<bool> isAgencyTier() async {
    final tier = await redisService.get('fh:license:tier');
    return tier == 'agency';
  }

  /// Get billing configuration
  Future<BillingConfig> getConfig() async {
    final enabled =
        await redisService.get('fh:billing:enabled') == 'true';
    final currency =
        await redisService.get('fh:billing:currency') ?? 'USD';
    final bandwidthOverageEnabled =
        await redisService.get('fh:billing:overage:bandwidth:enabled') == 'true';
    final bandwidthOveragePrice = int.tryParse(
            await redisService.get('fh:billing:overage:bandwidth:price') ?? '0') ??
        0;
    final rpsOverageEnabled =
        await redisService.get('fh:billing:overage:rps:enabled') == 'true';
    final rpsOveragePrice = int.tryParse(
            await redisService.get('fh:billing:overage:rps:price') ?? '0') ??
        0;

    return BillingConfig(
      enabled: enabled,
      currency: currency,
      bandwidthOverageEnabled: bandwidthOverageEnabled,
      bandwidthOveragePricePerGb: bandwidthOveragePrice,
      rpsOverageEnabled: rpsOverageEnabled,
      rpsOveragePricePer100Rps: rpsOveragePrice,
    );
  }

  /// Update billing configuration
  Future<void> updateConfig(BillingConfig config) async {
    await redisService.set('fh:billing:enabled', config.enabled.toString());
    await redisService.set('fh:billing:currency', config.currency);
    await redisService.set('fh:billing:overage:bandwidth:enabled',
        config.bandwidthOverageEnabled.toString());
    await redisService.set('fh:billing:overage:bandwidth:price',
        config.bandwidthOveragePricePerGb.toString());
    await redisService.set(
        'fh:billing:overage:rps:enabled', config.rpsOverageEnabled.toString());
    await redisService.set(
        'fh:billing:overage:rps:price', config.rpsOveragePricePer100Rps.toString());
  }

  /// Get preset prices (levels 1-4)
  Future<Map<String, int>> getPresetPrices() async {
    final prices = <String, int>{};
    for (final level in ['1', '2', '3', '4']) {
      final price = int.tryParse(
              await redisService.get('fh:billing:preset:$level:price') ?? '0') ??
          0;
      prices[level] = price;
    }
    return prices;
  }

  /// Update preset prices
  Future<void> updatePresetPrices(Map<String, int> prices) async {
    for (final entry in prices.entries) {
      if (['1', '2', '3', '4'].contains(entry.key)) {
        await redisService.set(
            'fh:billing:preset:${entry.key}:price', entry.value.toString());
      }
    }
  }

  /// Calculate billing for a single tenant
  Future<TenantBill> calculateTenantBill(String tenantId) async {
    final config = await getConfig();
    final presetPrices = await getPresetPrices();

    // Get tenant's preset level
    final preset =
        await redisService.hget('fh:tenant:$tenantId:metadata', 'quota_preset') ??
            'custom';

    // Get preset price (0 if custom or not set)
    final presetPrice = presetPrices[preset] ?? 0;

    // Get preset name from quota presets
    String presetName = 'Custom';
    if (['1', '2', '3', '4'].contains(preset)) {
      final presetJson = await redisService.hget('fh:quota:presets', preset);
      if (presetJson != null) {
        final presetData = jsonDecode(presetJson) as Map<String, dynamic>;
        presetName = presetData['name'] as String? ?? 'Level $preset';
      }
    }

    // Calculate bandwidth overage
    int bandwidthUsedGb = 0;
    int bandwidthLimitGb = 0;
    int bandwidthOverageGb = 0;
    int bandwidthOverageCharge = 0;

    if (config.bandwidthOverageEnabled) {
      final monthlyBytes = await _computeMonthlyBandwidthBytes(tenantId);
      bandwidthUsedGb = (monthlyBytes / (1024 * 1024 * 1024)).ceil();

      final maxBandwidth = int.tryParse(
              await redisService.hget('fh:tenant:$tenantId:quota', 'max_bandwidth') ??
                  '0') ??
          0;
      // Convert bytes to GB (0 means unlimited, so no overage)
      bandwidthLimitGb =
          maxBandwidth > 0 ? (maxBandwidth / (1024 * 1024 * 1024)).floor() : 0;

      if (bandwidthLimitGb > 0 && bandwidthUsedGb > bandwidthLimitGb) {
        bandwidthOverageGb = bandwidthUsedGb - bandwidthLimitGb;
        bandwidthOverageCharge =
            bandwidthOverageGb * config.bandwidthOveragePricePerGb;
      }
    }

    // Calculate RPS overage
    int peakRps = 0;
    int rpsLimit = 0;
    int rpsOverage = 0;
    int rpsOverageCharge = 0;

    if (config.rpsOverageEnabled) {
      peakRps = int.tryParse(
              await redisService.get('fh:tenant:$tenantId:metrics:peak_rps') ??
                  '0') ??
          0;

      rpsLimit = int.tryParse(
              await redisService.hget('fh:tenant:$tenantId:quota', 'max_rps') ??
                  '0') ??
          0;

      // 0 means unlimited, so no overage
      if (rpsLimit > 0 && peakRps > rpsLimit) {
        rpsOverage = peakRps - rpsLimit;
        // Charge per 100 RPS over limit
        rpsOverageCharge =
            ((rpsOverage / 100).ceil()) * config.rpsOveragePricePer100Rps;
      }
    }

    final totalCharge = presetPrice + bandwidthOverageCharge + rpsOverageCharge;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    // Store calculated bill for tenant
    await redisService.set(
        'fh:tenant:$tenantId:billing:preset_price', presetPrice.toString());
    await redisService.set('fh:tenant:$tenantId:billing:overage_bandwidth',
        bandwidthOverageCharge.toString());
    await redisService.set(
        'fh:tenant:$tenantId:billing:overage_rps', rpsOverageCharge.toString());
    await redisService.set(
        'fh:tenant:$tenantId:billing:total', totalCharge.toString());
    await redisService.set(
        'fh:tenant:$tenantId:billing:calculated_at', now.toString());

    return TenantBill(
      tenantId: tenantId,
      preset: preset,
      presetName: presetName,
      presetPrice: presetPrice,
      bandwidthUsedGb: bandwidthUsedGb,
      bandwidthLimitGb: bandwidthLimitGb,
      bandwidthOverageGb: bandwidthOverageGb,
      bandwidthOverageCharge: bandwidthOverageCharge,
      peakRps: peakRps,
      rpsLimit: rpsLimit,
      rpsOverage: rpsOverage,
      rpsOverageCharge: rpsOverageCharge,
      totalCharge: totalCharge,
      calculatedAt: now,
    );
  }

  /// Calculate bills for all tenants
  Future<List<TenantBill>> calculateAllTenantBills() async {
    final tenants = await redisService.smembers('fh:tenants');
    final bills = <TenantBill>[];

    for (final tenantId in tenants) {
      // Skip default tenant
      if (tenantId == 'default') continue;

      // Check if tenant is enabled
      final enabled =
          await redisService.get('fh:tenant:$tenantId:enabled') == 'true';
      if (!enabled) continue;

      final bill = await calculateTenantBill(tenantId);
      bills.add(bill);
    }

    return bills;
  }

  /// Get billing summary for all tenants
  Future<BillingSummary> getBillingSummary() async {
    final bills = await calculateAllTenantBills();
    final config = await getConfig();

    final totalRevenue = bills.fold<int>(0, (sum, bill) => sum + bill.totalCharge);
    final avgBill = bills.isNotEmpty ? (totalRevenue / bills.length).round() : 0;

    return BillingSummary(
      totalRevenue: totalRevenue,
      tenantCount: bills.length,
      averageBill: avgBill,
      currency: config.currency,
      bills: bills,
    );
  }

  /// Archive current month's billing to history
  Future<void> archiveMonth(int year, int month) async {
    final summary = await getBillingSummary();
    final config = await getConfig();
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    final monthKey = 'fh:billing:history:$year:${month.toString().padLeft(2, '0')}';

    // Store monthly summary
    await redisService.hmset(monthKey, {
      'total_revenue': summary.totalRevenue.toString(),
      'tenant_count': summary.tenantCount.toString(),
      'calculated_at': now.toString(),
      'currency': config.currency,
    });

    // Store per-tenant bills
    for (final bill in summary.bills) {
      await redisService.hmset('$monthKey:tenant:${bill.tenantId}', {
        'preset': bill.preset,
        'preset_name': bill.presetName,
        'preset_price': bill.presetPrice.toString(),
        'bandwidth_used_gb': bill.bandwidthUsedGb.toString(),
        'bandwidth_limit_gb': bill.bandwidthLimitGb.toString(),
        'bandwidth_overage_gb': bill.bandwidthOverageGb.toString(),
        'bandwidth_overage_charge': bill.bandwidthOverageCharge.toString(),
        'peak_rps': bill.peakRps.toString(),
        'rps_limit': bill.rpsLimit.toString(),
        'rps_overage': bill.rpsOverage.toString(),
        'rps_overage_charge': bill.rpsOverageCharge.toString(),
        'total': bill.totalCharge.toString(),
        'calculated_at': now.toString(),
      });
    }

    print('[BillingService] Archived billing for $year-$month: ${summary.tenantCount} tenants, ${summary.totalRevenue} cents');
  }

  /// Get archived billing history
  Future<List<ArchivedMonth>> getHistory() async {
    // Scan for history keys
    final keys = await redisService.scan('fh:billing:history:*');
    final months = <ArchivedMonth>[];

    // Filter to only summary keys (not tenant-specific)
    final monthKeys = keys
        .where((k) => RegExp(r'^fh:billing:history:\d{4}:\d{2}$').hasMatch(k))
        .toList();

    for (final key in monthKeys) {
      final data = await redisService.hgetall(key);
      if (data.isNotEmpty) {
        // Parse year/month from key
        final parts = key.split(':');
        final year = int.tryParse(parts[3]) ?? 0;
        final month = int.tryParse(parts[4]) ?? 0;

        months.add(ArchivedMonth(
          year: year,
          month: month,
          totalRevenue: int.tryParse(data['total_revenue'] ?? '0') ?? 0,
          tenantCount: int.tryParse(data['tenant_count'] ?? '0') ?? 0,
          calculatedAt: int.tryParse(data['calculated_at'] ?? '0') ?? 0,
          currency: data['currency'] ?? 'USD',
        ));
      }
    }

    // Sort by date descending
    months.sort((a, b) {
      final aDate = a.year * 100 + a.month;
      final bDate = b.year * 100 + b.month;
      return bDate.compareTo(aDate);
    });

    return months;
  }

  /// Get archived billing details for a specific month
  Future<BillingSummary?> getArchivedMonth(int year, int month) async {
    final monthKey = 'fh:billing:history:$year:${month.toString().padLeft(2, '0')}';
    final summary = await redisService.hgetall(monthKey);

    if (summary.isEmpty) return null;

    // Get tenant bills for this month
    final tenantKeys = await redisService.scan('$monthKey:tenant:*');
    final bills = <TenantBill>[];

    for (final key in tenantKeys) {
      final data = await redisService.hgetall(key);
      if (data.isNotEmpty) {
        // Parse tenant ID from key
        final tenantId = key.split(':').last;

        bills.add(TenantBill(
          tenantId: tenantId,
          preset: data['preset'] ?? 'custom',
          presetName: data['preset_name'] ?? 'Custom',
          presetPrice: int.tryParse(data['preset_price'] ?? '0') ?? 0,
          bandwidthUsedGb: int.tryParse(data['bandwidth_used_gb'] ?? '0') ?? 0,
          bandwidthLimitGb: int.tryParse(data['bandwidth_limit_gb'] ?? '0') ?? 0,
          bandwidthOverageGb: int.tryParse(data['bandwidth_overage_gb'] ?? '0') ?? 0,
          bandwidthOverageCharge:
              int.tryParse(data['bandwidth_overage_charge'] ?? '0') ?? 0,
          peakRps: int.tryParse(data['peak_rps'] ?? '0') ?? 0,
          rpsLimit: int.tryParse(data['rps_limit'] ?? '0') ?? 0,
          rpsOverage: int.tryParse(data['rps_overage'] ?? '0') ?? 0,
          rpsOverageCharge: int.tryParse(data['rps_overage_charge'] ?? '0') ?? 0,
          totalCharge: int.tryParse(data['total'] ?? '0') ?? 0,
          calculatedAt: int.tryParse(data['calculated_at'] ?? '0') ?? 0,
        ));
      }
    }

    return BillingSummary(
      totalRevenue: int.tryParse(summary['total_revenue'] ?? '0') ?? 0,
      tenantCount: int.tryParse(summary['tenant_count'] ?? '0') ?? 0,
      averageBill: bills.isNotEmpty
          ? (int.tryParse(summary['total_revenue'] ?? '0') ?? 0) ~/ bills.length
          : 0,
      currency: summary['currency'] ?? 'USD',
      bills: bills,
    );
  }

  /// Get usage trends for a tenant over N months
  /// Returns monthly peak RPS and bandwidth for chart display
  Future<UsageTrends> getUsageTrends(String tenantId, {int months = 3}) async {
    final trends = <MonthlyUsage>[];
    final now = DateTime.now();

    // Get current quota limits for reference lines
    final maxRps = int.tryParse(
            await redisService.hget('fh:tenant:$tenantId:quota', 'max_rps') ?? '0') ?? 0;
    final maxBandwidth = int.tryParse(
            await redisService.hget('fh:tenant:$tenantId:quota', 'max_bandwidth') ?? '0') ?? 0;
    final maxBandwidthGb = maxBandwidth > 0 ? (maxBandwidth / (1024 * 1024 * 1024)).floor() : 0;

    for (var i = 0; i < months; i++) {
      final targetDate = DateTime(now.year, now.month - i, 1);
      final year = targetDate.year;
      final month = targetDate.month;

      if (i == 0) {
        // Current month: calculate on-demand
        final bill = await calculateTenantBill(tenantId);
        trends.add(MonthlyUsage(
          year: year,
          month: month,
          peakRps: bill.peakRps,
          bandwidthGb: bill.bandwidthUsedGb,
        ));
      } else {
        // Past months: get from archive
        final monthKey = 'fh:billing:history:$year:${month.toString().padLeft(2, '0')}:tenant:$tenantId';
        final archived = await redisService.hgetall(monthKey);

        if (archived.isNotEmpty) {
          trends.add(MonthlyUsage(
            year: year,
            month: month,
            peakRps: int.tryParse(archived['peak_rps'] ?? '0') ?? 0,
            bandwidthGb: int.tryParse(archived['bandwidth_used_gb'] ?? '0') ?? 0,
          ));
        } else {
          // No archived data for this month
          trends.add(MonthlyUsage(
            year: year,
            month: month,
            peakRps: 0,
            bandwidthGb: 0,
          ));
        }
      }
    }

    // Reverse so oldest is first (for chart display)
    return UsageTrends(
      months: trends.reversed.toList(),
      rpsLimit: maxRps,
      bandwidthLimitGb: maxBandwidthGb,
    );
  }

  /// Export billing data as CSV
  String exportCsv(BillingSummary summary, String billingPeriod) {
    final buffer = StringBuffer();

    // Header
    buffer.writeln(
        'tenant_id,preset_level,preset_name,preset_price,bandwidth_used_gb,bandwidth_limit_gb,bandwidth_overage_gb,bandwidth_overage_charge,peak_rps,rps_limit,rps_overage,rps_overage_charge,total_charge,currency,billing_period');

    // Rows
    for (final bill in summary.bills) {
      buffer.writeln([
        bill.tenantId,
        bill.preset,
        '"${bill.presetName}"',
        (bill.presetPrice / 100).toStringAsFixed(2),
        bill.bandwidthUsedGb,
        bill.bandwidthLimitGb,
        bill.bandwidthOverageGb,
        (bill.bandwidthOverageCharge / 100).toStringAsFixed(2),
        bill.peakRps,
        bill.rpsLimit,
        bill.rpsOverage,
        (bill.rpsOverageCharge / 100).toStringAsFixed(2),
        (bill.totalCharge / 100).toStringAsFixed(2),
        summary.currency,
        billingPeriod,
      ].join(','));
    }

    return buffer.toString();
  }

  /// Export billing data as JSON
  Map<String, dynamic> exportJson(BillingSummary summary, String billingPeriod) {
    return {
      'billing_period': billingPeriod,
      'currency': summary.currency,
      'total_revenue': summary.totalRevenue / 100,
      'tenant_count': summary.tenantCount,
      'average_bill': summary.averageBill / 100,
      'tenants': summary.bills.map((bill) => {
        'tenant_id': bill.tenantId,
        'preset': {
          'level': bill.preset,
          'name': bill.presetName,
          'price': bill.presetPrice / 100,
        },
        'bandwidth': {
          'used_gb': bill.bandwidthUsedGb,
          'limit_gb': bill.bandwidthLimitGb,
          'overage_gb': bill.bandwidthOverageGb,
          'overage_charge': bill.bandwidthOverageCharge / 100,
        },
        'rps': {
          'peak': bill.peakRps,
          'limit': bill.rpsLimit,
          'overage': bill.rpsOverage,
          'overage_charge': bill.rpsOverageCharge / 100,
        },
        'total': bill.totalCharge / 100,
      }).toList(),
    };
  }

  /// Compute monthly bandwidth usage in bytes (reused from auto_upgrade_service)
  Future<int> _computeMonthlyBandwidthBytes(String tenantId) async {
    final now = DateTime.now();
    final cycleStartStr =
        await redisService.get('fh:tenant:$tenantId:billing_cycle_start');

    // Check if we need to reset the billing cycle (new month or first time)
    bool needsReset = false;
    if (cycleStartStr == null) {
      needsReset = true;
    } else {
      final cycleTimestamp = int.tryParse(cycleStartStr);
      if (cycleTimestamp != null) {
        final cycleStart =
            DateTime.fromMillisecondsSinceEpoch(cycleTimestamp * 1000);
        if (cycleStart.year != now.year || cycleStart.month != now.month) {
          needsReset = true;
        }
      } else {
        needsReset = true;
      }
    }

    // Get current bytes
    final bytesInStr =
        await redisService.get('fh:tenant:$tenantId:metrics:bytes:in');
    final bytesOutStr =
        await redisService.get('fh:tenant:$tenantId:metrics:bytes:out');
    final bytesIn = int.tryParse(bytesInStr ?? '0') ?? 0;
    final bytesOut = int.tryParse(bytesOutStr ?? '0') ?? 0;

    if (needsReset) {
      // Start of new billing cycle - store current values as baseline
      final cycleTimestamp =
          DateTime(now.year, now.month, 1).millisecondsSinceEpoch ~/ 1000;
      await redisService.set(
          'fh:tenant:$tenantId:billing_cycle_start', cycleTimestamp.toString());
      await redisService.set(
          'fh:tenant:$tenantId:billing_cycle_bytes_in', bytesIn.toString());
      await redisService.set(
          'fh:tenant:$tenantId:billing_cycle_bytes_out', bytesOut.toString());
      return 0; // New cycle, no usage yet
    }

    // Calculate usage since cycle start
    final startBytesInStr =
        await redisService.get('fh:tenant:$tenantId:billing_cycle_bytes_in');
    final startBytesOutStr =
        await redisService.get('fh:tenant:$tenantId:billing_cycle_bytes_out');
    final startBytesIn = int.tryParse(startBytesInStr ?? '0') ?? 0;
    final startBytesOut = int.tryParse(startBytesOutStr ?? '0') ?? 0;

    final monthlyBytes = (bytesIn - startBytesIn) + (bytesOut - startBytesOut);

    // Handle edge case where counters may have been reset (negative result)
    if (monthlyBytes < 0) {
      return bytesIn + bytesOut;
    }

    return monthlyBytes;
  }
}

/// Billing configuration
class BillingConfig {
  final bool enabled;
  final String currency;
  final bool bandwidthOverageEnabled;
  final int bandwidthOveragePricePerGb; // cents
  final bool rpsOverageEnabled;
  final int rpsOveragePricePer100Rps; // cents

  BillingConfig({
    required this.enabled,
    required this.currency,
    required this.bandwidthOverageEnabled,
    required this.bandwidthOveragePricePerGb,
    required this.rpsOverageEnabled,
    required this.rpsOveragePricePer100Rps,
  });

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'currency': currency,
        'bandwidth_overage_enabled': bandwidthOverageEnabled,
        'bandwidth_overage_price_per_gb': bandwidthOveragePricePerGb,
        'rps_overage_enabled': rpsOverageEnabled,
        'rps_overage_price_per_100_rps': rpsOveragePricePer100Rps,
      };
}

/// Individual tenant bill
class TenantBill {
  final String tenantId;
  final String preset;
  final String presetName;
  final int presetPrice; // cents
  final int bandwidthUsedGb;
  final int bandwidthLimitGb;
  final int bandwidthOverageGb;
  final int bandwidthOverageCharge; // cents
  final int peakRps;
  final int rpsLimit;
  final int rpsOverage;
  final int rpsOverageCharge; // cents
  final int totalCharge; // cents
  final int calculatedAt; // unix timestamp

  TenantBill({
    required this.tenantId,
    required this.preset,
    required this.presetName,
    required this.presetPrice,
    required this.bandwidthUsedGb,
    required this.bandwidthLimitGb,
    required this.bandwidthOverageGb,
    required this.bandwidthOverageCharge,
    required this.peakRps,
    required this.rpsLimit,
    required this.rpsOverage,
    required this.rpsOverageCharge,
    required this.totalCharge,
    required this.calculatedAt,
  });

  Map<String, dynamic> toJson() => {
        'tenant_id': tenantId,
        'preset': preset,
        'preset_name': presetName,
        'preset_price': presetPrice,
        'bandwidth_used_gb': bandwidthUsedGb,
        'bandwidth_limit_gb': bandwidthLimitGb,
        'bandwidth_overage_gb': bandwidthOverageGb,
        'bandwidth_overage_charge': bandwidthOverageCharge,
        'peak_rps': peakRps,
        'rps_limit': rpsLimit,
        'rps_overage': rpsOverage,
        'rps_overage_charge': rpsOverageCharge,
        'total_charge': totalCharge,
        'calculated_at': calculatedAt,
      };
}

/// Billing summary for all tenants
class BillingSummary {
  final int totalRevenue; // cents
  final int tenantCount;
  final int averageBill; // cents
  final String currency;
  final List<TenantBill> bills;

  BillingSummary({
    required this.totalRevenue,
    required this.tenantCount,
    required this.averageBill,
    required this.currency,
    required this.bills,
  });

  Map<String, dynamic> toJson() => {
        'total_revenue': totalRevenue,
        'tenant_count': tenantCount,
        'average_bill': averageBill,
        'currency': currency,
        'bills': bills.map((b) => b.toJson()).toList(),
      };
}

/// Archived month summary
class ArchivedMonth {
  final int year;
  final int month;
  final int totalRevenue; // cents
  final int tenantCount;
  final int calculatedAt; // unix timestamp
  final String currency;

  ArchivedMonth({
    required this.year,
    required this.month,
    required this.totalRevenue,
    required this.tenantCount,
    required this.calculatedAt,
    required this.currency,
  });

  Map<String, dynamic> toJson() => {
        'year': year,
        'month': month,
        'period': '$year-${month.toString().padLeft(2, '0')}',
        'total_revenue': totalRevenue,
        'tenant_count': tenantCount,
        'calculated_at': calculatedAt,
        'currency': currency,
      };
}

/// Monthly usage data for trends chart
class MonthlyUsage {
  final int year;
  final int month;
  final int peakRps;
  final int bandwidthGb;

  MonthlyUsage({
    required this.year,
    required this.month,
    required this.peakRps,
    required this.bandwidthGb,
  });

  String get period => '$year-${month.toString().padLeft(2, '0')}';

  String get monthName {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
                    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return months[month - 1];
  }

  Map<String, dynamic> toJson() => {
        'year': year,
        'month': month,
        'period': period,
        'month_name': monthName,
        'peak_rps': peakRps,
        'bandwidth_gb': bandwidthGb,
      };
}

/// Usage trends for a tenant over multiple months
class UsageTrends {
  final List<MonthlyUsage> months;
  final int rpsLimit;       // Current plan limit for reference line (0 = unlimited)
  final int bandwidthLimitGb; // Current plan limit for reference line (0 = unlimited)

  UsageTrends({
    required this.months,
    required this.rpsLimit,
    required this.bandwidthLimitGb,
  });

  Map<String, dynamic> toJson() => {
        'months': months.map((m) => m.toJson()).toList(),
        'rps_limit': rpsLimit,
        'bandwidth_limit_gb': bandwidthLimitGb,
      };
}
