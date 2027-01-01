import 'dart:async';
import 'dart:convert';
import 'dart:io' show InternetAddress;

import 'package:http/http.dart' as http;
import 'package:synchronized/synchronized.dart';
import 'package:uuid/uuid.dart';

import '../redis_service.dart';
import '../trust_ip_hash.dart';
import '../models/ai_assistant_models.dart';
import '../handlers/crs_handlers.dart' show applicationPresets;
import 'ai_context_builder.dart';
import 'ai_documentation_loader.dart';
import 'waf_test_service.dart';

/// Request queue to enforce rate limiting and prevent 429 errors from Anthropic API.
/// Uses a singleton pattern with a lock to serialize API requests.
class _RequestQueue {
  static final _instance = _RequestQueue._();
  factory _RequestQueue() => _instance;
  _RequestQueue._();

  DateTime? _lastRequestTime;
  final _lock = Lock();

  // Anthropic rate limits: ~60 requests/minute for most tiers
  // Using 1.1s delay = ~55 req/min to stay safely under limit
  static const minDelayMs = 1100;

  /// Get estimated wait time in milliseconds before next request can proceed.
  /// Returns 0 if no wait is needed.
  int getEstimatedWaitMs() {
    if (_lastRequestTime == null) return 0;
    final elapsed = DateTime.now().difference(_lastRequestTime!).inMilliseconds;
    if (elapsed >= minDelayMs) return 0;
    return minDelayMs - elapsed;
  }

  /// Throttle API requests to prevent rate limiting.
  /// All requests go through this method to ensure minimum delay between calls.
  Future<T> throttle<T>(Future<T> Function() request) async {
    return _lock.synchronized(() async {
      // Enforce minimum delay between requests
      if (_lastRequestTime != null) {
        final elapsed = DateTime.now().difference(_lastRequestTime!).inMilliseconds;
        if (elapsed < minDelayMs) {
          await Future.delayed(Duration(milliseconds: minDelayMs - elapsed));
        }
      }
      _lastRequestTime = DateTime.now();
      return await request();
    });
  }
}

/// Safety limits that cannot be overridden by AI
class AiSafetyLimits {
  /// Minimum paranoia level allowed
  static const int minParanoiaLevel = 1;

  /// Maximum anomaly threshold (above this effectively disables WAF)
  static const int maxThreshold = 50;

  /// Minimum anomaly threshold (below this blocks legitimate traffic)
  static const int minThreshold = 3;

  /// Categories that cannot be fully disabled
  static const criticalCategories = ['sqli', 'rce', 'lfi'];

  /// Maximum actions per session to prevent runaway AI
  static const int maxActionsPerSession = 50;

  /// Maximum rules excluded per single request
  static const int maxRulesExcludedPerRequest = 10;

  /// Maximum conversation history messages to retain (token optimization)
  static const int maxHistoryMessages = 6;

  /// Whether an action waits for a person even in auto mode: it weakens
  /// protection for many requests at once, or changes where traffic goes.
  static bool requiresApproval(PendingAction action) {
    final params = action.parameters;
    switch (action.tool) {
      case 'update_mode':
        return params['mode'] != 'block';
      case 'toggle_category':
        return params['enabled'] != true;
      case 'update_trust_config':
      case 'update_dos_config':
        return params['enabled'] == false || params['mode'] == 'off';
      case 'set_trust_level':
        return params['level'] == 2; // Trusted
      case 'apply_preset':
      case 'update_waf_phases':
      case 'add_path_whitelist':
      case 'add_global_whitelist':
      case 'add_bot_whitelist':
      case 'create_route':
      case 'update_route':
      case 'delete_route':
      case 'toggle_route':
      case 'update_upstream_weights':
      case 'reorder_routes':
      case 'register_domain':
      case 'delete_domain':
      case 'request_tls_certificate':
      case 'update_tls_mode':
        return true;
      default:
        return false;
    }
  }

  /// Limits that hold for every action, whoever approved it.
  /// They live here and not in the prompt so that no input can change them.
  static void validate(PendingAction action) {
    final params = action.parameters;
    switch (action.tool) {
      case 'update_threshold':
        final threshold = params['new_threshold'] as int;
        if (threshold < minThreshold || threshold > maxThreshold) {
          throw Exception(
              'Threshold must be between $minThreshold and $maxThreshold');
        }

      case 'update_paranoia_level':
        final level = params['level'] as int;
        if (level < minParanoiaLevel) {
          throw Exception('Paranoia level cannot be below $minParanoiaLevel');
        }

      case 'toggle_category':
        final category = params['category'] as String;
        if (params['enabled'] != true && criticalCategories.contains(category)) {
          throw Exception('Cannot disable critical security category: $category');
        }

      case 'add_path_whitelist':
        final path = params['path_pattern'] as String;
        if (!RegExp(r'^/[^*]+\*?$').hasMatch(path)) {
          throw Exception('Path must start with / and cannot cover the whole site');
        }

      case 'block_ip':
      case 'block_ip_session':
      case 'set_trust_level':
      case 'reset_trust_profile':
        final ip = params['ip'] as String;
        if (InternetAddress.tryParse(ip) == null) {
          throw Exception('Not an IP address: $ip');
        }

      case 'add_permanent_block':
        final ip = params['ip'] as String;
        if (InternetAddress.tryParse(ip.split('/').first) == null) {
          throw Exception('Not an IP address or CIDR range: $ip');
        }
    }
  }
}

/// Counts actions against the per-session and per-request limits
class _ActionBudget {
  final List<ActionResult> _earlier;
  late int _applied = _earlier.where((r) => r.success).length;
  int _exclusions = 0;

  _ActionBudget(AiSession? session) : _earlier = session?.appliedResults ?? [];

  void spend(PendingAction action) {
    if (_applied >= AiSafetyLimits.maxActionsPerSession) {
      throw Exception(
          'Limit of ${AiSafetyLimits.maxActionsPerSession} actions per session reached');
    }
    if (action.tool == 'exclude_rule' &&
        ++_exclusions > AiSafetyLimits.maxRulesExcludedPerRequest) {
      throw Exception(
          'At most ${AiSafetyLimits.maxRulesExcludedPerRequest} rules can be excluded at once');
    }
    _applied++;
  }

  /// Everything applied in the session, including [results]
  List<ActionResult> record(List<ActionResult> results) =>
      [..._earlier, ...results];
}

/// AI Assistant Service - Orchestrates Claude API calls and action execution.
///
/// This service:
/// 1. Builds context from Redis
/// 2. Calls Claude API with tools
/// 3. Handles mode-based action execution
/// 4. Manages conversation sessions
/// 5. Tracks usage analytics and costs (Phase 3)
/// 6. Routes to appropriate model based on query complexity (Phase 4)
/// 7. Tracks feedback for learning (Phase 4)
class AiAssistantService {
  final RedisService redis;
  String? _claudeApiKey;
  final String claudeApiUrl;
  final String claudeModel = ModelRoutingConfig.defaultModel;

  final AiContextBuilder _contextBuilder;
  final _uuid = const Uuid();

  /// Cost configuration for calculating API costs
  final AiCostConfig _costConfig = AiCostConfig.defaultPricing();

  /// All tool names for feedback tracking
  static const _allToolNames = [
    // WAF/CRS Tools (Original)
    'apply_preset',
    'exclude_rule',
    'include_rule',
    'add_path_whitelist',
    'update_threshold',
    'update_paranoia_level',
    'update_mode',
    'toggle_category',
    'block_ip',
    'update_trust_config',
    // DoS Protection Tools
    'update_dos_config',
    'unblock_dos_ip',
    // Bot Protection Tools
    'toggle_bot_category',
    'add_bot_whitelist',
    'remove_bot_whitelist',
    'update_bot_auto_block',
    // Global Whitelist Tools
    'add_global_whitelist',
    'remove_global_whitelist',
    // Permanent Blocklist Tools
    'add_permanent_block',
    'remove_permanent_block',
    // WAF/CRS Completeness Tools (Batch 1)
    'update_crs_auto_block',
    'reset_crs_block_counts',
    'remove_crs_whitelist',
    'remove_rule_exclusion',
    'remove_rule_inclusion',
    'clear_preset',
    'reset_category',
    // Trust System Tools (Batch 2)
    'set_trust_level',
    'reset_trust_profile',
    // Session Blocking Tools (Batch 3)
    'block_ip_session',
    'unblock_ip_session',
    // Counter Reset Tools (Batch 4)
    'reset_dos_counters',
    'reset_bot_counts',
    // Advanced WAF Tools (Batch 5)
    'update_waf_phases',
    'update_performance_tier',
    'test_waf_rules',
    // Route Management Tools
    'create_route',
    'update_route',
    'delete_route',
    'toggle_route',
    'update_upstream_weights',
    'reorder_routes',
    // Domain Management Tools
    'register_domain',
    'delete_domain',
    'request_tls_certificate',
    'update_tls_mode',
  ];

  AiAssistantService({
    required this.redis,
    String? claudeApiKey,
    this.claudeApiUrl = 'https://api.anthropic.com/v1/messages',
  })  : _claudeApiKey = claudeApiKey,
        _contextBuilder = AiContextBuilder(redis);

  /// Check if AI assistant is available (API key configured)
  bool get isAvailable => _claudeApiKey != null && _claudeApiKey!.isNotEmpty;

  /// Refresh API key from Redis (called after key is updated via UI)
  Future<void> refreshApiKey() async {
    final redisKey = await redis.get('fh:config:ai:api_key');
    if (redisKey != null && redisKey.isNotEmpty) {
      _claudeApiKey = redisKey;
    }
  }

  /// Get masked preview of API key for display (super-admin only)
  String? getApiKeyPreview() {
    if (_claudeApiKey == null || _claudeApiKey!.length < 12) return null;
    return '${_claudeApiKey!.substring(0, 10)}...${_claudeApiKey!.substring(_claudeApiKey!.length - 4)}';
  }

  /// Trim conversation history to reduce token usage.
  /// Keeps the first message (original context) + the most recent messages.
  List<ChatMessage>? _trimHistory(List<ChatMessage>? history) {
    if (history == null || history.length <= AiSafetyLimits.maxHistoryMessages) {
      return history;
    }

    // Keep first message (original context) + last N-1 messages
    return [
      history.first,
      ...history.sublist(history.length - (AiSafetyLimits.maxHistoryMessages - 1)),
    ];
  }

  // ==========================================================================
  // PHASE 4: Model Routing - Choose model based on query complexity
  // ==========================================================================

  /// Get model routing configuration for a tenant
  Future<ModelRoutingConfig> getModelRoutingConfig(String tenantId) async {
    final configJson =
        await redis.get('fh:tenant:$tenantId:ai_assistant:model_routing');
    if (configJson != null) {
      try {
        return ModelRoutingConfig.fromJson(
            jsonDecode(configJson) as Map<String, dynamic>);
      } catch (_) {}
    }
    return ModelRoutingConfig();
  }

  /// Update model routing configuration
  Future<void> updateModelRoutingConfig(
      String tenantId, ModelRoutingConfig config) async {
    await redis.set(
      'fh:tenant:$tenantId:ai_assistant:model_routing',
      jsonEncode(config.toJson()),
    );
  }

  /// Classify query complexity to determine which model to use
  QueryComplexity classifyQueryComplexity(String message) {
    final lowerMessage = message.toLowerCase();

    // Simple queries - lookups, explanations, status
    final simplePatterns = [
      'what is',
      'what does',
      'explain',
      'how does',
      'show me',
      'list',
      'status',
      'current',
      'get ',
    ];

    // Complex queries - debugging, multi-step analysis
    final complexPatterns = [
      'debug',
      'troubleshoot',
      'investigate',
      'why is',
      'root cause',
      'analyze all',
      'comprehensive',
      'complete analysis',
      'deep dive',
      'find the problem',
    ];

    // Check for complex patterns first
    for (final pattern in complexPatterns) {
      if (lowerMessage.contains(pattern)) {
        return QueryComplexity.complex;
      }
    }

    // Check for simple patterns
    for (final pattern in simplePatterns) {
      if (lowerMessage.contains(pattern)) {
        return QueryComplexity.simple;
      }
    }

    // Default to standard
    return QueryComplexity.standard;
  }

  /// Select the appropriate model for a query
  Future<String> selectModelForQuery(
    String tenantId,
    String message, {
    bool forceModel = false,
    String? preferredModel,
  }) async {
    // If a specific model is requested, use it
    if (forceModel && preferredModel != null) {
      return ModelRoutingConfig.currentModel(preferredModel);
    }

    // Get routing config
    final config = await getModelRoutingConfig(tenantId);

    // If auto-routing is disabled, use standard model
    if (!config.autoRouteEnabled) {
      return config.standardModel;
    }

    // Classify and route
    final complexity = classifyQueryComplexity(message);
    return config.getModelForComplexity(complexity);
  }

