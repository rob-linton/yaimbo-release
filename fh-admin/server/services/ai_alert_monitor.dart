import 'dart:async';
import 'dart:convert';

import '../redis_service.dart';
import 'ai_alert_service.dart';
import 'yaimbo_email_service.dart';

/// Real-time alert monitoring service for AI-powered alerts.
///
/// This service runs every 5 minutes and performs fast Redis-only checks
/// (no AI/Claude calls) to detect conditions requiring immediate attention.
///
/// Checks performed:
/// - Upstream health failures
/// - Active DoS attacks
/// - High block rate spikes
/// - TLS certificate expiry
/// - Bot attack surges
/// - Trust system anomalies
///
/// When conditions are detected, it:
/// 1. Checks if an enabled alert rule matches
/// 2. Checks cooldown to prevent spam
/// 3. Sends email via YaimboEmailService
/// 4. Records to alert history
class AiAlertMonitor {
  final RedisService redis;
  final AiAlertService alertService;
  final YaimboEmailService? emailService;

  Timer? _monitorTimer;
  bool _isRunning = false;

  // Default check interval: 5 minutes
  static const Duration defaultInterval = Duration(minutes: 5);

  AiAlertMonitor({
    required this.redis,
    required this.alertService,
    this.emailService,
  });

  /// Start the monitoring service
  void start({Duration? interval}) {
    _monitorTimer?.cancel();
    _monitorTimer = Timer.periodic(
      interval ?? defaultInterval,
      (_) => runChecks(),
    );

    // ignore: avoid_print
    print('[AI Alert Monitor] Started with ${(interval ?? defaultInterval).inMinutes}m interval');
  }

  /// Stop the monitoring service
  void stop() {
    _monitorTimer?.cancel();
    _monitorTimer = null;
    // ignore: avoid_print
    print('[AI Alert Monitor] Stopped');
  }

  /// Run all real-time checks for all tenants
  Future<void> runChecks() async {
    if (_isRunning) {
      // ignore: avoid_print
      print('[AI Alert Monitor] Skipping - already running');
      return;
    }

    _isRunning = true;

    try {
      // Check license tier
      final tier = await redis.get('fh:license:tier') ?? 'free';
      if (!['professional', 'business', 'agency'].contains(tier)) {
        return;
      }

      // Get all tenants
      final tenantIds = await redis.smembers('fh:tenants');

      for (final tenantId in tenantIds) {
        // Skip default tenant
        if (tenantId == 'default') continue;

        // Check if alerts are enabled for this tenant
        final enabled = await alertService.isEnabled(tenantId);
        if (!enabled) continue;

        try {
          await _runTenantChecks(tenantId);
        } catch (e) {
          // ignore: avoid_print
          print('[AI Alert Monitor] Error checking tenant $tenantId: $e');
        }
      }
    } finally {
      _isRunning = false;
    }
  }

  /// Run all checks for a specific tenant
  Future<void> _runTenantChecks(String tenantId) async {
    // Get all enabled rules for this tenant
    final rules = await alertService.getRules(tenantId);
    final enabledRules = rules.where((r) => r.enabled).toList();

    if (enabledRules.isEmpty) return;

    // Gather current metric values
    final metrics = await _gatherMetrics(tenantId);

    // Check each rule
    for (final rule in enabledRules) {
      // Check if rule condition is met
      final triggered = _evaluateRule(rule, metrics);
      if (!triggered) continue;

      // Check cooldown
      final inCooldown = await alertService.isInCooldown(tenantId, rule.id);
      if (inCooldown) continue;

      // Rule triggered! Send alert
      await _sendAlert(tenantId, rule, metrics);
    }
  }

