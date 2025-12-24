import 'dart:async';
import 'dart:convert';

import '../redis_service.dart';

/// Background service that monitors tenant usage and auto-upgrades
/// tenants when they exceed their plan's RPS or bandwidth limits.
///
/// Key behaviors:
/// - Runs every 5 minutes
/// - Never blocks traffic (fh-client doesn't enforce RPS/bandwidth)
/// - Auto-upgrades to next tier when limits exceeded
/// - Records last_quota_breach timestamp (blocks downgrade for 30 days)
class AutoUpgradeService {
  final RedisService redisService;
  Timer? _timer;

  // Track last request count to compute RPS delta
  final Map<String, int> _lastRequestCounts = {};
  final Map<String, DateTime> _lastCheckTimes = {};

  AutoUpgradeService({required this.redisService});

  /// Start the background monitoring service
  void start() {
    print('[AutoUpgradeService] Starting usage monitoring (5 minute interval)');
    // Run immediately on start, then every 5 minutes
    _checkAllTenants();
    _timer = Timer.periodic(const Duration(minutes: 5), (_) => _checkAllTenants());
  }

  /// Stop the background service
  void stop() {
    _timer?.cancel();
    _timer = null;
    print('[AutoUpgradeService] Stopped');
  }

  /// Check all tenants for quota breaches
  Future<void> _checkAllTenants() async {
    try {
      final tenants = await redisService.smembers('fh:tenants');
      for (final tenantId in tenants) {
        await _checkTenantUsage(tenantId);
      }
    } catch (e) {
      print('[AutoUpgradeService] Error checking tenants: $e');
    }
  }

  /// Check a single tenant's usage against their quota limits
  Future<void> _checkTenantUsage(String tenantId) async {
    try {
      // Get tenant's current quota
      final quota = await redisService.hgetall('fh:tenant:$tenantId:quota');
      final maxRps = int.tryParse(quota['max_rps'] ?? '0') ?? 0;
      final maxBandwidth = int.tryParse(quota['max_bandwidth'] ?? '0') ?? 0;

      // Skip if no RPS or bandwidth limits (0 = unlimited)
      if (maxRps == 0 && maxBandwidth == 0) return;

      bool breached = false;
      String reason = '';

      // Check RPS
      if (maxRps > 0) {
        final currentRps = await _computeCurrentRps(tenantId);
        if (currentRps > maxRps) {
          breached = true;
          reason = 'RPS exceeded ($currentRps > $maxRps limit)';
        }
      }

      // Check bandwidth (monthly)
      if (maxBandwidth > 0 && !breached) {
        final monthlyBandwidthGb = await _computeMonthlyBandwidth(tenantId);
        if (monthlyBandwidthGb > maxBandwidth) {
          breached = true;
          reason = 'Bandwidth exceeded (${monthlyBandwidthGb.toStringAsFixed(2)} GB > $maxBandwidth GB limit)';
        }
      }

      if (breached) {
        await _autoUpgradeTenant(tenantId, reason);
      }
    } catch (e) {
      print('[AutoUpgradeService] Error checking tenant $tenantId: $e');
    }
  }

  /// Compute current RPS from request counter delta
  Future<int> _computeCurrentRps(String tenantId) async {
    final now = DateTime.now();
    final requestsStr =
        await redisService.get('fh:tenant:$tenantId:metrics:requests');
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

  /// Compute monthly bandwidth usage in GB
  ///
  /// Uses billing cycle baselines to calculate per-month usage from cumulative
  /// counters. Automatically resets baselines at the start of each month.
  Future<double> _computeMonthlyBandwidth(String tenantId) async {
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
      return 0.0; // New cycle, no usage yet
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
      // Counters were reset, use current values as the month's usage
      return (bytesIn + bytesOut) / (1024 * 1024 * 1024);
    }

    return monthlyBytes / (1024 * 1024 * 1024);
  }

