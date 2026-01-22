import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../redis_service.dart';
import '../models/ai_assistant_models.dart';
import 'ai_context_builder.dart';
import 'ai_documentation_loader.dart';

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
  final String claudeApiUrl = 'https://api.anthropic.com/v1/messages';
  final String claudeModel = 'claude-sonnet-4-20250514';

  final AiContextBuilder _contextBuilder;
  final _uuid = const Uuid();

  /// Cost configuration for calculating API costs
  final AiCostConfig _costConfig = AiCostConfig.defaultPricing();

  AiAssistantService({
    required this.redis,
    String? claudeApiKey,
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
      return preferredModel;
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

    // Build context from Redis
    final context = await _contextBuilder.build(tenantId);

    // Build system prompt with documentation
    final systemPrompt = AiDocumentationLoader.buildSystemPrompt(mode: mode.name);

    // Build messages array
    final messages = <Map<String, dynamic>>[];

    // Add conversation history if provided
    if (conversationHistory != null) {
      for (final msg in conversationHistory) {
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
${jsonEncode(context)}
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
    final toolUseBlocks = content.where((c) => c['type'] == 'tool_use').toList();

    // Extract text response
    final responseText = textBlocks.isNotEmpty
        ? textBlocks.map((t) => t['text']).join('\n')
        : 'No response generated.';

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
    if (mode == AiAssistantMode.auto && pendingActions.isNotEmpty) {
      // Auto mode - execute all actions immediately
      for (final action in pendingActions) {
        try {
          final result = await _executeAction(tenantId, action, 'ai_assistant');
          appliedActions.add(ActionResult(
            actionId: action.id,
            success: true,
            message: result,
            undo: _getUndoAction(action),
          ));
        } catch (e) {
          appliedActions.add(ActionResult(
            actionId: action.id,
            success: false,
            error: e.toString(),
          ));
        }
      }
      // Clear pending since all were applied
      pendingActions.clear();
    }

    // Store session state
    await _saveSession(tenantId, sid, messages, pendingActions);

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

    // Add conversation history if provided
    if (conversationHistory != null) {
      for (final msg in conversationHistory) {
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
${jsonEncode(context)}
</context>

User request: $userMessage
''',
    });

    yield StreamEvent(
      type: StreamEventType.status,
      data: {'status': 'Connecting to AI...'},
    );

    // Call Claude API with streaming
    int totalInputTokens = 0;
    int totalOutputTokens = 0;
    final textBuffer = StringBuffer();
    final toolUseBlocks = <Map<String, dynamic>>[];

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

    // Parse tool calls into pending actions
    final pendingActions = <PendingAction>[];
    for (final toolUse in toolUseBlocks) {
      final input = toolUse['input'];
      final params = input is Map<String, dynamic> ? input : <String, dynamic>{};
      final action = PendingAction(
        id: toolUse['id'] as String? ?? _uuid.v4(),
        tool: toolUse['name'] as String? ?? 'unknown',
        parameters: params,
        reason: params['reason'] as String? ?? 'AI recommendation',
      );
      pendingActions.add(action);
    }

    // Yield pending actions
    if (pendingActions.isNotEmpty) {
      yield StreamEvent(
        type: StreamEventType.pendingActions,
        data: {
          'actions': pendingActions.map((a) => a.toJson()).toList(),
        },
      );
    }

    // Handle auto mode - execute actions immediately
    final appliedActions = <ActionResult>[];
    if (mode == AiAssistantMode.auto && pendingActions.isNotEmpty) {
      yield StreamEvent(
        type: StreamEventType.status,
        data: {'status': 'Applying actions...'},
      );

      for (final action in pendingActions) {
        try {
          final result = await _executeAction(tenantId, action, 'ai_assistant');
          appliedActions.add(ActionResult(
            actionId: action.id,
            success: true,
            message: result,
            undo: _getUndoAction(action),
          ));
          yield StreamEvent(
            type: StreamEventType.actionApplied,
            data: {
              'action_id': action.id,
              'success': true,
              'message': result,
            },
          );
        } catch (e) {
          appliedActions.add(ActionResult(
            actionId: action.id,
            success: false,
            error: e.toString(),
          ));
          yield StreamEvent(
            type: StreamEventType.actionApplied,
            data: {
              'action_id': action.id,
              'success': false,
              'error': e.toString(),
            },
          );
        }
      }
      pendingActions.clear();
    }

    // Save session
    await _saveSession(tenantId, sid, messages, pendingActions);

    // Yield completion with final response
    yield StreamEvent(
      type: StreamEventType.complete,
      data: {
        'session_id': sid,
        'message': textBuffer.toString(),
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

  /// Call Claude API with streaming enabled
  Stream<Map<String, dynamic>> _callClaudeStreaming({
    required String systemPrompt,
    required List<Map<String, dynamic>> messages,
    required List<Map<String, dynamic>> tools,
    String? model,
  }) async* {
    final client = http.Client();
    try {
      final request = http.Request('POST', Uri.parse(claudeApiUrl));
      request.headers.addAll({
        'Content-Type': 'application/json',
        'x-api-key': _claudeApiKey!,
        'anthropic-version': '2023-06-01',
      });
      request.body = jsonEncode({
        'model': model ?? claudeModel,
        'max_tokens': 4096,
        'system': systemPrompt,
        'messages': messages,
        'tools': tools,
        'stream': true,
      });

      final response = await client.send(request);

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
    if (sessionId != null) {
      session = await _loadSession(tenantId, sessionId);
    }

    if (session == null) {
      return ApplyResponse(results: [
        ActionResult(
          actionId: 'session',
          success: false,
          error: 'Session not found or expired',
        ),
      ]);
    }

    // Find and execute requested actions
    for (final actionId in actionIds) {
      final action = session.pendingActions.where((a) => a.id == actionId).firstOrNull;
      if (action == null) {
        results.add(ActionResult(
          actionId: actionId,
          success: false,
          error: 'Action not found in session',
        ));
        continue;
      }

      try {
        // Validate safety limits
        _validateSafetyLimits(action);

        final message = await _executeAction(tenantId, action, actor);
        results.add(ActionResult(
          actionId: actionId,
          success: true,
          message: message,
          undo: _getUndoAction(action),
        ));

        // Log to audit trail
        await _auditLog(tenantId, action, actor, true);
      } catch (e) {
        results.add(ActionResult(
          actionId: actionId,
          success: false,
          error: e.toString(),
        ));
        await _auditLog(tenantId, action, actor, false, error: e.toString());
      }
    }

    // Update session - remove applied actions from pending
    final appliedIds = results.where((r) => r.success).map((r) => r.actionId).toSet();
    final remainingActions = session.pendingActions
        .where((a) => !appliedIds.contains(a.id))
        .toList();
    await _saveSession(tenantId, session.id, [], remainingActions);

    return ApplyResponse(results: results);
  }

  /// Call Claude API
  Future<Map<String, dynamic>> _callClaude({
    required String systemPrompt,
    required List<Map<String, dynamic>> messages,
    required List<Map<String, dynamic>> tools,
    String? model,
  }) async {
    final response = await http.post(
      Uri.parse(claudeApiUrl),
      headers: {
        'Content-Type': 'application/json',
        'x-api-key': _claudeApiKey!,
        'anthropic-version': '2023-06-01',
      },
      body: jsonEncode({
        'model': model ?? claudeModel,
        'max_tokens': 4096,
        'system': systemPrompt,
        'messages': messages,
        'tools': tools,
      }),
    );

    if (response.statusCode != 200) {
      throw Exception('Claude API error: ${response.statusCode} - ${response.body}');
    }

    return jsonDecode(response.body) as Map<String, dynamic>;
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
    final tools = [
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
    ];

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
    final tools = [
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
    ];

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

      default:
        throw Exception('Unknown tool: ${action.tool}');
    }
  }

  // ==================== Tool Implementations ====================

  Future<String> _applyPreset(String tenantId, Map<String, dynamic> params) async {
    final presetId = params['preset_id'] as String;

    // Get preset definition
    final presetJson = await redis.hget('fh:crs:presets', presetId);
    if (presetJson == null) {
      throw Exception('Preset not found: $presetId');
    }

    final preset = jsonDecode(presetJson) as Map<String, dynamic>;
    final exclusions = (preset['exclusions'] as List?)?.cast<String>() ?? [];
    final whitelist = (preset['whitelist'] as List?)?.cast<String>() ?? [];

    // Apply exclusions
    for (final ruleId in exclusions) {
      await redis.sadd('fh:tenant:$tenantId:crs:exclusions', ruleId);
    }

    // Apply whitelist
    for (final path in whitelist) {
      await redis.sadd('fh:tenant:$tenantId:crs:whitelist', path);
    }

    // Store applied preset
    await redis.set('fh:tenant:$tenantId:crs:preset', presetId);
    await redis.set('fh:tenant:$tenantId:crs:preset_applied_at',
        DateTime.now().millisecondsSinceEpoch.toString());

    // Notify fh-client
    await _publishCrsUpdate(tenantId);

    return 'Applied $presetId preset: ${exclusions.length} rule exclusions, ${whitelist.length} path whitelists';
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

  // ==================== Helper Methods ====================

  Future<void> _publishCrsUpdate(String tenantId) async {
    await redis.publish('fh:routes:updates', jsonEncode({
      'action': 'crs_config_updated',
      'tenant_id': tenantId,
    }));
  }

  void _validateSafetyLimits(PendingAction action) {
    switch (action.tool) {
      case 'update_threshold':
        final threshold = action.parameters['new_threshold'] as int;
        if (threshold < AiSafetyLimits.minThreshold ||
            threshold > AiSafetyLimits.maxThreshold) {
          throw Exception(
              'Threshold must be between ${AiSafetyLimits.minThreshold} and ${AiSafetyLimits.maxThreshold}');
        }
        break;

      case 'update_paranoia_level':
        final level = action.parameters['level'] as int;
        if (level < AiSafetyLimits.minParanoiaLevel) {
          throw Exception(
              'Paranoia level cannot be below ${AiSafetyLimits.minParanoiaLevel}');
        }
        break;

      case 'toggle_category':
        final category = action.parameters['category'] as String;
        final enabled = action.parameters['enabled'] as bool;
        if (!enabled && AiSafetyLimits.criticalCategories.contains(category)) {
          throw Exception('Cannot disable critical security category: $category');
        }
        break;
    }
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
    // Load existing session to preserve started_at and history
    final existing = await _loadSession(tenantId, sessionId);
    final startedAt = existing?.startedAt ?? DateTime.now();

    final session = {
      'id': sessionId,
      'messages': messages,
      'pending_actions': pendingActions.map((a) => a.toJson()).toList(),
      'applied_results': appliedResults?.map((a) => a.toJson()).toList() ??
          existing?.appliedResults?.map((a) => a.toJson()).toList() ?? [],
      'started_at': startedAt.millisecondsSinceEpoch,
      'last_activity': DateTime.now().millisecondsSinceEpoch,
    };

    await redis.set(
      'fh:tenant:$tenantId:ai_assistant:sessions:$sessionId',
      jsonEncode(session),
      expireSeconds: 3600, // 1 hour TTL
    );
  }

  Future<AiSession?> _loadSession(String tenantId, String sessionId) async {
    final data = await redis.get(
        'fh:tenant:$tenantId:ai_assistant:sessions:$sessionId');
    if (data == null) return null;

    try {
      final json = jsonDecode(data) as Map<String, dynamic>;
      return AiSession.fromJson(json);
    } catch (_) {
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
          sessions.add({
            'id': json['id'],
            'started_at': json['started_at'],
            'last_activity': json['last_activity'],
            'message_count': (json['messages'] as List?)?.length ?? 0,
            'pending_count': (json['pending_actions'] as List?)?.length ?? 0,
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