  /// Gather all metrics needed for rule evaluation
  Future<Map<String, dynamic>> _gatherMetrics(String tenantId) async {
    final metrics = <String, dynamic>{};

    // 1. Upstream health status
    final routesHash = await redis.hgetall('fh:tenant:$tenantId:routes');
    var hasDeadUpstream = false;
    final deadUpstreams = <String>[];

    for (final routeId in routesHash.keys) {
      final healthJson = await redis.get('fh:tenant:$tenantId:routes:$routeId:health');
      if (healthJson != null) {
        try {
          final health = jsonDecode(healthJson) as Map<String, dynamic>;
          final upstreams = health['upstreams'] as List?;
          if (upstreams != null) {
            for (final upstream in upstreams) {
              if (upstream['status'] == 'dead' ||
                  (upstream['consecutive_failures'] as int? ?? 0) >= 3) {
                hasDeadUpstream = true;
                deadUpstreams.add(upstream['url'] as String? ?? 'unknown');
              }
            }
          }
        } catch (_) {}
      }
    }
    metrics['upstream_status'] = hasDeadUpstream ? 'dead' : 'healthy';
    metrics['dead_upstreams'] = deadUpstreams;

    // 2. Active DoS attacks
    final attackHistory = await redis.lrange(
        'fh:tenant:$tenantId:dos:attacks:history', 0, 4);
    var attackActive = false;
    String? attackType;
    final recentAttacks = <Map<String, dynamic>>[];

    for (final attackJson in attackHistory) {
      try {
        final attack = jsonDecode(attackJson) as Map<String, dynamic>;
        final timestamp = attack['timestamp'] as int?;
        if (timestamp != null) {
          final attackTime = DateTime.fromMillisecondsSinceEpoch(timestamp);
          final age = DateTime.now().difference(attackTime);
          if (age.inMinutes < 10) {
            attackActive = true;
            attackType = attack['type'] as String?;
            recentAttacks.add(attack);
          }
        }
      } catch (_) {}
    }
    metrics['attack_active'] = attackActive;
    metrics['attack_type'] = attackType;
    metrics['recent_attacks'] = recentAttacks;

    // 3. Block rate (CRS blocks in last 5 minutes)
    final currentBlocks = int.tryParse(
        await redis.get('fh:tenant:$tenantId:metrics:crs:total_blocked') ?? '0') ?? 0;
    // Store current value for delta calculation on next run
    final lastBlocksStr = await redis.get('fh:tenant:$tenantId:ai_alerts:last_block_count');
    final lastBlocks = int.tryParse(lastBlocksStr ?? '0') ?? 0;
    final blockDelta = currentBlocks - lastBlocks;
    await redis.set('fh:tenant:$tenantId:ai_alerts:last_block_count', currentBlocks.toString());

    metrics['blocks_per_hour'] = (blockDelta / 5 * 60).round(); // Extrapolate to hourly
    metrics['blocks_5min'] = blockDelta;
    metrics['total_blocks'] = currentBlocks;

    // 4. TLS certificate expiry
    final domains = await redis.smembers('fh:tenant:$tenantId:domains');
    var minDaysRemaining = 999;
    String? expiringDomain;

    for (final domain in domains) {
      final expiresAtStr = await redis.get('fh:domain:$domain:tls:expires_at');
      if (expiresAtStr != null) {
        final expiresAt = int.tryParse(expiresAtStr);
        if (expiresAt != null) {
          final expiryDate = DateTime.fromMillisecondsSinceEpoch(expiresAt * 1000);
          final daysRemaining = expiryDate.difference(DateTime.now()).inDays;
          if (daysRemaining < minDaysRemaining) {
            minDaysRemaining = daysRemaining;
            expiringDomain = domain;
          }
        }
      }
    }
    metrics['tls_days_remaining'] = minDaysRemaining;
    metrics['expiring_domain'] = expiringDomain;

    // 5. Bot block surge
    final currentBotBlocks = int.tryParse(
        await redis.get('fh:tenant:$tenantId:metrics:bot:total_blocked') ?? '0') ?? 0;
    final lastBotBlocksStr = await redis.get('fh:tenant:$tenantId:ai_alerts:last_bot_block_count');
    final lastBotBlocks = int.tryParse(lastBotBlocksStr ?? '0') ?? 0;
    final botBlockDelta = currentBotBlocks - lastBotBlocks;
    await redis.set('fh:tenant:$tenantId:ai_alerts:last_bot_block_count', currentBotBlocks.toString());

    metrics['bot_blocks_5min'] = botBlockDelta;

    // 6. Trust system anomalies (IPs demoted to Suspect/Malicious)
    final trustEvents = await redis.lrange('fh:tenant:$tenantId:trust:events', 0, 49);
    var recentDemotions = 0;
    final fiveMinutesAgo = DateTime.now().subtract(const Duration(minutes: 5));

    for (final eventJson in trustEvents) {
      try {
        final event = jsonDecode(eventJson) as Map<String, dynamic>;
        final timestamp = event['timestamp'] as int?;
        final newLevel = event['new_level'] as int?;
        if (timestamp != null && newLevel != null) {
          final eventTime = DateTime.fromMillisecondsSinceEpoch(timestamp);
          if (eventTime.isAfter(fiveMinutesAgo) && newLevel >= 3) {
            recentDemotions++;
          }
        }
      } catch (_) {}
    }
    metrics['trust_demotions_5min'] = recentDemotions;

    // 7. Health score (from proactive analysis)
    final healthScoreStr = await redis.get(
        'fh:tenant:$tenantId:ai_assistant:proactive:last_health_score');
    metrics['health_score'] = int.tryParse(healthScoreStr ?? '100') ?? 100;

    // 8. Estimated false positive rate (from last proactive analysis)
    final historyList = await redis.lrange(
        'fh:tenant:$tenantId:ai_assistant:proactive:history', 0, 0);
    if (historyList.isNotEmpty) {
      try {
        final history = jsonDecode(historyList.first) as Map<String, dynamic>;
        final metricsSummary = history['metrics_summary'] as Map<String, dynamic>?;
        final fpEstimate = metricsSummary?['false_positive_estimate'] as String?;
        // Convert textual estimate to percentage
        switch (fpEstimate) {
          case 'high':
            metrics['estimated_fp_rate'] = 50;
            break;
          case 'medium':
            metrics['estimated_fp_rate'] = 25;
            break;
          default:
            metrics['estimated_fp_rate'] = 5;
        }
      } catch (_) {
        metrics['estimated_fp_rate'] = 0;
      }
    } else {
      metrics['estimated_fp_rate'] = 0;
    }

    return metrics;
  }

