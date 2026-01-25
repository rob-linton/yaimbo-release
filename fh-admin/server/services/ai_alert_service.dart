import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../redis_service.dart';

/// Alert severity levels
enum AlertSeverity {
  info,
  warning,
  critical;

  static AlertSeverity fromString(String value) {
    return AlertSeverity.values.firstWhere(
      (e) => e.name == value,
      orElse: () => AlertSeverity.warning,
    );
  }
}

/// Alert types - predefined conditions that can trigger alerts
enum AlertType {
  healthScoreDrop,
  highBlockRate,
  attackDetected,
  upstreamUnhealthy,
  falsePositiveSurge,
  tlsExpiry,
  custom;

  static AlertType fromString(String value) {
    switch (value) {
      case 'health_score_drop':
        return AlertType.healthScoreDrop;
      case 'high_block_rate':
        return AlertType.highBlockRate;
      case 'attack_detected':
        return AlertType.attackDetected;
      case 'upstream_unhealthy':
        return AlertType.upstreamUnhealthy;
      case 'false_positive_surge':
        return AlertType.falsePositiveSurge;
      case 'tls_expiry':
        return AlertType.tlsExpiry;
      default:
        return AlertType.custom;
    }
  }

  String toJsonString() {
    switch (this) {
      case AlertType.healthScoreDrop:
        return 'health_score_drop';
      case AlertType.highBlockRate:
        return 'high_block_rate';
      case AlertType.attackDetected:
        return 'attack_detected';
      case AlertType.upstreamUnhealthy:
        return 'upstream_unhealthy';
      case AlertType.falsePositiveSurge:
        return 'false_positive_surge';
      case AlertType.tlsExpiry:
        return 'tls_expiry';
      case AlertType.custom:
        return 'custom';
    }
  }
}

/// Digest mode for alert delivery
enum DigestMode {
  immediate,
  dailyDigest;

  static DigestMode fromString(String value) {
    switch (value) {
      case 'daily_digest':
        return DigestMode.dailyDigest;
      default:
        return DigestMode.immediate;
    }
  }

  String toJsonString() {
    switch (this) {
      case DigestMode.immediate:
        return 'immediate';
      case DigestMode.dailyDigest:
        return 'daily_digest';
    }
  }
}

/// Alert condition for rule evaluation
class AlertCondition {
  final String metric;
  final String operator;
  final dynamic value;

  AlertCondition({
    required this.metric,
    required this.operator,
    required this.value,
  });

  factory AlertCondition.fromJson(Map<String, dynamic> json) {
    return AlertCondition(
      metric: json['metric'] as String? ?? '',
      operator: json['operator'] as String? ?? 'lt',
      value: json['value'],
    );
  }

  Map<String, dynamic> toJson() => {
        'metric': metric,
        'operator': operator,
        'value': value,
      };

  /// Evaluate the condition against a current value
  bool evaluate(dynamic currentValue) {
    if (currentValue == null || value == null) return false;

    final num current;
    final num threshold;

    try {
      current = currentValue is num ? currentValue : num.parse(currentValue.toString());
      threshold = value is num ? value : num.parse(value.toString());
    } catch (_) {
      return false;
    }

    switch (operator) {
      case 'lt':
        return current < threshold;
      case 'lte':
        return current <= threshold;
      case 'gt':
        return current > threshold;
      case 'gte':
        return current >= threshold;
      case 'eq':
        return current == threshold;
      case 'ne':
        return current != threshold;
      default:
        return false;
    }
  }
}

/// An alert rule definition
class AlertRule {
  final String id;
  final AlertType type;
  final String name;
  final String description;
  final bool enabled;
  final AlertSeverity severity;
  final AlertCondition conditions;
  final int cooldownHours;
  final int createdAt;

  AlertRule({
    required this.id,
    required this.type,
    required this.name,
    required this.description,
    required this.enabled,
    required this.severity,
    required this.conditions,
    this.cooldownHours = 4,
    int? createdAt,
  }) : createdAt = createdAt ?? DateTime.now().millisecondsSinceEpoch;