  /// Analyze tenant WAF and return recommendations
  Future<AnalyzeResponse> analyze({
    required String tenantId,
    required String userMessage,
    required AiAssistantMode mode,
    String? sessionId,
    List<ChatMessage>? conversationHistory,
    String? preferredModel,
    Map<String, dynamic>? screenContext,
  }) async {
    if (!isAvailable) {
      throw Exception('AI Assistant not configured - CLAUDE_API_KEY not set');
    }

    // Generate or use existing session ID
    final sid = sessionId ?? _uuid.v4();

    // Phase 4: Select model based on query complexity
    final selectedModel = await selectModelForQuery(
      tenantId,
      userMessage,
      preferredModel: preferredModel,
      forceModel: preferredModel != null,
    );

    // Build context from Redis - use focused context if screen context provided
    final context = screenContext != null
        ? await _contextBuilder.buildFocused(tenantId, screenContext: screenContext)
        : await _contextBuilder.build(tenantId);

    // Build system prompt with documentation
    final systemPrompt = AiDocumentationLoader.buildSystemPrompt(mode: mode.name);

    // Build messages array
    final messages = <Map<String, dynamic>>[];

    // Add conversation history if provided (trimmed to reduce tokens)
    final trimmedHistory = _trimHistory(conversationHistory);
    if (trimmedHistory != null) {
      for (final msg in trimmedHistory) {
        // A reply that only proposed actions has no text; the API rejects empty content
        if (msg.content.isEmpty) continue;
        messages.add({
          'role': msg.role,
          'content': msg.content,
        });
      }
    }

    // Add context as a system message describing current state
    messages.add({
      'role': 'user',
      'content': '''
Here is the current WAF context for tenant "$tenantId":

<context>
${AiDocumentationLoader.encodeContext(context)}
</context>

User request: $userMessage
''',
    });

    // Call Claude API with selected model
    final response = await _callClaude(
      systemPrompt: systemPrompt,
      messages: messages,
      tools: _getToolDefinitions(),
      model: selectedModel,
    );

    // Phase 3: Track usage and costs
    final usage = response['usage'] as Map<String, dynamic>?;
    if (usage != null) {
      await _trackUsage(
        tenantId: tenantId,
        model: selectedModel,
        inputTokens: usage['input_tokens'] as int? ?? 0,
        outputTokens: usage['output_tokens'] as int? ?? 0,
        requestType: 'analyze',
      );
    }

    // Parse response
    final content = response['content'] as List;
    final textBlocks = content.where((c) => c['type'] == 'text').toList();
    final incomplete = _incompleteReason(response['stop_reason'] as String?);
    final toolUseBlocks = incomplete == null
        ? content.where((c) => c['type'] == 'tool_use').toList()
        : const [];

    // Extract text response (empty string if AI only returned tool calls)
    final responseText = [
      ...textBlocks.map((t) => t['text'] as String),
      if (incomplete != null) incomplete,
    ].join('\n');

    // Parse tool calls into pending actions
    final pendingActions = <PendingAction>[];
    for (final toolUse in toolUseBlocks) {
      final action = PendingAction(
        id: toolUse['id'] as String,
        tool: toolUse['name'] as String,
        parameters: toolUse['input'] as Map<String, dynamic>,
        reason: toolUse['input']['reason'] as String? ?? 'AI recommendation',
      );
      pendingActions.add(action);
    }

    // Handle based on mode
    final appliedActions = <ActionResult>[];
    final budget = _ActionBudget(await _loadSession(tenantId, sid));
    if (mode == AiAssistantMode.auto) {
      for (final action in _takeAutomatic(pendingActions)) {
        appliedActions.add(
            await _executeGuarded(tenantId, action, 'ai_assistant', budget));
      }
    }

    // Build proper chat messages for session storage (not Claude API messages)
    final chatMessages = <Map<String, dynamic>>[];

    // Add previous conversation history
    if (conversationHistory != null) {
      for (final msg in conversationHistory) {
        chatMessages.add(msg.toJson());
      }
    }

    // Add the new user message
    chatMessages.add({
      'role': 'user',
      'content': userMessage,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });

    // Add the AI response
    if (responseText.isNotEmpty || pendingActions.isNotEmpty) {
      chatMessages.add({
        'role': 'assistant',
        'content': responseText,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
        if (pendingActions.isNotEmpty)
          'actions': pendingActions.map((a) => a.toJson()).toList(),
      });
    }

    // Store session state with proper chat messages
    await _saveSession(tenantId, sid, chatMessages, pendingActions,
        appliedResults: budget.record(appliedActions));

    // Extract analysis if available
    AiAnalysis? analysis;
    // Try to parse structured analysis from response
    final analysisMatch = RegExp(r'health[_\s]?score[:\s]+(\d+)', caseSensitive: false)
        .firstMatch(responseText);
    if (analysisMatch != null) {
      analysis = AiAnalysis(
        healthScore: int.tryParse(analysisMatch.group(1) ?? ''),
      );
    }

    return AnalyzeResponse(
      sessionId: sid,
      message: responseText,
      pendingActions: pendingActions,
      appliedActions: appliedActions,
      analysis: analysis,
    );
  }

  // ==========================================================================
  // PHASE 3: Streaming Responses (SSE)
  // ==========================================================================

  /// Analyze with streaming response for SSE
  /// Returns a Stream of SSE events for real-time UI updates
  Stream<StreamEvent> analyzeStreaming({
    required String tenantId,
    required String userMessage,
    required AiAssistantMode mode,
    String? sessionId,
    List<ChatMessage>? conversationHistory,
    String? preferredModel,
  }) async* {
    if (!isAvailable) {
      yield StreamEvent(
        type: StreamEventType.error,
        data: {'error': 'AI Assistant not configured - CLAUDE_API_KEY not set'},
      );
      return;
    }

    // Generate or use existing session ID
    final sid = sessionId ?? _uuid.v4();
    yield StreamEvent(
      type: StreamEventType.sessionCreated,
      data: {'session_id': sid},
    );

    // Phase 4: Select model based on query complexity
    final selectedModel = await selectModelForQuery(
      tenantId,
      userMessage,
      preferredModel: preferredModel,
      forceModel: preferredModel != null,
    );
    yield StreamEvent(
      type: StreamEventType.modelSelected,
      data: {'model': selectedModel},
    );

    // Build context from Redis
    yield StreamEvent(
      type: StreamEventType.status,
      data: {'status': 'Building WAF context...'},
    );
    final context = await _contextBuilder.build(tenantId);

    // Build system prompt with documentation
    final systemPrompt = AiDocumentationLoader.buildSystemPrompt(mode: mode.name);

    // Build messages array
    final messages = <Map<String, dynamic>>[];

    // Add conversation history if provided (trimmed to reduce tokens)
    final trimmedHistory = _trimHistory(conversationHistory);
    if (trimmedHistory != null) {
      for (final msg in trimmedHistory) {
        // A reply that only proposed actions has no text; the API rejects empty content
        if (msg.content.isEmpty) continue;
        messages.add({
          'role': msg.role,
          'content': msg.content,
        });
      }
    }

    // Add context as a system message describing current state
    messages.add({
      'role': 'user',
      'content': '''
Here is the current WAF context for tenant "$tenantId":

<context>
${AiDocumentationLoader.encodeContext(context)}
</context>

User request: $userMessage
''',
    });

    // Check if we need to wait for rate limiting
    final waitMs = _RequestQueue().getEstimatedWaitMs();
    if (waitMs > 0) {
      yield StreamEvent(
        type: StreamEventType.status,
        data: {'status': 'Queued...', 'wait_ms': waitMs},
      );
    }

    yield StreamEvent(
      type: StreamEventType.status,
      data: {'status': 'Connecting to AI...'},
    );

    // Call Claude API with streaming
    int totalInputTokens = 0;
    int totalOutputTokens = 0;
    final textBuffer = StringBuffer();
    final toolUseBlocks = <Map<String, dynamic>>[];
    String? stopReason;

    try {
      await for (final event in _callClaudeStreaming(
        systemPrompt: systemPrompt,
        messages: messages,
        tools: _getToolDefinitions(),
        model: selectedModel,
      )) {
        // Handle different stream event types from Claude
        if (event['type'] == 'message_start') {
          final usage = event['message']?['usage'] as Map<String, dynamic>?;
          if (usage != null) {
            totalInputTokens = usage['input_tokens'] as int? ?? 0;
          }
        } else if (event['type'] == 'content_block_start') {
          final contentBlock = event['content_block'] as Map<String, dynamic>?;
          if (contentBlock != null && contentBlock['type'] == 'tool_use') {
            // Start tracking a tool use block
            toolUseBlocks.add({
              'id': contentBlock['id'],
              'name': contentBlock['name'],
              'input': '',
            });
          }
        } else if (event['type'] == 'content_block_delta') {
          final delta = event['delta'] as Map<String, dynamic>?;
          if (delta != null) {
            if (delta['type'] == 'text_delta') {
              final text = delta['text'] as String? ?? '';
              textBuffer.write(text);
              yield StreamEvent(
                type: StreamEventType.textDelta,
                data: {'text': text},
              );
            } else if (delta['type'] == 'input_json_delta') {
              // Accumulate JSON for tool use
              final partialJson = delta['partial_json'] as String? ?? '';
              if (toolUseBlocks.isNotEmpty) {
                final lastTool = toolUseBlocks.last;
                lastTool['input'] =
                    (lastTool['input'] as String) + partialJson;
              }
            }
          }
        } else if (event['type'] == 'content_block_stop') {
          // A content block finished - if it's a tool use, parse the JSON
          if (toolUseBlocks.isNotEmpty) {
            final lastTool = toolUseBlocks.last;
            if (lastTool['input'] is String &&
                (lastTool['input'] as String).isNotEmpty) {
              try {
                lastTool['input'] = jsonDecode(lastTool['input'] as String);
              } catch (_) {
                // Keep as string if not valid JSON
              }
            }
          }
        } else if (event['type'] == 'message_delta') {
          stopReason = event['delta']?['stop_reason'] as String? ?? stopReason;
          final usage = event['usage'] as Map<String, dynamic>?;
          if (usage != null) {
            totalOutputTokens = usage['output_tokens'] as int? ?? 0;
          }
        } else if (event['type'] == 'message_stop') {
          // Stream complete
          break;
        } else if (event['type'] == 'error') {
          final error = event['error'] as Map<String, dynamic>?;
          yield StreamEvent(
            type: StreamEventType.error,
            data: {
              'error': error?['message'] ?? 'Unknown streaming error',
            },
          );
          return;
        }
      }
    } catch (e) {
      yield StreamEvent(
        type: StreamEventType.error,
        data: {'error': 'Streaming error: $e'},
      );
      return;
    }

    // Track usage after streaming completes
    if (totalInputTokens > 0 || totalOutputTokens > 0) {
      await _trackUsage(
        tenantId: tenantId,
        model: selectedModel,
        inputTokens: totalInputTokens,
        outputTokens: totalOutputTokens,
        requestType: 'analyze_streaming',
      );
    }

    final incomplete = _incompleteReason(stopReason);
    if (incomplete != null) {
      toolUseBlocks.clear();
      textBuffer.write(textBuffer.isEmpty ? incomplete : '\n$incomplete');
      yield StreamEvent(
        type: StreamEventType.textDelta,
        data: {'text': incomplete},
      );
    }

    // Parse tool calls into pending actions
    final pendingActions = <PendingAction>[];
    for (final toolUse in toolUseBlocks) {
      final input = toolUse['input'];
      if (input is String && input.isNotEmpty) continue; // Not valid JSON
      final params = input is Map<String, dynamic> ? input : <String, dynamic>{};
      final action = PendingAction(
        id: toolUse['id'] as String? ?? _uuid.v4(),
        tool: toolUse['name'] as String? ?? 'unknown',
        parameters: params,
        reason: params['reason'] as String? ?? 'AI recommendation',
      );
      pendingActions.add(action);
    }

    // In auto mode, take out what may run without approval
    final automatic = mode == AiAssistantMode.auto
        ? _takeAutomatic(pendingActions)
        : const <PendingAction>[];

    if (pendingActions.isNotEmpty) {
      yield StreamEvent(
        type: StreamEventType.pendingActions,
        data: {
          'actions': pendingActions.map((a) => a.toJson()).toList(),
        },
      );
    }

    final appliedActions = <ActionResult>[];
    final budget = _ActionBudget(await _loadSession(tenantId, sid));
    if (automatic.isNotEmpty) {
      yield StreamEvent(
        type: StreamEventType.status,
        data: {'status': 'Applying actions...'},
      );

      for (final action in automatic) {
        final result =
            await _executeGuarded(tenantId, action, 'ai_assistant', budget);
        appliedActions.add(result);
        yield StreamEvent(
          type: StreamEventType.actionApplied,
          data: {
            'action_id': action.id,
            'success': result.success,
            if (result.message != null) 'message': result.message,
            if (result.error != null) 'error': result.error,
          },
        );
      }
    }

    // Build proper chat messages for session storage (not Claude API messages)
    final responseText = textBuffer.toString();
    final chatMessages = <Map<String, dynamic>>[];

    // Add previous conversation history
    if (conversationHistory != null) {
      for (final msg in conversationHistory) {
        chatMessages.add(msg.toJson());
      }
    }

    // Add the new user message
    chatMessages.add({
      'role': 'user',
      'content': userMessage,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });

    // Add the AI response
    if (responseText.isNotEmpty || pendingActions.isNotEmpty) {
      chatMessages.add({
        'role': 'assistant',
        'content': responseText,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
        if (pendingActions.isNotEmpty)
          'actions': pendingActions.map((a) => a.toJson()).toList(),
      });
    }

    // Save session with proper chat messages
    await _saveSession(tenantId, sid, chatMessages, pendingActions,
        appliedResults: budget.record(appliedActions));

    // Yield completion with final response
    yield StreamEvent(
      type: StreamEventType.complete,
      data: {
        'session_id': sid,
        'message': responseText,
        'pending_actions': pendingActions.map((a) => a.toJson()).toList(),
        'applied_actions': appliedActions.map((a) => a.toJson()).toList(),
        'usage': {
          'input_tokens': totalInputTokens,
          'output_tokens': totalOutputTokens,
          'model': selectedModel,
        },
      },
    );
  }

  Map<String, String> get _requestHeaders => {
        'Content-Type': 'application/json',
        'x-api-key': _claudeApiKey!,
        'anthropic-version': '2023-06-01',
        'anthropic-beta': 'server-side-fallback-2026-07-01',
      };

  Map<String, dynamic> _requestBody(
    String? model,
    String systemPrompt,
    List<Map<String, dynamic>> messages,
    List<Map<String, dynamic>> tools,
  ) =>
      {
        'model': model ?? claudeModel,
        'max_tokens': 16000, // Includes the model's thinking
        'output_config': {'effort': 'medium'},
        // Attack payloads in the context can trip a safety classifier; let
        // another model answer instead of failing the request
        'fallbacks': 'default',
        'system': systemPrompt,
        'messages': messages,
        'tools': tools,
      };

  /// Explain a response that stopped early, or return null if it is complete
  static String? _incompleteReason(String? stopReason) => switch (stopReason) {
        'refusal' => 'The model declined this request, so no changes were proposed.',
        'max_tokens' => 'The response was cut off, so no changes were proposed. '
            'Try a narrower question.',
        _ => null,
      };

  /// Call Claude API with streaming enabled and rate limiting
  Stream<Map<String, dynamic>> _callClaudeStreaming({
    required String systemPrompt,
    required List<Map<String, dynamic>> messages,
    required List<Map<String, dynamic>> tools,
    String? model,
  }) async* {
    // Wait for rate limiting before starting request
    await _RequestQueue().throttle(() async {});

    final client = http.Client();
    try {
      final request = http.Request('POST', Uri.parse(claudeApiUrl));
      request.headers.addAll(_requestHeaders);
      request.body = jsonEncode({
        ..._requestBody(model, systemPrompt, messages, tools),
        'stream': true,
      });

      final response = await client.send(request);

      // Handle rate limit (429) and overloaded (529) errors
      if (response.statusCode == 429 || response.statusCode == 529) {
        await response.stream.drain<void>(); // Consume stream to release connection
        final retryAfter = response.headers['retry-after'];
        final waitTime = retryAfter ?? '5';
        yield {
          'type': 'error',
          'error': {
            'message': 'Rate limited. Please wait ${waitTime}s and try again.',
            'type': 'rate_limit',
            'retry_after': waitTime,
          },
        };
        return;
      }

      if (response.statusCode != 200) {
        final body = await response.stream.bytesToString();
        yield {
          'type': 'error',
          'error': {'message': 'Claude API error: ${response.statusCode} - $body'},
        };
        return;
      }

      // Parse SSE stream
      final lineBuffer = StringBuffer();

      await for (final chunk in response.stream.transform(utf8.decoder)) {
        lineBuffer.write(chunk);
        final lines = lineBuffer.toString().split('\n');

        // Keep last incomplete line in buffer
        lineBuffer.clear();
        if (!chunk.endsWith('\n')) {
          lineBuffer.write(lines.removeLast());
        }

        for (final line in lines) {
          if (line.isEmpty) continue;
          if (line.startsWith('event:')) continue; // Skip event type lines

          if (line.startsWith('data: ')) {
            final data = line.substring(6);
            if (data == '[DONE]') {
              return;
            }
            try {
              final json = jsonDecode(data) as Map<String, dynamic>;
              yield json;
            } catch (_) {
              // Skip malformed JSON
            }
          }
        }
      }
    } finally {
      client.close();
    }
  }

