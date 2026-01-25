import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth_provider.dart';
import '../services/api_client.dart';

/// AI Assistant operation modes
enum AiAssistantMode {
  plan, // Analyze and suggest changes, but don't apply
  ask, // Propose each change and wait for confirmation
  auto, // Analyze and apply changes automatically
}

extension AiAssistantModeExtension on AiAssistantMode {
  String get displayName => switch (this) {
        AiAssistantMode.plan => 'Plan',
        AiAssistantMode.ask => 'Ask',
        AiAssistantMode.auto => 'Auto',
      };

  String get description => switch (this) {
        AiAssistantMode.plan =>
            'AI analyzes and suggests changes. You review and approve each action before it\'s applied.',
        AiAssistantMode.ask =>
            'AI proposes each change individually and waits for your confirmation.',
        AiAssistantMode.auto =>
            'AI analyzes and applies changes automatically. Use with caution.',
      };
}

/// A message in the conversation
class ChatMessage {
  final String role;
  final String content;
  final DateTime timestamp;
  final List<PendingAction>? actions;

  ChatMessage({
    required this.role,
    required this.content,
    required this.timestamp,
    this.actions,
  });

  factory ChatMessage.user(String content) => ChatMessage(
        role: 'user',
        content: content,
        timestamp: DateTime.now(),
      );

  factory ChatMessage.assistant(String content, {List<PendingAction>? actions}) =>
      ChatMessage(
        role: 'assistant',
        content: content,
        timestamp: DateTime.now(),
        actions: actions,
      );

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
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

  Map<String, dynamic> toJson() => {
        'role': role,
        'content': content,
        'timestamp': timestamp.millisecondsSinceEpoch,
        if (actions != null) 'actions': actions!.map((a) => a.toJson()).toList(),
      };
}

/// A pending action proposed by the AI
class PendingAction {
  final String id;
  final String tool;
  final Map<String, dynamic> parameters;
  final String reason;
  final String? impact;
  bool applied;

  PendingAction({
    required this.id,
    required this.tool,
    required this.parameters,
    required this.reason,
    this.impact,
    this.applied = false,
  });

  factory PendingAction.fromJson(Map<String, dynamic> json) => PendingAction(
        id: json['id'] as String,
        tool: json['tool'] as String,
        parameters: json['parameters'] as Map<String, dynamic>,
        reason: json['reason'] as String,
        impact: json['impact'] as String?,
        applied: json['applied'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'tool': tool,
        'parameters': parameters,
        'reason': reason,
        if (impact != null) 'impact': impact,
        'applied': applied,
      };

  /// Generate a content-based key for deduplication (tool + sorted parameters)
  String get contentKey {
    final sortedParams = Map.fromEntries(
      parameters.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
    );
    return '$tool:${sortedParams.toString()}';
  }

  /// Get a human-readable description of the action
  String get description {
    switch (tool) {
      case 'apply_preset':
        return 'Apply ${parameters['preset_id']} preset';
      case 'exclude_rule':
        return 'Exclude rule ${parameters['rule_id']}';
      case 'include_rule':
        return 'Include rule ${parameters['rule_id']}';
      case 'add_path_whitelist':
        return 'Whitelist path ${parameters['path_pattern']}';
      case 'update_threshold':
        return 'Set threshold to ${parameters['new_threshold']}';
      case 'update_paranoia_level':
        return 'Set paranoia level to ${parameters['level']}';
      case 'update_mode':
        return 'Set WAF mode to ${parameters['mode']}';
      case 'toggle_category':
        final enabled = parameters['enabled'] as bool;
        return '${enabled ? 'Enable' : 'Disable'} category ${parameters['category']}';
      case 'block_ip':
        return 'Block IP ${parameters['ip']} for ${parameters['duration_hours']}h';
      case 'update_trust_config':
        return 'Update trust system configuration';
      default:
        return tool;
    }
  }
}

/// Result of applying an action
class ActionResult {
  final String actionId;
  final bool success;
  final String? message;
  final String? error;

  ActionResult({
    required this.actionId,
    required this.success,
    this.message,
    this.error,
  });

  factory ActionResult.fromJson(Map<String, dynamic> json) => ActionResult(
        actionId: json['action_id'] as String,
        success: json['success'] as bool,
        message: json['message'] as String?,
        error: json['error'] as String?,
      );
}

/// AI analysis result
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

  factory AiAnalysis.fromJson(Map<String, dynamic> json) => AiAnalysis(
        healthScore: json['health_score'] as int?,
        falsePositiveEstimate: json['false_positive_estimate'] as String?,
        detectedApplication: json['detected_application'] as String?,
        topIssues: json['top_issues'] != null
            ? (json['top_issues'] as List).cast<String>()
            : null,
      );
}

