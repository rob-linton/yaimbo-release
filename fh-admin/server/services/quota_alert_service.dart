import 'dart:async';
import 'dart:convert';

import '../redis_service.dart';
import 'yaimbo_email_service.dart';
import 'billing_service.dart';
import 'license_service.dart';

/// Background service that monitors tenant usage and sends email alerts
/// when tenants approach or exceed their quota limits.
///
/// Key behaviors:
/// - Runs every 5 minutes
/// - ONLY ACTIVE FOR AGENCY TIER LICENSES
/// - Never blocks traffic (fh-client doesn't enforce RPS/bandwidth)
/// - At 90%: Sends warning email
/// - At 100%: Sends breach notification email (NO auto-upgrade)
/// - Creates dashboard notifications for super-admin
/// - Auto-archives billing data at month boundary
class QuotaAlertService {
  final RedisService redisService;
  final YaimboEmailService emailService;
  final BillingService billingService;
  final LicenseService? licenseService;
  Timer? _timer;

  // Track last request count to compute RPS delta
  final Map<String, int> _lastRequestCounts = {};
  final Map<String, DateTime> _lastCheckTimes = {};

  QuotaAlertService({
    required this.redisService,
    required this.emailService,
    required this.billingService,
    this.licenseService,
  });

  /// Start the background monitoring service
  void start() {
    print('[QuotaAlertService] Starting usage monitoring (5 minute interval)');
    // Run immediately on start, then every 5 minutes
    _checkAllTenants();
    _timer = Timer.periodic(const Duration(minutes: 5), (_) => _checkAllTenants());
  }

  /// Stop the background service
  void stop() {
    _timer?.cancel();
    _timer = null;
    print('[QuotaAlertService] Stopped');
  }

  /// Check all tenants for quota warnings/breaches
  /// ONLY runs for Agency tier licenses - non-Agency tiers don't have per-tenant quotas
  Future<void> _checkAllTenants() async {
    try {
      // Skip monitoring entirely for non-Agency tiers
      // Per-tenant quota system is ONLY available for Agency tier
      if (licenseService != null && !await licenseService!.isAgencyTier()) {
        return;
      }

      // Auto-archive previous month if needed (Part 3 requirement)
      await _maybeArchivePreviousMonth();

      final tenants = await redisService.smembers('fh:tenants');
      for (final tenantId in tenants) {
        await _checkTenantUsage(tenantId);
      }
    } catch (e) {
      print('[QuotaAlertService] Error checking tenants: $e');
    }
  }

  /// Auto-archive billing data when a new month starts
  Future<void> _maybeArchivePreviousMonth() async {
    try {
      final now = DateTime.now();
      final lastArchiveStr = await redisService.get('fh:billing:last_auto_archive');

      if (lastArchiveStr != null) {
        final lastArchiveTimestamp = int.tryParse(lastArchiveStr);
        if (lastArchiveTimestamp != null) {
          final lastArchive = DateTime.fromMillisecondsSinceEpoch(lastArchiveTimestamp * 1000);
          // If we already archived this month, skip
          if (lastArchive.year == now.year && lastArchive.month == now.month) {
            return;
          }
        }
      }

      // Archive previous month
      final previousMonth = DateTime(now.year, now.month - 1, 1);

      final period = '${previousMonth.year}-${previousMonth.month.toString().padLeft(2, '0')}';
      print('[QuotaAlertService] Auto-archiving billing for $period');
      await billingService.archiveMonth(previousMonth.year, previousMonth.month);

      // Mark this month as archived
      final nowTimestamp = now.millisecondsSinceEpoch ~/ 1000;
      await redisService.set('fh:billing:last_auto_archive', nowTimestamp.toString());

      // Clear quota email flags for new billing cycle
      final tenants = await redisService.smembers('fh:tenants');
      for (final tenantId in tenants) {
        await emailService.clearQuotaEmailFlags(tenantId);
      }

      // Check if auto-send invoices is enabled
      final invoiceConfig = await redisService.hgetall('fh:billing:invoice_config');
      if (invoiceConfig['auto_send_emails'] == 'true') {
        print('[QuotaAlertService] Auto-sending invoices for $period');
        await _sendAllInvoices(period, invoiceConfig);
      }

      print('[QuotaAlertService] Auto-archive complete');
    } catch (e) {
      print('[QuotaAlertService] Error auto-archiving: $e');
    }
  }

