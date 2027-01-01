/// Operation mode for AI assistant
enum AiAssistantMode {
  plan, // Analyze and suggest changes, but don't apply
  ask, // Propose each change and wait for confirmation
  auto, // Analyze and apply changes automatically
}

/// A pending action proposed by the AI
class PendingAction {
  final String id;
  final String tool;
  final Map<String, dynamic> parameters;
  final String reason;
  final String? impact;

  PendingAction({
    required this.id,
    required this.tool,
    required this.parameters,
    required this.reason,
    this.impact,
  });

  factory PendingAction.fromJson(Map<String, dynamic> json) {
    return PendingAction(
      id: json['id'] as String,
      tool: json['tool'] as String,
      parameters: json['parameters'] as Map<String, dynamic>,
      reason: json['reason'] as String,
      impact: json['impact'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'tool': tool,
        'parameters': parameters,
        'reason': reason,
        if (impact != null) 'impact': impact,
      };
}

/// Result of executing an action
class ActionResult {
  final String actionId;
  final bool success;
  final String? message;
  final String? error;
  final Map<String, dynamic>? undo;

  ActionResult({
    required this.actionId,
    required this.success,
    this.message,
    this.error,
    this.undo,
  });

  factory ActionResult.fromJson(Map<String, dynamic> json) {
    return ActionResult(
      actionId: json['action_id'] as String,
      success: json['success'] as bool,
      message: json['message'] as String?,
      error: json['error'] as String?,
      undo: json['undo'] as Map<String, dynamic>?,
    );
  }

  Map<String, dynamic> toJson() => {
        'action_id': actionId,
        'success': success,
        if (message != null) 'message': message,
        if (error != null) 'error': error,
        if (undo != null) 'undo': undo,
      };
}

/// A message in the conversation
class ChatMessage {
  final String role; // 'user', 'assistant', 'system'
  final String content;
  final DateTime timestamp;
  final List<PendingAction>? actions;

  ChatMessage({
    required this.role,
    required this.content,
    required this.timestamp,
    this.actions,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    return ChatMessage(
      role: json['role'] as String,
      content: json['content'] as String,
      timestamp: json['timestamp'] != null
          ? DateTime.fromMillisecondsSinceEpoch(json['timestamp'] as int)
          : DateTime.now(),
      actions: json['actions'] != null
          ? (json['actions'] as List)
              .map((a) => PendingAction.fromJson(a as Map<String, dynamic>))
              .toList()
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'role': role,
        'content': content,
        'timestamp': timestamp.millisecondsSinceEpoch,
        if (actions != null) 'actions': actions!.map((a) => a.toJson()).toList(),
      };
}

/// Analysis result from AI
class AiAnalysis {
  final int? healthScore;
  final String? falsePositiveEstimate;
  final String? detectedApplication;
  final List<String>? topIssues;

  AiAnalysis({
    this.healthScore,
    this.falsePositiveEstimate,
    this.detectedApplication,
    this.topIssues,
  });

  factory AiAnalysis.fromJson(Map<String, dynamic> json) {
    return AiAnalysis(
      healthScore: json['health_score'] as int?,
      falsePositiveEstimate: json['false_positive_estimate'] as String?,
      detectedApplication: json['detected_application'] as String?,
      topIssues: json['top_issues'] != null
          ? (json['top_issues'] as List).cast<String>()
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
        if (healthScore != null) 'health_score': healthScore,
        if (falsePositiveEstimate != null)
          'false_positive_estimate': falsePositiveEstimate,
        if (detectedApplication != null)
          'detected_application': detectedApplication,
        if (topIssues != null) 'top_issues': topIssues,
      };
}

/// Request to analyze WAF configuration
class AnalyzeRequest {
  final String message;
  final AiAssistantMode mode;
  final String? sessionId;
  final List<ChatMessage>? history;
  final String? model;
  final Map<String, dynamic>? screenContext;

  AnalyzeRequest({
    required this.message,
    required this.mode,
    this.sessionId,
    this.history,
    this.model,
    this.screenContext,
  });

  factory AnalyzeRequest.fromJson(Map<String, dynamic> json) {
    final modeStr = json['mode'] as String? ?? 'plan';
    return AnalyzeRequest(
      message: json['message'] as String,
      mode: AiAssistantMode.values.firstWhere(
        (m) => m.name == modeStr,
        orElse: () => AiAssistantMode.plan,
      ),
      sessionId: json['session_id'] as String?,
      history: json['history'] != null
          ? (json['history'] as List)
              .map((m) => ChatMessage.fromJson(m as Map<String, dynamic>))
              .toList()
          : null,
      model: json['model'] as String?,
      screenContext: json['screen_context'] as Map<String, dynamic>?,
    );
  }
}

/// Response from AI analysis
class AnalyzeResponse {
  final String sessionId;
  final String message;
  final List<PendingAction> pendingActions;
  final List<ActionResult> appliedActions;
  final AiAnalysis? analysis;

  AnalyzeResponse({
    required this.sessionId,
    required this.message,
    required this.pendingActions,
    required this.appliedActions,
    this.analysis,
  });

  Map<String, dynamic> toJson() => {
        'session_id': sessionId,
        'message': message,
        'pending_actions': pendingActions.map((a) => a.toJson()).toList(),
        'applied_actions': appliedActions.map((a) => a.toJson()).toList(),
        if (analysis != null) 'analysis': analysis!.toJson(),
      };
}

/// Request to apply specific actions
class ApplyRequest {
  final String? sessionId;
  final List<String> actionIds;

  ApplyRequest({
    this.sessionId,
    required this.actionIds,
  });

  factory ApplyRequest.fromJson(Map<String, dynamic> json) {
    return ApplyRequest(
      sessionId: json['session_id'] as String?,
      actionIds: (json['action_ids'] as List).cast<String>(),
    );
  }
}

/// Response from applying actions
class ApplyResponse {
  final List<ActionResult> results;

  ApplyResponse({required this.results});

  Map<String, dynamic> toJson() => {
        'results': results.map((r) => r.toJson()).toList(),
      };
}

/// Claude API tool call
class ToolCall {
  final String id;
  final String name;
  final Map<String, dynamic> input;

  ToolCall({
    required this.id,
    required this.name,
    required this.input,
  });

  factory ToolCall.fromJson(Map<String, dynamic> json) {
    return ToolCall(
      id: json['id'] as String,
      name: json['name'] as String,
      input: json['input'] as Map<String, dynamic>,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'input': input,
      };
}

/// Session state stored in Redis
class AiSession {
  final String id;
  final List<ChatMessage> messages;
  final List<PendingAction> pendingActions;
  final List<ActionResult>? appliedResults;
  final DateTime startedAt;
  final DateTime lastActivity;

  AiSession({
    required this.id,
    required this.messages,
    required this.pendingActions,
    this.appliedResults,
    required this.startedAt,
    required this.lastActivity,
  });

  factory AiSession.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now();
    return AiSession(
      id: json['id'] as String,
      messages: (json['messages'] as List)
          .map((m) => ChatMessage.fromJson(m as Map<String, dynamic>))
          .toList(),
      pendingActions: (json['pending_actions'] as List)
          .map((a) => PendingAction.fromJson(a as Map<String, dynamic>))
          .toList(),
      appliedResults: json['applied_results'] != null
          ? (json['applied_results'] as List)
              .map((a) => ActionResult.fromJson(a as Map<String, dynamic>))
              .toList()
          : null,
      startedAt: json['started_at'] != null
          ? DateTime.fromMillisecondsSinceEpoch(json['started_at'] as int)
          : now,
      lastActivity: json['last_activity'] != null
          ? DateTime.fromMillisecondsSinceEpoch(json['last_activity'] as int)
          : now,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'messages': messages.map((m) => m.toJson()).toList(),
        'pending_actions': pendingActions.map((a) => a.toJson()).toList(),
        if (appliedResults != null)
          'applied_results': appliedResults!.map((a) => a.toJson()).toList(),
        'started_at': startedAt.millisecondsSinceEpoch,
        'last_activity': lastActivity.millisecondsSinceEpoch,
      };
}

/// AI assistant settings
class AiAssistantSettings {
  final bool enabled;
  final AiAssistantMode mode;

  AiAssistantSettings({
    required this.enabled,
    required this.mode,
  });

  factory AiAssistantSettings.fromJson(Map<String, dynamic> json) {
    final modeStr = json['mode'] as String? ?? 'plan';
    return AiAssistantSettings(
      enabled: json['enabled'] as bool? ?? true,
      mode: AiAssistantMode.values.firstWhere(
        (m) => m.name == modeStr,
        orElse: () => AiAssistantMode.plan,
      ),
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'mode': mode.name,
      };
}

/// Proactive analysis result
class ProactiveAnalysisResult {
  final int healthScore;
  final List<ProactiveIssue> issues;
  final ProactiveMetricsSummary metricsSummary;

  ProactiveAnalysisResult({
    required this.healthScore,
    required this.issues,
    required this.metricsSummary,
  });

  factory ProactiveAnalysisResult.fromJson(Map<String, dynamic> json) {
    return ProactiveAnalysisResult(
      healthScore: json['health_score'] as int,
      issues: (json['issues'] as List)
          .map((i) => ProactiveIssue.fromJson(i as Map<String, dynamic>))
          .toList(),
      metricsSummary: ProactiveMetricsSummary.fromJson(
          json['metrics_summary'] as Map<String, dynamic>),
    );
  }

  Map<String, dynamic> toJson() => {
        'health_score': healthScore,
        'issues': issues.map((i) => i.toJson()).toList(),
        'metrics_summary': metricsSummary.toJson(),
      };
}

/// Issue identified during proactive analysis
class ProactiveIssue {
  final String severity; // critical, warning, info
  final String category; // false_positive, attack, config, trust
  final String summary;
  final String details;
  final String? suggestedAction;

  ProactiveIssue({
    required this.severity,
    required this.category,
    required this.summary,
    required this.details,
    this.suggestedAction,
  });

  factory ProactiveIssue.fromJson(Map<String, dynamic> json) {
    return ProactiveIssue(
      severity: json['severity'] as String,
      category: json['category'] as String,
      summary: json['summary'] as String,
      details: json['details'] as String,
      suggestedAction: json['suggested_action'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'severity': severity,
        'category': category,
        'summary': summary,
        'details': details,
        if (suggestedAction != null) 'suggested_action': suggestedAction,
      };
}

/// Metrics summary from proactive analysis
class ProactiveMetricsSummary {
  final int blocks24h;
  final String falsePositiveEstimate;
  final String attackLikelihood;

  ProactiveMetricsSummary({
    required this.blocks24h,
    required this.falsePositiveEstimate,
    required this.attackLikelihood,
  });

  factory ProactiveMetricsSummary.fromJson(Map<String, dynamic> json) {
    return ProactiveMetricsSummary(
      blocks24h: json['blocks_24h'] as int,
      falsePositiveEstimate: json['false_positive_estimate'] as String,
      attackLikelihood: json['attack_likelihood'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
        'blocks_24h': blocks24h,
        'false_positive_estimate': falsePositiveEstimate,
        'attack_likelihood': attackLikelihood,
      };
}

/// Proactive monitoring status
class ProactiveStatus {
  final bool enabled;
  final String frequency;
  final DateTime? lastRun;
  final int? lastHealthScore;
  final int pendingIssues;
  final DateTime? nextRun;

  ProactiveStatus({
    required this.enabled,
    required this.frequency,
    this.lastRun,
    this.lastHealthScore,
    required this.pendingIssues,
    this.nextRun,
  });

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'frequency': frequency,
        if (lastRun != null) 'last_run': lastRun!.toIso8601String(),
        if (lastHealthScore != null) 'last_health_score': lastHealthScore,
        'pending_issues': pendingIssues,
        if (nextRun != null) 'next_run': nextRun!.toIso8601String(),
      };
}

// =============================================================================
// PHASE 3 & 4: Usage Analytics, Cost Tracking, Model Routing, Feedback Learning
// =============================================================================

/// Model selection strategy for routing queries
enum AiModelTier {
  /// Fast, cheap model for simple queries (Claude Haiku)
  haiku,

  /// Default model for most queries (Claude Sonnet)
  sonnet,

  /// Most capable model for complex analysis (Claude Opus)
  opus,
}

/// Usage statistics for AI assistant per tenant
class AiUsageStats {
  final int totalRequests;
  final int inputTokens;
  final int outputTokens;
  final int totalCostCents; // Cost in cents
  final Map<String, int> requestsByModel; // model_id -> count
  final Map<String, int> tokensByModel; // model_id -> token count
  final DateTime periodStart;
  final DateTime periodEnd;

  AiUsageStats({
    required this.totalRequests,
    required this.inputTokens,
    required this.outputTokens,
    required this.totalCostCents,
    required this.requestsByModel,
    required this.tokensByModel,
    required this.periodStart,
    required this.periodEnd,
  });

  factory AiUsageStats.empty({DateTime? start, DateTime? end}) {
    final now = DateTime.now();
    return AiUsageStats(
      totalRequests: 0,
      inputTokens: 0,
      outputTokens: 0,
      totalCostCents: 0,
      requestsByModel: {},
      tokensByModel: {},
      periodStart: start ?? DateTime(now.year, now.month, 1),
      periodEnd: end ?? now,
    );
  }

  factory AiUsageStats.fromJson(Map<String, dynamic> json) {
    return AiUsageStats(
      totalRequests: json['total_requests'] as int? ?? 0,
      inputTokens: json['input_tokens'] as int? ?? 0,
      outputTokens: json['output_tokens'] as int? ?? 0,
      totalCostCents: json['total_cost_cents'] as int? ?? 0,
      requestsByModel: (json['requests_by_model'] as Map<String, dynamic>?)
              ?.map((k, v) => MapEntry(k, v as int)) ??
          {},
      tokensByModel: (json['tokens_by_model'] as Map<String, dynamic>?)
              ?.map((k, v) => MapEntry(k, v as int)) ??
          {},
      periodStart: json['period_start'] != null
          ? DateTime.parse(json['period_start'] as String)
          : DateTime.now(),
      periodEnd: json['period_end'] != null
          ? DateTime.parse(json['period_end'] as String)
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
        'total_requests': totalRequests,
        'input_tokens': inputTokens,
        'output_tokens': outputTokens,
        'total_cost_cents': totalCostCents,
        'requests_by_model': requestsByModel,
        'tokens_by_model': tokensByModel,
        'period_start': periodStart.toIso8601String(),
        'period_end': periodEnd.toIso8601String(),
      };

  /// Get cost formatted as dollars
  String get formattedCost {
    final dollars = totalCostCents / 100;
    return '\$${dollars.toStringAsFixed(2)}';
  }

  /// Get average tokens per request
  double get avgTokensPerRequest {
    if (totalRequests == 0) return 0;
    return (inputTokens + outputTokens) / totalRequests;
  }
}

/// Single usage event for tracking
class AiUsageEvent {
  final String tenantId;
  final String model;
  final int inputTokens;
  final int outputTokens;
  final int costCents;
  final String requestType; // 'analyze', 'apply', 'proactive'
  final DateTime timestamp;

  AiUsageEvent({
    required this.tenantId,
    required this.model,
    required this.inputTokens,
    required this.outputTokens,
    required this.costCents,
    required this.requestType,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() => {
        'tenant_id': tenantId,
        'model': model,
        'input_tokens': inputTokens,
        'output_tokens': outputTokens,
        'cost_cents': costCents,
        'request_type': requestType,
        'timestamp': timestamp.millisecondsSinceEpoch,
      };
}

/// Cost configuration for different models
class AiCostConfig {
  /// Cost per 1M input tokens in cents
  final Map<String, int> inputCostPerMillion;

  /// Cost per 1M output tokens in cents
  final Map<String, int> outputCostPerMillion;

  AiCostConfig({
    required this.inputCostPerMillion,
    required this.outputCostPerMillion,
  });

  /// Default pricing based on Anthropic's published rates (as of Jan 2027)
  factory AiCostConfig.defaultPricing() {
    return AiCostConfig(
      inputCostPerMillion: {
        ModelRoutingConfig.defaultModel: 200, // $2.00 per 1M input tokens
        ModelRoutingConfig.defaultComplexModel: 400, // $4.00 per 1M input tokens
      },
      outputCostPerMillion: {
        ModelRoutingConfig.defaultModel: 1000, // $10.00 per 1M output tokens
        ModelRoutingConfig.defaultComplexModel: 2000, // $20.00 per 1M output tokens
      },
    );
  }

  /// Calculate cost for a request in cents
  int calculateCost(String model, int inputTokens, int outputTokens) {
    final inputRate = inputCostPerMillion[model] ?? 200; // Default to Sonnet
    final outputRate = outputCostPerMillion[model] ?? 1000;

    // Cost = (tokens / 1M) * rate_per_million
    final inputCost = (inputTokens * inputRate) / 1000000;
    final outputCost = (outputTokens * outputRate) / 1000000;

    return (inputCost + outputCost).ceil();
  }
}

/// Query classification for model routing
enum QueryComplexity {
  /// Simple lookups, explanations, status checks
  simple,

  /// Standard analysis, recommendations
  standard,

  /// Complex multi-step analysis, debugging
  complex,
}

/// Model routing configuration
class ModelRoutingConfig {
  /// Model to use for simple queries
  final String simpleModel;

  /// Model to use for standard queries
  final String standardModel;

  /// Model to use for complex queries
  final String complexModel;

  /// Whether to auto-route based on query analysis
  final bool autoRouteEnabled;

  /// Default model for simple and standard queries, and for the health check
  static const String defaultModel = 'claude-sonnet-5-6';

  /// Default model for complex queries
  static const String defaultComplexModel = 'claude-opus-5-6';

  /// Replace a stored model that the API no longer serves, or soon will not
  static String currentModel(String model) => switch (model) {
        'claude-sonnet-4-20250514' => defaultModel,
        'claude-opus-4-5-20251101' => defaultComplexModel,
        _ => model,
      };

  ModelRoutingConfig({
    this.simpleModel = defaultModel,
    this.standardModel = defaultModel,
    this.complexModel = defaultComplexModel,
    this.autoRouteEnabled = true,
  });

  factory ModelRoutingConfig.fromJson(Map<String, dynamic> json) {
    return ModelRoutingConfig(
      simpleModel: currentModel(json['simple_model'] as String? ?? defaultModel),
      standardModel:
          currentModel(json['standard_model'] as String? ?? defaultModel),
      complexModel:
          currentModel(json['complex_model'] as String? ?? defaultComplexModel),
      autoRouteEnabled: json['auto_route_enabled'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
        'simple_model': simpleModel,
        'standard_model': standardModel,
        'complex_model': complexModel,
        'auto_route_enabled': autoRouteEnabled,
      };

  /// Get model for a given complexity
  String getModelForComplexity(QueryComplexity complexity) {
    switch (complexity) {
      case QueryComplexity.simple:
        return simpleModel;
      case QueryComplexity.standard:
        return standardModel;
      case QueryComplexity.complex:
        return complexModel;
    }
  }
}

/// Feedback on AI suggestions for learning
class AiFeedback {
  final String actionId;
  final String tenantId;
  final String tool;
  final String outcome; // 'accepted', 'rejected', 'modified'
  final String? modificationDetails;
  final DateTime timestamp;

  AiFeedback({
    required this.actionId,
    required this.tenantId,
    required this.tool,
    required this.outcome,
    this.modificationDetails,
    required this.timestamp,
  });

  factory AiFeedback.fromJson(Map<String, dynamic> json) {
    return AiFeedback(
      actionId: json['action_id'] as String,
      tenantId: json['tenant_id'] as String,
      tool: json['tool'] as String,
      outcome: json['outcome'] as String,
      modificationDetails: json['modification_details'] as String?,
      timestamp: DateTime.fromMillisecondsSinceEpoch(json['timestamp'] as int),
    );
  }

  Map<String, dynamic> toJson() => {
        'action_id': actionId,
        'tenant_id': tenantId,
        'tool': tool,
        'outcome': outcome,
        if (modificationDetails != null)
          'modification_details': modificationDetails,
        'timestamp': timestamp.millisecondsSinceEpoch,
      };
}

/// Aggregated feedback statistics
class AiFeedbackStats {
  final int totalSuggestions;
  final int accepted;
  final int rejected;
  final int modified;
  final Map<String, ToolFeedbackStats> byTool;
  final double acceptanceRate;

  AiFeedbackStats({
    required this.totalSuggestions,
    required this.accepted,
    required this.rejected,
    required this.modified,
    required this.byTool,
    required this.acceptanceRate,
  });

  factory AiFeedbackStats.empty() {
    return AiFeedbackStats(
      totalSuggestions: 0,
      accepted: 0,
      rejected: 0,
      modified: 0,
      byTool: {},
      acceptanceRate: 0,
    );
  }

  factory AiFeedbackStats.fromJson(Map<String, dynamic> json) {
    return AiFeedbackStats(
      totalSuggestions: json['total_suggestions'] as int? ?? 0,
      accepted: json['accepted'] as int? ?? 0,
      rejected: json['rejected'] as int? ?? 0,
      modified: json['modified'] as int? ?? 0,
      byTool: (json['by_tool'] as Map<String, dynamic>?)?.map(
            (k, v) =>
                MapEntry(k, ToolFeedbackStats.fromJson(v as Map<String, dynamic>)),
          ) ??
          {},
      acceptanceRate: (json['acceptance_rate'] as num?)?.toDouble() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'total_suggestions': totalSuggestions,
        'accepted': accepted,
        'rejected': rejected,
        'modified': modified,
        'by_tool': byTool.map((k, v) => MapEntry(k, v.toJson())),
        'acceptance_rate': acceptanceRate,
      };
}

/// Per-tool feedback statistics
class ToolFeedbackStats {
  final String tool;
  final int suggested;
  final int accepted;
  final int rejected;

  ToolFeedbackStats({
    required this.tool,
    required this.suggested,
    required this.accepted,
    required this.rejected,
  });

  factory ToolFeedbackStats.fromJson(Map<String, dynamic> json) {
    return ToolFeedbackStats(
      tool: json['tool'] as String,
      suggested: json['suggested'] as int? ?? 0,
      accepted: json['accepted'] as int? ?? 0,
      rejected: json['rejected'] as int? ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'tool': tool,
        'suggested': suggested,
        'accepted': accepted,
        'rejected': rejected,
      };

  double get acceptanceRate {
    if (suggested == 0) return 0;
    return accepted / suggested;
  }
}

// =============================================================================
// PHASE 3: Streaming Response Models (SSE)
// =============================================================================

/// Event types for streaming responses
enum StreamEventType {
  /// Session created with ID
  sessionCreated,

  /// Model selected for query
  modelSelected,

  /// Status update (building context, connecting, etc.)
  status,

  /// Text content delta (streaming text)
  textDelta,

  /// Pending actions ready
  pendingActions,

  /// Action was applied (auto mode)
  actionApplied,

  /// Stream complete with final response
  complete,

  /// Error occurred
  error,
}

/// A streaming event for SSE responses
class StreamEvent {
  final StreamEventType type;
  final Map<String, dynamic> data;
  final DateTime timestamp;

  StreamEvent({
    required this.type,
    required this.data,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  /// Convert to SSE format string
  String toSse() {
    final eventName = type.name;
    final jsonData = _jsonEncode(data);
    return 'event: $eventName\ndata: $jsonData\n\n';
  }

  Map<String, dynamic> toJson() => {
        'type': type.name,
        'data': data,
        'timestamp': timestamp.millisecondsSinceEpoch,
      };

  /// Simple JSON encoder (avoids importing dart:convert in models)
  static String _jsonEncode(Map<String, dynamic> data) {
    final buffer = StringBuffer('{');
    var first = true;
    for (final entry in data.entries) {
      if (!first) buffer.write(',');
      first = false;
      buffer.write('"${entry.key}":${_encodeValue(entry.value)}');
    }
    buffer.write('}');
    return buffer.toString();
  }

  static String _encodeValue(dynamic value) {
    if (value == null) return 'null';
    if (value is bool) return value.toString();
    if (value is num) return value.toString();
    if (value is String) {
      return '"${value.replaceAll('\\', '\\\\').replaceAll('"', '\\"').replaceAll('\n', '\\n').replaceAll('\r', '\\r')}"';
    }
    if (value is List) {
      return '[${value.map(_encodeValue).join(',')}]';
    }
    if (value is Map) {
      final buffer = StringBuffer('{');
      var first = true;
      for (final entry in value.entries) {
        if (!first) buffer.write(',');
        first = false;
        buffer.write('"${entry.key}":${_encodeValue(entry.value)}');
      }
      buffer.write('}');
      return buffer.toString();
    }
    return '"$value"';
  }
}