/// Available Claude models for the AI assistant
class AiModel {
  final String id;
  final String displayName;
  final String description;

  const AiModel({
    required this.id,
    required this.displayName,
    required this.description,
  });

  static const sonnet = AiModel(
    id: 'claude-sonnet-4-20250514',
    displayName: 'Claude Sonnet 4',
    description: 'Fast and efficient',
  );

  static const opus = AiModel(
    id: 'claude-opus-4-5-20251101',
    displayName: 'Claude Opus 4.5',
    description: 'Most capable',
  );

  static const List<AiModel> availableModels = [sonnet, opus];

  static AiModel fromId(String id) {
    return availableModels.firstWhere(
      (m) => m.id == id,
      orElse: () => sonnet,
    );
  }
}

/// State for the AI assistant
class AiAssistantState {
  final AiAssistantMode mode;
  final List<ChatMessage> messages;
  final List<PendingAction> pendingActions;
  final bool isLoading;
  final bool isLoadingSettings;
  final String? error;
  final String? sessionId;
  final AiAnalysis? lastAnalysis;
  final bool isAvailable;
  final bool hasApiKey;
  final String? apiKeyPreview;
  final AiModel selectedModel;
  final bool wasSessionRestored;

  const AiAssistantState({
    this.mode = AiAssistantMode.ask,
    this.messages = const [],
    this.pendingActions = const [],
    this.isLoading = false,
    this.isLoadingSettings = true,
    this.error,
    this.sessionId,
    this.lastAnalysis,
    this.isAvailable = false,
    this.hasApiKey = false,
    this.apiKeyPreview,
    this.selectedModel = AiModel.sonnet,
    this.wasSessionRestored = false,
  });

  AiAssistantState copyWith({
    AiAssistantMode? mode,
    List<ChatMessage>? messages,
    List<PendingAction>? pendingActions,
    bool? isLoading,
    bool? isLoadingSettings,
    String? error,
    String? sessionId,
    AiAnalysis? lastAnalysis,
    bool? isAvailable,
    bool? hasApiKey,
    String? apiKeyPreview,
    AiModel? selectedModel,
    bool? wasSessionRestored,
  }) {
    return AiAssistantState(
      mode: mode ?? this.mode,
      messages: messages ?? this.messages,
      pendingActions: pendingActions ?? this.pendingActions,
      isLoading: isLoading ?? this.isLoading,
      isLoadingSettings: isLoadingSettings ?? this.isLoadingSettings,
      error: error,
      sessionId: sessionId ?? this.sessionId,
      lastAnalysis: lastAnalysis ?? this.lastAnalysis,
      isAvailable: isAvailable ?? this.isAvailable,
      hasApiKey: hasApiKey ?? this.hasApiKey,
      apiKeyPreview: apiKeyPreview ?? this.apiKeyPreview,
      selectedModel: selectedModel ?? this.selectedModel,
      wasSessionRestored: wasSessionRestored ?? this.wasSessionRestored,
    );
  }
}

/// Notifier for AI assistant state
class AiAssistantNotifier extends StateNotifier<AiAssistantState> {
  final ApiClient api;
  final String tenantId;

  AiAssistantNotifier({required this.api, required this.tenantId})
      : super(const AiAssistantState());