  /// Send invoices to all tenants with email addresses
  Future<void> _sendAllInvoices(
      String period, Map<String, String> invoiceConfig) async {
    try {
      final billingConfig = await billingService.getConfig();
      final tenants = await redisService.smembers('fh:tenants');

      int sent = 0;
      int failed = 0;
      int skipped = 0;

      for (final tenantId in tenants) {
        // Skip default tenant
        if (tenantId == 'default') {
          skipped++;
          continue;
        }

        // Get tenant email
        final tenantEmail = await _getTenantEmail(tenantId);
        if (tenantEmail == null) {
          skipped++;
          continue;
        }

        // Get tenant billing data
        final TenantBill bill;
        try {
          bill = await billingService.calculateTenantBill(tenantId);
        } catch (e) {
          skipped++;
          continue;
        }

        // Build invoice number
        final invoicePrefix = invoiceConfig['invoice_prefix'] ?? 'INV-';
        final invoiceNumber = '$invoicePrefix$period-$tenantId';

        // Format period display
        final parts = period.split('-');
        final year = int.parse(parts[0]);
        final month = int.parse(parts[1]);
        final monthNames = [
          'January', 'February', 'March', 'April', 'May', 'June',
          'July', 'August', 'September', 'October', 'November', 'December'
        ];
        final periodDisplay = '${monthNames[month - 1]} $year';

        // Build line items (must use string format for email template)
        final lineItems = <Map<String, dynamic>>[];
        final currency = billingConfig.currency;

        // Base plan
        lineItems.add({
          'description': '${bill.presetName} Plan',
          'quantity': '1',
          'rate': _formatCents(bill.presetPrice, currency),
          'amount': _formatCents(bill.presetPrice, currency),
        });

        // Bandwidth overage
        if (billingConfig.bandwidthOverageEnabled &&
            bill.bandwidthOverageCharge > 0) {
          lineItems.add({
            'description': 'Bandwidth Overage',
            'quantity': '${bill.bandwidthOverageGb} GB',
            'rate': '${_formatCents(billingConfig.bandwidthOveragePricePerGb, currency)}/GB',
            'amount': _formatCents(bill.bandwidthOverageCharge, currency),
          });
        }

        // RPS overage
        if (billingConfig.rpsOverageEnabled && bill.rpsOverageCharge > 0) {
          lineItems.add({
            'description': 'RPS Overage',
            'quantity': '${bill.rpsOverage} RPS',
            'rate': '${_formatCents(billingConfig.rpsOveragePricePer100Rps, currency)}/100 RPS',
            'amount': _formatCents(bill.rpsOverageCharge, currency),
          });
        }

        // Send invoice email
        final result = await emailService.sendBillingInvoice(
          toEmail: tenantEmail,
          tenantId: tenantId,
          invoiceNumber: invoiceNumber,
          period: period,
          periodDisplay: periodDisplay,
          totalAmountCents: bill.totalCharge,
          currency: billingConfig.currency,
          lineItems: lineItems,
          companyName: invoiceConfig['company_name'] ?? 'Your Company',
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
          print(
              '[QuotaAlertService] Failed to send invoice to $tenantEmail: ${result.error}');
        }
      }

      print(
          '[QuotaAlertService] Invoice sending complete: sent=$sent, failed=$failed, skipped=$skipped');
    } catch (e) {
      print('[QuotaAlertService] Error sending invoices: $e');
    }
  }