  /// Split off the actions auto mode may run. The rest stay in [pending] and
  /// wait for a person.
  List<PendingAction> _takeAutomatic(List<PendingAction> pending) {
    final automatic =
        pending.where((a) => !AiSafetyLimits.requiresApproval(a)).toList();
    pending.removeWhere(automatic.contains);
    return automatic;
  }

  /// The only way an action runs: limits are checked, the outcome is audited.
  Future<ActionResult> _executeGuarded(
    String tenantId,
    PendingAction action,
    String actor,
    _ActionBudget budget,
  ) async {
    try {
      AiSafetyLimits.validate(action);
      budget.spend(action);
      final message = await _executeAction(tenantId, action, actor);
      await _auditLog(tenantId, action, actor, true);
      return ActionResult(
        actionId: action.id,
        success: true,
        message: message,
        undo: _getUndoAction(action),
      );
    } catch (e) {
      // ignore: avoid_print
      print('[AI Action] ${action.tool} failed: $e');
      await _auditLog(tenantId, action, actor, false, error: e.toString());
      return ActionResult(
        actionId: action.id,
        success: false,
        error: e.toString(),
      );
    }
  }

  /// Apply approved actions
  Future<ApplyResponse> applyActions({
    required String tenantId,
    required List<String> actionIds,
    required String actor,
    String? sessionId,
  }) async {
    final results = <ActionResult>[];

    // Load session to get pending actions
    AiSession? session;
    String? loadError;

    if (sessionId == null) {
      loadError = 'No session ID provided';
    } else {
      final key = 'fh:tenant:$tenantId:ai_assistant:sessions:$sessionId';
      final data = await redis.get(key);

      if (data == null) {
        loadError = 'Session not found in Redis (key: $key)';
      } else {
        try {
          final json = jsonDecode(data) as Map<String, dynamic>;
          session = AiSession.fromJson(json);
        } catch (e) {
          loadError = 'Session parse error: $e';
        }
      }
    }

    if (session == null) {
      // ignore: avoid_print
      print('[AI Session] Apply failed: $loadError');
      return ApplyResponse(results: [
        ActionResult(
          actionId: 'session',
          success: false,
          error: loadError ?? 'Session not found or expired',
        ),
      ]);
    }

    // Find and execute requested actions
    // ignore: avoid_print
    print('[AI Apply] Processing ${actionIds.length} action(s), session has ${session.pendingActions.length} pending');
    final budget = _ActionBudget(session);
    for (final actionId in actionIds) {
      final action = session.pendingActions.where((a) => a.id == actionId).firstOrNull;
      if (action == null) {
        // ignore: avoid_print
        print('[AI Apply] Action $actionId not found in pending: ${session.pendingActions.map((a) => a.id).toList()}');
        results.add(ActionResult(
          actionId: actionId,
          success: false,
          error: 'Action not found in session',
        ));
        continue;
      }

      results.add(await _executeGuarded(tenantId, action, actor, budget));
    }

    // Update session - remove applied actions from pending
    final appliedIds = results.where((r) => r.success).map((r) => r.actionId).toSet();
    final remainingActions = session.pendingActions
        .where((a) => !appliedIds.contains(a.id))
        .toList();
    await updateSessionActions(tenantId, session.id,
        remainingActions.map((a) => a.toJson()).toList());
    await _saveSession(tenantId, session.id, [], remainingActions,
        appliedResults: budget.record(results));

    return ApplyResponse(results: results);
  }

  /// Call Claude API with rate limiting and retry logic
  Future<Map<String, dynamic>> _callClaude({
    required String systemPrompt,
    required List<Map<String, dynamic>> messages,
    required List<Map<String, dynamic>> tools,
    String? model,
  }) async {
    // Use request queue to enforce rate limiting
    return _RequestQueue().throttle(() async {
      return _callClaudeWithRetry(
        systemPrompt: systemPrompt,
        messages: messages,
        tools: tools,
        model: model,
      );
    });
  }