  /// Load initial settings and optionally restore last session
  Future<void> loadSettings({bool restoreSession = true}) async {
    try {
      final response = await api.aiAssistantGetSettings(tenantId);

      final modeStr = response['mode'] as String? ?? 'plan';
      final mode = AiAssistantMode.values.firstWhere(
        (m) => m.name == modeStr,
        orElse: () => AiAssistantMode.plan,
      );
      final available = response['available'] as bool? ?? false;

      state = state.copyWith(
        mode: mode,
        isAvailable: available,
      );

      // Only restore last session if we don't already have messages loaded
      // This prevents re-populating actions when navigating away and back
      if (restoreSession && available && state.messages.isEmpty) {
        await restoreLastSession();
      }
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Restore the most recent session if one exists
  Future<bool> restoreLastSession() async {
    try {
      // List sessions (sorted by last_activity, newest first)
      final response = await api.aiAssistantListSessions(tenantId);
      final sessions = response['sessions'] as List? ?? [];

      if (sessions.isEmpty) return false;

      final mostRecent = sessions.first as Map<String, dynamic>;
      final sessionId = mostRecent['id'] as String?;
      if (sessionId == null) return false;

      // Fetch full session data
      final sessionData = await api.aiAssistantGetSession(tenantId, sessionId);

      final messages = (sessionData['messages'] as List?)
          ?.map((m) => ChatMessage.fromJson(m as Map<String, dynamic>))
          .toList() ?? [];

      final rawPendingActions = (sessionData['pending_actions'] as List?)
          ?.map((a) => PendingAction.fromJson(a as Map<String, dynamic>))
          .toList() ?? [];

      // Deduplicate actions from saved session (may contain duplicates)
      final pendingActions = _deduplicateActions(rawPendingActions);

      if (messages.isEmpty) return false;

      state = state.copyWith(
        sessionId: sessionId,
        messages: messages,
        pendingActions: pendingActions,
        wasSessionRestored: true,
      );

      return true;
    } catch (e) {
      // Silently fail - don't interrupt UX if restore fails
      return false;
    }
  }

  /// Load admin settings including API key status (super-admin only)
  Future<void> loadAdminSettings() async {
    try {
      final response = await api.getAiAdminSettings();

      final hasKey = response['has_api_key'] as bool? ?? false;
      final preview = response['api_key_preview'] as String?;
      final available = response['available'] as bool? ?? false;

      state = state.copyWith(
        hasApiKey: hasKey,
        apiKeyPreview: preview,
        isAvailable: available,
        isLoadingSettings: false,
      );
    } catch (e) {
      // Mark loading complete even on error
      state = state.copyWith(isLoadingSettings: false);
    }
  }

  /// Update API key (super-admin only)
  Future<bool> updateApiKey(String apiKey) async {
    try {
      await api.updateAiAdminSettings(apiKey: apiKey);
      await loadAdminSettings(); // Refresh state
      await loadSettings(); // Refresh availability
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  /// Set the operation mode
  Future<void> setMode(AiAssistantMode mode) async {
    try {
      await api.aiAssistantUpdateSettings(tenantId, mode: mode.name);
      state = state.copyWith(mode: mode);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Set the AI model
  void setModel(AiModel model) {
    state = state.copyWith(selectedModel: model);
  }

  /// Send a message to the AI assistant
  /// Optionally include screen context for focused analysis
  Future<void> sendMessage(String message, {Map<String, dynamic>? screenContext}) async {
    if (message.trim().isEmpty) return;

    state = state.copyWith(
      isLoading: true,
      error: null,
      messages: [
        ...state.messages,
        ChatMessage.user(message),
      ],
    );

    try {
      final response = await api.aiAssistantAnalyze(
        tenantId,
        message: message,
        mode: state.mode.name,
        sessionId: state.sessionId,
        history: state.messages.map((m) => m.toJson()).toList(),
        model: state.selectedModel.id,
        screenContext: screenContext,
      );

      final sessionId = response['session_id'] as String?;
      final responseMessage = response['message'] as String? ?? 'No response';
      final rawPendingActions = (response['pending_actions'] as List?)
              ?.map((a) => PendingAction.fromJson(a as Map<String, dynamic>))
              .toList() ??
          [];
      // Note: applied_actions is handled server-side in auto mode

      // Deduplicate actions from the response itself (server may return duplicates)
      final pendingActions = _deduplicateActions(rawPendingActions);

      AiAnalysis? analysis;
      if (response['analysis'] != null) {
        analysis =
            AiAnalysis.fromJson(response['analysis'] as Map<String, dynamic>);
      }

      // Create assistant message
      final assistantMessage = ChatMessage.assistant(
        responseMessage,
        actions: pendingActions,
      );

      // Merge new actions with existing unapplied actions
      // Server returns only new actions from this turn, so we need to preserve existing ones
      // Deduplicate by content (tool + parameters) to avoid showing the same action twice
      final existingUnapplied = state.pendingActions.where((a) => !a.applied).toList();
      final newContentKeys = pendingActions.map((a) => a.contentKey).toSet();
      // Keep existing actions that aren't duplicates of new actions (by content, not just ID)
      final preserved = existingUnapplied.where((a) => !newContentKeys.contains(a.contentKey)).toList();
      final mergedActions = [...preserved, ...pendingActions];

      // Note: In auto mode, applied actions are already reflected in the response message

      state = state.copyWith(
        isLoading: false,
        sessionId: sessionId,
        messages: [...state.messages, assistantMessage],
        pendingActions: mergedActions,
        lastAnalysis: analysis,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
    }
  }

  /// Apply a single pending action
  Future<void> applyAction(PendingAction action) async {
    if (state.sessionId == null) return;

    state = state.copyWith(isLoading: true, error: null);

    try {
      final response = await api.aiAssistantApply(
        tenantId,
        actionIds: [action.id],
        sessionId: state.sessionId,
      );

      final results = (response['results'] as List?)
              ?.map((r) => ActionResult.fromJson(r as Map<String, dynamic>))
              .toList() ??
          [];

      if (results.isNotEmpty && results.first.success) {
        // Mark action as applied
        final updatedActions = state.pendingActions.map((a) {
          if (a.id == action.id) {
            return PendingAction(
              id: a.id,
              tool: a.tool,
              parameters: a.parameters,
              reason: a.reason,
              impact: a.impact,
              applied: true,
            );
          }
          return a;
        }).toList();

        // Add confirmation message
        final confirmMessage = ChatMessage.assistant(
          '✓ Applied: ${action.description}\n\n${results.first.message ?? ""}',
        );

        state = state.copyWith(
          isLoading: false,
          pendingActions: updatedActions,
          messages: [...state.messages, confirmMessage],
        );
      } else {
        final errorMsg = results.isNotEmpty
            ? results.first.error ?? 'Unknown error'
            : 'No result returned';
        state = state.copyWith(
          isLoading: false,
          error: errorMsg,
        );
      }
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
    }
  }

  /// Apply all pending actions
  Future<void> applyAllActions() async {
    if (state.sessionId == null || state.pendingActions.isEmpty) return;

    final unappliedActions =
        state.pendingActions.where((a) => !a.applied).toList();
    if (unappliedActions.isEmpty) return;

    state = state.copyWith(isLoading: true, error: null);

    try {
      final response = await api.aiAssistantApply(
        tenantId,
        actionIds: unappliedActions.map((a) => a.id).toList(),
        sessionId: state.sessionId,
      );

      final results = (response['results'] as List?)
              ?.map((r) => ActionResult.fromJson(r as Map<String, dynamic>))
              .toList() ??
          [];

      // Mark successful actions as applied
      final successIds = results
          .where((r) => r.success)
          .map((r) => r.actionId)
          .toSet();

      final updatedActions = state.pendingActions.map((a) {
        if (successIds.contains(a.id)) {
          return PendingAction(
            id: a.id,
            tool: a.tool,
            parameters: a.parameters,
            reason: a.reason,
            impact: a.impact,
            applied: true,
          );
        }
        return a;
      }).toList();

      // Build summary message
      final successCount = results.where((r) => r.success).length;
      final failCount = results.where((r) => !r.success).length;

      final summary = StringBuffer();
      if (successCount > 0) {
        summary.writeln('✓ Applied $successCount action(s) successfully');
      }
      if (failCount > 0) {
        summary.writeln('✗ Failed to apply $failCount action(s)');
        for (final result in results.where((r) => !r.success)) {
          summary.writeln('  - ${result.error}');
        }
      }

      final summaryMessage = ChatMessage.assistant(summary.toString());

      state = state.copyWith(
        isLoading: false,
        pendingActions: updatedActions,
        messages: [...state.messages, summaryMessage],
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
    }
  }

  /// Reject a pending action (remove from list and persist)
  Future<void> rejectAction(PendingAction action) async {
    final updatedActions =
        state.pendingActions.where((a) => a.id != action.id).toList();
    state = state.copyWith(pendingActions: updatedActions);

    // Persist the change to Redis
    if (state.sessionId != null) {
      try {
        await api.aiAssistantUpdateSessionActions(
          tenantId,
          state.sessionId!,
          updatedActions.map((a) => a.toJson()).toList(),
        );
      } catch (_) {
        // Ignore errors - local state is already updated
      }
    }
  }

  /// Reject all pending actions
  Future<void> rejectAllActions() async {
    // ignore: avoid_print
    print('[AI Provider] rejectAllActions: sessionId=${state.sessionId}, pendingCount=${state.pendingActions.length}');

    state = state.copyWith(pendingActions: []);

    // Persist the change to Redis
    if (state.sessionId != null) {
      try {
        // ignore: avoid_print
        print('[AI Provider] Calling API to update session actions to empty list');
        await api.aiAssistantUpdateSessionActions(
          tenantId,
          state.sessionId!,
          [],
        );
        // ignore: avoid_print
        print('[AI Provider] API call completed successfully');
      } catch (e) {
        // ignore: avoid_print
        print('[AI Provider] API call failed: $e');
      }
    } else {
      // ignore: avoid_print
      print('[AI Provider] No session ID, skipping API call');
    }
  }

  /// Clear the conversation
  Future<void> clearSession() async {
    if (state.sessionId != null) {
      try {
        await api.aiAssistantClearSession(tenantId, state.sessionId!);
      } catch (_) {
        // Ignore errors when clearing
      }
    }

    // Reset session-related state but preserve settings (isAvailable, hasApiKey, etc.)
    state = state.copyWith(
      sessionId: null,
      messages: [],
      pendingActions: [],
      isLoading: false,
      error: null,
      lastAnalysis: null,
      wasSessionRestored: false,
    );
  }

  /// Load a specific session by ID (for history navigation)
  Future<void> loadSession(String sessionId) async {
    try {
      state = state.copyWith(isLoading: true, error: null);

      final sessionData = await api.aiAssistantGetSession(tenantId, sessionId);

      final messages = (sessionData['messages'] as List?)
              ?.map((m) => ChatMessage.fromJson(m as Map<String, dynamic>))
              .toList() ??
          [];

      final pendingActions = (sessionData['pending_actions'] as List?)
              ?.map((a) => PendingAction.fromJson(a as Map<String, dynamic>))
              .toList() ??
          [];

      state = state.copyWith(
        sessionId: sessionId,
        messages: messages,
        pendingActions: pendingActions,
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(
        error: 'Failed to load session: $e',
        isLoading: false,
      );
    }
  }

  /// Delete a session from history (without loading it)
  Future<void> deleteSession(String sessionId) async {
    try {
      await api.aiAssistantClearSession(tenantId, sessionId);
    } catch (_) {
      // Ignore errors when deleting
    }
  }

  /// Deduplicate actions by content (tool + parameters), keeping the first occurrence
  List<PendingAction> _deduplicateActions(List<PendingAction> actions) {
    final seen = <String>{};
    final result = <PendingAction>[];
    for (final action in actions) {
      if (!seen.contains(action.contentKey)) {
        seen.add(action.contentKey);
        result.add(action);
      }
    }
    return result;
  }

  /// Clear error
  void clearError() {
    state = state.copyWith(error: null);
  }

  /// Acknowledge that the session restore notification was shown
  void acknowledgeSessionRestore() {
    state = state.copyWith(wasSessionRestored: false);
  }

  /// Request the AI to generate actionable recommendations from the conversation
  Future<void> generateActions() async {
    if (state.messages.isEmpty) return;

    state = state.copyWith(isLoading: true, error: null);

    // Add a user message requesting actions
    // Use explicit instructions to generate multiple pending actions at once
    final requestMessage = ChatMessage.user(
      'Based on our conversation, generate ALL recommended configuration changes as pending actions. '
      'Create multiple tool calls in a single response for each recommendation you have. '
      'Do NOT apply them automatically - create them as pending actions for me to review and apply.',
    );

    state = state.copyWith(
      messages: [...state.messages, requestMessage],
    );

    try {
      // Always use supervised mode for generateActions so actions are queued, not auto-applied
      final response = await api.aiAssistantAnalyze(
        tenantId,
        message: requestMessage.content,
        mode: 'supervised',  // Force supervised mode to queue actions for review
        sessionId: state.sessionId,
        history: state.messages.map((m) => m.toJson()).toList(),
        model: state.selectedModel.id,
      );

      final sessionId = response['session_id'] as String?;
      final responseMessage = response['message'] as String? ?? 'No response';
      final rawPendingActions = (response['pending_actions'] as List?)
              ?.map((a) => PendingAction.fromJson(a as Map<String, dynamic>))
              .toList() ??
          [];

      // Deduplicate actions from the response itself (server may return duplicates)
      final pendingActions = _deduplicateActions(rawPendingActions);

      final assistantMessage = ChatMessage.assistant(
        responseMessage,
        actions: pendingActions,
      );

      // Merge new actions with existing unapplied actions
      // Server returns only new actions from this turn, so we need to preserve existing ones
      // Deduplicate by content (tool + parameters) to avoid showing the same action twice
      final existingUnapplied = state.pendingActions.where((a) => !a.applied).toList();
      final newContentKeys = pendingActions.map((a) => a.contentKey).toSet();
      // Keep existing actions that aren't duplicates of new actions (by content, not just ID)
      final preserved = existingUnapplied.where((a) => !newContentKeys.contains(a.contentKey)).toList();
      final mergedActions = [...preserved, ...pendingActions];

      state = state.copyWith(
        isLoading: false,
        sessionId: sessionId,
        messages: [...state.messages, assistantMessage],
        pendingActions: mergedActions,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
    }
  }
}

/// Provider for AI assistant state
final aiAssistantProvider = StateNotifierProvider.family<AiAssistantNotifier,
    AiAssistantState, String>(
  (ref, tenantId) {
    final api = ref.watch(apiClientProvider);
    return AiAssistantNotifier(api: api, tenantId: tenantId);
  },
);