  /// Evaluate if a rule's condition is met
  bool _evaluateRule(AlertRule rule, Map<String, dynamic> metrics) {
    final metric = rule.conditions.metric;
    final currentValue = metrics[metric];

    if (currentValue == null) return false;

    return rule.conditions.evaluate(currentValue);
  }

  /// Send an alert for a triggered rule
  Future<void> _sendAlert(
    String tenantId,
    AlertRule rule,
    Map<String, dynamic> metrics,
  ) async {
    // Get config and recipients
    final config = await alertService.getConfig(tenantId);
    final recipients = await alertService.getRecipients(tenantId);

    // Check severity meets minimum threshold
    if (rule.severity.index < config.minSeverity.index) {
      return; // Severity too low
    }

    // Get tenant info
    final tenantMeta = await redis.hgetall('fh:tenant:$tenantId:metadata');
    final tenantName = tenantMeta['company_name'] ?? tenantId;

    // Build alert message
    final message = _buildAlertMessage(rule, metrics);
    final triggerData = _buildTriggerData(rule, metrics);

    // Record alert sent (start cooldown)
    await alertService.recordAlertSent(
      tenantId,
      rule.id,
      cooldownHours: rule.cooldownHours,
    );

    // Add to history
    final historyEntry = AlertHistoryEntry(
      id: '${DateTime.now().millisecondsSinceEpoch}_${rule.id}',
      ruleId: rule.id,
      ruleName: rule.name,
      severity: rule.severity,
      message: message,
      recipients: recipients,
      sentAt: DateTime.now().millisecondsSinceEpoch,
      triggerData: triggerData,
    );
    await alertService.addToHistory(tenantId, historyEntry);

    // Send emails
    if (emailService != null && recipients.isNotEmpty) {
      for (final email in recipients) {
        try {
          await emailService!.sendAiAlert(
            toEmail: email,
            tenantId: tenantId,
            tenantName: tenantName,
            severity: rule.severity.name,
            alertType: rule.type.toJsonString(),
            title: rule.name,
            message: message,
            triggerData: triggerData,
            recommendedActions: _getRecommendedActions(rule, metrics),
          );
        } catch (e) {
          // ignore: avoid_print
          print('[AI Alert Monitor] Failed to send email to $email: $e');
        }
      }

      // Also send to super-admin if configured
      if (config.includeSuperAdmin) {
        final adminEmail = await redis.get('fh:account:email');
        if (adminEmail != null && !recipients.contains(adminEmail)) {
          try {
            await emailService!.sendAiAlert(
              toEmail: adminEmail,
              tenantId: tenantId,
              tenantName: tenantName,
              severity: rule.severity.name,
              alertType: rule.type.toJsonString(),
              title: rule.name,
              message: message,
              triggerData: triggerData,
              recommendedActions: _getRecommendedActions(rule, metrics),
            );
          } catch (e) {
            // ignore: avoid_print
            print('[AI Alert Monitor] Failed to send email to super-admin: $e');
          }
        }
      }
    }

    // Create super-admin notification
    await _createNotification(tenantId, tenantName, rule, message);

    // ignore: avoid_print
    print('[AI Alert Monitor] Alert triggered for tenant $tenantId: ${rule.name}');
  }

  /// Build human-readable alert message
  String _buildAlertMessage(AlertRule rule, Map<String, dynamic> metrics) {
    switch (rule.type) {
      case AlertType.upstreamUnhealthy:
        final deadUpstreams = metrics['dead_upstreams'] as List? ?? [];
        if (deadUpstreams.isNotEmpty) {
          return 'Backend server(s) unhealthy: ${deadUpstreams.join(", ")}';
        }
        return 'One or more backend servers are not responding.';

      case AlertType.attackDetected:
        final attackType = metrics['attack_type'] as String? ?? 'unknown';
        return 'Active $attackType attack detected. DoS protection is blocking malicious traffic.';

      case AlertType.highBlockRate:
        final blocksPerHour = metrics['blocks_per_hour'] ?? 0;
        return 'High WAF block rate detected: ~$blocksPerHour blocks/hour. Review for potential false positives.';

      case AlertType.tlsExpiry:
        final days = metrics['tls_days_remaining'] ?? 0;
        final domain = metrics['expiring_domain'] ?? 'unknown';
        return 'TLS certificate for $domain expires in $days days.';

      case AlertType.healthScoreDrop:
        final score = metrics['health_score'] ?? 0;
        return 'WAF health score dropped to $score%. Configuration may need attention.';

      case AlertType.falsePositiveSurge:
        final rate = metrics['estimated_fp_rate'] ?? 0;
        return 'Estimated false positive rate is $rate%. Review recent blocks for legitimate traffic.';

      default:
        return rule.description;
    }
  }