  factory AlertRule.fromJson(Map<String, dynamic> json) {
    return AlertRule(
      id: json['id'] as String? ?? '',
      type: AlertType.fromString(json['type'] as String? ?? 'custom'),
      name: json['name'] as String? ?? '',
      description: json['description'] as String? ?? '',
      enabled: json['enabled'] as bool? ?? true,
      severity: AlertSeverity.fromString(json['severity'] as String? ?? 'warning'),
      conditions: AlertCondition.fromJson(
          json['conditions'] as Map<String, dynamic>? ?? {}),
      cooldownHours: json['cooldown_hours'] as int? ?? 4,
      createdAt: json['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.toJsonString(),
        'name': name,
        'description': description,
        'enabled': enabled,
        'severity': severity.name,
        'conditions': conditions.toJson(),
        'cooldown_hours': cooldownHours,
        'created_at': createdAt,
      };

  AlertRule copyWith({
    String? id,
    AlertType? type,
    String? name,
    String? description,
    bool? enabled,
    AlertSeverity? severity,
    AlertCondition? conditions,
    int? cooldownHours,
    int? createdAt,
  }) {
    return AlertRule(
      id: id ?? this.id,
      type: type ?? this.type,
      name: name ?? this.name,
      description: description ?? this.description,
      enabled: enabled ?? this.enabled,
      severity: severity ?? this.severity,
      conditions: conditions ?? this.conditions,
      cooldownHours: cooldownHours ?? this.cooldownHours,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

/// Alert configuration for a tenant
class AlertConfig {
  final bool enabled;
  final bool includeSuperAdmin;
  final AlertSeverity minSeverity;
  final int cooldownHours;
  final DigestMode digestMode;

  AlertConfig({
    this.enabled = false,
    this.includeSuperAdmin = true,
    this.minSeverity = AlertSeverity.warning,
    this.cooldownHours = 4,
    this.digestMode = DigestMode.immediate,
  });

  factory AlertConfig.fromHash(Map<String, String> hash) {
    return AlertConfig(
      enabled: hash['enabled'] == 'true',
      includeSuperAdmin: hash['include_super_admin'] != 'false',
      minSeverity: AlertSeverity.fromString(hash['min_severity'] ?? 'warning'),
      cooldownHours: int.tryParse(hash['cooldown_hours'] ?? '4') ?? 4,
      digestMode: DigestMode.fromString(hash['digest_mode'] ?? 'immediate'),
    );
  }

  Map<String, String> toHash() => {
        'enabled': enabled.toString(),
        'include_super_admin': includeSuperAdmin.toString(),
        'min_severity': minSeverity.name,
        'cooldown_hours': cooldownHours.toString(),
        'digest_mode': digestMode.toJsonString(),
      };

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'include_super_admin': includeSuperAdmin,
        'min_severity': minSeverity.name,
        'cooldown_hours': cooldownHours,
        'digest_mode': digestMode.toJsonString(),
      };
}

/// A sent alert record for history
class AlertHistoryEntry {
  final String id;
  final String ruleId;
  final String ruleName;
  final AlertSeverity severity;
  final String message;
  final List<String> recipients;
  final int sentAt;
  final Map<String, dynamic>? triggerData;

  AlertHistoryEntry({
    required this.id,
    required this.ruleId,
    required this.ruleName,
    required this.severity,
    required this.message,
    required this.recipients,
    required this.sentAt,
    this.triggerData,
  });

  factory AlertHistoryEntry.fromJson(Map<String, dynamic> json) {
    return AlertHistoryEntry(
      id: json['id'] as String? ?? '',
      ruleId: json['rule_id'] as String? ?? '',
      ruleName: json['rule_name'] as String? ?? '',
      severity: AlertSeverity.fromString(json['severity'] as String? ?? 'warning'),
      message: json['message'] as String? ?? '',
      recipients: (json['recipients'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
      sentAt: json['sent_at'] as int? ?? 0,
      triggerData: json['trigger_data'] as Map<String, dynamic>?,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'rule_id': ruleId,
        'rule_name': ruleName,
        'severity': severity.name,
        'message': message,
        'recipients': recipients,
        'sent_at': sentAt,
        'trigger_data': triggerData,
      };
}

/// Service for managing AI Assistant alert configuration and rules.
///
/// Manages:
/// - Alert configuration (enabled, recipients, severity filters)
/// - Alert rules (predefined and custom)
/// - Alert history
/// - Cooldown/deduplication logic
class AiAlertService {
  final RedisService redis;
  final _uuid = const Uuid();

  AiAlertService({required this.redis});

  // ============================================
  // Key Helpers
  // ============================================

  String _configKey(String tenantId) =>
      'fh:tenant:$tenantId:ai_assistant:alerts:config';
  String _recipientsKey(String tenantId) =>
      'fh:tenant:$tenantId:ai_assistant:alerts:recipients';
  String _rulesKey(String tenantId) =>
      'fh:tenant:$tenantId:ai_assistant:alerts:rules';
  String _historyKey(String tenantId) =>
      'fh:tenant:$tenantId:ai_assistant:alerts:history';
  String _sentKey(String tenantId, String ruleId) =>
      'fh:tenant:$tenantId:ai_assistant:alerts:sent:$ruleId';
  String _pendingActionsCountKey(String tenantId) =>
      'fh:tenant:$tenantId:ai_assistant:pending_actions_count';

  // ============================================
  // Alert Configuration
  // ============================================

  /// Get alert configuration for a tenant
  Future<AlertConfig> getConfig(String tenantId) async {
    final hash = await redis.hgetall(_configKey(tenantId));
    return AlertConfig.fromHash(hash);
  }

  /// Update alert configuration
  Future<void> updateConfig(String tenantId, AlertConfig config) async {
    await redis.hmset(_configKey(tenantId), config.toHash());
  }

  /// Check if alerts are enabled for a tenant
  Future<bool> isEnabled(String tenantId) async {
    final enabled = await redis.hget(_configKey(tenantId), 'enabled');
    return enabled == 'true';
  }

  /// Enable or disable alerts
  Future<void> setEnabled(String tenantId, bool enabled) async {
    await redis.hset(_configKey(tenantId), 'enabled', enabled.toString());
  }

  // ============================================
  // Recipients Management
  // ============================================

  /// Get all alert recipients for a tenant
  Future<List<String>> getRecipients(String tenantId) async {
    final set = await redis.smembers(_recipientsKey(tenantId));
    return set.toList();
  }

  /// Add a recipient
  Future<void> addRecipient(String tenantId, String email) async {
    await redis.sadd(_recipientsKey(tenantId), email);
  }

  /// Remove a recipient
  Future<void> removeRecipient(String tenantId, String email) async {
    await redis.srem(_recipientsKey(tenantId), email);
  }

  /// Set all recipients (replaces existing)
  Future<void> setRecipients(String tenantId, List<String> emails) async {
    // Clear existing
    final existing = await getRecipients(tenantId);
    for (final email in existing) {
      await redis.srem(_recipientsKey(tenantId), email);
    }
    // Add new
    for (final email in emails) {
      await redis.sadd(_recipientsKey(tenantId), email);
    }
  }

  // ============================================
  // Alert Rules CRUD
  // ============================================

  /// Get all alert rules for a tenant
  Future<List<AlertRule>> getRules(String tenantId) async {
    final rulesHash = await redis.hgetall(_rulesKey(tenantId));
    final rules = <AlertRule>[];

    for (final jsonStr in rulesHash.values) {
      try {
        final json = jsonDecode(jsonStr) as Map<String, dynamic>;
        rules.add(AlertRule.fromJson(json));
      } catch (_) {
        // Skip invalid entries
      }
    }

    // Sort by created_at descending
    rules.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return rules;
  }

  /// Get a specific rule by ID
  Future<AlertRule?> getRule(String tenantId, String ruleId) async {
    final jsonStr = await redis.hget(_rulesKey(tenantId), ruleId);
    if (jsonStr == null) return null;

    try {
      final json = jsonDecode(jsonStr) as Map<String, dynamic>;
      return AlertRule.fromJson(json);
    } catch (_) {
      return null;
    }
  }

  /// Create a new alert rule
  Future<AlertRule> createRule(String tenantId, AlertRule rule) async {
    final ruleWithId = rule.copyWith(
      id: rule.id.isEmpty ? _uuid.v4() : rule.id,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );

    await redis.hset(
      _rulesKey(tenantId),
      ruleWithId.id,
      jsonEncode(ruleWithId.toJson()),
    );

    return ruleWithId;
  }

  /// Update an existing rule
  Future<AlertRule?> updateRule(
      String tenantId, String ruleId, AlertRule rule) async {
    // Check rule exists
    final existing = await getRule(tenantId, ruleId);
    if (existing == null) return null;

    // Preserve original ID and created_at
    final updated = rule.copyWith(
      id: ruleId,
      createdAt: existing.createdAt,
    );

    await redis.hset(
      _rulesKey(tenantId),
      ruleId,
      jsonEncode(updated.toJson()),
    );

    return updated;
  }

  /// Delete a rule
  Future<bool> deleteRule(String tenantId, String ruleId) async {
    // Check if rule exists first
    final exists = await redis.hexists(_rulesKey(tenantId), ruleId);
    if (!exists) return false;

    await redis.hdel(_rulesKey(tenantId), ruleId);
    // Also clear any cooldown for this rule
    await redis.del(_sentKey(tenantId, ruleId));
    return true;
  }

  /// Toggle rule enabled state
  Future<AlertRule?> toggleRule(String tenantId, String ruleId) async {
    final rule = await getRule(tenantId, ruleId);
    if (rule == null) return null;

    final updated = rule.copyWith(enabled: !rule.enabled);
    await redis.hset(
      _rulesKey(tenantId),
      ruleId,
      jsonEncode(updated.toJson()),
    );

    return updated;
  }

  // ============================================
  // Alert History
  // ============================================

  /// Get alert history for a tenant
  Future<List<AlertHistoryEntry>> getHistory(
    String tenantId, {
    int limit = 100,
    int offset = 0,
  }) async {
    final entries = await redis.lrange(_historyKey(tenantId), offset, offset + limit - 1);
    final history = <AlertHistoryEntry>[];

    for (final jsonStr in entries) {
      try {
        final json = jsonDecode(jsonStr) as Map<String, dynamic>;
        history.add(AlertHistoryEntry.fromJson(json));
      } catch (_) {
        // Skip invalid entries
      }
    }

    return history;
  }

  /// Add an entry to alert history
  Future<void> addToHistory(String tenantId, AlertHistoryEntry entry) async {
    await redis.lpush(_historyKey(tenantId), jsonEncode(entry.toJson()));
    // Trim to last 100 entries
    await redis.ltrim(_historyKey(tenantId), 0, 99);
  }

  // ============================================
  // Cooldown / Deduplication
  // ============================================

  /// Check if a rule is in cooldown (recently triggered)
  Future<bool> isInCooldown(String tenantId, String ruleId) async {
    final sent = await redis.get(_sentKey(tenantId, ruleId));
    return sent != null;
  }

  /// Record that an alert was sent (starts cooldown)
  Future<void> recordAlertSent(
    String tenantId,
    String ruleId, {
    int? cooldownHours,
  }) async {
    final ttlSeconds = (cooldownHours ?? 4) * 3600;
    final now = DateTime.now().millisecondsSinceEpoch.toString();
    await redis.set(_sentKey(tenantId, ruleId), now, expireSeconds: ttlSeconds);
  }

  /// Get last sent timestamp for a rule
  Future<int?> getLastSentTime(String tenantId, String ruleId) async {
    final sent = await redis.get(_sentKey(tenantId, ruleId));
    if (sent == null) return null;
    return int.tryParse(sent);
  }

  /// Clear cooldown for a rule (for testing)
  Future<void> clearCooldown(String tenantId, String ruleId) async {
    await redis.del(_sentKey(tenantId, ruleId));
  }

  // ============================================
  // Pending Actions Badge (for sidebar indicator)
  // ============================================

  /// Get the count of pending actions from automated alerts
  Future<int> getPendingActionsCount(String tenantId) async {
    final count = await redis.get(_pendingActionsCountKey(tenantId));
    return int.tryParse(count ?? '0') ?? 0;
  }

  /// Increment pending actions count
  Future<int> incrementPendingActions(String tenantId, [int amount = 1]) async {
    return await redis.incrby(_pendingActionsCountKey(tenantId), amount);
  }

  /// Decrement pending actions count
  Future<int> decrementPendingActions(String tenantId, [int amount = 1]) async {
    // Use incrby with negative value to decrement
    final result = await redis.incrby(_pendingActionsCountKey(tenantId), -amount);
    // Don't go negative
    if (result < 0) {
      await redis.set(_pendingActionsCountKey(tenantId), '0');
      return 0;
    }
    return result;
  }

  /// Reset pending actions count to zero
  Future<void> clearPendingActions(String tenantId) async {
    await redis.set(_pendingActionsCountKey(tenantId), '0');
  }

  // ============================================
  // Full Alert State for API Response
  // ============================================

  /// Get complete alert state for a tenant (config + recipients + rules + history count)
  Future<Map<String, dynamic>> getFullAlertState(String tenantId) async {
    final config = await getConfig(tenantId);
    final recipients = await getRecipients(tenantId);
    final rules = await getRules(tenantId);
    final history = await getHistory(tenantId, limit: 10);
    final pendingCount = await getPendingActionsCount(tenantId);

    return {
      'enabled': config.enabled,
      'config': config.toJson(),
      'recipients': recipients,
      'rules': rules.map((r) => r.toJson()).toList(),
      'recent_history': history.map((h) => h.toJson()).toList(),
      'pending_actions_count': pendingCount,
    };
  }

  // ============================================
  // Default Rules Seeding
  // ============================================

  /// Seed default alert rules for a tenant if none exist
  Future<void> seedDefaultRules(String tenantId) async {
    final existingRules = await getRules(tenantId);
    if (existingRules.isNotEmpty) return;

    // Default predefined rules
    final defaultRules = [
      AlertRule(
        id: 'health_score_critical',
        type: AlertType.healthScoreDrop,
        name: 'Critical Health Drop',
        description: 'Alert when WAF health score drops below 30',
        enabled: true,
        severity: AlertSeverity.critical,
        conditions: AlertCondition(metric: 'health_score', operator: 'lt', value: 30),
        cooldownHours: 1,
      ),
      AlertRule(
        id: 'health_score_warning',
        type: AlertType.healthScoreDrop,
        name: 'Low Health Score',
        description: 'Alert when WAF health score drops below 60',
        enabled: true,
        severity: AlertSeverity.warning,
        conditions: AlertCondition(metric: 'health_score', operator: 'lt', value: 60),
        cooldownHours: 4,
      ),
      AlertRule(
        id: 'upstream_down',
        type: AlertType.upstreamUnhealthy,
        name: 'Backend Unhealthy',
        description: 'Alert when any upstream backend is marked as dead',
        enabled: true,
        severity: AlertSeverity.critical,
        conditions: AlertCondition(metric: 'upstream_status', operator: 'eq', value: 'dead'),
        cooldownHours: 1,
      ),
      AlertRule(
        id: 'attack_active',
        type: AlertType.attackDetected,
        name: 'Active Attack',
        description: 'Alert when DoS/DDoS attack is detected',
        enabled: true,
        severity: AlertSeverity.critical,
        conditions: AlertCondition(metric: 'attack_active', operator: 'eq', value: true),
        cooldownHours: 1,
      ),
      AlertRule(
        id: 'high_blocks',
        type: AlertType.highBlockRate,
        name: 'High Block Rate',
        description: 'Alert when WAF blocks exceed 1000 per hour',
        enabled: false, // Disabled by default - can be noisy
        severity: AlertSeverity.warning,
        conditions: AlertCondition(metric: 'blocks_per_hour', operator: 'gt', value: 1000),
        cooldownHours: 4,
      ),
      AlertRule(
        id: 'false_positive_high',
        type: AlertType.falsePositiveSurge,
        name: 'High False Positive Rate',
        description: 'Alert when AI estimates false positive rate exceeds 30%',
        enabled: true,
        severity: AlertSeverity.warning,
        conditions: AlertCondition(metric: 'estimated_fp_rate', operator: 'gt', value: 30),
        cooldownHours: 24,
      ),
      AlertRule(
        id: 'tls_expiry_warning',
        type: AlertType.tlsExpiry,
        name: 'TLS Certificate Expiring',
        description: 'Alert when TLS certificate expires in less than 14 days',
        enabled: true,
        severity: AlertSeverity.warning,
        conditions: AlertCondition(metric: 'tls_days_remaining', operator: 'lt', value: 14),
        cooldownHours: 24,
      ),
      AlertRule(
        id: 'tls_expiry_critical',
        type: AlertType.tlsExpiry,
        name: 'TLS Certificate Critical',
        description: 'Alert when TLS certificate expires in less than 3 days',
        enabled: true,
        severity: AlertSeverity.critical,
        conditions: AlertCondition(metric: 'tls_days_remaining', operator: 'lt', value: 3),
        cooldownHours: 12,
      ),
    ];

    for (final rule in defaultRules) {
      await createRule(tenantId, rule);
    }
  }
}