  /// Check a single tenant's usage against their quota limits
  /// - At 90%: Send warning email
  /// - At 100%: Send breach notification (no upgrade)
  /// - Below 80%: Clear warning
  Future<void> _checkTenantUsage(String tenantId) async {
    try {
      // Get tenant's current quota
      final quota = await redisService.hgetall('fh:tenant:$tenantId:quota');
      final maxRps = int.tryParse(quota['max_rps'] ?? '0') ?? 0;
      final maxBandwidth = int.tryParse(quota['max_bandwidth'] ?? '0') ?? 0;

      // Skip if no RPS or bandwidth limits (0 = unlimited)
      if (maxRps == 0 && maxBandwidth == 0) return;

      // Get tenant email for notifications
      final tenantEmail = await _getTenantEmail(tenantId);
      final tenantName = await _getTenantName(tenantId);

      // Check RPS
      if (maxRps > 0) {
        final currentRps = await _computeCurrentRps(tenantId);

        // Store peak RPS for UI display and billing
        await _updatePeakRps(tenantId, currentRps);

        if (currentRps >= maxRps) {
          // 100%+ - send breach notification
          await _handleBreach(tenantId, 'rps', currentRps, maxRps, tenantEmail, tenantName);
        } else if (currentRps >= maxRps * 0.9) {
          // 90-99% - send warning
          await _handleWarning(tenantId, 'rps', currentRps, maxRps, tenantEmail, tenantName);
        } else if (currentRps < maxRps * 0.8) {
          // Below 80% - clear warning
          await _clearWarning(tenantId, 'rps');
        }
      }

      // Check bandwidth (monthly)
      if (maxBandwidth > 0) {
        final monthlyBandwidthBytes = await _computeMonthlyBandwidthBytes(tenantId);
        final maxBandwidthBytes = maxBandwidth; // Already in bytes from preset

        if (monthlyBandwidthBytes >= maxBandwidthBytes) {
          // 100%+ - send breach notification
          await _handleBreach(tenantId, 'bandwidth', monthlyBandwidthBytes, maxBandwidthBytes, tenantEmail, tenantName);
        } else if (monthlyBandwidthBytes >= maxBandwidthBytes * 0.9) {
          // 90-99% - send warning
          await _handleWarning(tenantId, 'bandwidth', monthlyBandwidthBytes, maxBandwidthBytes, tenantEmail, tenantName);
        } else if (monthlyBandwidthBytes < maxBandwidthBytes * 0.8) {
          // Below 80% - clear warning
          await _clearWarning(tenantId, 'bandwidth');
        }
      }
    } catch (e) {
      print('[QuotaAlertService] Error checking tenant $tenantId: $e');
    }
  }

  /// Handle 90% warning threshold
  Future<void> _handleWarning(
    String tenantId,
    String type,
    num current,
    num max,
    String? email,
    String? tenantName,
  ) async {
    final warningKey = '${type}_warning_at';
    final existing = await redisService.hget('fh:tenant:$tenantId:quota_warning', warningKey);

    // Only process if not already warned
    if (existing == null) {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await redisService.hset('fh:tenant:$tenantId:quota_warning', warningKey, now.toString());
      await redisService.hset('fh:tenant:$tenantId:quota_warning', '${type}_current', current.toString());
      await redisService.hset('fh:tenant:$tenantId:quota_warning', '${type}_max', max.toString());

      final percentage = ((current / max) * 100).round();
      print('[QuotaAlertService] Warning: Tenant $tenantId at $percentage% $type usage');

      // Send email if tenant has email configured
      if (email != null && email.isNotEmpty) {
        await emailService.sendQuotaWarning(
          toEmail: email,
          tenantId: tenantId,
          type: type,
          currentValue: current.toInt(),
          maxValue: max.toInt(),
          percentage: percentage,
          tenantName: tenantName,
        );
      }

      // Audit log
      await _auditLog(tenantId, 'quota_warning', {
        'type': type,
        'current': current,
        'max': max,
        'percentage': percentage,
        'triggered_by': 'system',
      });
    }
  }