  /// Auto-upgrade tenant to the next plan tier
  Future<void> _autoUpgradeTenant(String tenantId, String reason) async {
    try {
      // Get current plan
      final metadata = await redisService.hgetall('fh:tenant:$tenantId:metadata');
      final currentPlanId = metadata['plan'] ?? 'free';

      // Get all plans sorted by display_order
      final plans = await _getAllPlans();
      if (plans.isEmpty) return;

      // Find current plan and next tier
      final currentPlanIndex =
          plans.indexWhere((p) => p['id'] == currentPlanId);
      if (currentPlanIndex < 0 || currentPlanIndex >= plans.length - 1) {
        // Already on highest plan or plan not found
        print('[AutoUpgradeService] Tenant $tenantId already on highest plan or plan not found');
        return;
      }

      final nextPlan = plans[currentPlanIndex + 1];
      final nextPlanId = nextPlan['id'] as String;

      // Skip if next plan is not selectable
      if (nextPlan['selectable'] != true) {
        print('[AutoUpgradeService] Next plan $nextPlanId is not selectable');
        return;
      }

      print('[AutoUpgradeService] Auto-upgrading tenant $tenantId from $currentPlanId to $nextPlanId - $reason');

      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;

      // Update plan in metadata
      await redisService.hset('fh:tenant:$tenantId:metadata', 'plan', nextPlanId);
      await redisService.hset(
          'fh:tenant:$tenantId:metadata', 'plan_changed_at', now.toString());

      // Update quotas from new plan
      final quotas = nextPlan['quotas'] as Map<String, dynamic>?;
      if (quotas != null && quotas.isNotEmpty) {
        await redisService.del('fh:tenant:$tenantId:quota');
        await redisService.hmset(
          'fh:tenant:$tenantId:quota',
          quotas.map((k, v) => MapEntry(k, v.toString())),
        );
      }

      // Record quota breach timestamp (blocks downgrade for 30 days)
      await redisService.set(
          'fh:tenant:$tenantId:last_quota_breach', now.toString());

      // Audit log
      await _auditLog(tenantId, 'auto_upgrade', {
        'previous_plan': currentPlanId,
        'new_plan': nextPlanId,
        'reason': reason,
        'triggered_by': 'system',
      });

      print('[AutoUpgradeService] Successfully upgraded tenant $tenantId to $nextPlanId');
    } catch (e) {
      print('[AutoUpgradeService] Error auto-upgrading tenant $tenantId: $e');
    }
  }

  /// Get all plans sorted by display_order
  Future<List<Map<String, dynamic>>> _getAllPlans() async {
    final planIds = await redisService.smembers('fh:plans');
    final plans = <Map<String, dynamic>>[];

    for (final id in planIds) {
      final data = await redisService.hgetall('fh:plan:$id');
      if (data.isNotEmpty) {
        Map<String, int> quotas = {};
        if (data['quotas'] != null) {
          final quotaJson = jsonDecode(data['quotas']!) as Map<String, dynamic>;
          quotas = quotaJson.map((k, v) => MapEntry(k, v as int));
        }

        plans.add({
          'id': id,
          'name': data['name'] ?? id,
          'display_order': int.tryParse(data['display_order'] ?? '0') ?? 0,
          'selectable': data['selectable'] == 'true',
          'quotas': quotas,
        });
      }
    }

    plans.sort((a, b) =>
        (a['display_order'] as int).compareTo(b['display_order'] as int));
    return plans;
  }

  /// Add an entry to the tenant's audit log
  Future<void> _auditLog(
      String tenantId, String action, Map<String, dynamic> details) async {
    final entry = {
      'action': action,
      'timestamp': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      ...details,
    };
    await redisService.lpush('fh:tenant:$tenantId:audit', jsonEncode(entry));
    await redisService.ltrim('fh:tenant:$tenantId:audit', 0, 99);
  }
}
