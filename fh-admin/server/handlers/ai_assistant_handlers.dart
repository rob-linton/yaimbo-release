import 'dart:async';
import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../auth_service.dart';
import '../redis_service.dart';
import '../middleware/auth_middleware.dart';
import '../services/ai_assistant_service.dart';
import '../services/ai_context_builder.dart';
import '../services/license_service.dart';
import '../services/proactive_monitor_service.dart';
import '../models/ai_assistant_models.dart';

/// Handlers for AI Assistant endpoints.
///
/// All endpoints require Professional+ tier license.
///
/// Endpoints:
/// - POST /api/tenants/{id}/ai-assistant/analyze - Send message, get analysis
/// - POST /api/tenants/{id}/ai-assistant/apply - Apply approved actions
/// - POST /api/tenants/{id}/ai-assistant/undo - Undo an applied action
/// - GET /api/tenants/{id}/ai-assistant/history - Get action history
/// - GET /api/tenants/{id}/ai-assistant/settings - Get AI settings
/// - PUT /api/tenants/{id}/ai-assistant/settings - Update AI settings
/// - DELETE /api/tenants/{id}/ai-assistant/session - Clear current session
/// - GET /api/tenants/{id}/ai-assistant/context - Get current context (debug)
/// - GET /api/tenants/{id}/ai-assistant/sessions - List active sessions
/// - GET /api/tenants/{id}/ai-assistant/sessions/{sessionId} - Get specific session
///
/// Proactive Monitoring:
/// - GET /api/tenants/{id}/ai-assistant/proactive/status - Get proactive monitoring status
/// - PUT /api/tenants/{id}/ai-assistant/proactive/settings - Update proactive settings
/// - POST /api/tenants/{id}/ai-assistant/proactive/trigger - Trigger proactive analysis
/// - GET /api/tenants/{id}/ai-assistant/proactive/history - Get proactive analysis history
///
/// Phase 3 - Streaming & Usage Tracking:
/// - GET /api/tenants/{id}/ai-assistant/analyze/stream - Stream analysis (SSE)
/// - GET /api/tenants/{id}/ai-assistant/usage - Get usage statistics
/// - GET /api/ai-assistant/usage/global - Get global usage stats (super-admin)
///
/// Phase 4 - Model Routing:
/// - GET /api/tenants/{id}/ai-assistant/model-routing - Get model routing config
/// - PUT /api/tenants/{id}/ai-assistant/model-routing - Update model routing config
///
/// Phase 4 - Feedback Learning:
/// - POST /api/tenants/{id}/ai-assistant/feedback - Record feedback
/// - GET /api/tenants/{id}/ai-assistant/feedback/stats - Get feedback statistics
/// - GET /api/tenants/{id}/ai-assistant/feedback/recent - Get recent feedback events
/// - GET /api/ai-assistant/feedback/global - Get global feedback stats (super-admin)
class AiAssistantHandlers {
  final RedisService redisService;
  final AuthService authService;
  final AiAssistantService aiService;
  final LicenseService licenseService;
  final ProactiveMonitorService proactiveService;

  AiAssistantHandlers({
    required this.redisService,
    required this.authService,
    required this.aiService,
    required this.licenseService,
    required this.proactiveService,
  });

  /// Check if AI Assistant is available for this tenant.
  /// Requires Professional+ tier.
  Future<Response?> _checkAiAccess(Request request, String tenantId) async {
    // First check tenant access
    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    // Check license tier
    final tier = await licenseService.getCurrentTier();
    final allowedTiers = ['professional', 'business', 'agency'];

    if (!allowedTiers.contains(tier)) {
      return Response(402,
          body: jsonEncode({
            'error': 'ai_assistant_unavailable',
            'message':
                'AI Assistant requires Professional tier or higher. Current tier: $tier',
            'upgrade_url': 'https://yaimbo.example.com/pricing',
          }),
          headers: {'content-type': 'application/json'});
    }

    // Check if AI service is configured
    if (!aiService.isAvailable) {
      return Response(503,
          body: jsonEncode({
            'error': 'ai_not_configured',
            'message':
                'AI Assistant is not configured. Configure API key in AI Assistant settings.',
          }),
          headers: {'content-type': 'application/json'});
    }

    return null;
  }

