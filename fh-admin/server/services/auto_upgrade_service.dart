import 'dart:async';
import 'dart:convert';

import '../redis_service.dart';

/// Background service that monitors tenant usage and auto-upgrades
/// tenants when they exceed their quota preset's RPS or bandwidth limits.
///
/// Key behaviors:
/// - Runs every 5 minutes
/// - Never blocks traffic (fh-client doesn't enforce RPS/bandwidth)
/// - Auto-upgrades to next preset level (1→2→3→4) when limits exceeded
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
  /// - At 80%: Record warning (audit + Redis key)
  /// - At 100%: Auto-upgrade
  /// - Below 70%: Clear warning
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

        // Store peak RPS for UI display
        await _updatePeakRps(tenantId, currentRps);

        if (currentRps >= maxRps) {
          // 100%+ - auto-upgrade
          breached = true;
          reason = 'RPS exceeded ($currentRps > $maxRps limit)';
        } else if (currentRps >= maxRps * 0.8) {
          // 80-99% - record warning
          await _recordWarning(tenantId, 'rps', currentRps, maxRps);
        } else if (currentRps < maxRps * 0.7) {
          // Below 70% - clear warning
          await _clearWarning(tenantId, 'rps');
        }
      }

      // Check bandwidth (monthly)
      if (maxBandwidth > 0 && !breached) {
        final monthlyBandwidthBytes = await _computeMonthlyBandwidthBytes(tenantId);
        final maxBandwidthBytes = maxBandwidth; // Already in bytes from preset

        if (monthlyBandwidthBytes >= maxBandwidthBytes) {
          // 100%+ - auto-upgrade
          breached = true;
          final gbUsed = monthlyBandwidthBytes / (1024 * 1024 * 1024);
          final gbMax = maxBandwidthBytes / (1024 * 1024 * 1024);
          reason = 'Bandwidth exceeded (${gbUsed.toStringAsFixed(2)} GB > ${gbMax.toStringAsFixed(2)} GB limit)';
        } else if (monthlyBandwidthBytes >= maxBandwidthBytes * 0.8) {
          // 80-99% - record warning
          await _recordWarning(tenantId, 'bandwidth', monthlyBandwidthBytes, maxBandwidthBytes);
        } else if (monthlyBandwidthBytes < maxBandwidthBytes * 0.7) {
          // Below 70% - clear warning
          await _clearWarning(tenantId, 'bandwidth');
        }
      }

      if (breached) {
        await _autoUpgradeTenant(tenantId, reason);
      }
    } catch (e) {
      print('[AutoUpgradeService] Error checking tenant $tenantId: $e');
    }
  }

  /// Record a warning when usage reaches 80% threshold
  Future<void> _recordWarning(String tenantId, String type, num current, num max) async {
    final warningKey = '${type}_warning_at';
    final existing = await redisService.hget('fh:tenant:$tenantId:quota_warning', warningKey);

    // Only record if not already warned (avoid duplicate audit entries)
    if (existing == null) {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await redisService.hset('fh:tenant:$tenantId:quota_warning', warningKey, now.toString());
      await redisService.hset('fh:tenant:$tenantId:quota_warning', '${type}_current', current.toString());
      await redisService.hset('fh:tenant:$tenantId:quota_warning', '${type}_max', max.toString());

      final percentage = ((current / max) * 100).round();
      print('[AutoUpgradeService] Warning: Tenant $tenantId at $percentage% $type usage');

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

  /// Clear warning when usage drops below 70%
  Future<void> _clearWarning(String tenantId, String type) async {
    final warningKey = '${type}_warning_at';
    final existing = await redisService.hget('fh:tenant:$tenantId:quota_warning', warningKey);

    if (existing != null) {
      await redisService.hdel('fh:tenant:$tenantId:quota_warning', warningKey);
      await redisService.hdel('fh:tenant:$tenantId:quota_warning', '${type}_current');
      await redisService.hdel('fh:tenant:$tenantId:quota_warning', '${type}_max');
      print('[AutoUpgradeService] Cleared $type warning for tenant $tenantId');
    }
  }

  /// Update peak RPS metric for UI display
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

  /// Compute monthly bandwidth usage in bytes
  ///
  /// Uses billing cycle baselines to calculate per-month usage from cumulative
  /// counters. Automatically resets baselines at the start of each month.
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
      // Counters were reset, use current values as the month's usage
      return bytesIn + bytesOut;
    }

    return monthlyBytes;
  }

  /// Auto-upgrade tenant to the next quota preset level (1→2→3→4)
  Future<void> _autoUpgradeTenant(String tenantId, String reason) async {
    try {
      // Get current preset level
      final metadata = await redisService.hgetall('fh:tenant:$tenantId:metadata');
      final currentLevel = metadata['quota_preset'] ?? '1';
      final currentLevelInt = int.tryParse(currentLevel) ?? 1;

      // Check if already at max level
      if (currentLevelInt >= 4) {
        print('[AutoUpgradeService] Tenant $tenantId already on highest preset level (4)');
        return;
      }

      final nextLevel = currentLevelInt + 1;
      final nextLevelStr = nextLevel.toString();

      // Get the next preset's quotas
      final presetJson = await redisService.hget('fh:quota:presets', nextLevelStr);
      if (presetJson == null) {
        print('[AutoUpgradeService] Preset level $nextLevelStr not found');
        return;
      }

      final presetData = jsonDecode(presetJson) as Map<String, dynamic>;
      final presetName = presetData['name'] as String? ?? 'Level $nextLevel';

      print('[AutoUpgradeService] Auto-upgrading tenant $tenantId from preset $currentLevel to $nextLevelStr - $reason');

      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;

      // Update preset level in metadata
      await redisService.hset('fh:tenant:$tenantId:metadata', 'quota_preset', nextLevelStr);

      // Update quotas from new preset
      final quotas = {
        'max_domains': presetData['max_domains'],
        'max_rps': presetData['max_rps'],
        'max_bandwidth': presetData['max_bandwidth'],
      };
      await redisService.hmset(
        'fh:tenant:$tenantId:quota',
        quotas.map((k, v) => MapEntry(k, v.toString())),
      );

      // Record quota breach timestamp (blocks downgrade for 30 days)
      await redisService.set(
          'fh:tenant:$tenantId:last_quota_breach', now.toString());

      // Audit log
      await _auditLog(tenantId, 'quota_auto_upgrade', {
        'from_level': currentLevel,
        'to_level': nextLevelStr,
        'to_preset_name': presetName,
        'reason': reason,
        'triggered_by': 'system',
      });

      // Create notification for super-admin
      await _createUpgradeNotification(
        tenantId: tenantId,
        oldLevel: currentLevel,
        newLevel: nextLevelStr,
        newPresetName: presetName,
        reason: reason,
      );

      print('[AutoUpgradeService] Successfully upgraded tenant $tenantId to preset level $nextLevelStr ($presetName)');
    } catch (e) {
      print('[AutoUpgradeService] Error auto-upgrading tenant $tenantId: $e');
    }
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

  /// Create a notification for super-admin when a tenant is auto-upgraded
  Future<void> _createUpgradeNotification({
    required String tenantId,
    required String oldLevel,
    required String newLevel,
    required String newPresetName,
    required String reason,
  }) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final notificationId = 'upgrade_${tenantId}_$now';

      // Get tenant name for display
      final metadata = await redisService.hgetall('fh:tenant:$tenantId:metadata');
      final tenantName = metadata['company_name'] ?? tenantId;

      // Create notification
      final notification = {
        'id': notificationId,
        'type': 'quota_auto_upgrade',
        'tenant_id': tenantId,
        'tenant_name': tenantName,
        'old_level': oldLevel,
        'new_level': newLevel,
        'new_preset_name': newPresetName,
        'reason': reason,
        'timestamp': now,
        'read': 'false',
      };

      // Store notification data
      await redisService.hmset('fh:notification:$notificationId',
          notification.map((k, v) => MapEntry(k, v.toString())));

      // Add to pending notifications list (newest first)
      await redisService.lpush('fh:notifications:pending', notificationId);

      // Keep only last 100 notifications
      await redisService.ltrim('fh:notifications:pending', 0, 99);

      // Update unread count
      final unreadKey = 'fh:notifications:unread_count';
      await redisService.incr(unreadKey);

      print('[AutoUpgradeService] Created notification $notificationId for tenant preset upgrade');
    } catch (e) {
      print('[AutoUpgradeService] Error creating upgrade notification: $e');
      // Don't fail the upgrade if notification creation fails
    }
  }
}