  /// Handle 100% breach threshold
  Future<void> _handleBreach(
    String tenantId,
    String type,
    num current,
    num max,
    String? email,
    String? tenantName,
  ) async {
    // Check if we already notified this breach
    final breachKey = 'fh:tenant:$tenantId:quota_breach:$type';
    final existing = await redisService.get(breachKey);

    if (existing == null) {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await redisService.set(breachKey, now.toString());

      final displayValue = type == 'bandwidth'
          ? '${(current / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB'
          : current.toString();
      final displayMax = type == 'bandwidth'
          ? '${(max / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB'
          : max.toString();

      print('[QuotaAlertService] Breach: Tenant $tenantId exceeded $type limit ($displayValue > $displayMax)');

      // Send email if tenant has email configured
      if (email != null && email.isNotEmpty) {
        await emailService.sendQuotaBreach(
          toEmail: email,
          tenantId: tenantId,
          type: type,
          currentValue: current.toInt(),
          maxValue: max.toInt(),
          tenantName: tenantName,
        );
      }

      // Audit log
      await _auditLog(tenantId, 'quota_breach', {
        'type': type,
        'current': current,
        'max': max,
        'triggered_by': 'system',
      });

      // Create dashboard notification for super-admin
      await _createBreachNotification(
        tenantId: tenantId,
        type: type,
        current: current,
        max: max,
        tenantName: tenantName,
      );
    }
  }

  /// Clear warning when usage drops below 80%
  Future<void> _clearWarning(String tenantId, String type) async {
    final warningKey = '${type}_warning_at';
    final existing = await redisService.hget('fh:tenant:$tenantId:quota_warning', warningKey);

    if (existing != null) {
      await redisService.hdel('fh:tenant:$tenantId:quota_warning', warningKey);
      await redisService.hdel('fh:tenant:$tenantId:quota_warning', '${type}_current');
      await redisService.hdel('fh:tenant:$tenantId:quota_warning', '${type}_max');

      // Also clear breach flag so they get notified again if they breach again
      await redisService.del('fh:tenant:$tenantId:quota_breach:$type');

      // Clear email sent flags so they get fresh notifications next time
      await emailService.clearQuotaEmailFlags(tenantId, type: type);

      print('[QuotaAlertService] Cleared $type warning for tenant $tenantId');
    }
  }

  /// Get tenant's contact email
  Future<String?> _getTenantEmail(String tenantId) async {
    final metadata = await redisService.hgetall('fh:tenant:$tenantId:metadata');
    return metadata['contact_email'];
  }

  /// Get tenant's display name
  Future<String?> _getTenantName(String tenantId) async {
    final metadata = await redisService.hgetall('fh:tenant:$tenantId:metadata');
    return metadata['company_name'] ?? tenantId;
  }

  /// Update peak RPS metric for UI display and billing
  Future<void> _updatePeakRps(String tenantId, int currentRps) async {
    final existingStr = await redisService.get('fh:tenant:$tenantId:metrics:peak_rps');
    final existing = int.tryParse(existingStr ?? '0') ?? 0;

    if (currentRps > existing) {
      await redisService.set('fh:tenant:$tenantId:metrics:peak_rps', currentRps.toString());
    }
  }

  /// Compute current RPS from request counter delta
  Future<int> _computeCurrentRps(String tenantId) async {
    final now = DateTime.now();
    final requestsStr = await redisService.get('fh:tenant:$tenantId:metrics:requests');
    final currentRequests = int.tryParse(requestsStr ?? '0') ?? 0;

    final lastRequests = _lastRequestCounts[tenantId] ?? currentRequests;
    final lastCheck = _lastCheckTimes[tenantId] ?? now;

    // Update tracking
    _lastRequestCounts[tenantId] = currentRequests;
    _lastCheckTimes[tenantId] = now;

    // Compute RPS from delta
    final elapsedSeconds = now.difference(lastCheck).inSeconds;
    if (elapsedSeconds <= 0) return 0;

    final requestDelta = currentRequests - lastRequests;
    if (requestDelta <= 0) return 0;

    return (requestDelta / elapsedSeconds).round();
  }