  /// POST /api/tenants/{id}/ai-assistant/analyze
  /// Send a message and get AI analysis/recommendations
  Future<Response> analyze(Request request, String tenantId) async {
    final aiCheck = await _checkAiAccess(request, tenantId);
    if (aiCheck != null) return aiCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      final analyzeRequest = AnalyzeRequest.fromJson(json);

      // Get actor for audit
      final session = request.context['session'] as AuthSession?;
      String actor = 'unknown';
      if (session != null) {
        if (session.isApiKeySession && session.apiKeyId != null) {
          actor = 'apikey:${session.apiKeyId}';
        } else if (session.isSuperAdmin) {
          actor = 'super_admin';
        } else {
          actor = 'tenant:${session.tenantId}';
        }
      }

      final result = await aiService.analyze(
        tenantId: tenantId,
        userMessage: analyzeRequest.message,
        mode: analyzeRequest.mode,
        sessionId: analyzeRequest.sessionId,
        conversationHistory: analyzeRequest.history,
        preferredModel: analyzeRequest.model,
        screenContext: analyzeRequest.screenContext,
      );

      // Log to history
      await aiService.addToHistory(tenantId, {
        'type': 'analyze',
        'timestamp': DateTime.now().millisecondsSinceEpoch ~/ 1000,
        'actor': actor,
        'message': analyzeRequest.message,
        'mode': analyzeRequest.mode.name,
        'pending_actions': result.pendingActions.length,
        'applied_actions': result.appliedActions.length,
      });

      return Response.ok(
        jsonEncode(result.toJson()),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'analysis_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// GET /api/tenants/{id}/ai-assistant/analyze/stream
  /// Stream AI analysis using Server-Sent Events (SSE)
  Future<Response> analyzeStream(Request request, String tenantId) async {
    final aiCheck = await _checkAiAccess(request, tenantId);
    if (aiCheck != null) return aiCheck;

    try {
      final params = request.url.queryParameters;

      final message = params['message'];
      if (message == null || message.isEmpty) {
        return Response(400,
            body: jsonEncode({
              'error': 'missing_message',
              'message': 'message query parameter is required',
            }),
            headers: {'content-type': 'application/json'});
      }

      final modeStr = params['mode'] ?? 'plan';
      final mode = AiAssistantMode.values.firstWhere(
        (m) => m.name == modeStr,
        orElse: () => AiAssistantMode.plan,
      );

      final sessionId = params['session_id'];
      final preferredModel = params['model'];

      // Get actor for audit
      final session = request.context['session'] as AuthSession?;
      String actor = 'unknown';
      if (session != null) {
        if (session.isApiKeySession && session.apiKeyId != null) {
          actor = 'apikey:${session.apiKeyId}';
        } else if (session.isSuperAdmin) {
          actor = 'super_admin';
        } else {
          actor = 'tenant:${session.tenantId}';
        }
      }

      // Create SSE stream controller
      final controller = StreamController<List<int>>();

      // Start streaming analysis in background
      _streamAnalysis(
        controller: controller,
        tenantId: tenantId,
        message: message,
        mode: mode,
        sessionId: sessionId,
        preferredModel: preferredModel,
        actor: actor,
      );

      // Return SSE response
      return Response.ok(
        controller.stream,
        headers: {
          'content-type': 'text/event-stream',
          'cache-control': 'no-cache',
          'connection': 'keep-alive',
          'access-control-allow-origin': '*',
        },
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'streaming_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// Helper to stream analysis events to SSE
  Future<void> _streamAnalysis({
    required StreamController<List<int>> controller,
    required String tenantId,
    required String message,
    required AiAssistantMode mode,
    String? sessionId,
    String? preferredModel,
    required String actor,
  }) async {
    try {
      await for (final event in aiService.analyzeStreaming(
        tenantId: tenantId,
        userMessage: message,
        mode: mode,
        sessionId: sessionId,
        preferredModel: preferredModel,
      )) {
        if (controller.isClosed) break;

        // Send SSE event
        final sseData = event.toSse();
        controller.add(utf8.encode(sseData));

        // If complete or error, log to history
        if (event.type == StreamEventType.complete) {
          await aiService.addToHistory(tenantId, {
            'type': 'analyze_streaming',
            'timestamp': DateTime.now().millisecondsSinceEpoch ~/ 1000,
            'actor': actor,
            'message': message,
            'mode': mode.name,
            'session_id': event.data['session_id'],
          });
        }
      }
    } catch (e) {
      // Send error event
      if (!controller.isClosed) {
        final errorEvent = StreamEvent(
          type: StreamEventType.error,
          data: {'error': e.toString()},
        );
        controller.add(utf8.encode(errorEvent.toSse()));
      }
    } finally {
      // Close the stream
      if (!controller.isClosed) {
        await controller.close();
      }
    }
  }

  /// POST /api/tenants/{id}/ai-assistant/apply
  /// Apply approved actions
  Future<Response> apply(Request request, String tenantId) async {
    final aiCheck = await _checkAiAccess(request, tenantId);
    if (aiCheck != null) return aiCheck;

    // Check write access
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      final applyRequest = ApplyRequest.fromJson(json);

      // Get actor for audit
      final session = request.context['session'] as AuthSession?;
      String actor = 'unknown';
      if (session != null) {
        if (session.isApiKeySession && session.apiKeyId != null) {
          actor = 'apikey:${session.apiKeyId}';
        } else if (session.isSuperAdmin) {
          actor = 'super_admin';
        } else if (session.userId != null) {
          actor = 'user:${session.userId}';
        } else {
          actor = 'tenant:${session.tenantId}';
        }
      }

      final result = await aiService.applyActions(
        tenantId: tenantId,
        actionIds: applyRequest.actionIds,
        actor: actor,
        sessionId: applyRequest.sessionId,
      );

      // Log to history
      await aiService.addToHistory(tenantId, {
        'type': 'apply',
        'timestamp': DateTime.now().millisecondsSinceEpoch ~/ 1000,
        'actor': actor,
        'action_ids': applyRequest.actionIds,
        'results': result.results.map((r) => r.toJson()).toList(),
      });

      return Response.ok(
        jsonEncode(result.toJson()),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'apply_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// GET /api/tenants/{id}/ai-assistant/history
  /// Get AI action history
  Future<Response> getHistory(Request request, String tenantId) async {
    final aiCheck = await _checkAiAccess(request, tenantId);
    if (aiCheck != null) return aiCheck;

    try {
      final params = request.url.queryParameters;
      final limit = int.tryParse(params['limit'] ?? '50') ?? 50;

      final history = await aiService.getHistory(tenantId, limit: limit);

      return Response.ok(
        jsonEncode({'history': history}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'history_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// GET /api/tenants/{id}/ai-assistant/settings
  /// Get AI assistant settings
  Future<Response> getSettings(Request request, String tenantId) async {
    final aiCheck = await _checkAiAccess(request, tenantId);
    if (aiCheck != null) return aiCheck;

    try {
      final settings = await aiService.getSettings(tenantId);

      return Response.ok(
        jsonEncode({
          ...settings.toJson(),
          'available': aiService.isAvailable,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'settings_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// PUT /api/tenants/{id}/ai-assistant/settings
  /// Update AI assistant settings
  Future<Response> updateSettings(Request request, String tenantId) async {
    final aiCheck = await _checkAiAccess(request, tenantId);
    if (aiCheck != null) return aiCheck;

    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      final settings = AiAssistantSettings.fromJson(json);
      await aiService.updateSettings(tenantId, settings);

      // Audit log
      final session = request.context['session'] as AuthSession?;
      String? actor;
      if (session != null) {
        if (session.isApiKeySession && session.apiKeyId != null) {
          actor = session.apiKeyId;
        } else {
          actor = session.isSuperAdmin ? 'super_admin' : session.tenantId;
        }
      }

      final entry = {
        'action': 'ai_assistant_settings_updated',
        'timestamp': DateTime.now().millisecondsSinceEpoch ~/ 1000,
        'actor': actor,
        'settings': settings.toJson(),
      };
      await redisService.lpush('fh:tenant:$tenantId:audit', jsonEncode(entry));
      await redisService.ltrim('fh:tenant:$tenantId:audit', 0, 99);

      return Response.ok(
        jsonEncode({
          'success': true,
          'settings': settings.toJson(),
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'settings_update_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// DELETE /api/tenants/{id}/ai-assistant/session
  /// Clear current AI session
  Future<Response> clearSession(Request request, String tenantId) async {
    final aiCheck = await _checkAiAccess(request, tenantId);
    if (aiCheck != null) return aiCheck;

    try {
      final params = request.url.queryParameters;
      final sessionId = params['session_id'];

      if (sessionId == null) {
        return Response(400,
            body: jsonEncode({
              'error': 'missing_session_id',
              'message': 'session_id query parameter is required',
            }),
            headers: {'content-type': 'application/json'});
      }

      await aiService.clearSession(tenantId, sessionId);

      return Response.ok(
        jsonEncode({'success': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'clear_session_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// GET /api/tenants/{id}/ai-assistant/context
  /// Get current WAF context (for debugging/preview)
  Future<Response> getContext(Request request, String tenantId) async {
    final aiCheck = await _checkAiAccess(request, tenantId);
    if (aiCheck != null) return aiCheck;

    try {
      final contextBuilder = AiContextBuilder(redisService);
      final context = await contextBuilder.build(tenantId);

      return Response.ok(
        jsonEncode(context),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'context_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// GET /api/ai-assistant/status (super-admin only)
  /// Check AI assistant configuration status
  Future<Response> getStatus(Request request) async {
    final superCheck = checkSuperAdmin(request);
    if (superCheck != null) return superCheck;

    return Response.ok(
      jsonEncode({
        'available': aiService.isAvailable,
        'model': aiService.claudeModel,
        'documentation_loaded':
            true, // AiDocumentationLoader.isLoaded would need to be checked
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST /api/tenants/{id}/ai-assistant/undo
  /// Undo an applied action
  Future<Response> undoAction(Request request, String tenantId) async {
    final aiCheck = await _checkAiAccess(request, tenantId);
    if (aiCheck != null) return aiCheck;

    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      final undoInfo = json['undo'] as Map<String, dynamic>?;
      if (undoInfo == null) {
        return Response(400,
            body: jsonEncode({
              'error': 'missing_undo_info',
              'message': 'undo object is required in request body',
            }),
            headers: {'content-type': 'application/json'});
      }

      // Get actor for audit
      final session = request.context['session'] as AuthSession?;
      String actor = 'unknown';
      if (session != null) {
        if (session.isApiKeySession && session.apiKeyId != null) {
          actor = 'apikey:${session.apiKeyId}';
        } else if (session.isSuperAdmin) {
          actor = 'super_admin';
        } else if (session.userId != null) {
          actor = 'user:${session.userId}';
        } else {
          actor = 'tenant:${session.tenantId}';
        }
      }

      final result = await aiService.undoAction(
        tenantId: tenantId,
        undoInfo: undoInfo,
        actor: actor,
      );

      // Log to history
      await aiService.addToHistory(tenantId, {
        'type': 'undo',
        'timestamp': DateTime.now().millisecondsSinceEpoch ~/ 1000,
        'actor': actor,
        'undo_tool': undoInfo['tool'],
        'success': result.success,
        if (result.error != null) 'error': result.error,
      });

      return Response.ok(
        jsonEncode(result.toJson()),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'undo_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  // ==================== Proactive Monitoring Endpoints ====================

  /// GET /api/tenants/{id}/ai-assistant/proactive/status
  /// Get proactive monitoring status
  Future<Response> getProactiveStatus(Request request, String tenantId) async {
    final aiCheck = await _checkAiAccess(request, tenantId);
    if (aiCheck != null) return aiCheck;

    try {
      final status = await proactiveService.getStatus(tenantId);

      return Response.ok(
        jsonEncode(status.toJson()),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'proactive_status_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// PUT /api/tenants/{id}/ai-assistant/proactive/settings
  /// Update proactive monitoring settings
  Future<Response> updateProactiveSettings(Request request, String tenantId) async {
    final aiCheck = await _checkAiAccess(request, tenantId);
    if (aiCheck != null) return aiCheck;

    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      await proactiveService.updateSettings(
        tenantId,
        enabled: json['enabled'] as bool?,
        frequency: json['frequency'] as String?,
      );

      // Audit log
      final session = request.context['session'] as AuthSession?;
      String? actor;
      if (session != null) {
        if (session.isApiKeySession && session.apiKeyId != null) {
          actor = session.apiKeyId;
        } else {
          actor = session.isSuperAdmin ? 'super_admin' : session.tenantId;
        }
      }

      final entry = {
        'action': 'ai_proactive_settings_updated',
        'timestamp': DateTime.now().millisecondsSinceEpoch ~/ 1000,
        'actor': actor,
        'settings': json,
      };
      await redisService.lpush('fh:tenant:$tenantId:audit', jsonEncode(entry));
      await redisService.ltrim('fh:tenant:$tenantId:audit', 0, 99);

      // Return updated status
      final status = await proactiveService.getStatus(tenantId);

      return Response.ok(
        jsonEncode({
          'success': true,
          'status': status.toJson(),
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'proactive_settings_update_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// POST /api/tenants/{id}/ai-assistant/proactive/trigger
  /// Trigger proactive analysis manually
  Future<Response> triggerProactiveAnalysis(Request request, String tenantId) async {
    final aiCheck = await _checkAiAccess(request, tenantId);
    if (aiCheck != null) return aiCheck;

    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final result = await proactiveService.analyzeTenant(tenantId);

      if (result == null) {
        return Response.ok(
          jsonEncode({
            'success': false,
            'message': 'Insufficient data for analysis (need at least 100 requests)',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      return Response.ok(
        jsonEncode({
          'success': true,
          'result': result.toJson(),
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'proactive_analysis_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// GET /api/tenants/{id}/ai-assistant/proactive/history
  /// Get proactive analysis history
  Future<Response> getProactiveHistory(Request request, String tenantId) async {
    final aiCheck = await _checkAiAccess(request, tenantId);
    if (aiCheck != null) return aiCheck;

    try {
      final params = request.url.queryParameters;
      final limit = int.tryParse(params['limit'] ?? '10') ?? 10;

      final history = await proactiveService.getHistory(tenantId, limit: limit);

      return Response.ok(
        jsonEncode({'history': history}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'proactive_history_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// GET /api/tenants/{id}/ai-assistant/sessions
  /// List all active sessions for a tenant
  Future<Response> listSessions(Request request, String tenantId) async {
    final aiCheck = await _checkAiAccess(request, tenantId);
    if (aiCheck != null) return aiCheck;

    try {
      final sessions = await aiService.listSessions(tenantId);

      return Response.ok(
        jsonEncode({'sessions': sessions}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'list_sessions_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// GET /api/tenants/{id}/ai-assistant/sessions/{sessionId}
  /// Get a specific session for restoring conversation
  Future<Response> getSession(Request request, String tenantId, String sessionId) async {
    final aiCheck = await _checkAiAccess(request, tenantId);
    if (aiCheck != null) return aiCheck;

    try {
      final session = await aiService.getSession(tenantId, sessionId);

      if (session == null) {
        return Response(404,
            body: jsonEncode({
              'error': 'session_not_found',
              'message': 'Session not found or expired',
            }),
            headers: {'content-type': 'application/json'});
      }

      return Response.ok(
        jsonEncode(session.toJson()),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'get_session_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// PUT /api/tenants/{id}/ai-assistant/sessions/{sessionId}/actions
  /// Update pending actions for a session (used when rejecting actions)
  Future<Response> updateSessionActions(
      Request request, String tenantId, String sessionId) async {
    // ignore: avoid_print
    print('[AI Handler] updateSessionActions: tenant=$tenantId, session=$sessionId');

    final aiCheck = await _checkAiAccess(request, tenantId);
    if (aiCheck != null) {
      // ignore: avoid_print
      print('[AI Handler] Access check failed');
      return aiCheck;
    }

    try {
      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;
      final pendingActions = data['pending_actions'] as List<dynamic>;

      // ignore: avoid_print
      print('[AI Handler] Updating to ${pendingActions.length} pending actions');

      await aiService.updateSessionActions(
        tenantId,
        sessionId,
        pendingActions.cast<Map<String, dynamic>>(),
      );

      // ignore: avoid_print
      print('[AI Handler] Update successful');

      return Response.ok(
        jsonEncode({'success': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      // ignore: avoid_print
      print('[AI Handler] Error: $e');
      return Response(500,
          body: jsonEncode({
            'error': 'update_session_actions_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  // ==================== Phase 3: Usage & Cost Tracking Endpoints ====================

  /// GET /api/tenants/{id}/ai-assistant/usage
  /// Get AI usage statistics for a tenant
  Future<Response> getUsageStats(Request request, String tenantId) async {
    final aiCheck = await _checkAiAccess(request, tenantId);
    if (aiCheck != null) return aiCheck;

    try {
      final params = request.url.queryParameters;
      final monthKey = params['month']; // Optional: 'YYYY-MM' format

      final stats = await aiService.getUsageStats(tenantId, monthKey: monthKey);

      return Response.ok(
        jsonEncode(stats.toJson()),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'usage_stats_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// GET /api/ai-assistant/usage/global
  /// Get global AI usage statistics (super-admin only)
  Future<Response> getGlobalUsageStats(Request request) async {
    final superAdminCheck = checkSuperAdmin(request);
    if (superAdminCheck != null) return superAdminCheck;

    // Check if AI service is configured
    if (!aiService.isAvailable) {
      return Response(503,
          body: jsonEncode({
            'error': 'ai_not_configured',
            'message': 'AI Assistant is not configured.',
          }),
          headers: {'content-type': 'application/json'});
    }

    try {
      final stats = await aiService.getGlobalUsageStats();

      return Response.ok(
        jsonEncode(stats.toJson()),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'global_usage_stats_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  // ==================== Phase 4: Model Routing Endpoints ====================

  /// GET /api/tenants/{id}/ai-assistant/model-routing
  /// Get model routing configuration
  Future<Response> getModelRouting(Request request, String tenantId) async {
    final aiCheck = await _checkAiAccess(request, tenantId);
    if (aiCheck != null) return aiCheck;

    try {
      final config = await aiService.getModelRoutingConfig(tenantId);

      return Response.ok(
        jsonEncode(config.toJson()),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'model_routing_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// PUT /api/tenants/{id}/ai-assistant/model-routing
  /// Update model routing configuration
  Future<Response> updateModelRouting(Request request, String tenantId) async {
    final aiCheck = await _checkAiAccess(request, tenantId);
    if (aiCheck != null) return aiCheck;

    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final config = ModelRoutingConfig.fromJson(json);

      await aiService.updateModelRoutingConfig(tenantId, config);

      // Audit log
      final session = request.context['session'] as AuthSession?;
      String? actor;
      if (session != null) {
        if (session.isApiKeySession && session.apiKeyId != null) {
          actor = session.apiKeyId;
        } else {
          actor = session.isSuperAdmin ? 'super_admin' : session.tenantId;
        }
      }

      final entry = {
        'action': 'ai_model_routing_updated',
        'timestamp': DateTime.now().millisecondsSinceEpoch ~/ 1000,
        'actor': actor,
        'config': config.toJson(),
      };
      await redisService.lpush('fh:tenant:$tenantId:audit', jsonEncode(entry));
      await redisService.ltrim('fh:tenant:$tenantId:audit', 0, 99);

      return Response.ok(
        jsonEncode({'success': true, 'config': config.toJson()}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'model_routing_update_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  // ==================== Phase 4: Feedback Learning Endpoints ====================

  /// POST /api/tenants/{id}/ai-assistant/feedback
  /// Record feedback on an AI suggestion
  Future<Response> recordFeedback(Request request, String tenantId) async {
    final aiCheck = await _checkAiAccess(request, tenantId);
    if (aiCheck != null) return aiCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      final actionId = json['action_id'] as String?;
      final tool = json['tool'] as String?;
      final outcome = json['outcome'] as String?;
      final modificationDetails = json['modification_details'] as String?;

      if (actionId == null || tool == null || outcome == null) {
        return Response(400,
            body: jsonEncode({
              'error': 'missing_fields',
              'message': 'action_id, tool, and outcome are required',
            }),
            headers: {'content-type': 'application/json'});
      }

      final validOutcomes = ['accepted', 'rejected', 'modified'];
      if (!validOutcomes.contains(outcome)) {
        return Response(400,
            body: jsonEncode({
              'error': 'invalid_outcome',
              'message': 'outcome must be one of: ${validOutcomes.join(", ")}',
            }),
            headers: {'content-type': 'application/json'});
      }

      await aiService.recordFeedback(
        tenantId: tenantId,
        actionId: actionId,
        tool: tool,
        outcome: outcome,
        modificationDetails: modificationDetails,
      );

      return Response.ok(
        jsonEncode({'success': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'feedback_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// GET /api/tenants/{id}/ai-assistant/feedback/stats
  /// Get feedback statistics for a tenant
  Future<Response> getFeedbackStats(Request request, String tenantId) async {
    final aiCheck = await _checkAiAccess(request, tenantId);
    if (aiCheck != null) return aiCheck;

    try {
      final stats = await aiService.getFeedbackStats(tenantId);

      return Response.ok(
        jsonEncode(stats.toJson()),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'feedback_stats_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// GET /api/ai-assistant/feedback/global
  /// Get global feedback statistics (super-admin only)
  Future<Response> getGlobalFeedbackStats(Request request) async {
    final superAdminCheck = checkSuperAdmin(request);
    if (superAdminCheck != null) return superAdminCheck;

    if (!aiService.isAvailable) {
      return Response(503,
          body: jsonEncode({
            'error': 'ai_not_configured',
            'message': 'AI Assistant is not configured.',
          }),
          headers: {'content-type': 'application/json'});
    }

    try {
      final stats = await aiService.getGlobalFeedbackStats();

      return Response.ok(
        jsonEncode(stats.toJson()),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'global_feedback_stats_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// GET /api/tenants/{id}/ai-assistant/feedback/recent
  /// Get recent feedback events
  Future<Response> getRecentFeedback(Request request, String tenantId) async {
    final aiCheck = await _checkAiAccess(request, tenantId);
    if (aiCheck != null) return aiCheck;

    try {
      final params = request.url.queryParameters;
      final limit = int.tryParse(params['limit'] ?? '50') ?? 50;

      final feedback = await aiService.getRecentFeedback(tenantId, limit: limit);

      return Response.ok(
        jsonEncode({'feedback': feedback.map((f) => f.toJson()).toList()}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'recent_feedback_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  // ==================== Admin API Key Settings (Super-Admin Only) ====================

  /// GET /api/admin/ai/settings
  /// Get AI admin settings including API key status (super-admin only)
  Future<Response> getAiAdminSettings(Request request) async {
    final superCheck = checkSuperAdmin(request);
    if (superCheck != null) return superCheck;

    try {
      final hasKey = aiService.isAvailable;
      final preview = aiService.getApiKeyPreview();
      final updatedAt = await redisService.get('fh:config:ai:updated_at');

      return Response.ok(
        jsonEncode({
          'has_api_key': hasKey,
          'api_key_preview': preview,
          'available': hasKey,
          'model': aiService.claudeModel,
          'updated_at': updatedAt != null ? int.tryParse(updatedAt) : null,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'ai_admin_settings_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// PUT /api/admin/ai/settings
  /// Update AI admin settings including API key (super-admin only)
  Future<Response> updateAiAdminSettings(Request request) async {
    final superCheck = checkSuperAdmin(request);
    if (superCheck != null) return superCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final apiKey = json['api_key'] as String?;

      if (apiKey != null && apiKey.isNotEmpty) {
        // Validate format - Claude API keys start with sk-ant-
        if (!apiKey.startsWith('sk-ant-')) {
          return Response(400,
              body: jsonEncode({
                'error': 'invalid_api_key',
                'message': 'API key must start with sk-ant-',
              }),
              headers: {'content-type': 'application/json'});
        }

        // Store in Redis
        await redisService.set('fh:config:ai:api_key', apiKey);
        await redisService.set('fh:config:ai:updated_at',
            DateTime.now().millisecondsSinceEpoch.toString());

        // Refresh the service
        await aiService.refreshApiKey();

        // Audit log
        final session = request.context['session'] as AuthSession?;
        final actor = session?.isSuperAdmin == true ? 'super_admin' : 'unknown';

        final entry = {
          'action': 'ai_api_key_updated',
          'timestamp': DateTime.now().millisecondsSinceEpoch ~/ 1000,
          'actor': actor,
        };
        await redisService.lpush('fh:tenant:default:audit', jsonEncode(entry));
        await redisService.ltrim('fh:tenant:default:audit', 0, 99);
      }

      return Response.ok(
        jsonEncode({'success': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'ai_admin_settings_update_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }
}