  /// Build trigger data for email template
  Map<String, dynamic> _buildTriggerData(AlertRule rule, Map<String, dynamic> metrics) {
    final data = <String, dynamic>{
      'rule_name': rule.name,
      'rule_type': rule.type.toJsonString(),
      'severity': rule.severity.name,
      'metric': rule.conditions.metric,
      'current_value': metrics[rule.conditions.metric],
      'threshold_operator': rule.conditions.operator,
      'threshold_value': rule.conditions.value,
    };

    // Add type-specific data
    switch (rule.type) {
      case AlertType.upstreamUnhealthy:
        data['dead_upstreams'] = metrics['dead_upstreams'];
        break;
      case AlertType.attackDetected:
        data['attack_type'] = metrics['attack_type'];
        data['recent_attacks'] = metrics['recent_attacks'];
        break;
      case AlertType.tlsExpiry:
        data['expiring_domain'] = metrics['expiring_domain'];
        data['days_remaining'] = metrics['tls_days_remaining'];
        break;
      default:
        break;
    }

    return data;
  }

  /// Get recommended actions based on alert type
  List<Map<String, dynamic>> _getRecommendedActions(
    AlertRule rule,
    Map<String, dynamic> metrics,
  ) {
    switch (rule.type) {
      case AlertType.upstreamUnhealthy:
        return [
          {
            'action': 'Check backend server status',
            'description': 'Verify the backend server is running and accessible',
          },
          {
            'action': 'Review backend logs',
            'description': 'Check for errors or crashes in the backend application',
          },
          {
            'action': 'Verify network connectivity',
            'description': 'Ensure network path between proxy and backend is healthy',
          },
        ];

      case AlertType.attackDetected:
        return [
          {
            'action': 'Monitor attack dashboard',
            'description': 'Watch the DoS protection dashboard for attack patterns',
          },
          {
            'action': 'Review blocked IPs',
            'description': 'Check if legitimate traffic is being blocked',
          },
          {
            'action': 'Consider rate limit adjustments',
            'description': 'If attack persists, consider tightening rate limits',
          },
        ];

      case AlertType.highBlockRate:
        return [
          {
            'action': 'Review recent blocks',
            'description': 'Check if blocks are legitimate attacks or false positives',
          },
          {
            'action': 'Adjust WAF rules',
            'description': 'Consider disabling overly aggressive rules',
          },
        ];

      case AlertType.tlsExpiry:
        return [
          {
            'action': 'Renew certificate',
            'description': 'Trigger ACME renewal or upload a new certificate',
          },
        ];

      case AlertType.healthScoreDrop:
        return [
          {
            'action': 'Run AI analysis',
            'description': 'Use the AI Assistant to diagnose configuration issues',
          },
        ];

      case AlertType.falsePositiveSurge:
        return [
          {
            'action': 'Review blocked requests',
            'description': 'Check recent WAF blocks for patterns',
          },
          {
            'action': 'Apply preset',
            'description': 'Consider applying an application preset (WordPress, Node.js, etc.)',
          },
        ];

      default:
        return [];
    }
  }

  /// Create a super-admin notification
  Future<void> _createNotification(
    String tenantId,
    String tenantName,
    AlertRule rule,
    String message,
  ) async {
    final id = rule.id;
    final notificationId = 'ai_alert_${DateTime.now().millisecondsSinceEpoch}_$id';

    await redis.hmset('fh:notification:$notificationId', {
      'id': notificationId,
      'type': 'ai_alert',
      'tenant_id': tenantId,
      'tenant_name': tenantName,
      'severity': rule.severity.name,
      'category': rule.type.toJsonString(),
      'message': '${rule.name}: $message',
      'created_at': DateTime.now().millisecondsSinceEpoch.toString(),
      'read': 'false',
    });

    // Add to pending notifications list
    await redis.lpush('fh:notifications:pending', notificationId);

    // Increment unread count
    await redis.incr('fh:notifications:unread_count');

    // Trim to max 100 notifications
    await redis.ltrim('fh:notifications:pending', 0, 99);
  }
}