  /// Internal method that handles retries with exponential backoff for 429 errors
  Future<Map<String, dynamic>> _callClaudeWithRetry({
    required String systemPrompt,
    required List<Map<String, dynamic>> messages,
    required List<Map<String, dynamic>> tools,
    String? model,
    int maxRetries = 3,
  }) async {
    int attempt = 0;

    while (true) {
      attempt++;
      final response = await http.post(
        Uri.parse(claudeApiUrl),
        headers: _requestHeaders,
        body: jsonEncode(_requestBody(model, systemPrompt, messages, tools)),
      );

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }

      // Handle rate limit (429) with exponential backoff
      if (response.statusCode == 429 && attempt < maxRetries) {
        // Parse retry-after header if available, otherwise use exponential backoff
        final retryAfter = response.headers['retry-after'];
        final delaySeconds = retryAfter != null
            ? int.tryParse(retryAfter) ?? (2 << attempt) // 4, 8, 16...
            : (2 << attempt);

        // ignore: avoid_print
        print('[AI] Rate limited (429), retrying in ${delaySeconds}s (attempt $attempt/$maxRetries)');
        await Future.delayed(Duration(seconds: delaySeconds));
        continue;
      }

      // Handle overloaded (529) with backoff
      if (response.statusCode == 529 && attempt < maxRetries) {
        final delaySeconds = 5 * attempt; // 5, 10, 15 seconds
        // ignore: avoid_print
        print('[AI] API overloaded (529), retrying in ${delaySeconds}s (attempt $attempt/$maxRetries)');
        await Future.delayed(Duration(seconds: delaySeconds));
        continue;
      }

      // Include status code in error message for proper UI handling
      if (response.statusCode == 429) {
        throw Exception('429 rate_limit: Rate limit exceeded after $attempt attempts');
      }
      if (response.statusCode == 529) {
        throw Exception('529 overloaded: API overloaded after $attempt attempts');
      }

      throw Exception('Claude API error: ${response.statusCode} - ${response.body}');
    }
  }

  // ==========================================================================
  // PHASE 3: Usage Analytics & Cost Tracking
  // ==========================================================================

  /// Track API usage for a tenant
  Future<void> _trackUsage({
    required String tenantId,
    required String model,
    required int inputTokens,
    required int outputTokens,
    required String requestType,
  }) async {
    final now = DateTime.now();
    final monthKey = '${now.year}-${now.month.toString().padLeft(2, '0')}';

    // Calculate cost
    final cost = _costConfig.calculateCost(model, inputTokens, outputTokens);

    // Create usage event
    final event = AiUsageEvent(
      tenantId: tenantId,
      model: model,
      inputTokens: inputTokens,
      outputTokens: outputTokens,
      costCents: cost,
      requestType: requestType,
      timestamp: now,
    );

    // Store event in recent events list (last 1000)
    await redis.lpush(
      'fh:tenant:$tenantId:ai_assistant:usage:events',
      jsonEncode(event.toJson()),
    );
    await redis.ltrim('fh:tenant:$tenantId:ai_assistant:usage:events', 0, 999);

    // Update monthly aggregates using INCRBY for atomic updates
    final baseKey = 'fh:tenant:$tenantId:ai_assistant:usage:$monthKey';
    await redis.incrby('$baseKey:requests', 1);
    await redis.incrby('$baseKey:input_tokens', inputTokens);
    await redis.incrby('$baseKey:output_tokens', outputTokens);
    await redis.incrby('$baseKey:cost_cents', cost);
    await redis.incrby('$baseKey:model:$model:requests', 1);
    await redis.incrby('$baseKey:model:$model:tokens', inputTokens + outputTokens);

    // Update global totals as well
    await redis.incrby('fh:ai_assistant:usage:total:requests', 1);
    await redis.incrby('fh:ai_assistant:usage:total:input_tokens', inputTokens);
    await redis.incrby('fh:ai_assistant:usage:total:output_tokens', outputTokens);
    await redis.incrby('fh:ai_assistant:usage:total:cost_cents', cost);
  }

  /// Get usage statistics for a tenant
  Future<AiUsageStats> getUsageStats(String tenantId, {String? monthKey}) async {
    final now = DateTime.now();
    final key = monthKey ?? '${now.year}-${now.month.toString().padLeft(2, '0')}';
    final baseKey = 'fh:tenant:$tenantId:ai_assistant:usage:$key';

    // Get aggregate values
    final requests = int.tryParse(await redis.get('$baseKey:requests') ?? '0') ?? 0;
    final inputTokens =
        int.tryParse(await redis.get('$baseKey:input_tokens') ?? '0') ?? 0;
    final outputTokens =
        int.tryParse(await redis.get('$baseKey:output_tokens') ?? '0') ?? 0;
    final costCents =
        int.tryParse(await redis.get('$baseKey:cost_cents') ?? '0') ?? 0;

    // Get per-model breakdown
    final requestsByModel = <String, int>{};
    final tokensByModel = <String, int>{};

    // Scan for model keys
    final modelKeys = await redis.scan('$baseKey:model:*:requests', count: 100);
    for (final modelKey in modelKeys) {
      // Extract model name from key
      final parts = modelKey.split(':');
      if (parts.length >= 2) {
        final modelIndex = parts.indexOf('model');
        if (modelIndex >= 0 && modelIndex + 1 < parts.length) {
          final model = parts[modelIndex + 1];
          final reqCount =
              int.tryParse(await redis.get(modelKey) ?? '0') ?? 0;
          final tokCount = int.tryParse(
                  await redis.get('$baseKey:model:$model:tokens') ?? '0') ??
              0;
          requestsByModel[model] = reqCount;
          tokensByModel[model] = tokCount;
        }
      }
    }

    // Parse month key for period dates
    final keyParts = key.split('-');
    final year = int.parse(keyParts[0]);
    final month = int.parse(keyParts[1]);
    final periodStart = DateTime(year, month, 1);
    final periodEnd = DateTime(year, month + 1, 0); // Last day of month

    return AiUsageStats(
      totalRequests: requests,
      inputTokens: inputTokens,
      outputTokens: outputTokens,
      totalCostCents: costCents,
      requestsByModel: requestsByModel,
      tokensByModel: tokensByModel,
      periodStart: periodStart,
      periodEnd: periodEnd,
    );
  }

  /// Get global usage statistics (super-admin)
  Future<AiUsageStats> getGlobalUsageStats() async {
    final requests = int.tryParse(
            await redis.get('fh:ai_assistant:usage:total:requests') ?? '0') ??
        0;
    final inputTokens = int.tryParse(
            await redis.get('fh:ai_assistant:usage:total:input_tokens') ??
                '0') ??
        0;
    final outputTokens = int.tryParse(
            await redis.get('fh:ai_assistant:usage:total:output_tokens') ??
                '0') ??
        0;
    final costCents = int.tryParse(
            await redis.get('fh:ai_assistant:usage:total:cost_cents') ?? '0') ??
        0;

    return AiUsageStats(
      totalRequests: requests,
      inputTokens: inputTokens,
      outputTokens: outputTokens,
      totalCostCents: costCents,
      requestsByModel: {},
      tokensByModel: {},
      periodStart: DateTime(2024, 1, 1), // All time
      periodEnd: DateTime.now(),
    );
  }

  // ==========================================================================
  // PHASE 4: Learning from Feedback
  // ==========================================================================

  /// Record feedback when a user accepts, rejects, or modifies an AI suggestion
  Future<void> recordFeedback({
    required String tenantId,
    required String actionId,
    required String tool,
    required String outcome, // 'accepted', 'rejected', 'modified'
    String? modificationDetails,
  }) async {
    final feedback = AiFeedback(
      actionId: actionId,
      tenantId: tenantId,
      tool: tool,
      outcome: outcome,
      modificationDetails: modificationDetails,
      timestamp: DateTime.now(),
    );

    // Store in feedback history
    await redis.lpush(
      'fh:tenant:$tenantId:ai_assistant:feedback',
      jsonEncode(feedback.toJson()),
    );
    await redis.ltrim('fh:tenant:$tenantId:ai_assistant:feedback', 0, 999);

    // Update aggregates
    await redis.incrby(
        'fh:tenant:$tenantId:ai_assistant:feedback:total:$outcome', 1);
    await redis.incrby(
        'fh:tenant:$tenantId:ai_assistant:feedback:tool:$tool:suggested', 1);
    await redis.incrby(
        'fh:tenant:$tenantId:ai_assistant:feedback:tool:$tool:$outcome', 1);

    // Update global aggregates for cross-tenant learning
    await redis.incrby('fh:ai_assistant:feedback:total:$outcome', 1);
    await redis.incrby('fh:ai_assistant:feedback:tool:$tool:suggested', 1);
    await redis.incrby('fh:ai_assistant:feedback:tool:$tool:$outcome', 1);
  }

  /// Get feedback statistics for a tenant
  Future<AiFeedbackStats> getFeedbackStats(String tenantId) async {
    final baseKey = 'fh:tenant:$tenantId:ai_assistant:feedback';

    final accepted =
        int.tryParse(await redis.get('$baseKey:total:accepted') ?? '0') ?? 0;
    final rejected =
        int.tryParse(await redis.get('$baseKey:total:rejected') ?? '0') ?? 0;
    final modified =
        int.tryParse(await redis.get('$baseKey:total:modified') ?? '0') ?? 0;
    final total = accepted + rejected + modified;

    // Get per-tool stats
    final byTool = <String, ToolFeedbackStats>{};
    final tools = _allToolNames;

    for (final tool in tools) {
      final suggested = int.tryParse(
              await redis.get('$baseKey:tool:$tool:suggested') ?? '0') ??
          0;
      if (suggested > 0) {
        final toolAccepted = int.tryParse(
                await redis.get('$baseKey:tool:$tool:accepted') ?? '0') ??
            0;
        final toolRejected = int.tryParse(
                await redis.get('$baseKey:tool:$tool:rejected') ?? '0') ??
            0;
        byTool[tool] = ToolFeedbackStats(
          tool: tool,
          suggested: suggested,
          accepted: toolAccepted,
          rejected: toolRejected,
        );
      }
    }

    return AiFeedbackStats(
      totalSuggestions: total,
      accepted: accepted,
      rejected: rejected,
      modified: modified,
      byTool: byTool,
      acceptanceRate: total > 0 ? accepted / total : 0,
    );
  }

  /// Get global feedback statistics (for learning across tenants)
  Future<AiFeedbackStats> getGlobalFeedbackStats() async {
    const baseKey = 'fh:ai_assistant:feedback';

    final accepted =
        int.tryParse(await redis.get('$baseKey:total:accepted') ?? '0') ?? 0;
    final rejected =
        int.tryParse(await redis.get('$baseKey:total:rejected') ?? '0') ?? 0;
    final modified =
        int.tryParse(await redis.get('$baseKey:total:modified') ?? '0') ?? 0;
    final total = accepted + rejected + modified;

    // Get per-tool stats
    final byTool = <String, ToolFeedbackStats>{};
    final tools = _allToolNames;

    for (final tool in tools) {
      final suggested = int.tryParse(
              await redis.get('$baseKey:tool:$tool:suggested') ?? '0') ??
          0;
      if (suggested > 0) {
        final toolAccepted = int.tryParse(
                await redis.get('$baseKey:tool:$tool:accepted') ?? '0') ??
            0;
        final toolRejected = int.tryParse(
                await redis.get('$baseKey:tool:$tool:rejected') ?? '0') ??
            0;
        byTool[tool] = ToolFeedbackStats(
          tool: tool,
          suggested: suggested,
          accepted: toolAccepted,
          rejected: toolRejected,
        );
      }
    }

    return AiFeedbackStats(
      totalSuggestions: total,
      accepted: accepted,
      rejected: rejected,
      modified: modified,
      byTool: byTool,
      acceptanceRate: total > 0 ? accepted / total : 0,
    );
  }

  /// Get recent feedback events
  Future<List<AiFeedback>> getRecentFeedback(String tenantId,
      {int limit = 50}) async {
    final feedbackList = await redis.lrange(
        'fh:tenant:$tenantId:ai_assistant:feedback', 0, limit - 1);
    return feedbackList.map((f) {
      try {
        return AiFeedback.fromJson(jsonDecode(f) as Map<String, dynamic>);
      } catch (_) {
        return null;
      }
    }).whereType<AiFeedback>().toList();
  }

  /// Get tool definitions for Claude
  List<Map<String, dynamic>> _getToolDefinitions() {
    return [
      {
        'name': 'apply_preset',
        'description': 'Apply an application-specific WAF preset (wordpress, nodejs, django, rails, laravel, php, java). This configures appropriate rule exclusions and settings for the application type.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'preset_id': {
              'type': 'string',
              'description': 'The preset to apply',
              'enum': ['wordpress', 'nodejs', 'django', 'rails', 'laravel', 'php', 'java'],
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why this preset is recommended',
            },
          },
          'required': ['preset_id', 'reason'],
        },
      },
      {
        'name': 'exclude_rule',
        'description': 'Exclude a specific WAF rule from enforcement. Use when a rule is causing false positives.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'rule_id': {
              'type': 'string',
              'description': 'The rule ID to exclude (e.g., "942100")',
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why this rule should be excluded',
            },
          },
          'required': ['rule_id', 'reason'],
        },
      },
      {
        'name': 'include_rule',
        'description': 'Force-include a specific WAF rule that may be excluded by tier filtering.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'rule_id': {
              'type': 'string',
              'description': 'The rule ID to include',
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why this rule should be included',
            },
          },
          'required': ['rule_id', 'reason'],
        },
      },
      {
        'name': 'add_path_whitelist',
        'description': 'Add a path pattern to the WAF whitelist. Requests matching this path will skip WAF checks.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'path_pattern': {
              'type': 'string',
              'description': 'The path pattern to whitelist (e.g., "/api/webhook/*")',
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why this path should be whitelisted',
            },
          },
          'required': ['path_pattern', 'reason'],
        },
      },
      {
        'name': 'update_threshold',
        'description': 'Update the anomaly score threshold. Higher values are more permissive, lower values are stricter.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'new_threshold': {
              'type': 'integer',
              'description': 'The new threshold value (3-50)',
              'minimum': 3,
              'maximum': 50,
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why the threshold should be changed',
            },
          },
          'required': ['new_threshold', 'reason'],
        },
      },
      {
        'name': 'update_paranoia_level',
        'description': 'Update the WAF paranoia level. Higher levels enable more rules but may increase false positives.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'level': {
              'type': 'integer',
              'description': 'The paranoia level (1-4)',
              'minimum': 1,
              'maximum': 4,
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why the paranoia level should be changed',
            },
          },
          'required': ['level', 'reason'],
        },
      },
      {
        'name': 'update_mode',
        'description': 'Update the WAF mode. "block" actively blocks attacks, "warn" only logs them, "off" disables WAF.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'mode': {
              'type': 'string',
              'description': 'The WAF mode',
              'enum': ['off', 'warn', 'block'],
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why the mode should be changed',
            },
          },
          'required': ['mode', 'reason'],
        },
      },
      {
        'name': 'toggle_category',
        'description': 'Enable or disable a WAF rule category.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'category': {
              'type': 'string',
              'description': 'The category ID (e.g., "sqli", "xss", "rce")',
            },
            'enabled': {
              'type': 'boolean',
              'description': 'Whether to enable or disable the category',
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why this change is recommended',
            },
          },
          'required': ['category', 'enabled', 'reason'],
        },
      },
      {
        'name': 'block_ip',
        'description': 'Temporarily block an IP address via DoS protection.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'ip': {
              'type': 'string',
              'description': 'The IP address to block',
            },
            'duration_hours': {
              'type': 'integer',
              'description': 'How long to block the IP (1-168 hours)',
              'minimum': 1,
              'maximum': 168,
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why this IP should be blocked',
            },
          },
          'required': ['ip', 'duration_hours', 'reason'],
        },
      },
      {
        'name': 'update_trust_config',
        'description': 'Adjust trust system parameters.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'enabled': {
              'type': 'boolean',
              'description': 'Enable or disable the trust system',
            },
            'promote_threshold': {
              'type': 'integer',
              'description': 'Clean requests required to become trusted (default: 100)',
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why this change is recommended',
            },
          },
          'required': ['reason'],
        },
      },
      // ==================== DoS Protection Tools ====================
      {
        'name': 'update_dos_config',
        'description': 'Update DoS protection configuration. Controls rate limiting and auto-blocking.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'enabled': {
              'type': 'boolean',
              'description': 'Enable or disable DoS protection',
            },
            'mode': {
              'type': 'string',
              'enum': ['off', 'warn', 'throttle', 'block'],
              'description': 'DoS mode: off (disabled), warn (log only), throttle (rate limit), block (reject)',
            },
            'ip_burst_limit': {
              'type': 'integer',
              'description': 'Max requests per second per IP (default: 100)',
            },
            'ip_sustained_limit': {
              'type': 'integer',
              'description': 'Max requests per minute per IP (default: 1000)',
            },
            'auto_block_threshold': {
              'type': 'integer',
              'description': 'Violations before auto-blocking IP (default: 5)',
            },
            'auto_block_duration_secs': {
              'type': 'integer',
              'description': 'Auto-block duration in seconds (default: 3600)',
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why this change is recommended',
            },
          },
          'required': ['reason'],
        },
      },
      {
        'name': 'unblock_dos_ip',
        'description': 'Remove an IP from DoS auto-block list.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'ip': {
              'type': 'string',
              'description': 'The IP address to unblock',
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why this IP should be unblocked',
            },
          },
          'required': ['ip', 'reason'],
        },
      },
      // ==================== Bot Protection Tools ====================
      {
        'name': 'toggle_bot_category',
        'description': 'Enable or disable a bot protection category.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'category': {
              'type': 'string',
              'description': 'Bot category ID (e.g., "scrapers", "spam_bots", "vulnerability_scanners")',
            },
            'enabled': {
              'type': 'boolean',
              'description': 'Whether to enable or disable the category',
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why this change is recommended',
            },
          },
          'required': ['category', 'enabled', 'reason'],
        },
      },
      {
        'name': 'add_bot_whitelist',
        'description': 'Add a path or user-agent pattern to bot protection whitelist.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'entry': {
              'type': 'string',
              'description': 'Whitelist entry (format: "path:/api/health" or "ua:MyBot/*")',
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why this should be whitelisted',
            },
          },
          'required': ['entry', 'reason'],
        },
      },
      {
        'name': 'remove_bot_whitelist',
        'description': 'Remove a path or user-agent pattern from bot protection whitelist.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'entry': {
              'type': 'string',
              'description': 'Whitelist entry to remove',
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why this should be removed',
            },
          },
          'required': ['entry', 'reason'],
        },
      },
      {
        'name': 'update_bot_auto_block',
        'description': 'Configure bot protection auto-block escalation settings.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'mode': {
              'type': 'string',
              'enum': ['off', 'warn', 'block'],
              'description': 'Auto-block mode',
            },
            'threshold': {
              'type': 'integer',
              'description': 'Bot detections before auto-block (default: 25)',
            },
            'duration_hours': {
              'type': 'integer',
              'description': 'Auto-block duration in hours (default: 24)',
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why this change is recommended',
            },
          },
          'required': ['reason'],
        },
      },
      // ==================== Global Whitelist Tools ====================
      {
        'name': 'add_global_whitelist',
        'description': 'Add an IP or CIDR to the global whitelist. Whitelisted IPs bypass ALL blocking (WAF, DoS, bots).',
        'input_schema': {
          'type': 'object',
          'properties': {
            'type': {
              'type': 'string',
              'enum': ['ip', 'cidr'],
              'description': 'Type of entry',
            },
            'value': {
              'type': 'string',
              'description': 'IP address or CIDR range (e.g., "192.168.1.100" or "10.0.0.0/8")',
            },
            'note': {
              'type': 'string',
              'description': 'Description of why this IP/CIDR is whitelisted',
            },
          },
          'required': ['type', 'value', 'note'],
        },
      },
      {
        'name': 'remove_global_whitelist',
        'description': 'Remove an IP or CIDR from the global whitelist.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'entry': {
              'type': 'string',
              'description': 'The whitelist entry to remove (e.g., "ip:192.168.1.100" or "cidr:10.0.0.0/8")',
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why this should be removed',
            },
          },
          'required': ['entry', 'reason'],
        },
      },
      // ==================== Permanent Blocklist Tools ====================
      {
        'name': 'add_permanent_block',
        'description': 'Add an IP to the permanent blocklist. Use for confirmed malicious actors.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'ip': {
              'type': 'string',
              'description': 'IP address to permanently block',
            },
            'note': {
              'type': 'string',
              'description': 'Reason for blocking this IP',
            },
          },
          'required': ['ip', 'note'],
        },
      },
      {
        'name': 'remove_permanent_block',
        'description': 'Remove an IP from the permanent blocklist.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'ip': {
              'type': 'string',
              'description': 'IP address to unblock',
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why this IP should be unblocked',
            },
          },
          'required': ['ip', 'reason'],
        },
      },
      // ==================== WAF/CRS Completeness Tools (Batch 1) ====================
      {
        'name': 'update_crs_auto_block',
        'description': 'Configure WAF auto-block escalation settings for repeat offenders.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'mode': {
              'type': 'string',
              'enum': ['off', 'warn', 'block'],
              'description': 'Auto-block mode',
            },
            'threshold': {
              'type': 'integer',
              'description': 'WAF blocks before auto-block IP (default: 5)',
            },
            'duration_hours': {
              'type': 'integer',
              'description': 'Auto-block duration in hours (default: 24)',
            },
            'reset_mode': {
              'type': 'string',
              'enum': ['daily', 'rolling'],
              'description': 'Counter reset mode',
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why this change is recommended',
            },
          },
          'required': ['reason'],
        },
      },
      {
        'name': 'reset_crs_block_counts',
        'description': 'Reset WAF block counters for all IPs. Use after fixing false positives.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'reason': {
              'type': 'string',
              'description': 'Explanation of why counters should be reset',
            },
          },
          'required': ['reason'],
        },
      },
      {
        'name': 'remove_crs_whitelist',
        'description': 'Remove a path from the WAF whitelist, re-enabling WAF checks for that path.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'path': {
              'type': 'string',
              'description': 'The path pattern to remove from whitelist',
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why this path should be removed',
            },
          },
          'required': ['path', 'reason'],
        },
      },
      {
        'name': 'remove_rule_exclusion',
        'description': 'Remove a rule from exclusions, re-enabling it for WAF enforcement.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'rule_id': {
              'type': 'string',
              'description': 'The rule ID to re-enable (e.g., "942100")',
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why this rule should be re-enabled',
            },
          },
          'required': ['rule_id', 'reason'],
        },
      },
      {
        'name': 'remove_rule_inclusion',
        'description': 'Remove a rule from force-inclusions.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'rule_id': {
              'type': 'string',
              'description': 'The rule ID to remove from inclusions',
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why this rule should be removed from inclusions',
            },
          },
          'required': ['rule_id', 'reason'],
        },
      },
      {
        'name': 'clear_preset',
        'description': 'Clear the applied WAF preset without removing individual customizations.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'reason': {
              'type': 'string',
              'description': 'Explanation of why the preset should be cleared',
            },
          },
          'required': ['reason'],
        },
      },
      {
        'name': 'reset_category',
        'description': 'Reset a WAF category to tier defaults, removing all rule overrides for that category.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'category': {
              'type': 'string',
              'description': 'The category ID to reset (e.g., "sqli", "xss")',
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why this category should be reset',
            },
          },
          'required': ['category', 'reason'],
        },
      },
      // ==================== Trust System Tools (Batch 2) ====================
      {
        'name': 'set_trust_level',
        'description': 'Manually set IP trust level. Use for known good/bad actors.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'ip': {
              'type': 'string',
              'description': 'The IP address',
            },
            'level': {
              'type': 'integer',
              'minimum': 0,
              'maximum': 4,
              'description': 'Trust level: 0=Unknown, 1=Establishing, 2=Trusted, 3=Suspect, 4=Malicious',
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why this level is being set',
            },
          },
          'required': ['ip', 'level', 'reason'],
        },
      },
      {
        'name': 'reset_trust_profile',
        'description': 'Reset IP trust profile to Unknown (level 0), clearing all history.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'ip': {
              'type': 'string',
              'description': 'The IP address to reset',
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why this profile should be reset',
            },
          },
          'required': ['ip', 'reason'],
        },
      },
      // ==================== Session Blocking Tools (Batch 3) ====================
      {
        'name': 'block_ip_session',
        'description': 'Temporarily block IP for current session only (not permanent).',
        'input_schema': {
          'type': 'object',
          'properties': {
            'ip': {
              'type': 'string',
              'description': 'The IP address to block',
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why this IP should be blocked',
            },
          },
          'required': ['ip', 'reason'],
        },
      },
      {
        'name': 'unblock_ip_session',
        'description': 'Remove session-based IP block.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'ip': {
              'type': 'string',
              'description': 'The IP address to unblock',
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why this IP should be unblocked',
            },
          },
          'required': ['ip', 'reason'],
        },
      },
      // ==================== Counter Reset Tools (Batch 4) ====================
      {
        'name': 'reset_dos_counters',
        'description': 'Reset DoS rate limit counters for all IPs.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'reason': {
              'type': 'string',
              'description': 'Explanation of why counters should be reset',
            },
          },
          'required': ['reason'],
        },
      },
      {
        'name': 'reset_bot_counts',
        'description': 'Reset bot detection counters for all IPs.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'reason': {
              'type': 'string',
              'description': 'Explanation of why counters should be reset',
            },
          },
          'required': ['reason'],
        },
      },
      // ==================== Advanced WAF Tools (Batch 5) ====================
      {
        'name': 'update_waf_phases',
        'description': 'Enable/disable WAF inspection phases. Phase 4 (response body) impacts performance.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'phases': {
              'type': 'array',
              'items': {
                'type': 'string',
                'enum': ['1', '2', '3', '4'],
              },
              'description': 'Phases to enable (1=request headers, 2=request body, 3=response headers, 4=response body)',
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why these phases should be enabled',
            },
          },
          'required': ['phases', 'reason'],
        },
      },
      {
        'name': 'update_performance_tier',
        'description': 'Set WAF performance tier. Higher tiers enable more rules but may be slower.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'tier': {
              'type': 'string',
              'enum': ['essential', 'balanced', 'comprehensive'],
              'description': 'Performance tier',
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why this tier should be set',
            },
          },
          'required': ['tier', 'reason'],
        },
      },
      {
        'name': 'test_waf_rules',
        'description': 'Test WAF rules against a sample request to check if it would be blocked.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'method': {
              'type': 'string',
              'description': 'HTTP method (GET, POST, etc.)',
            },
            'path': {
              'type': 'string',
              'description': 'Request path',
            },
            'query_string': {
              'type': 'string',
              'description': 'Query string (optional)',
            },
            'headers': {
              'type': 'object',
              'description': 'Request headers (optional)',
            },
            'body': {
              'type': 'string',
              'description': 'Request body (optional)',
            },
          },
          'required': ['method', 'path'],
        },
      },
      // ==================== Route Management Tools ====================
      {
        'name': 'create_route',
        'description': 'Create a new route for traffic routing. Routes match requests by host and path prefix and forward to upstream servers.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'host': {
              'type': 'string',
              'description': 'Host pattern to match. Use "*" for any host, "example.com" for exact match, "*.example.com" for wildcard subdomain.',
            },
            'path_prefix': {
              'type': 'string',
              'description': 'Path prefix to match (e.g., "/api", "/v1"). Must start with "/".',
            },
            'upstreams': {
              'type': 'array',
              'description': 'Backend servers to forward traffic to.',
              'items': {
                'type': 'object',
                'properties': {
                  'url': {'type': 'string', 'description': 'Server URL (e.g., "http://backend:8080")'},
                  'weight': {'type': 'integer', 'description': 'Load balancing weight (1-100, default 100)'},
                },
                'required': ['url'],
              },
            },
            'priority': {
              'type': 'integer',
              'description': 'Route priority (higher = matched first). Default 0.',
            },
            'health_check_path': {
              'type': 'string',
              'description': 'Optional path for health checks (e.g., "/health").',
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why this route is being created.',
            },
          },
          'required': ['host', 'path_prefix', 'upstreams', 'reason'],
        },
      },
      {
        'name': 'update_route',
        'description': 'Update an existing route configuration.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'route_id': {'type': 'string', 'description': 'ID of the route to update'},
            'host': {'type': 'string', 'description': 'New host pattern (optional)'},
            'path_prefix': {'type': 'string', 'description': 'New path prefix (optional)'},
            'upstreams': {
              'type': 'array',
              'description': 'New upstream list (optional)',
              'items': {
                'type': 'object',
                'properties': {
                  'url': {'type': 'string'},
                  'weight': {'type': 'integer'},
                },
                'required': ['url'],
              },
            },
            'priority': {'type': 'integer', 'description': 'New priority (optional)'},
            'health_check_path': {'type': 'string', 'description': 'New health check path (optional)'},
            'enabled': {'type': 'boolean', 'description': 'Enable/disable route (optional)'},
            'reason': {'type': 'string', 'description': 'Explanation of why this change is recommended'},
          },
          'required': ['route_id', 'reason'],
        },
      },
      {
        'name': 'delete_route',
        'description': 'Delete a route. Use with caution - this will stop traffic from being routed.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'route_id': {'type': 'string', 'description': 'ID of the route to delete'},
            'reason': {'type': 'string', 'description': 'Explanation of why this route should be deleted'},
          },
          'required': ['route_id', 'reason'],
        },
      },
      {
        'name': 'toggle_route',
        'description': 'Enable or disable a route without deleting it.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'route_id': {'type': 'string', 'description': 'ID of the route'},
            'enabled': {'type': 'boolean', 'description': 'True to enable, false to disable'},
            'reason': {'type': 'string', 'description': 'Explanation of why this change is recommended'},
          },
          'required': ['route_id', 'enabled', 'reason'],
        },
      },
      {
        'name': 'update_upstream_weights',
        'description': 'Adjust load balancing weights for a route\'s upstream servers.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'route_id': {'type': 'string', 'description': 'ID of the route'},
            'upstreams': {
              'type': 'array',
              'description': 'Upstream servers with updated weights',
              'items': {
                'type': 'object',
                'properties': {
                  'url': {'type': 'string'},
                  'weight': {'type': 'integer', 'minimum': 1, 'maximum': 100},
                },
                'required': ['url', 'weight'],
              },
            },
            'reason': {'type': 'string', 'description': 'Explanation of why weights should be adjusted'},
          },
          'required': ['route_id', 'upstreams', 'reason'],
        },
      },
      {
        'name': 'reorder_routes',
        'description': 'Change route priorities to control matching order. Higher priority routes are matched first.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'route_priorities': {
              'type': 'array',
              'description': 'List of route IDs with new priorities',
              'items': {
                'type': 'object',
                'properties': {
                  'route_id': {'type': 'string'},
                  'priority': {'type': 'integer'},
                },
                'required': ['route_id', 'priority'],
              },
            },
            'reason': {'type': 'string', 'description': 'Explanation of why routes should be reordered'},
          },
          'required': ['route_priorities', 'reason'],
        },
      },
      // ==================== Domain Management Tools ====================
      {
        'name': 'register_domain',
        'description': 'Register a new domain for this tenant. The domain must be verified via DNS before routes can use it.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'domain': {
              'type': 'string',
              'description': 'Domain name to register (e.g., "api.example.com")',
            },
            'reason': {
              'type': 'string',
              'description': 'Explanation of why this domain is being registered',
            },
          },
          'required': ['domain', 'reason'],
        },
      },
      {
        'name': 'delete_domain',
        'description': 'Remove a domain from the tenant. Routes using this domain will stop working.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'domain': {'type': 'string', 'description': 'Domain name to delete'},
            'reason': {'type': 'string', 'description': 'Explanation of why this domain should be removed'},
          },
          'required': ['domain', 'reason'],
        },
      },
      {
        'name': 'request_tls_certificate',
        'description': 'Request a TLS certificate via ACME (Let\'s Encrypt) for a domain.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'domain': {'type': 'string', 'description': 'Domain name to get certificate for'},
            'email': {'type': 'string', 'description': 'Contact email for ACME notifications'},
            'staging': {'type': 'boolean', 'description': 'Use staging environment for testing (default: false)'},
            'reason': {'type': 'string', 'description': 'Explanation of why TLS is being configured'},
          },
          'required': ['domain', 'email', 'reason'],
        },
      },
      {
        'name': 'update_tls_mode',
        'description': 'Change the TLS mode for a domain.',
        'input_schema': {
          'type': 'object',
          'properties': {
            'domain': {'type': 'string', 'description': 'Domain name'},
            'mode': {
              'type': 'string',
              'enum': ['off', 'acme', 'custom'],
              'description': 'TLS mode: "off" (no TLS), "acme" (Let\'s Encrypt), "custom" (uploaded cert)',
            },
            'reason': {'type': 'string', 'description': 'Explanation of why TLS mode is being changed'},
          },
          'required': ['domain', 'mode', 'reason'],
        },
      },
    ];
  }

  /// Execute a single action
  Future<String> _executeAction(String tenantId, PendingAction action, String actor) async {
    switch (action.tool) {
      case 'apply_preset':
        return await _applyPreset(tenantId, action.parameters);

      case 'exclude_rule':
        return await _excludeRule(tenantId, action.parameters);

      case 'include_rule':
        return await _includeRule(tenantId, action.parameters);

      case 'add_path_whitelist':
        return await _addPathWhitelist(tenantId, action.parameters);

      case 'update_threshold':
        return await _updateThreshold(tenantId, action.parameters);

      case 'update_paranoia_level':
        return await _updateParanoiaLevel(tenantId, action.parameters);

      case 'update_mode':
        return await _updateMode(tenantId, action.parameters);

      case 'toggle_category':
        return await _toggleCategory(tenantId, action.parameters);

      case 'block_ip':
        return await _blockIp(tenantId, action.parameters);

      case 'update_trust_config':
        return await _updateTrustConfig(tenantId, action.parameters);

      // DoS Protection
      case 'update_dos_config':
        return await _updateDosConfig(tenantId, action.parameters);

      case 'unblock_dos_ip':
        return await _unblockDosIp(tenantId, action.parameters);

      // Bot Protection
      case 'toggle_bot_category':
        return await _toggleBotCategory(tenantId, action.parameters);

      case 'add_bot_whitelist':
        return await _addBotWhitelist(tenantId, action.parameters);

      case 'remove_bot_whitelist':
        return await _removeBotWhitelist(tenantId, action.parameters);

      case 'update_bot_auto_block':
        return await _updateBotAutoBlock(tenantId, action.parameters);

      // Global Whitelist
      case 'add_global_whitelist':
        return await _addGlobalWhitelist(tenantId, action.parameters);

      case 'remove_global_whitelist':
        return await _removeGlobalWhitelist(tenantId, action.parameters);

      // Permanent Blocklist
      case 'add_permanent_block':
        return await _addPermanentBlock(tenantId, action.parameters);

      case 'remove_permanent_block':
        return await _removePermanentBlock(tenantId, action.parameters);

      // WAF/CRS Completeness (Batch 1)
      case 'update_crs_auto_block':
        return await _updateCrsAutoBlock(tenantId, action.parameters);

      case 'reset_crs_block_counts':
        return await _resetCrsBlockCounts(tenantId, action.parameters);

      case 'remove_crs_whitelist':
        return await _removeCrsWhitelist(tenantId, action.parameters);

      case 'remove_rule_exclusion':
        return await _removeRuleExclusion(tenantId, action.parameters);

      case 'remove_rule_inclusion':
        return await _removeRuleInclusion(tenantId, action.parameters);

      case 'clear_preset':
        return await _clearPreset(tenantId, action.parameters);

      case 'reset_category':
        return await _resetCategory(tenantId, action.parameters);

      // Trust System (Batch 2)
      case 'set_trust_level':
        return await _setTrustLevel(tenantId, action.parameters);

      case 'reset_trust_profile':
        return await _resetTrustProfile(tenantId, action.parameters);

      // Session Blocking (Batch 3)
      case 'block_ip_session':
        return await _blockIpSession(tenantId, action.parameters);

      case 'unblock_ip_session':
        return await _unblockIpSession(tenantId, action.parameters);

      // Counter Resets (Batch 4)
      case 'reset_dos_counters':
        return await _resetDosCounters(tenantId, action.parameters);

      case 'reset_bot_counts':
        return await _resetBotCounts(tenantId, action.parameters);

      // Advanced WAF (Batch 5)
      case 'update_waf_phases':
        return await _updateWafPhases(tenantId, action.parameters);

      case 'update_performance_tier':
        return await _updatePerformanceTier(tenantId, action.parameters);

      case 'test_waf_rules':
        return await _testWafRules(tenantId, action.parameters);

      // Route Management
      case 'create_route':
        return await _createRoute(tenantId, action.parameters);

      case 'update_route':
        return await _updateRoute(tenantId, action.parameters);

      case 'delete_route':
        return await _deleteRoute(tenantId, action.parameters);

      case 'toggle_route':
        return await _toggleRoute(tenantId, action.parameters);

      case 'update_upstream_weights':
        return await _updateUpstreamWeights(tenantId, action.parameters);

      case 'reorder_routes':
        return await _reorderRoutes(tenantId, action.parameters);

      // Domain Management
      case 'register_domain':
        return await _registerDomain(tenantId, action.parameters);

      case 'delete_domain':
        return await _deleteDomain(tenantId, action.parameters);

      case 'request_tls_certificate':
        return await _requestTlsCertificate(tenantId, action.parameters);

      case 'update_tls_mode':
        return await _updateTlsMode(tenantId, action.parameters);

      default:
        throw Exception('Unknown tool: ${action.tool}');
    }
  }

  // ==================== Tool Implementations ====================

  Future<String> _applyPreset(String tenantId, Map<String, dynamic> params) async {
    final presetId = params['preset_id'] as String;

    // Get preset definition from the applicationPresets constant
    final preset = applicationPresets[presetId];
    if (preset == null) {
      throw Exception('Preset not found: $presetId. Available presets: ${applicationPresets.keys.join(', ')}');
    }

    // Apply performance tier
    await redis.set('fh:tenant:$tenantId:crs:performance_tier', preset.recommendedTier);

    // Apply enabled categories
    for (final cat in preset.enabledCategories) {
      await redis.sadd('fh:tenant:$tenantId:crs:categories', cat);
    }

    // Apply rule exclusions
    for (final ruleId in preset.ruleExclusions) {
      await redis.sadd('fh:tenant:$tenantId:crs:exclusions', ruleId);
    }

    // Apply path whitelist
    for (final path in preset.pathWhitelist) {
      await redis.sadd('fh:tenant:$tenantId:crs:whitelist', path);
    }

    // Store applied preset
    await redis.set('fh:tenant:$tenantId:crs:preset', presetId);
    await redis.set('fh:tenant:$tenantId:crs:preset_applied_at',
        DateTime.now().millisecondsSinceEpoch.toString());

    // Notify fh-client
    await _publishCrsUpdate(tenantId);

    return 'Applied ${preset.name} preset: ${preset.ruleExclusions.length} rule exclusions, ${preset.pathWhitelist.length} path whitelists, tier=${preset.recommendedTier}';
  }

  Future<String> _excludeRule(String tenantId, Map<String, dynamic> params) async {
    final ruleId = params['rule_id'] as String;
    await redis.sadd('fh:tenant:$tenantId:crs:exclusions', ruleId);
    await _publishCrsUpdate(tenantId);
    return 'Excluded rule $ruleId';
  }

  Future<String> _includeRule(String tenantId, Map<String, dynamic> params) async {
    final ruleId = params['rule_id'] as String;
    await redis.sadd('fh:tenant:$tenantId:crs:inclusions', ruleId);
    await _publishCrsUpdate(tenantId);
    return 'Force-included rule $ruleId';
  }

  Future<String> _addPathWhitelist(String tenantId, Map<String, dynamic> params) async {
    final path = params['path_pattern'] as String;
    await redis.sadd('fh:tenant:$tenantId:crs:whitelist', path);
    await _publishCrsUpdate(tenantId);
    return 'Added path whitelist: $path';
  }

  Future<String> _updateThreshold(String tenantId, Map<String, dynamic> params) async {
    final threshold = params['new_threshold'] as int;

    // Safety check
    if (threshold < AiSafetyLimits.minThreshold ||
        threshold > AiSafetyLimits.maxThreshold) {
      throw Exception(
          'Threshold must be between ${AiSafetyLimits.minThreshold} and ${AiSafetyLimits.maxThreshold}');
    }

    // Capture original value for undo
    final original = await redis.get('fh:tenant:$tenantId:crs:anomaly_threshold') ?? '5';
    params['original_threshold'] = int.tryParse(original) ?? 5;

    await redis.set('fh:tenant:$tenantId:crs:anomaly_threshold', threshold.toString());
    await _publishCrsUpdate(tenantId);
    return 'Updated anomaly threshold from $original to $threshold';
  }

  Future<String> _updateParanoiaLevel(String tenantId, Map<String, dynamic> params) async {
    final level = params['level'] as int;

    // Safety check
    if (level < AiSafetyLimits.minParanoiaLevel) {
      throw Exception('Paranoia level cannot be below ${AiSafetyLimits.minParanoiaLevel}');
    }

    // Capture original value for undo
    final original = await redis.get('fh:tenant:$tenantId:crs:paranoia_level') ?? '1';
    params['original_level'] = int.tryParse(original) ?? 1;

    await redis.set('fh:tenant:$tenantId:crs:paranoia_level', level.toString());
    await _publishCrsUpdate(tenantId);
    return 'Updated paranoia level from $original to $level';
  }

  Future<String> _updateMode(String tenantId, Map<String, dynamic> params) async {
    final mode = params['mode'] as String;

    // Capture original value for undo
    final original = await redis.get('fh:tenant:$tenantId:crs:mode') ?? 'warn';
    params['original_mode'] = original;

    await redis.set('fh:tenant:$tenantId:crs:mode', mode);
    await _publishCrsUpdate(tenantId);
    return 'Updated WAF mode from $original to $mode';
  }

  Future<String> _toggleCategory(String tenantId, Map<String, dynamic> params) async {
    final category = params['category'] as String;
    final enabled = params['enabled'] as bool;

    // Safety check for critical categories
    if (!enabled && AiSafetyLimits.criticalCategories.contains(category)) {
      throw Exception('Cannot disable critical security category: $category');
    }

    if (enabled) {
      await redis.sadd('fh:tenant:$tenantId:crs:categories', category);
    } else {
      await redis.srem('fh:tenant:$tenantId:crs:categories', category);
    }

    await _publishCrsUpdate(tenantId);
    return '${enabled ? "Enabled" : "Disabled"} category: $category';
  }

  Future<String> _blockIp(String tenantId, Map<String, dynamic> params) async {
    final ip = params['ip'] as String;
    final durationHours = params['duration_hours'] as int;
    final reason = params['reason'] as String;

    final now = DateTime.now();
    final expiresAt = now.add(Duration(hours: durationHours));

    // Add to blocked set
    await redis.sadd('fh:tenant:$tenantId:dos:blocked', ip);

    // Store metadata
    await redis.hmset('fh:tenant:$tenantId:dos:blocked:meta:$ip', {
      'reason': reason,
      'blocked_at': (now.millisecondsSinceEpoch ~/ 1000).toString(),
      'expires_at': (expiresAt.millisecondsSinceEpoch ~/ 1000).toString(),
      'blocked_by': 'ai_assistant',
    });

    // Publish update
    await redis.publish('fh:routes:updates', jsonEncode({
      'action': 'dos_ip_blocked',
      'tenant_id': tenantId,
      'ip': ip,
      'reason': reason,
      'duration_secs': durationHours * 3600,
    }));

    return 'Blocked IP $ip for $durationHours hours';
  }

  Future<String> _updateTrustConfig(String tenantId, Map<String, dynamic> params) async {
    final updates = <String, String>{};

    if (params.containsKey('enabled')) {
      updates['enabled'] = params['enabled'] == true ? 'true' : 'false';
    }
    if (params.containsKey('promote_threshold')) {
      updates['promote_threshold'] = params['promote_threshold'].toString();
    }

    if (updates.isNotEmpty) {
      await redis.hmset('fh:tenant:$tenantId:trust:config', updates);
      await redis.publish('fh:routes:updates', jsonEncode({
        'action': 'trust_config_updated',
        'tenant_id': tenantId,
      }));
    }

    return 'Updated trust configuration: ${updates.keys.join(', ')}';
  }

  // ==================== DoS Protection Tool Implementations ====================

  Future<String> _updateDosConfig(String tenantId, Map<String, dynamic> params) async {
    final updates = <String, String>{};
    final changes = <String>[];

    if (params.containsKey('enabled')) {
      final enabled = params['enabled'] == true;
      updates['enabled'] = enabled ? 'true' : 'false';
      changes.add('enabled=$enabled');
    }
    if (params.containsKey('mode')) {
      final mode = params['mode'] as String;
      updates['mode'] = mode;
      changes.add('mode=$mode');
    }
    if (params.containsKey('ip_burst_limit')) {
      final limit = params['ip_burst_limit'] as int;
      updates['ip_burst_limit'] = limit.toString();
      changes.add('ip_burst_limit=$limit');
    }
    if (params.containsKey('ip_sustained_limit')) {
      final limit = params['ip_sustained_limit'] as int;
      updates['ip_sustained_limit'] = limit.toString();
      changes.add('ip_sustained_limit=$limit');
    }
    if (params.containsKey('auto_block_threshold')) {
      final threshold = params['auto_block_threshold'] as int;
      updates['auto_block_threshold'] = threshold.toString();
      changes.add('auto_block_threshold=$threshold');
    }
    if (params.containsKey('auto_block_duration_secs')) {
      final duration = params['auto_block_duration_secs'] as int;
      updates['auto_block_duration_secs'] = duration.toString();
      changes.add('auto_block_duration_secs=$duration');
    }

    if (updates.isNotEmpty) {
      await redis.hmset('fh:tenant:$tenantId:dos:config', updates);
      await redis.publish('fh:routes:updates', jsonEncode({
        'action': 'dos_config_updated',
        'tenant_id': tenantId,
      }));
    }

    return 'Updated DoS config: ${changes.join(', ')}';
  }

  Future<String> _unblockDosIp(String tenantId, Map<String, dynamic> params) async {
    final ip = params['ip'] as String;

    // Remove from blocked set
    await redis.srem('fh:tenant:$tenantId:dos:blocked', ip);

    // Remove metadata
    await redis.del('fh:tenant:$tenantId:dos:blocked:meta:$ip');

    // Publish update
    await redis.publish('fh:routes:updates', jsonEncode({
      'action': 'dos_ip_unblocked',
      'tenant_id': tenantId,
      'ip': ip,
    }));

    return 'Unblocked IP $ip from DoS protection';
  }

  // ==================== Bot Protection Tool Implementations ====================

  Future<String> _toggleBotCategory(String tenantId, Map<String, dynamic> params) async {
    final category = params['category'] as String;
    final enabled = params['enabled'] as bool;

    if (enabled) {
      await redis.sadd('fh:tenant:$tenantId:bot_protection:categories', category);
    } else {
      await redis.srem('fh:tenant:$tenantId:bot_protection:categories', category);
    }

    await redis.publish('fh:routes:updates', jsonEncode({
      'action': 'bot_config_updated',
      'tenant_id': tenantId,
    }));

    return '${enabled ? "Enabled" : "Disabled"} bot category: $category';
  }

  Future<String> _addBotWhitelist(String tenantId, Map<String, dynamic> params) async {
    final entry = params['entry'] as String;

    // Validate format (path:/... or ua:...)
    if (!entry.startsWith('path:') && !entry.startsWith('ua:')) {
      throw Exception('Invalid whitelist entry format. Use "path:/pattern" or "ua:pattern"');
    }

    await redis.sadd('fh:tenant:$tenantId:bot_protection:whitelist', entry);

    await redis.publish('fh:routes:updates', jsonEncode({
      'action': 'bot_config_updated',
      'tenant_id': tenantId,
    }));

    return 'Added bot whitelist entry: $entry';
  }

  Future<String> _removeBotWhitelist(String tenantId, Map<String, dynamic> params) async {
    final entry = params['entry'] as String;

    await redis.srem('fh:tenant:$tenantId:bot_protection:whitelist', entry);

    await redis.publish('fh:routes:updates', jsonEncode({
      'action': 'bot_config_updated',
      'tenant_id': tenantId,
    }));

    return 'Removed bot whitelist entry: $entry';
  }

  Future<String> _updateBotAutoBlock(String tenantId, Map<String, dynamic> params) async {
    final updates = <String, String>{};
    final changes = <String>[];

    if (params.containsKey('mode')) {
      final mode = params['mode'] as String;
      updates['mode'] = mode;
      changes.add('mode=$mode');
    }
    if (params.containsKey('threshold')) {
      final threshold = params['threshold'] as int;
      updates['threshold'] = threshold.toString();
      changes.add('threshold=$threshold');
    }
    if (params.containsKey('duration_hours')) {
      final hours = params['duration_hours'] as int;
      updates['duration_hours'] = hours.toString();
      changes.add('duration_hours=$hours');
    }

    if (updates.isNotEmpty) {
      await redis.hmset('fh:tenant:$tenantId:bot_protection:auto_block_config', updates);
      await redis.publish('fh:routes:updates', jsonEncode({
        'action': 'bot_config_updated',
        'tenant_id': tenantId,
      }));
    }

    return 'Updated bot auto-block config: ${changes.join(', ')}';
  }

  // ==================== Global Whitelist Tool Implementations ====================

  Future<String> _addGlobalWhitelist(String tenantId, Map<String, dynamic> params) async {
    final type = params['type'] as String;
    final value = params['value'] as String;
    final note = params['note'] as String;

    final entry = '$type:$value';

    // Add to whitelist set
    await redis.sadd('fh:tenant:$tenantId:whitelist', entry);

    // Store metadata
    await redis.hset(
      'fh:tenant:$tenantId:whitelist:metadata',
      entry,
      jsonEncode({
        'note': note,
        'added_at': DateTime.now().millisecondsSinceEpoch,
        'added_by': 'ai_assistant',
      }),
    );

    // Publish update
    await redis.publish('fh:routes:updates', jsonEncode({
      'action': 'whitelist_added',
      'tenant_id': tenantId,
      'entry': entry,
    }));

    return 'Added $value to global whitelist ($type)';
  }

  Future<String> _removeGlobalWhitelist(String tenantId, Map<String, dynamic> params) async {
    final entry = params['entry'] as String;

    // Remove from whitelist set
    await redis.srem('fh:tenant:$tenantId:whitelist', entry);

    // Remove metadata
    await redis.hdel('fh:tenant:$tenantId:whitelist:metadata', entry);

    // Publish update
    await redis.publish('fh:routes:updates', jsonEncode({
      'action': 'whitelist_removed',
      'tenant_id': tenantId,
      'entry': entry,
    }));

    return 'Removed $entry from global whitelist';
  }

  // ==================== Permanent Blocklist Tool Implementations ====================

  Future<String> _addPermanentBlock(String tenantId, Map<String, dynamic> params) async {
    final ip = params['ip'] as String;
    final note = params['note'] as String;

    // Same keys and message as MetricsHandlers.addPermanentBlock
    await redis.sadd('fh:tenant:$tenantId:blocks:permanent', ip);
    await redis.hmset('fh:tenant:$tenantId:blocks:permanent:meta:$ip', {
      'reason': note,
      'blocked_at': (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString(),
      'blocked_by': 'ai_assistant',
      'requests_blocked': '0',
    });
    await redis.publish('fh:routes:updates', jsonEncode({
      'action': 'permanent_block_added',
      'tenant_id': tenantId,
      'ip': ip,
      'reason': note,
    }));

    return 'Added $ip to permanent blocklist';
  }

  Future<String> _removePermanentBlock(String tenantId, Map<String, dynamic> params) async {
    final ip = params['ip'] as String;

    // The reason tells fh-client which kind of rule to remove
    final metaKey = 'fh:tenant:$tenantId:blocks:permanent:meta:$ip';
    final reason = (await redis.hgetall(metaKey))['reason'] ?? '';
    await redis.srem('fh:tenant:$tenantId:blocks:permanent', ip);
    await redis.del(metaKey);
    await redis.publish('fh:routes:updates', jsonEncode({
      'action': 'permanent_block_removed',
      'tenant_id': tenantId,
      'ip': ip,
      'reason': reason,
    }));

    return 'Removed $ip from permanent blocklist';
  }

  // ==================== WAF/CRS Completeness Tool Implementations (Batch 1) ====================

  Future<String> _updateCrsAutoBlock(String tenantId, Map<String, dynamic> params) async {
    final updates = <String, String>{};
    final changes = <String>[];

    if (params.containsKey('mode')) {
      final mode = params['mode'] as String;
      updates['mode'] = mode;
      changes.add('mode=$mode');
    }
    if (params.containsKey('threshold')) {
      final threshold = params['threshold'] as int;
      updates['threshold'] = threshold.toString();
      changes.add('threshold=$threshold');
    }
    if (params.containsKey('duration_hours')) {
      final hours = params['duration_hours'] as int;
      updates['duration_hours'] = hours.toString();
      changes.add('duration_hours=$hours');
    }
    if (params.containsKey('reset_mode')) {
      final resetMode = params['reset_mode'] as String;
      updates['reset_mode'] = resetMode;
      changes.add('reset_mode=$resetMode');
    }

    if (updates.isNotEmpty) {
      await redis.hmset('fh:tenant:$tenantId:crs:auto_block_config', updates);
      await _publishCrsUpdate(tenantId);
    }

    return 'Updated CRS auto-block config: ${changes.join(', ')}';
  }

  Future<String> _resetCrsBlockCounts(String tenantId, Map<String, dynamic> params) async {
    // Reset the last_reset timestamp to now
    await redis.hset(
      'fh:tenant:$tenantId:crs:auto_block_config',
      'last_reset',
      DateTime.now().millisecondsSinceEpoch.toString(),
    );

    // Publish update to notify fh-client to clear its counters
    await redis.publish('fh:routes:updates', jsonEncode({
      'action': 'crs_block_counts_reset',
      'tenant_id': tenantId,
    }));

    return 'Reset CRS block counters for all IPs';
  }

  Future<String> _removeCrsWhitelist(String tenantId, Map<String, dynamic> params) async {
    final path = params['path'] as String;
    await redis.srem('fh:tenant:$tenantId:crs:whitelist', path);
    await _publishCrsUpdate(tenantId);
    return 'Removed path whitelist: $path';
  }

  Future<String> _removeRuleExclusion(String tenantId, Map<String, dynamic> params) async {
    final ruleId = params['rule_id'] as String;
    await redis.srem('fh:tenant:$tenantId:crs:exclusions', ruleId);
    await _publishCrsUpdate(tenantId);
    return 'Re-enabled rule $ruleId (removed from exclusions)';
  }

  Future<String> _removeRuleInclusion(String tenantId, Map<String, dynamic> params) async {
    final ruleId = params['rule_id'] as String;
    await redis.srem('fh:tenant:$tenantId:crs:inclusions', ruleId);
    await _publishCrsUpdate(tenantId);
    return 'Removed rule $ruleId from force-inclusions';
  }

  Future<String> _clearPreset(String tenantId, Map<String, dynamic> params) async {
    // Get current preset name for the response
    final currentPreset = await redis.get('fh:tenant:$tenantId:crs:preset');

    // Remove preset markers (but keep individual exclusions/whitelists)
    await redis.del('fh:tenant:$tenantId:crs:preset');
    await redis.del('fh:tenant:$tenantId:crs:preset_applied_at');

    await _publishCrsUpdate(tenantId);

    if (currentPreset != null) {
      return 'Cleared preset: $currentPreset (individual customizations preserved)';
    }
    return 'No preset was applied';
  }

  Future<String> _resetCategory(String tenantId, Map<String, dynamic> params) async {
    final category = params['category'] as String;

    // Get all rules in this category
    final rulesJson = await redis.hgetall('fh:crs:rules:$category');
    final ruleIds = rulesJson.keys.toList();

    // Remove all category rules from exclusions and inclusions
    for (final ruleId in ruleIds) {
      await redis.srem('fh:tenant:$tenantId:crs:exclusions', ruleId);
      await redis.srem('fh:tenant:$tenantId:crs:inclusions', ruleId);
    }

    await _publishCrsUpdate(tenantId);
    return 'Reset category $category to tier defaults (${ruleIds.length} rules)';
  }

  // ==================== Trust System Tool Implementations (Batch 2) ====================

  Future<String> _setTrustLevel(String tenantId, Map<String, dynamic> params) async {
    final ip = params['ip'] as String;
    final level = params['level'] as int;
    final reason = params['reason'] as String;

    // Validate level is in range
    if (level < 0 || level > 4) {
      throw Exception('Trust level must be between 0 and 4');
    }

    final ipHash = trustIpHash(ip);

    // Get current level for the event
    final currentData = await redis.hgetall('fh:tenant:$tenantId:trust:$ipHash');
    final previousLevel = int.tryParse(currentData['level'] ?? '0') ?? 0;

    final levelNames = ['Unknown', 'Establishing', 'Trusted', 'Suspect', 'Malicious'];

    // Update trust profile
    await redis.hmset('fh:tenant:$tenantId:trust:$ipHash', {
      'level': level.toString(),
      'last_request': (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString(),
    });

    // Set 2h TTL on the profile
    await redis.expire('fh:tenant:$tenantId:trust:$ipHash', 7200);

    // Record event
    await redis.lpush('fh:tenant:$tenantId:trust:events', jsonEncode({
      'timestamp': DateTime.now().millisecondsSinceEpoch,
      'ip_hash': ipHash,
      'ip_masked': '${ip.split('.').take(2).join('.')}.xxx.xxx',
      'previous_level': previousLevel,
      'new_level': level,
      'trigger': 'ai_assistant: $reason',
    }));
    await redis.ltrim('fh:tenant:$tenantId:trust:events', 0, 99);

    // Publish update
    await redis.publish('fh:routes:updates', jsonEncode({
      'action': 'trust_level_set',
      'tenant_id': tenantId,
      'ip_hash': ipHash,
      'level': level,
    }));

    return 'Set trust level for $ip: ${levelNames[previousLevel]} → ${levelNames[level]}';
  }

  Future<String> _resetTrustProfile(String tenantId, Map<String, dynamic> params) async {
    final ip = params['ip'] as String;
    final reason = params['reason'] as String;

    final ipHash = trustIpHash(ip);

    // Get current level for the event
    final currentData = await redis.hgetall('fh:tenant:$tenantId:trust:$ipHash');
    final previousLevel = int.tryParse(currentData['level'] ?? '0') ?? 0;
    final levelNames = ['Unknown', 'Establishing', 'Trusted', 'Suspect', 'Malicious'];

    // Delete the trust profile
    await redis.del('fh:tenant:$tenantId:trust:$ipHash');

    // Record event
    await redis.lpush('fh:tenant:$tenantId:trust:events', jsonEncode({
      'timestamp': DateTime.now().millisecondsSinceEpoch,
      'ip_hash': ipHash,
      'ip_masked': '${ip.split('.').take(2).join('.')}.xxx.xxx',
      'previous_level': previousLevel,
      'new_level': 0,
      'trigger': 'ai_assistant_reset: $reason',
    }));
    await redis.ltrim('fh:tenant:$tenantId:trust:events', 0, 99);

    // Publish update
    await redis.publish('fh:routes:updates', jsonEncode({
      'action': 'trust_profile_reset',
      'tenant_id': tenantId,
      'ip_hash': ipHash,
    }));

    return 'Reset trust profile for $ip (was ${levelNames[previousLevel]}, now Unknown)';
  }

  // ==================== Session Blocking Tool Implementations (Batch 3) ====================

  Future<String> _blockIpSession(String tenantId, Map<String, dynamic> params) async {
    final ip = params['ip'] as String;
    final reason = params['reason'] as String;

    // Add to blocklist SET (same pattern as metrics_handlers.dart)
    await redis.sadd('fh:tenant:$tenantId:blocklist', ip);

    // Store metadata in a HASH
    await redis.hmset('fh:tenant:$tenantId:blocklist:meta:$ip', {
      'reason': reason,
      'blocked_at': (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString(),
      'blocked_by': 'ai_assistant',
      'auto_expire': 'true',
      'requests_blocked': '0',
    });

    // Publish update (same action as metrics_handlers.dart)
    await redis.publish('fh:routes:updates', jsonEncode({
      'action': 'ip_blocked',
      'tenant_id': tenantId,
      'ip': ip,
    }));

    return 'Blocked IP $ip';
  }

  Future<String> _unblockIpSession(String tenantId, Map<String, dynamic> params) async {
    final ip = params['ip'] as String;

    // Remove from blocklist SET
    await redis.srem('fh:tenant:$tenantId:blocklist', ip);

    // Remove metadata
    await redis.del('fh:tenant:$tenantId:blocklist:meta:$ip');

    // Publish update (same action as metrics_handlers.dart)
    await redis.publish('fh:routes:updates', jsonEncode({
      'action': 'ip_unblocked',
      'tenant_id': tenantId,
      'ip': ip,
    }));

    return 'Unblocked IP $ip';
  }

  // ==================== Counter Reset Tool Implementations (Batch 4) ====================

  Future<String> _resetDosCounters(String tenantId, Map<String, dynamic> params) async {
    // Publish reset command to fh-client
    await redis.publish('fh:routes:updates', jsonEncode({
      'action': 'dos_counters_reset',
      'tenant_id': tenantId,
    }));

    return 'Reset DoS rate limit counters for all IPs';
  }

  Future<String> _resetBotCounts(String tenantId, Map<String, dynamic> params) async {
    // Reset the last_reset timestamp
    await redis.hset(
      'fh:tenant:$tenantId:bot_protection:auto_block_config',
      'last_reset',
      DateTime.now().millisecondsSinceEpoch.toString(),
    );

    // Publish update
    await redis.publish('fh:routes:updates', jsonEncode({
      'action': 'bot_counts_reset',
      'tenant_id': tenantId,
    }));

    return 'Reset bot detection counters for all IPs';
  }

  // ==================== Advanced WAF Tool Implementations (Batch 5) ====================

  Future<String> _updateWafPhases(String tenantId, Map<String, dynamic> params) async {
    final phases = (params['phases'] as List).cast<String>();

    // Clear existing phases
    await redis.del('fh:tenant:$tenantId:crs:enabled_phases');

    // Add new phases
    for (final phase in phases) {
      await redis.sadd('fh:tenant:$tenantId:crs:enabled_phases', phase);
    }

    await _publishCrsUpdate(tenantId);

    final phaseNames = {
      '1': 'request headers',
      '2': 'request body',
      '3': 'response headers',
      '4': 'response body',
    };
    final enabledNames = phases.map((p) => phaseNames[p] ?? p).join(', ');
    return 'Enabled WAF phases: $enabledNames';
  }

  Future<String> _updatePerformanceTier(String tenantId, Map<String, dynamic> params) async {
    final tier = params['tier'] as String;

    // Get current tier for response
    final originalTier = await redis.get('fh:tenant:$tenantId:crs:performance_tier') ?? 'balanced';

    await redis.set('fh:tenant:$tenantId:crs:performance_tier', tier);
    await _publishCrsUpdate(tenantId);

    final tierDescriptions = {
      'essential': 'Essential (fewest rules, lowest latency)',
      'balanced': 'Balanced (recommended)',
      'comprehensive': 'Comprehensive (all rules, maximum protection)',
    };

    return 'Updated performance tier from $originalTier to $tier: ${tierDescriptions[tier]}';
  }

  Future<String> _testWafRules(String tenantId, Map<String, dynamic> params) async {
    final method = params['method'] as String;
    final path = params['path'] as String;
    final queryString = params['query_string'] as String?;
    final headers = params['headers'] as Map<String, dynamic>?;
    final body = params['body'] as String?;

    final query =
        queryString == null || queryString.isEmpty ? '' : '?$queryString';
    final result = await WafTestService(redis).run(
      tenantId,
      method: method,
      path: '$path$query',
      headers: headers ?? const {},
      body: body,
    );
    return 'WAF result for $method $path$query: ${jsonEncode(result)}';
  }

  // ==================== Route Management Tool Implementations ====================

  Future<String> _createRoute(String tenantId, Map<String, dynamic> params) async {
    final host = params['host'] as String;
    final pathPrefix = params['path_prefix'] as String;
    final upstreams = params['upstreams'] as List;
    final priority = params['priority'] as int? ?? 0;
    final healthCheckPath = params['health_check_path'] as String?;

    // Validate path prefix
    if (pathPrefix.startsWith('/_admin')) {
      throw Exception('Path prefix cannot start with /_admin (reserved)');
    }

    // Generate route ID
    final routeId = _uuid.v4();

    final routeData = {
      'host': host,
      'path_prefix': pathPrefix,
      'upstreams': upstreams.map((u) {
        final upstream = u as Map<String, dynamic>;
        return {
          'url': upstream['url'],
          'weight': upstream['weight'] ?? 100,
        };
      }).toList(),
      'priority': priority,
      'enabled': true,
      if (healthCheckPath != null) 'health_check_path': healthCheckPath,
    };

    await redis.hset('fh:tenant:$tenantId:routes', routeId, jsonEncode(routeData));
    await _publishRouteUpdate(tenantId, 'route_created', routeId);

    params['route_id'] = routeId;  // For undo
    return 'Created route $routeId: $host$pathPrefix → ${upstreams.length} upstream(s)';
  }

  Future<String> _updateRoute(String tenantId, Map<String, dynamic> params) async {
    final routeId = params['route_id'] as String;

    final existing = await redis.hget('fh:tenant:$tenantId:routes', routeId);
    if (existing == null) {
      throw Exception('Route $routeId not found');
    }

    final routeData = jsonDecode(existing) as Map<String, dynamic>;
    params['original'] = Map<String, dynamic>.from(routeData);  // For undo

    // Apply updates
    if (params['host'] != null) routeData['host'] = params['host'];
    if (params['path_prefix'] != null) {
      if ((params['path_prefix'] as String).startsWith('/_admin')) {
        throw Exception('Path prefix cannot start with /_admin');
      }
      routeData['path_prefix'] = params['path_prefix'];
    }
    if (params['upstreams'] != null) routeData['upstreams'] = params['upstreams'];
    if (params['priority'] != null) routeData['priority'] = params['priority'];
    if (params['health_check_path'] != null) routeData['health_check_path'] = params['health_check_path'];
    if (params['enabled'] != null) routeData['enabled'] = params['enabled'];

    await redis.hset('fh:tenant:$tenantId:routes', routeId, jsonEncode(routeData));
    await _publishRouteUpdate(tenantId, 'route_updated', routeId);

    return 'Updated route $routeId';
  }

  Future<String> _deleteRoute(String tenantId, Map<String, dynamic> params) async {
    final routeId = params['route_id'] as String;

    final existing = await redis.hget('fh:tenant:$tenantId:routes', routeId);
    if (existing == null) {
      throw Exception('Route $routeId not found');
    }

    params['original'] = jsonDecode(existing);  // For undo

    await redis.hdel('fh:tenant:$tenantId:routes', routeId);
    await _publishRouteUpdate(tenantId, 'route_deleted', routeId);

    return 'Deleted route $routeId';
  }

  Future<String> _toggleRoute(String tenantId, Map<String, dynamic> params) async {
    final routeId = params['route_id'] as String;
    final enabled = params['enabled'] as bool;

    final existing = await redis.hget('fh:tenant:$tenantId:routes', routeId);
    if (existing == null) {
      throw Exception('Route $routeId not found');
    }

    final routeData = jsonDecode(existing) as Map<String, dynamic>;
    params['original_enabled'] = routeData['enabled'] ?? true;  // For undo

    routeData['enabled'] = enabled;
    await redis.hset('fh:tenant:$tenantId:routes', routeId, jsonEncode(routeData));
    await _publishRouteUpdate(tenantId, 'route_updated', routeId);

    return '${enabled ? 'Enabled' : 'Disabled'} route $routeId';
  }

  Future<String> _updateUpstreamWeights(String tenantId, Map<String, dynamic> params) async {
    final routeId = params['route_id'] as String;
    final upstreams = params['upstreams'] as List;

    final existing = await redis.hget('fh:tenant:$tenantId:routes', routeId);
    if (existing == null) {
      throw Exception('Route $routeId not found');
    }

    final routeData = jsonDecode(existing) as Map<String, dynamic>;
    params['original_upstreams'] = routeData['upstreams'];  // For undo

    routeData['upstreams'] = upstreams;
    await redis.hset('fh:tenant:$tenantId:routes', routeId, jsonEncode(routeData));
    await _publishRouteUpdate(tenantId, 'route_updated', routeId);

    return 'Updated upstream weights for route $routeId';
  }

  Future<String> _reorderRoutes(String tenantId, Map<String, dynamic> params) async {
    final priorities = params['route_priorities'] as List;
    final originalPriorities = <String, int>{};

    for (final item in priorities) {
      final entry = item as Map<String, dynamic>;
      final routeId = entry['route_id'] as String;
      final priority = entry['priority'] as int;

      final existing = await redis.hget('fh:tenant:$tenantId:routes', routeId);
      if (existing == null) continue;

      final routeData = jsonDecode(existing) as Map<String, dynamic>;
      originalPriorities[routeId] = routeData['priority'] as int? ?? 0;

      routeData['priority'] = priority;
      await redis.hset('fh:tenant:$tenantId:routes', routeId, jsonEncode(routeData));
    }

    params['original_priorities'] = originalPriorities;  // For undo
    await _publishRouteUpdate(tenantId, 'routes_reordered', null);

    return 'Reordered ${priorities.length} routes';
  }

  // ==================== Domain Management Tool Implementations ====================

  Future<String> _registerDomain(String tenantId, Map<String, dynamic> params) async {
    final domain = (params['domain'] as String).toLowerCase().trim();

    // Check if domain exists
    final existingOwner = await redis.get('fh:domain:$domain');
    if (existingOwner != null) {
      if (existingOwner == tenantId) {
        return 'Domain $domain is already registered to this tenant';
      }
      throw Exception('Domain $domain is already registered to another tenant');
    }

    // Register domain
    await redis.set('fh:domain:$domain', tenantId);
    await redis.sadd('fh:tenant:$tenantId:domains', domain);
    await _publishDomainUpdate(tenantId, 'domain_added', domain);

    return 'Registered domain $domain. Please verify via DNS CNAME record.';
  }

  Future<String> _deleteDomain(String tenantId, Map<String, dynamic> params) async {
    final domain = (params['domain'] as String).toLowerCase().trim();

    // Verify ownership
    final owner = await redis.get('fh:domain:$domain');
    if (owner != tenantId) {
      throw Exception('Domain $domain is not owned by this tenant');
    }

    // Store for undo
    params['was_verified'] = await redis.sismember('fh:tenant:$tenantId:domains:verified', domain);

    // Remove domain
    await redis.del('fh:domain:$domain');
    await redis.srem('fh:tenant:$tenantId:domains', domain);
    await redis.srem('fh:tenant:$tenantId:domains:verified', domain);
    // Clean up TLS keys
    await redis.del('fh:domain:$domain:tls:mode');
    await redis.del('fh:domain:$domain:tls:status');

    await _publishDomainUpdate(tenantId, 'domain_removed', domain);

    return 'Deleted domain $domain';
  }

  Future<String> _requestTlsCertificate(String tenantId, Map<String, dynamic> params) async {
    final domain = (params['domain'] as String).toLowerCase().trim();
    final email = params['email'] as String;
    final staging = params['staging'] as bool? ?? false;

    // Verify ownership
    final owner = await redis.get('fh:domain:$domain');
    if (owner != tenantId) {
      throw Exception('Domain $domain is not owned by this tenant');
    }

    // Store original mode for undo
    params['original_mode'] = await redis.get('fh:domain:$domain:tls:mode') ?? 'off';

    // Set TLS config
    await redis.set('fh:domain:$domain:tls:mode', 'acme');
    await redis.set('fh:domain:$domain:tls:status', 'pending');
    await redis.set('fh:domain:$domain:tls:acme:email', email);
    await redis.set('fh:domain:$domain:tls:acme:staging', staging.toString());

    // Publish ACME request to fh-client
    await redis.publish('fh:routes:updates', jsonEncode({
      'action': 'tls_acme_request',
      'domain': domain,
      'email': email,
      'staging': staging,
    }));

    return 'Requested TLS certificate for $domain via ACME${staging ? ' (staging)' : ''}';
  }

  Future<String> _updateTlsMode(String tenantId, Map<String, dynamic> params) async {
    final domain = (params['domain'] as String).toLowerCase().trim();
    final mode = params['mode'] as String;

    // Verify ownership
    final owner = await redis.get('fh:domain:$domain');
    if (owner != tenantId) {
      throw Exception('Domain $domain is not owned by this tenant');
    }

    // Store original for undo
    params['original_mode'] = await redis.get('fh:domain:$domain:tls:mode') ?? 'off';

    await redis.set('fh:domain:$domain:tls:mode', mode);
    if (mode == 'off') {
      await redis.set('fh:domain:$domain:tls:status', 'not_configured');
    }

    await redis.publish('fh:routes:updates', jsonEncode({
      'action': 'tls_updated',
      'domain': domain,
    }));

    return 'Updated TLS mode for $domain to $mode';
  }

  // ==================== Route/Domain Pub/Sub Helpers ====================

  Future<void> _publishRouteUpdate(String tenantId, String action, String? routeId) async {
    await redis.publish('fh:routes:updates', jsonEncode({
      'action': action,
      'tenant_id': tenantId,
      if (routeId != null) 'route_id': routeId,
    }));
  }

  Future<void> _publishDomainUpdate(String tenantId, String action, String domain) async {
    await redis.publish('fh:routes:updates', jsonEncode({
      'action': action,
      'domain': domain,
      'tenant_id': tenantId,
    }));
  }

  // ==================== Helper Methods ====================

  Future<void> _publishCrsUpdate(String tenantId) async {
    await redis.publish('fh:routes:updates', jsonEncode({
      'action': 'crs_config_updated',
      'tenant_id': tenantId,
    }));
  }

  Map<String, dynamic>? _getUndoAction(PendingAction action) {
    switch (action.tool) {
      case 'exclude_rule':
        return {
          'tool': 'undo_exclude_rule',
          'parameters': {'rule_id': action.parameters['rule_id']},
        };
      case 'include_rule':
        return {
          'tool': 'undo_include_rule',
          'parameters': {'rule_id': action.parameters['rule_id']},
        };
      case 'add_path_whitelist':
        return {
          'tool': 'undo_path_whitelist',
          'parameters': {'path_pattern': action.parameters['path_pattern']},
        };
      case 'update_threshold':
        // Store original threshold for undo - would need to be captured before change
        return {
          'tool': 'undo_threshold',
          'parameters': {'original_threshold': action.parameters['original_threshold']},
        };
      case 'update_paranoia_level':
        return {
          'tool': 'undo_paranoia_level',
          'parameters': {'original_level': action.parameters['original_level']},
        };
      case 'update_mode':
        return {
          'tool': 'undo_mode',
          'parameters': {'original_mode': action.parameters['original_mode']},
        };
      case 'block_ip':
        return {
          'tool': 'undo_block_ip',
          'parameters': {'ip': action.parameters['ip']},
        };
      case 'apply_preset':
        // Presets are harder to undo - we'd need to track what was added
        return {
          'tool': 'undo_preset',
          'parameters': {'preset_id': action.parameters['preset_id']},
        };
      default:
        return null;
    }
  }

  /// Execute an undo action
  Future<ActionResult> undoAction({
    required String tenantId,
    required Map<String, dynamic> undoInfo,
    required String actor,
  }) async {
    final tool = undoInfo['tool'] as String;
    final parameters = undoInfo['parameters'] as Map<String, dynamic>;

    try {
      final message = await _executeUndoAction(tenantId, tool, parameters);

      // Log to audit trail
      await redis.lpush('fh:tenant:$tenantId:audit', jsonEncode({
        'action': 'ai_assistant_undo_$tool',
        'timestamp': DateTime.now().millisecondsSinceEpoch ~/ 1000,
        'actor': actor,
        'tool': tool,
        'parameters': parameters,
        'success': true,
      }));
      await redis.ltrim('fh:tenant:$tenantId:audit', 0, 99);

      return ActionResult(
        actionId: 'undo_${DateTime.now().millisecondsSinceEpoch}',
        success: true,
        message: message,
      );
    } catch (e) {
      return ActionResult(
        actionId: 'undo_${DateTime.now().millisecondsSinceEpoch}',
        success: false,
        error: e.toString(),
      );
    }
  }

  /// Execute an undo operation
  Future<String> _executeUndoAction(
    String tenantId,
    String tool,
    Map<String, dynamic> parameters,
  ) async {
    switch (tool) {
      case 'undo_exclude_rule':
        final ruleId = parameters['rule_id'] as String;
        await redis.srem('fh:tenant:$tenantId:crs:exclusions', ruleId);
        await _publishCrsUpdate(tenantId);
        return 'Removed rule $ruleId from exclusions';

      case 'undo_include_rule':
        final ruleId = parameters['rule_id'] as String;
        await redis.srem('fh:tenant:$tenantId:crs:inclusions', ruleId);
        await _publishCrsUpdate(tenantId);
        return 'Removed rule $ruleId from inclusions';

      case 'undo_path_whitelist':
        final path = parameters['path_pattern'] as String;
        await redis.srem('fh:tenant:$tenantId:crs:whitelist', path);
        await _publishCrsUpdate(tenantId);
        return 'Removed path $path from whitelist';

      case 'undo_threshold':
        final threshold = parameters['original_threshold'];
        if (threshold != null) {
          await redis.set('fh:tenant:$tenantId:crs:anomaly_threshold', threshold.toString());
          await _publishCrsUpdate(tenantId);
          return 'Restored threshold to $threshold';
        }
        throw Exception('Original threshold not available for undo');

      case 'undo_paranoia_level':
        final level = parameters['original_level'];
        if (level != null) {
          await redis.set('fh:tenant:$tenantId:crs:paranoia_level', level.toString());
          await _publishCrsUpdate(tenantId);
          return 'Restored paranoia level to $level';
        }
        throw Exception('Original paranoia level not available for undo');

      case 'undo_mode':
        final mode = parameters['original_mode'] as String?;
        if (mode != null) {
          await redis.set('fh:tenant:$tenantId:crs:mode', mode);
          await _publishCrsUpdate(tenantId);
          return 'Restored WAF mode to $mode';
        }
        throw Exception('Original mode not available for undo');

      case 'undo_block_ip':
        final ip = parameters['ip'] as String;
        await redis.srem('fh:tenant:$tenantId:dos:blocked', ip);
        await redis.del('fh:tenant:$tenantId:dos:blocked:meta:$ip');
        await redis.publish('fh:routes:updates', jsonEncode({
          'action': 'dos_ip_unblocked',
          'tenant_id': tenantId,
          'ip': ip,
        }));
        return 'Unblocked IP $ip';

      case 'undo_preset':
        // Clear the preset marker - rules remain but preset is no longer "applied"
        final presetId = parameters['preset_id'] as String;
        await redis.del('fh:tenant:$tenantId:crs:preset');
        await redis.del('fh:tenant:$tenantId:crs:preset_applied_at');
        await _publishCrsUpdate(tenantId);
        return 'Cleared $presetId preset marker (exclusions/whitelists remain)';

      default:
        throw Exception('Unknown undo tool: $tool');
    }
  }

  Future<void> _auditLog(
    String tenantId,
    PendingAction action,
    String actor,
    bool success, {
    String? error,
  }) async {
    final entry = {
      'action': 'ai_assistant_${action.tool}',
      'timestamp': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      'actor': actor,
      'tool': action.tool,
      'parameters': action.parameters,
      'reason': action.reason,
      'success': success,
      if (error != null) 'error': error,
    };
    await redis.lpush('fh:tenant:$tenantId:audit', jsonEncode(entry));
    await redis.ltrim('fh:tenant:$tenantId:audit', 0, 99);
  }

  // ==================== Session Management ====================

  Future<void> _saveSession(
    String tenantId,
    String sessionId,
    List<Map<String, dynamic>> messages,
    List<PendingAction> pendingActions, {
    List<ActionResult>? appliedResults,
  }) async {
    // Load existing session to preserve started_at, history, and existing pending actions
    final existing = await _loadSession(tenantId, sessionId);
    final startedAt = existing?.startedAt ?? DateTime.now();

    // Merge pending actions: keep existing actions that aren't in the new set,
    // then add all new actions. This preserves actions from previous messages.
    final mergedPendingActions = <PendingAction>[];
    final newActionIds = pendingActions.map((a) => a.id).toSet();

    // Keep existing actions that aren't being replaced
    if (existing != null) {
      for (final existingAction in existing.pendingActions) {
        if (!newActionIds.contains(existingAction.id)) {
          mergedPendingActions.add(existingAction);
        }
      }
    }
    // Add all new actions
    mergedPendingActions.addAll(pendingActions);

    // Preserve existing messages if empty list passed (e.g., when applying actions)
    final sessionMessages = messages.isEmpty && existing != null
        ? existing.messages.map((m) => m.toJson()).toList()
        : messages;

    final session = {
      'id': sessionId,
      'messages': sessionMessages,
      'pending_actions': mergedPendingActions.map((a) => a.toJson()).toList(),
      'applied_results': appliedResults?.map((a) => a.toJson()).toList() ??
          existing?.appliedResults?.map((a) => a.toJson()).toList() ?? [],
      'started_at': startedAt.millisecondsSinceEpoch,
      'last_activity': DateTime.now().millisecondsSinceEpoch,
    };

    await redis.set(
      'fh:tenant:$tenantId:ai_assistant:sessions:$sessionId',
      jsonEncode(session),
      expireSeconds: 86400, // 24 hour TTL
    );
  }

  /// Update the pending actions for a session (used when rejecting actions)
  Future<void> updateSessionActions(
    String tenantId,
    String sessionId,
    List<Map<String, dynamic>> pendingActions,
  ) async {
    final key = 'fh:tenant:$tenantId:ai_assistant:sessions:$sessionId';

    // ignore: avoid_print
    print('[AI Session] updateSessionActions called: tenant=$tenantId, session=$sessionId, actions=${pendingActions.length}');

    // Get existing session
    final sessionJson = await redis.get(key);
    if (sessionJson == null) {
      // ignore: avoid_print
      print('[AI Session] Session not found in Redis: $key');
      return;
    }

    final session = jsonDecode(sessionJson) as Map<String, dynamic>;
    final previousCount = (session['pending_actions'] as List?)?.length ?? 0;

    // Replace pending_actions entirely (not merge)
    session['pending_actions'] = pendingActions;
    session['last_activity'] = DateTime.now().millisecondsSinceEpoch;

    // Save back with TTL
    await redis.set(key, jsonEncode(session), expireSeconds: 86400);

    // ignore: avoid_print
    print('[AI Session] Updated pending_actions: $previousCount -> ${pendingActions.length}');
  }

  Future<AiSession?> _loadSession(String tenantId, String sessionId) async {
    final key = 'fh:tenant:$tenantId:ai_assistant:sessions:$sessionId';
    final data = await redis.get(key);

    if (data == null) {
      // ignore: avoid_print
      print('[AI Session] Session not found: $key');
      return null;
    }

    try {
      final json = jsonDecode(data) as Map<String, dynamic>;
      return AiSession.fromJson(json);
    } catch (e) {
      // ignore: avoid_print
      print('[AI Session] Failed to parse session $sessionId: $e');
      // ignore: avoid_print
      print('[AI Session] Raw data: ${data.length > 200 ? data.substring(0, 200) : data}...');
      return null;
    }
  }

  /// Get session for restoring conversation state
  Future<AiSession?> getSession(String tenantId, String sessionId) async {
    return _loadSession(tenantId, sessionId);
  }

  /// List all active sessions for a tenant
  Future<List<Map<String, dynamic>>> listSessions(String tenantId) async {
    final pattern = 'fh:tenant:$tenantId:ai_assistant:sessions:*';
    final keys = await redis.scan(pattern, count: 100);

    final sessions = <Map<String, dynamic>>[];
    for (final key in keys) {
      final data = await redis.get(key);
      if (data != null) {
        try {
          final json = jsonDecode(data) as Map<String, dynamic>;
          final messages = json['messages'] as List? ?? [];

          // Get preview from first user message
          String? preview;
          for (final msg in messages) {
            if (msg is Map && msg['role'] == 'user') {
              final content = msg['content'] as String? ?? '';
              // Truncate to ~80 chars for preview
              preview = content.length > 80
                  ? '${content.substring(0, 80)}...'
                  : content;
              break;
            }
          }

          sessions.add({
            'id': json['id'],
            'started_at': json['started_at'],
            'last_activity': json['last_activity'],
            'message_count': messages.length,
            'pending_count': (json['pending_actions'] as List?)?.length ?? 0,
            'preview': preview,
          });
        } catch (_) {
          // Skip malformed sessions
        }
      }
    }

    // Sort by last activity (most recent first)
    sessions.sort((a, b) =>
        (b['last_activity'] as int).compareTo(a['last_activity'] as int));

    return sessions;
  }

  Future<void> clearSession(String tenantId, String sessionId) async {
    await redis.del('fh:tenant:$tenantId:ai_assistant:sessions:$sessionId');
  }

  // ==================== Settings Management ====================

  Future<AiAssistantSettings> getSettings(String tenantId) async {
    final enabled = await redis.get('fh:tenant:$tenantId:ai_assistant:enabled');
    final mode = await redis.get('fh:tenant:$tenantId:ai_assistant:mode');

    return AiAssistantSettings(
      enabled: enabled != 'false',
      mode: AiAssistantMode.values.firstWhere(
        (m) => m.name == mode,
        orElse: () => AiAssistantMode.plan,
      ),
    );
  }

  Future<void> updateSettings(String tenantId, AiAssistantSettings settings) async {
    await redis.set(
        'fh:tenant:$tenantId:ai_assistant:enabled', settings.enabled.toString());
    await redis.set('fh:tenant:$tenantId:ai_assistant:mode', settings.mode.name);
  }

  // ==================== History Management ====================

  Future<List<Map<String, dynamic>>> getHistory(String tenantId, {int limit = 50}) async {
    final history = await redis.lrange(
        'fh:tenant:$tenantId:ai_assistant:history', 0, limit - 1);
    return history.map((h) {
      try {
        return jsonDecode(h) as Map<String, dynamic>;
      } catch (_) {
        return <String, dynamic>{'raw': h};
      }
    }).toList();
  }

  Future<void> addToHistory(String tenantId, Map<String, dynamic> entry) async {
    await redis.lpush('fh:tenant:$tenantId:ai_assistant:history', jsonEncode(entry));
    await redis.ltrim('fh:tenant:$tenantId:ai_assistant:history', 0, 99);
  }
}
