import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth_provider.dart';
import '../services/api_client.dart';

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

  String get displayName {
    switch (this) {
      case AlertSeverity.info:
        return 'Info';
      case AlertSeverity.warning:
        return 'Warning';
      case AlertSeverity.critical:
        return 'Critical';
    }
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

  String get displayName {
    switch (this) {
      case AlertType.healthScoreDrop:
        return 'Health Score Drop';
      case AlertType.highBlockRate:
        return 'High Block Rate';
      case AlertType.attackDetected:
        return 'Attack Detected';
      case AlertType.upstreamUnhealthy:
        return 'Upstream Unhealthy';
      case AlertType.falsePositiveSurge:
        return 'False Positive Surge';
      case AlertType.tlsExpiry:
        return 'TLS Certificate Expiry';
      case AlertType.custom:
        return 'Custom';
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

  String get displayName {
    switch (this) {
      case DigestMode.immediate:
        return 'Immediate';
      case DigestMode.dailyDigest:
        return 'Daily Digest';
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

  String get displayOperator {
    switch (operator) {
      case 'lt':
        return '<';
      case 'lte':
        return '≤';
      case 'gt':
        return '>';
      case 'gte':
        return '≥';
      case 'eq':
        return '=';
      case 'ne':
        return '≠';
      default:
        return operator;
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

  factory AlertConfig.fromJson(Map<String, dynamic> json) {
    return AlertConfig(
      enabled: json['enabled'] as bool? ?? false,
      includeSuperAdmin: json['include_super_admin'] as bool? ?? true,
      minSeverity: AlertSeverity.fromString(json['min_severity'] as String? ?? 'warning'),
      cooldownHours: json['cooldown_hours'] as int? ?? 4,
      digestMode: DigestMode.fromString(json['digest_mode'] as String? ?? 'immediate'),
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'include_super_admin': includeSuperAdmin,
        'min_severity': minSeverity.name,
        'cooldown_hours': cooldownHours,
        'digest_mode': digestMode.toJsonString(),
      };

  AlertConfig copyWith({
    bool? enabled,
    bool? includeSuperAdmin,
    AlertSeverity? minSeverity,
    int? cooldownHours,
    DigestMode? digestMode,
  }) {
    return AlertConfig(
      enabled: enabled ?? this.enabled,
      includeSuperAdmin: includeSuperAdmin ?? this.includeSuperAdmin,
      minSeverity: minSeverity ?? this.minSeverity,
      cooldownHours: cooldownHours ?? this.cooldownHours,
      digestMode: digestMode ?? this.digestMode,
    );
  }
}

/// A sent alert record for history
class AlertHistoryEntry {
  final String id;
  final String ruleId;
  final String ruleName;
  final AlertSeverity severity;
  final String message;
  final List<String> recipients;
  final DateTime sentAt;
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
      sentAt: DateTime.fromMillisecondsSinceEpoch(
          (json['sent_at'] as int? ?? 0)),
      triggerData: json['trigger_data'] as Map<String, dynamic>?,
    );
  }
}

/// Full alert state for a tenant
class AiAlertsState {
  final bool isLoading;
  final String? error;
  final AlertConfig config;
  final List<String> recipients;
  final List<AlertRule> rules;
  final List<AlertHistoryEntry> recentHistory;
  final int pendingActionsCount;
  final bool historyLoaded;

  AiAlertsState({
    this.isLoading = false,
    this.error,
    AlertConfig? config,
    this.recipients = const [],
    this.rules = const [],
    this.recentHistory = const [],
    this.pendingActionsCount = 0,
    this.historyLoaded = false,
  }) : config = config ?? AlertConfig();

  AiAlertsState copyWith({
    bool? isLoading,
    String? error,
    AlertConfig? config,
    List<String>? recipients,
    List<AlertRule>? rules,
    List<AlertHistoryEntry>? recentHistory,
    int? pendingActionsCount,
    bool? historyLoaded,
  }) {
    return AiAlertsState(
      isLoading: isLoading ?? this.isLoading,
      error: error,
      config: config ?? this.config,
      recipients: recipients ?? this.recipients,
      rules: rules ?? this.rules,
      recentHistory: recentHistory ?? this.recentHistory,
      pendingActionsCount: pendingActionsCount ?? this.pendingActionsCount,
      historyLoaded: historyLoaded ?? this.historyLoaded,
    );
  }

  /// Get counts of enabled rules by severity
  int get enabledCriticalCount =>
      rules.where((r) => r.enabled && r.severity == AlertSeverity.critical).length;
  int get enabledWarningCount =>
      rules.where((r) => r.enabled && r.severity == AlertSeverity.warning).length;
  int get enabledInfoCount =>
      rules.where((r) => r.enabled && r.severity == AlertSeverity.info).length;
}

/// AI Alerts provider notifier
class AiAlertsNotifier extends StateNotifier<AiAlertsState> {
  final ApiClient _api;
  final String _tenantId;

  AiAlertsNotifier(this._api, this._tenantId) : super(AiAlertsState());

  /// Load full alert state
  Future<void> load() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final data = await _api.getAiAlerts(_tenantId);

      final configJson = data['config'] as Map<String, dynamic>? ?? {};
      final recipientsList = (data['recipients'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [];
      final rulesList = (data['rules'] as List<dynamic>?)
              ?.map((e) => AlertRule.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [];
      final historyList = (data['recent_history'] as List<dynamic>?)
              ?.map((e) => AlertHistoryEntry.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [];

      state = state.copyWith(
        isLoading: false,
        config: AlertConfig.fromJson(configJson),
        recipients: recipientsList,
        rules: rulesList,
        recentHistory: historyList,
        pendingActionsCount: data['pending_actions_count'] as int? ?? 0,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
    }
  }

  /// Update alert configuration
  Future<void> updateConfig(AlertConfig config) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      await _api.updateAiAlertConfig(
        _tenantId,
        enabled: config.enabled,
        includeSuperAdmin: config.includeSuperAdmin,
        minSeverity: config.minSeverity.name,
        cooldownHours: config.cooldownHours,
        digestMode: config.digestMode.toJsonString(),
      );

      state = state.copyWith(
        isLoading: false,
        config: config,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
    }
  }

  /// Update recipients
  Future<void> updateRecipients(List<String> recipients) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      await _api.updateAiAlertRecipients(_tenantId, recipients);

      state = state.copyWith(
        isLoading: false,
        recipients: recipients,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
    }
  }

  /// Create a new rule
  Future<void> createRule(AlertRule rule) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await _api.createAiAlertRule(_tenantId, rule.toJson());
      final createdRule =
          AlertRule.fromJson(result['rule'] as Map<String, dynamic>);

      state = state.copyWith(
        isLoading: false,
        rules: [createdRule, ...state.rules],
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
    }
  }

  /// Update an existing rule
  Future<void> updateRule(String ruleId, AlertRule rule) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result =
          await _api.updateAiAlertRule(_tenantId, ruleId, rule.toJson());
      final updatedRule =
          AlertRule.fromJson(result['rule'] as Map<String, dynamic>);

      state = state.copyWith(
        isLoading: false,
        rules: state.rules
            .map((r) => r.id == ruleId ? updatedRule : r)
            .toList(),
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
    }
  }

  /// Delete a rule
  Future<void> deleteRule(String ruleId) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      await _api.deleteAiAlertRule(_tenantId, ruleId);

      state = state.copyWith(
        isLoading: false,
        rules: state.rules.where((r) => r.id != ruleId).toList(),
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
    }
  }

  /// Toggle a rule's enabled state
  Future<void> toggleRule(String ruleId) async {
    try {
      final result = await _api.toggleAiAlertRule(_tenantId, ruleId);
      final enabled = result['enabled'] as bool;

      state = state.copyWith(
        rules: state.rules
            .map((r) => r.id == ruleId ? r.copyWith(enabled: enabled) : r)
            .toList(),
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Send a test alert
  Future<Map<String, bool>> sendTestAlert() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await _api.sendTestAiAlert(_tenantId);
      final results =
          (result['results'] as Map<String, dynamic>?)?.cast<String, bool>() ??
              {};

      state = state.copyWith(isLoading: false);

      // Reload to get updated history
      await load();

      return results;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
      rethrow;
    }
  }

  /// Load more history
  Future<void> loadHistory({int limit = 100, int offset = 0}) async {
    // Prevent duplicate loads
    if (state.historyLoaded && offset == 0) return;

    try {
      final result = await _api.getAiAlertHistory(
        _tenantId,
        limit: limit,
        offset: offset,
      );

      final historyList = (result['history'] as List<dynamic>?)
              ?.map((e) => AlertHistoryEntry.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [];

      if (offset == 0) {
        state = state.copyWith(recentHistory: historyList, historyLoaded: true);
      } else {
        state = state.copyWith(
          recentHistory: [...state.recentHistory, ...historyList],
        );
      }
    } catch (e) {
      state = state.copyWith(error: e.toString(), historyLoaded: true);
    }
  }

  /// Force refresh history (resets historyLoaded flag)
  Future<void> refreshHistory() async {
    state = state.copyWith(historyLoaded: false);
    await loadHistory();
  }

  /// Seed default rules (super-admin only)
  Future<void> seedDefaults() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      await _api.seedAiAlertDefaults(_tenantId);
      await load();
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
    }
  }
}

/// AI Alerts provider - per tenant
final aiAlertsProvider =
    StateNotifierProvider.family<AiAlertsNotifier, AiAlertsState, String>(
        (ref, tenantId) {
  final api = ref.watch(apiClientProvider);
  return AiAlertsNotifier(api, tenantId);
});