  /// Compute monthly bandwidth usage in bytes
  ///
  /// Uses billing cycle baselines to calculate per-month usage from cumulative
  /// counters. Automatically resets baselines at the start of each month.
  Future<int> _computeMonthlyBandwidthBytes(String tenantId) async {
    final now = DateTime.now();
    final cycleStartStr = await redisService.get('fh:tenant:$tenantId:billing_cycle_start');

    // Check if we need to reset the billing cycle (new month or first time)
    bool needsReset = false;
    if (cycleStartStr == null) {
      needsReset = true;
    } else {
      final cycleTimestamp = int.tryParse(cycleStartStr);
      if (cycleTimestamp != null) {
        final cycleStart = DateTime.fromMillisecondsSinceEpoch(cycleTimestamp * 1000);
        if (cycleStart.year != now.year || cycleStart.month != now.month) {
          needsReset = true;
        }
      } else {
        needsReset = true;
      }
    }

    // Get current bytes
    final bytesInStr = await redisService.get('fh:tenant:$tenantId:metrics:bytes:in');
    final bytesOutStr = await redisService.get('fh:tenant:$tenantId:metrics:bytes:out');
    final bytesIn = int.tryParse(bytesInStr ?? '0') ?? 0;
    final bytesOut = int.tryParse(bytesOutStr ?? '0') ?? 0;

    if (needsReset) {
      // Start of new billing cycle - store current values as baseline
      final cycleTimestamp = DateTime(now.year, now.month, 1).millisecondsSinceEpoch ~/ 1000;
      await redisService.set('fh:tenant:$tenantId:billing_cycle_start', cycleTimestamp.toString());
      await redisService.set('fh:tenant:$tenantId:billing_cycle_bytes_in', bytesIn.toString());
      await redisService.set('fh:tenant:$tenantId:billing_cycle_bytes_out', bytesOut.toString());

      // Reset peak RPS for the new month
      await redisService.set('fh:tenant:$tenantId:metrics:peak_rps', '0');

      return 0; // New cycle, no usage yet
    }

    // Calculate usage since cycle start
    final startBytesInStr = await redisService.get('fh:tenant:$tenantId:billing_cycle_bytes_in');
    final startBytesOutStr = await redisService.get('fh:tenant:$tenantId:billing_cycle_bytes_out');
    final startBytesIn = int.tryParse(startBytesInStr ?? '0') ?? 0;
    final startBytesOut = int.tryParse(startBytesOutStr ?? '0') ?? 0;

    final monthlyBytes = (bytesIn - startBytesIn) + (bytesOut - startBytesOut);

    // Handle edge case where counters may have been reset (negative result)
    if (monthlyBytes < 0) {
      // Counters were reset, use current values as the month's usage
      return bytesIn + bytesOut;
    }

    return monthlyBytes;
  }

  /// Add an entry to the tenant's audit log
  Future<void> _auditLog(String tenantId, String action, Map<String, dynamic> details) async {
    final entry = {
      'action': action,
      'timestamp': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      ...details,
    };
    await redisService.lpush('fh:tenant:$tenantId:audit', jsonEncode(entry));
    await redisService.ltrim('fh:tenant:$tenantId:audit', 0, 99);
  }

  /// Create a notification for super-admin when quota is breached
  Future<void> _createBreachNotification({
    required String tenantId,
    required String type,
    required num current,
    required num max,
    String? tenantName,
  }) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final notificationId = 'breach_${tenantId}_${type}_$now';

      final displayValue = type == 'bandwidth'
          ? '${(current / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB'
          : '$current';
      final displayMax = type == 'bandwidth'
          ? '${(max / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB'
          : '$max';

      // Create notification
      final notification = {
        'id': notificationId,
        'type': 'quota_breach',
        'tenant_id': tenantId,
        'tenant_name': tenantName ?? tenantId,
        'quota_type': type,
        'current_value': displayValue,
        'max_value': displayMax,
        'timestamp': now,
        'read': 'false',
      };

      // Store notification data
      await redisService.hmset(
        'fh:notification:$notificationId',
        notification.map((k, v) => MapEntry(k, v.toString())),
      );

      // Add to pending notifications list (newest first)
      await redisService.lpush('fh:notifications:pending', notificationId);

      // Keep only last 100 notifications
      await redisService.ltrim('fh:notifications:pending', 0, 99);

      // Update unread count
      await redisService.incr('fh:notifications:unread_count');

      print('[QuotaAlertService] Created notification $notificationId for tenant quota breach');
    } catch (e) {
      print('[QuotaAlertService] Error creating breach notification: $e');
    }
  }

  /// Format cents as currency string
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
