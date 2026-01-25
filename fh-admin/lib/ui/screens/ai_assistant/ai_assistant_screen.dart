import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/ai_assistant_provider.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/license_provider.dart';
import '../../../providers/tenant_provider.dart';
import '../../../services/api_client.dart';
import '../../theme/app_theme.dart';
import 'alerts_tab.dart';
import 'widgets/message_bubble.dart';
import 'widgets/action_card.dart';
import 'widgets/thinking_indicator.dart';

/// AI Assistant screen - Full-page chat interface for WAF configuration help.
///
/// Professional+ tier feature that provides:
/// - Three operation modes: Plan (default), Ask, Auto
/// - Chat-based interaction with Claude AI
/// - Pending actions panel for reviewing/applying recommendations
/// - Health score visualization from proactive analysis
class AiAssistantScreen extends ConsumerStatefulWidget {
  const AiAssistantScreen({super.key});

  @override
  ConsumerState<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends ConsumerState<AiAssistantScreen>
    with SingleTickerProviderStateMixin {
  final _messageController = TextEditingController();
  final _apiKeyController = TextEditingController();
  final _scrollController = ScrollController();
  final _focusNode = FocusNode();
  bool _isSavingApiKey = false;

  // Tab controller for Chat/Alerts tabs
  late TabController _tabController;

  // Tenant selector for super-admins (null uses default logic)
  String? _selectedTenantId;

  // Prompt history for up/down arrow navigation
  final List<String> _promptHistory = [];
  int _historyIndex = -1;
  String _currentInput = ''; // Stores current input when navigating history

  /// Parse raw API error into user-friendly message
  String _parseErrorMessage(String rawError) {
    // Common Anthropic API error patterns
    if (rawError.contains('401') || rawError.contains('authentication')) {
      return 'Invalid API key. Please check your Anthropic API key in settings.';
    }
    if (rawError.contains('402') || rawError.contains('credit balance')) {
      return 'Insufficient API credits. Please add credits to your Anthropic account.';
    }
    if (rawError.contains('404') || rawError.contains('not_found')) {
      return 'Model not found. This may be a configuration issue. Please try again.';
    }
    if (rawError.contains('429') || rawError.contains('rate_limit')) {
      return 'Rate limit exceeded after retries. Please wait 30 seconds and try again.';
    }
    if (rawError.contains('overloaded') || rawError.contains('529')) {
      return 'Claude is currently overloaded after retries. Please try again in a minute.';
    }
    if (rawError.contains('500') || rawError.contains('internal')) {
      return 'Anthropic API encountered an error. Please try again.';
    }
    if (rawError.contains('timeout') || rawError.contains('Timeout')) {
      return 'Request timed out. Please try again.';
    }
    if (rawError.contains('connection') || rawError.contains('Connection')) {
      return 'Unable to connect to the AI service. Please check your connection.';
    }

    // Try to extract message from JSON error response
    final messageMatch = RegExp(r'"message"\s*:\s*"([^"]+)"').firstMatch(rawError);
    if (messageMatch != null) {
      return messageMatch.group(1) ?? rawError;
    }

    // Clean up generic "Exception:" prefix
    if (rawError.startsWith('Exception:')) {
      return rawError.substring(10).trim();
    }

    // Return cleaned version of original error
    return rawError.length > 200 ? '${rawError.substring(0, 200)}...' : rawError;
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initialize();
    });
  }

  void _initialize() {
    final authState = ref.read(authProvider);

    // For super-admins, load tenant list and default to 'default' tenant
    if (authState.isSuperAdmin) {
      _selectedTenantId = 'default';
      ref.read(tenantListProvider.notifier).loadTenants();
      ref.read(aiAssistantProvider('default').notifier).loadSettings();
      ref.read(aiAssistantProvider('default').notifier).loadAdminSettings();
    } else if (authState.tenantId != null) {
      // For tenant users, use their tenant
      ref.read(aiAssistantProvider(authState.tenantId!).notifier).loadSettings();
      ref.read(aiAssistantProvider(authState.tenantId!).notifier).loadAdminSettings();
    }

    // Scroll to bottom after initial render if there are existing messages
    // This handles returning to the view after navigating away
    Future.delayed(const Duration(milliseconds: 100), () {
      if (mounted) {
        _scrollToBottom();
      }
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    _messageController.dispose();
    _apiKeyController.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _sendMessage(String tenantId, String message) {
    if (message.trim().isEmpty) return;

    // Add to prompt history (avoid duplicates of the last entry)
    final trimmedMessage = message.trim();
    if (_promptHistory.isEmpty || _promptHistory.last != trimmedMessage) {
      _promptHistory.add(trimmedMessage);
    }
    // Reset history navigation
    _historyIndex = -1;
    _currentInput = '';

    ref.read(aiAssistantProvider(tenantId).notifier).sendMessage(message);
    _messageController.clear();
    _scrollToBottom();
  }

  /// Navigate through prompt history with up/down arrows
  void _navigateHistory(bool up) {
    if (_promptHistory.isEmpty) return;

    if (up) {
      // Going up (older)
      if (_historyIndex == -1) {
        // Save current input before navigating
        _currentInput = _messageController.text;
        _historyIndex = _promptHistory.length - 1;
      } else if (_historyIndex > 0) {
        _historyIndex--;
      }
      _messageController.text = _promptHistory[_historyIndex];
      _messageController.selection = TextSelection.fromPosition(
        TextPosition(offset: _messageController.text.length),
      );
    } else {
      // Going down (newer)
      if (_historyIndex == -1) return; // Already at current input

      if (_historyIndex < _promptHistory.length - 1) {
        _historyIndex++;
        _messageController.text = _promptHistory[_historyIndex];
      } else {
        // Return to current input
        _historyIndex = -1;
        _messageController.text = _currentInput;
      }
      _messageController.selection = TextSelection.fromPosition(
        TextPosition(offset: _messageController.text.length),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final licenseState = ref.watch(licenseProvider);
    // Super-admins use selected tenant, tenant users use their own tenant
    final tenantId = authState.isSuperAdmin
        ? (_selectedTenantId ?? 'default')
        : authState.tenantId;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Wait for license to load before checking tier
    // tier == null means not yet loaded (different from 'free' tier)
    if (licenseState.isLoading || licenseState.tier == null) {
      return Scaffold(
        backgroundColor: isDark ? AppTheme.darkBg : AppTheme.lightBg,
        body: const Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    // Check tier access (Professional+ required)
    final tier = licenseState.tier;
    final hasAccess = ['professional', 'business', 'agency'].contains(tier);

    if (!hasAccess) {
      return _buildUpgradePrompt(context, isDark);
    }

    if (tenantId == null) {
      return _buildNoTenantError(context, isDark);
    }

    final state = ref.watch(aiAssistantProvider(tenantId));

    // Show loading while settings are being loaded (super-admin only)
    if (authState.isSuperAdmin && state.isLoadingSettings) {
      return Scaffold(
        backgroundColor: isDark ? AppTheme.darkBg : AppTheme.lightBg,
        body: const Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    // Listen for state changes
    ref.listen<AiAssistantState>(
      aiAssistantProvider(tenantId),
      (previous, next) {
        // Scroll to bottom when messages change or loading state changes
        if (previous != null &&
            (previous.messages.length != next.messages.length ||
             previous.isLoading != next.isLoading)) {
          _scrollToBottom();
        }

        // Acknowledge session restoration silently (no snackbar)
        if (next.wasSessionRestored &&
            (previous == null || !previous.wasSessionRestored)) {
          ref.read(aiAssistantProvider(tenantId).notifier).acknowledgeSessionRestore();
          _scrollToBottom();
        }
      },
    );

    // Show API key setup view if not available AND user is super-admin
    if (!state.isAvailable && authState.isSuperAdmin) {
      return Scaffold(
        backgroundColor: isDark ? AppTheme.darkBg : AppTheme.lightBg,
        body: Column(
          children: [
            _buildHeader(context, tenantId, state, isDark),
            // API key banner for super-admin
            _buildApiKeyBanner(context, tenantId, state, isDark),
            Expanded(child: _buildNoApiKeyView(context, tenantId, isDark)),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: isDark ? AppTheme.darkBg : AppTheme.lightBg,
      body: Column(
        children: [
          // Header with tabs
          _buildHeader(context, tenantId, state, isDark),

          // API key banner for super-admin (when key is configured) - only on Chat tab
          if (authState.isSuperAdmin && _tabController.index == 0)
            _buildApiKeyBanner(context, tenantId, state, isDark),

          // Main content - TabBarView
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                // Chat tab
                Row(
                  children: [
                    // Chat area (main)
                    Expanded(
                      flex: 3,
                      child: Column(
                        children: [
                          // Messages
                          Expanded(
                            child: _buildChatArea(context, tenantId, state, isDark),
                          ),

                          // Quick action chips (when conversation started)
                          if (state.messages.isNotEmpty)
                            _buildQuickActionChips(context, tenantId, state, isDark),

                          // Input bar
                          _buildInputBar(context, tenantId, state, isDark),
                        ],
                      ),
                    ),

                    // Pending actions panel (side) - only show unapplied actions
                    if (state.pendingActions.any((a) => !a.applied))
                      Container(
                        width: 400,
                        decoration: BoxDecoration(
                          border: Border(
                            left: BorderSide(
                              color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
                            ),
                          ),
                        ),
                        child: _buildActionsPanel(context, tenantId, state, isDark),
                      ),
                  ],
                ),

                // Alerts tab
                AlertsTab(
                  tenantId: tenantId,
                  isDark: isDark,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    String tenantId,
    AiAssistantState state,
    bool isDark,
  ) {
    final authState = ref.watch(authProvider);

    return Container(
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
        border: Border(
          bottom: BorderSide(
            color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Top row: Title, tenant selector, controls
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: Row(
              children: [
                // Title
                Icon(
                  Icons.auto_awesome,
                  size: 28,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 12),
                Text(
                  'AI Assistant',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),

                // Tenant selector for super-admins - prominent placement
                if (authState.isSuperAdmin) ...[
                  const SizedBox(width: 24),
                  _buildTenantSelector(context, isDark),
                ],

                const Spacer(),

                // Model selector (only show on Chat tab)
                if (_tabController.index == 0) ...[
                  _buildModelSelector(context, tenantId, state, isDark),
                  const SizedBox(width: 12),
                ],

                // Health score badge (if available)
                if (state.lastAnalysis?.healthScore != null)
                  _buildHealthBadge(context, state.lastAnalysis!.healthScore!, isDark),
              ],
            ),
          ),

          // Tab bar
          TabBar(
            controller: _tabController,
            onTap: (_) => setState(() {}), // Rebuild to update header controls
            tabs: const [
              Tab(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.chat, size: 18),
                    SizedBox(width: 8),
                    Text('Chat'),
                  ],
                ),
              ),
              Tab(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.notifications, size: 18),
                    SizedBox(width: 8),
                    Text('Alerts'),
                  ],
                ),
              ),
            ],
            indicatorSize: TabBarIndicatorSize.label,
            labelPadding: const EdgeInsets.symmetric(horizontal: 24),
          ),
        ],
      ),
    );
  }

  // HIDDEN: Mode selector widget - not currently displayed in UI
  // May restore in the future when Plan/Auto modes become useful
  // ignore: unused_element
  Widget _buildModeSelector(
    BuildContext context,
    String tenantId,
    AiAssistantState state,
    bool isDark,
  ) {
    return SegmentedButton<AiAssistantMode>(
      segments: const [
        ButtonSegment(
          value: AiAssistantMode.plan,
          label: Text('Plan'),
          icon: Icon(Icons.list_alt, size: 16),
        ),
        ButtonSegment(
          value: AiAssistantMode.ask,
          label: Text('Ask'),
          icon: Icon(Icons.help_outline, size: 16),
        ),
        ButtonSegment(
          value: AiAssistantMode.auto,
          label: Text('Auto'),
          icon: Icon(Icons.auto_awesome, size: 16),
        ),
      ],
      selected: {state.mode},
      onSelectionChanged: (modes) {
        ref.read(aiAssistantProvider(tenantId).notifier).setMode(modes.first);
      },
      showSelectedIcon: false,
      style: ButtonStyle(
        visualDensity: VisualDensity.compact,
        minimumSize: WidgetStatePropertyAll(Size(72, 36)),
      ),
    );
  }

  Widget _buildModelSelector(
    BuildContext context,
    String tenantId,
    AiAssistantState state,
    bool isDark,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : Colors.grey.shade100,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<AiModel>(
          value: state.selectedModel,
          isDense: true,
          icon: const Icon(Icons.arrow_drop_down, size: 20),
          items: AiModel.availableModels.map((model) {
            return DropdownMenuItem(
              value: model,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    model == AiModel.opus ? Icons.star : Icons.bolt,
                    size: 16,
                    color: model == AiModel.opus
                        ? Colors.amber
                        : Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    model.displayName,
                    style: const TextStyle(fontSize: 13),
                  ),
                ],
              ),
            );
          }).toList(),
          onChanged: (model) {
            if (model != null) {
              ref.read(aiAssistantProvider(tenantId).notifier).setModel(model);
            }
          },
        ),
      ),
    );
  }

  /// Handle tenant selection change (super-admin only)
  void _onTenantChanged(String newTenantId) {
    if (newTenantId == _selectedTenantId) return;

    // Clear session from old tenant before switching
    if (_selectedTenantId != null) {
      ref.read(aiAssistantProvider(_selectedTenantId!).notifier).clearSession();
    }

    setState(() => _selectedTenantId = newTenantId);

    // Load settings for new tenant
    ref.read(aiAssistantProvider(newTenantId).notifier).loadSettings();
    ref.read(aiAssistantProvider(newTenantId).notifier).loadAdminSettings();

    // Scroll to bottom after tenant switch (allow time for messages to load)
    Future.delayed(const Duration(milliseconds: 150), () {
      if (mounted) {
        _scrollToBottom();
      }
    });
  }

  /// Build tenant selector dropdown (super-admin only)
  Widget _buildTenantSelector(BuildContext context, bool isDark) {
    final tenantsState = ref.watch(tenantListProvider);

    if (tenantsState.isLoading) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primaryContainer.withAlpha(100),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: Theme.of(context).colorScheme.primary.withAlpha(50),
            width: 1.5,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.business,
              size: 18,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(width: 10),
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 8),
            const Text('Loading tenants...', style: TextStyle(fontSize: 14)),
          ],
        ),
      );
    }

    // Show error state with retry option if tenant list failed to load
    if (tenantsState.error != null) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: AppTheme.error.withAlpha(20),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppTheme.error.withAlpha(80), width: 1.5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 18, color: AppTheme.error),
            const SizedBox(width: 10),
            const Text('Failed to load tenants',
                style: TextStyle(fontSize: 14)),
            const SizedBox(width: 8),
            InkWell(
              onTap: () => ref.read(tenantListProvider.notifier).loadTenants(),
              child: Icon(Icons.refresh, size: 18, color: AppTheme.error),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primaryContainer.withAlpha(100),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: Theme.of(context).colorScheme.primary.withAlpha(50),
          width: 1.5,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.business,
            size: 18,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: 10),
          Text(
            'Tenant:',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
          const SizedBox(width: 4),
          DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: _selectedTenantId,
              isDense: true,
              icon: Icon(
                Icons.arrow_drop_down,
                size: 22,
                color: Theme.of(context).colorScheme.primary,
              ),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.onSurface,
              ),
              items: [
                // Default tenant always first with special icon
                DropdownMenuItem(
                  value: 'default',
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.admin_panel_settings, size: 18,
                          color: Theme.of(context).colorScheme.primary),
                      const SizedBox(width: 8),
                      const Text('default'),
                    ],
                  ),
                ),
                // Other tenants
                ...tenantsState.tenantIds
                    .where((id) => id != 'default')
                    .map((id) => DropdownMenuItem(
                          value: id,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.business,
                                  size: 18, color: Colors.grey),
                              const SizedBox(width: 8),
                              Text(id),
                            ],
                          ),
                        )),
              ],
              onChanged: (value) {
                if (value != null) {
                  _onTenantChanged(value);
                }
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHealthBadge(BuildContext context, int score, bool isDark) {
    Color color;
    if (score >= 80) {
      color = AppTheme.success;
    } else if (score >= 60) {
      color = AppTheme.warning;
    } else {
      color = AppTheme.error;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withAlpha(30),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withAlpha(100)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.favorite, size: 16, color: color),
          const SizedBox(width: 8),
          Text(
            'Health: $score%',
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChatArea(
    BuildContext context,
    String tenantId,
    AiAssistantState state,
    bool isDark,
  ) {
    if (state.messages.isEmpty && !state.isLoading && state.error == null) {
      return _buildWelcomeView(context, tenantId, isDark);
    }

    // Calculate item count: messages + loading indicator (if loading) + error (if error)
    final hasError = state.error != null && !state.isLoading;
    final itemCount = state.messages.length +
        (state.isLoading ? 1 : 0) +
        (hasError ? 1 : 0);

    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.all(24),
      itemCount: itemCount,
      itemBuilder: (context, index) {
        // Show loading indicator after messages
        if (state.isLoading && index == state.messages.length) {
          return const Padding(
            padding: EdgeInsets.only(top: 16),
            child: ThinkingIndicator(),
          );
        }

        // Show error after messages (and after loading if it was showing)
        if (hasError && index == state.messages.length) {
          return _buildErrorWidget(context, tenantId, state.error!, isDark);
        }

        // Show message (skip empty assistant messages)
        if (index < state.messages.length) {
          final message = state.messages[index];
          // Skip empty messages (e.g., when AI only returned tool calls)
          if (message.content.trim().isEmpty && message.role == 'assistant') {
            return const SizedBox.shrink();
          }
          return Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: MessageBubble(
              message: message,
              isDark: isDark,
            ),
          );
        }

        return const SizedBox.shrink();
      },
    );
  }

  /// Build error display widget
  Widget _buildErrorWidget(
    BuildContext context,
    String tenantId,
    String error,
    bool isDark,
  ) {
    final friendlyMessage = _parseErrorMessage(error);
    final isCreditsError = error.contains('402') || error.contains('credit');
    final isAuthError = error.contains('401') || error.contains('authentication');

    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppTheme.error.withAlpha(20),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppTheme.error.withAlpha(50)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.error_outline,
                  color: AppTheme.error,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    friendlyMessage,
                    style: TextStyle(
                      color: isDark ? Colors.white : Colors.black87,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () {
                    ref.read(aiAssistantProvider(tenantId).notifier).clearError();
                  },
                  tooltip: 'Dismiss',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
            // Show helpful action for specific errors
            if (isCreditsError || isAuthError) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  if (isCreditsError)
                    TextButton.icon(
                      icon: const Icon(Icons.open_in_new, size: 16),
                      label: const Text('Add Credits'),
                      onPressed: () {
                        // Open Anthropic console
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Visit console.anthropic.com to add credits'),
                          ),
                        );
                      },
                    ),
                  if (isAuthError)
                    TextButton.icon(
                      icon: const Icon(Icons.key, size: 16),
                      label: const Text('Update API Key'),
                      onPressed: () => _showApiKeyDialog(context, tenantId),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildWelcomeView(BuildContext context, String tenantId, bool isDark) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.auto_awesome_outlined,
              size: 64,
              color: Theme.of(context).colorScheme.primary.withAlpha(100),
            ),
            const SizedBox(height: 24),
            Text(
              'AI WAF Configuration Assistant',
              style: Theme.of(context).textTheme.headlineMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Text(
              'I can help you analyze your WAF configuration, identify false positives, '
              'and recommend optimizations. What would you like to do?',
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 32),

            // Quick action cards
            Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.center,
              children: [
                _buildQuickAction(
                  context,
                  tenantId,
                  icon: Icons.analytics,
                  label: 'Analyze Configuration',
                  description: 'Review current WAF settings',
                  prompt: 'Analyze my current WAF configuration and identify any issues.',
                  isDark: isDark,
                ),
                _buildQuickAction(
                  context,
                  tenantId,
                  icon: Icons.warning_amber,
                  label: 'Find False Positives',
                  description: 'Identify blocked legitimate traffic',
                  prompt: 'Help me identify and fix false positives in my WAF rules.',
                  isDark: isDark,
                ),
                _buildQuickAction(
                  context,
                  tenantId,
                  icon: Icons.security,
                  label: 'Optimize Security',
                  description: 'Improve protection settings',
                  prompt: 'Suggest ways to optimize my WAF for better security.',
                  isDark: isDark,
                ),
                _buildQuickAction(
                  context,
                  tenantId,
                  icon: Icons.speed,
                  label: 'Check Performance',
                  description: 'Review WAF impact on latency',
                  prompt: 'Analyze the performance impact of my WAF rules and suggest optimizations.',
                  isDark: isDark,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickAction(
    BuildContext context,
    String tenantId, {
    required IconData icon,
    required String label,
    required String description,
    required String prompt,
    required bool isDark,
  }) {
    return SizedBox(
      width: 280,
      child: Card(
        child: InkWell(
          onTap: () => _sendMessage(tenantId, prompt),
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary.withAlpha(30),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    icon,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        description,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.arrow_forward_ios,
                  size: 16,
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInputBar(
    BuildContext context,
    String tenantId,
    AiAssistantState state,
    bool isDark,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
        border: Border(
          top: BorderSide(
            color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
          ),
        ),
      ),
      child: Row(
        children: [
          // New Chat button
          IconButton(
            icon: const Icon(Icons.add_comment_outlined),
            tooltip: 'New chat',
            onPressed: () =>
                ref.read(aiAssistantProvider(tenantId).notifier).clearSession(),
          ),

          // History button
          IconButton(
            icon: const Icon(Icons.history),
            tooltip: 'Chat history',
            onPressed: () => _showHistoryDialog(context, tenantId),
          ),

          const SizedBox(width: 8),

          // Text input (multi-line with Shift+Enter for new lines, up/down for history)
          Expanded(
            child: Focus(
              onKeyEvent: (node, event) {
                if (event is! KeyDownEvent) return KeyEventResult.ignored;

                // Handle Enter key: send if not Shift+Enter
                if (event.logicalKey == LogicalKeyboardKey.enter &&
                    !HardwareKeyboard.instance.isShiftPressed) {
                  if (!state.isLoading && _messageController.text.trim().isNotEmpty) {
                    _sendMessage(tenantId, _messageController.text);
                  }
                  return KeyEventResult.handled; // Consume event to prevent newline
                }

                // Handle Up arrow: navigate to previous prompt (only on single line or at start)
                if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                  final text = _messageController.text;
                  final selection = _messageController.selection;
                  // Only navigate history if cursor is at start or text has no newlines
                  if (!text.contains('\n') || selection.baseOffset == 0) {
                    _navigateHistory(true);
                    return KeyEventResult.handled;
                  }
                }

                // Handle Down arrow: navigate to next prompt (only on single line or at end)
                if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                  final text = _messageController.text;
                  final selection = _messageController.selection;
                  // Only navigate history if cursor is at end or text has no newlines
                  if (!text.contains('\n') || selection.baseOffset == text.length) {
                    _navigateHistory(false);
                    return KeyEventResult.handled;
                  }
                }

                return KeyEventResult.ignored;
              },
              child: TextField(
                controller: _messageController,
                focusNode: _focusNode,
                decoration: const InputDecoration(
                  labelText: 'Message',
                  hintText: 'Ask about your WAF configuration...',
                  prefixIcon: Icon(Icons.chat_bubble_outline),
                ),
                minLines: 1,
                maxLines: 5,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.newline,
                enabled: !state.isLoading,
              ),
            ),
          ),

          const SizedBox(width: 12),

          // Send button
          FilledButton.icon(
            onPressed: state.isLoading
                ? null
                : () => _sendMessage(tenantId, _messageController.text),
            icon: state.isLoading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.send),
            label: const Text('Send'),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActionChips(
    BuildContext context,
    String tenantId,
    AiAssistantState state,
    bool isDark,
  ) {
    // Define all available quick actions
    final quickActions = [
      (icon: Icons.analytics, label: 'Analyze config', prompt: 'Analyze my current WAF configuration'),
      (icon: Icons.warning, label: 'False positives', prompt: 'Help me reduce false positives'),
      (icon: Icons.speed, label: 'Performance', prompt: 'How can I improve WAF performance?'),
      (icon: Icons.security, label: 'Security gaps', prompt: 'Are there any security gaps in my WAF configuration?'),
      (icon: Icons.tune, label: 'Tune thresholds', prompt: 'Help me tune my WAF anomaly thresholds'),
      (icon: Icons.rule, label: 'Rule suggestions', prompt: 'Suggest WAF rules I should enable or disable'),
      (icon: Icons.bug_report, label: 'Recent blocks', prompt: 'Analyze my recent WAF blocks for issues'),
      (icon: Icons.trending_up, label: 'Traffic patterns', prompt: 'What traffic patterns do you see in my WAF data?'),
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
        border: Border(
          top: BorderSide(
            color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
          ),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Calculate how many chips fit on one line
          // Reserve space for Generate Actions button at the end
          // Button: icon (18) + spacing (6) + text (~56) + padding (24) + margin (8) ≈ 112px
          const chipSpacing = 8.0;
          const generateButtonWidth = 120.0;
          final availableWidth = constraints.maxWidth - generateButtonWidth;

          // Measure actual chip widths by calculating based on label length
          // ActionChip has ~12px padding on each side, avatar 18px, spacing 8px between avatar and label
          // Text is roughly 7-8px per character at default font size
          List<double> chipWidths = quickActions.map((action) {
            // avatar (18) + avatar-label spacing (8) + label text + horizontal padding (24)
            return 18.0 + 8.0 + (action.label.length * 7.5) + 24.0;
          }).toList();

          // Calculate how many chips fit
          double totalWidth = 0;
          int chipCount = 0;
          for (int i = 0; i < chipWidths.length; i++) {
            final chipWidth = chipWidths[i] + (chipCount > 0 ? chipSpacing : 0);
            if (totalWidth + chipWidth <= availableWidth) {
              totalWidth += chipWidth;
              chipCount++;
            } else {
              break;
            }
          }

          // Ensure at least 1 chip is shown (or 0 if no space)
          chipCount = chipCount.clamp(0, quickActions.length);

          final visibleActions = quickActions.take(chipCount).toList();

          return Row(
            children: [
              // Quick action chips in a flexible container
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: visibleActions.map((action) {
                      return Padding(
                        padding: const EdgeInsets.only(right: chipSpacing),
                        child: ActionChip(
                          avatar: Icon(action.icon, size: 18),
                          label: Text(action.label),
                          onPressed: () => _sendMessage(tenantId, action.prompt),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
              // Generate Actions button - fixed at right with accent outline
              OutlinedButton(
                onPressed: state.isLoading
                    ? null
                    : () => ref
                        .read(aiAssistantProvider(tenantId).notifier)
                        .generateActions(),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  visualDensity: VisualDensity.compact,
                  side: BorderSide(
                    color: Theme.of(context).colorScheme.primary,
                    width: 1.5,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.auto_fix_high,
                      size: 18,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Generate',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildActionsPanel(
    BuildContext context,
    String tenantId,
    AiAssistantState state,
    bool isDark,
  ) {
    // Filter to only show unapplied actions
    final unappliedActions = state.pendingActions.where((a) => !a.applied).toList();

    return Column(
      children: [
        // Panel header
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
            border: Border(
              bottom: BorderSide(
                color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.pending_actions,
                    color: AppTheme.warning,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Pending Actions (${unappliedActions.length})',
                      style: Theme.of(context).textTheme.titleSmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  // Generate more actions button
                  IconButton(
                    icon: const Icon(Icons.auto_fix_high, size: 18),
                    tooltip: 'Generate more actions',
                    onPressed: state.isLoading
                        ? null
                        : () => ref
                            .read(aiAssistantProvider(tenantId).notifier)
                            .generateActions(),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () =>
                          ref.read(aiAssistantProvider(tenantId).notifier).rejectAllActions(),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                        visualDensity: VisualDensity.compact,
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('Reject All'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed: () =>
                          ref.read(aiAssistantProvider(tenantId).notifier).applyAllActions(),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                        visualDensity: VisualDensity.compact,
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('Apply All'),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        // Action cards list - only unapplied actions
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: unappliedActions.length,
            itemBuilder: (context, index) {
              final action = unappliedActions[index];
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: ActionCard(
                  action: action,
                  onApply: () => ref
                      .read(aiAssistantProvider(tenantId).notifier)
                      .applyAction(action),
                  onReject: () => ref
                      .read(aiAssistantProvider(tenantId).notifier)
                      .rejectAction(action),
                  isDark: isDark,
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildUpgradePrompt(BuildContext context, bool isDark) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.lock_outline,
                  size: 64,
                  color: Theme.of(context).colorScheme.primary.withAlpha(100),
                ),
                const SizedBox(height: 24),
                Text(
                  'AI Assistant - Professional Feature',
                  style: Theme.of(context).textTheme.headlineSmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                Text(
                  'The AI Assistant is available on Professional, Business, and Agency tiers. '
                  'Upgrade your plan to access intelligent WAF configuration assistance.',
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                      ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: () {
                    // Navigate to billing or show upgrade dialog
                  },
                  icon: const Icon(Icons.upgrade),
                  label: const Text('View Pricing'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNoTenantError(BuildContext context, bool isDark) {
    return Center(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline,
                size: 64,
                color: AppTheme.error.withAlpha(100),
              ),
              const SizedBox(height: 24),
              Text(
                'No Tenant Selected',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              Text(
                'Please select a tenant to use the AI Assistant.',
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Build API key status banner (super-admin only)
  Widget _buildApiKeyBanner(
    BuildContext context,
    String tenantId,
    AiAssistantState state,
    bool isDark,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1C2128) : Colors.grey.shade100,
        border: Border(
          bottom: BorderSide(color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder),
        ),
      ),
      child: Row(
        children: [
          Icon(
            state.hasApiKey ? Icons.key : Icons.key_off,
            size: 16,
            color: state.hasApiKey ? AppTheme.success : AppTheme.warning,
          ),
          const SizedBox(width: 8),
          Text(
            state.hasApiKey
                ? 'API Key: ${state.apiKeyPreview ?? "Configured"}'
                : 'No API Key Configured',
            style: const TextStyle(fontSize: 13),
          ),
          const Spacer(),
          TextButton.icon(
            icon: const Icon(Icons.edit, size: 16),
            label: Text(state.hasApiKey ? 'Update' : 'Configure'),
            onPressed: () => _showApiKeyDialog(context, tenantId),
          ),
        ],
      ),
    );
  }

  /// Build the "No API Key" setup view
  Widget _buildNoApiKeyView(BuildContext context, String tenantId, bool isDark) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.key, size: 64, color: AppTheme.warning.withAlpha(150)),
                const SizedBox(height: 24),
                Text(
                  'Claude API Key Required',
                  style: Theme.of(context).textTheme.headlineSmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                Text(
                  'To use the AI Assistant, configure your Anthropic API key.',
                  style: Theme.of(context).textTheme.bodyLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),

                // Instructions
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: isDark ? Colors.black26 : Colors.grey.shade50,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('How to get an API key:',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      const Text('1. Go to console.anthropic.com'),
                      const Text('2. Sign up or log in'),
                      const Text('3. Navigate to API Keys'),
                      const Text('4. Create a new key and copy it'),
                      const SizedBox(height: 12),
                      SelectableText(
                        'https://console.anthropic.com',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // API Key input
                TextField(
                  controller: _apiKeyController,
                  decoration: const InputDecoration(
                    labelText: 'API Key',
                    hintText: 'sk-ant-...',
                    prefixIcon: Icon(Icons.key),
                  ),
                  obscureText: true,
                ),
                const SizedBox(height: 24),

                // Save button
                FilledButton.icon(
                  icon: _isSavingApiKey
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.save),
                  label: const Text('Save API Key'),
                  onPressed: _isSavingApiKey ? null : () => _saveApiKey(tenantId),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Show dialog to update API key
  void _showApiKeyDialog(BuildContext context, String tenantId) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    _apiKeyController.clear();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.key),
            SizedBox(width: 8),
            Text('Update Claude API Key'),
          ],
        ),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Enter your Anthropic API key to enable the AI Assistant.',
                style: TextStyle(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _apiKeyController,
                decoration: const InputDecoration(
                  labelText: 'API Key',
                  hintText: 'sk-ant-...',
                  prefixIcon: Icon(Icons.key),
                ),
                obscureText: true,
                autofocus: true,
              ),
              const SizedBox(height: 12),
              Text(
                'Get your API key at console.anthropic.com',
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(context).pop();
              _saveApiKey(tenantId);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  /// Save the API key
  Future<void> _saveApiKey(String tenantId) async {
    final apiKey = _apiKeyController.text.trim();
    if (apiKey.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter an API key')),
      );
      return;
    }

    if (!apiKey.startsWith('sk-ant-')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('API key must start with sk-ant-')),
      );
      return;
    }

    setState(() => _isSavingApiKey = true);

    try {
      final success =
          await ref.read(aiAssistantProvider(tenantId).notifier).updateApiKey(apiKey);

      if (success) {
        _apiKeyController.clear();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('API key saved successfully'),
              backgroundColor: AppTheme.success,
            ),
          );
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Failed to save API key'),
              backgroundColor: AppTheme.error,
            ),
          );
        }
      }
    } finally {
      if (mounted) {
        setState(() => _isSavingApiKey = false);
      }
    }
  }

  /// Show chat history dialog
  void _showHistoryDialog(BuildContext context, String tenantId) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final api = ref.read(apiClientProvider);

    showDialog(
      context: context,
      builder: (dialogContext) => _ChatHistoryDialog(
        tenantId: tenantId,
        isDark: isDark,
        api: api,
        onSelectSession: (sessionId) {
          Navigator.of(dialogContext).pop();
          ref.read(aiAssistantProvider(tenantId).notifier).loadSession(sessionId);
        },
        onDeleteSession: (sessionId) async {
          await ref.read(aiAssistantProvider(tenantId).notifier).deleteSession(sessionId);
        },
      ),
    );
  }
}

/// Dialog showing chat history for the AI Assistant
class _ChatHistoryDialog extends StatefulWidget {
  final String tenantId;
  final bool isDark;
  final ApiClient api;
  final void Function(String sessionId) onSelectSession;
  final Future<void> Function(String sessionId) onDeleteSession;

  const _ChatHistoryDialog({
    required this.tenantId,
    required this.isDark,
    required this.api,
    required this.onSelectSession,
    required this.onDeleteSession,
  });

  @override
  State<_ChatHistoryDialog> createState() => _ChatHistoryDialogState();
}

class _ChatHistoryDialogState extends State<_ChatHistoryDialog> {
  List<Map<String, dynamic>> _sessions = [];
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadSessions();
  }

  Future<void> _loadSessions() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final response = await widget.api.aiAssistantListSessions(widget.tenantId);
      final sessions = (response['sessions'] as List?)?.cast<Map<String, dynamic>>() ?? [];

      if (mounted) {
        setState(() {
          _sessions = sessions;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _deleteSession(String sessionId) async {
    await widget.onDeleteSession(sessionId);
    setState(() {
      _sessions.removeWhere((s) => s['id'] == sessionId);
    });
  }

  String _formatTimestamp(int? timestamp) {
    if (timestamp == null) return 'Unknown';
    final date = DateTime.fromMillisecondsSinceEpoch(timestamp);
    final now = DateTime.now();
    final diff = now.difference(date);

    if (diff.inDays == 0) {
      // Today - show time
      return 'Today, ${date.hour}:${date.minute.toString().padLeft(2, '0')}';
    } else if (diff.inDays == 1) {
      return 'Yesterday, ${date.hour}:${date.minute.toString().padLeft(2, '0')}';
    } else if (diff.inDays < 7) {
      final weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      return '${weekdays[date.weekday - 1]}, ${date.hour}:${date.minute.toString().padLeft(2, '0')}';
    } else {
      return '${date.month}/${date.day}/${date.year}';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500, maxHeight: 550),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer.withAlpha(50),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(16),
                  topRight: Radius.circular(16),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primary.withAlpha(20),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.history,
                      color: Theme.of(context).colorScheme.primary,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Chat History',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '${_sessions.length} conversation${_sessions.length == 1 ? '' : 's'}',
                          style: TextStyle(
                            fontSize: 13,
                            color: widget.isDark
                                ? AppTheme.darkTextSecondary
                                : AppTheme.lightTextSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh, size: 20),
                    tooltip: 'Refresh',
                    onPressed: _loadSessions,
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),

            // Content
            Flexible(
              child: _isLoading
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(40),
                        child: CircularProgressIndicator(),
                      ),
                    )
                  : _error != null
                      ? Padding(
                          padding: const EdgeInsets.all(40),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.error_outline, size: 48, color: AppTheme.error),
                              const SizedBox(height: 12),
                              const Text(
                                'Error loading history',
                                style: TextStyle(fontWeight: FontWeight.w500),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _error!,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: widget.isDark
                                      ? AppTheme.darkTextSecondary
                                      : AppTheme.lightTextSecondary,
                                ),
                              ),
                            ],
                          ),
                        )
                      : _sessions.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(40),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(20),
                                    decoration: BoxDecoration(
                                      color: widget.isDark
                                          ? Colors.white.withAlpha(10)
                                          : Colors.black.withAlpha(5),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      Icons.chat_bubble_outline,
                                      size: 40,
                                      color: widget.isDark
                                          ? AppTheme.darkTextSecondary
                                          : AppTheme.lightTextSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    'No conversations yet',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w500,
                                      color: widget.isDark
                                          ? AppTheme.darkTextSecondary
                                          : AppTheme.lightTextSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Start a new chat to see it here',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: widget.isDark
                                          ? AppTheme.darkTextSecondary.withAlpha(180)
                                          : AppTheme.lightTextSecondary.withAlpha(180),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : ListView.builder(
                              shrinkWrap: true,
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              itemCount: _sessions.length,
                              itemBuilder: (context, index) {
                                final session = _sessions[index];
                                final sessionId = session['id'] as String? ?? '';
                                final messageCount = session['message_count'] as int? ?? 0;
                                final lastActivity = session['last_activity'] as int?;
                                final preview = session['preview'] as String?;

                                return _buildSessionCard(
                                  context,
                                  sessionId: sessionId,
                                  messageCount: messageCount,
                                  lastActivity: lastActivity,
                                  preview: preview,
                                  isFirst: index == 0,
                                );
                              },
                            ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSessionCard(
    BuildContext context, {
    required String sessionId,
    required int messageCount,
    required int? lastActivity,
    required String? preview,
    required bool isFirst,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => widget.onSelectSession(sessionId),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isFirst
                  ? Theme.of(context).colorScheme.primary.withAlpha(15)
                  : (widget.isDark ? AppTheme.darkCard : AppTheme.lightCard),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isFirst
                    ? Theme.of(context).colorScheme.primary.withAlpha(50)
                    : (widget.isDark ? AppTheme.darkBorder : AppTheme.lightBorder),
              ),
            ),
            child: Row(
              children: [
                // Message count badge
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: isFirst
                        ? Theme.of(context).colorScheme.primary.withAlpha(30)
                        : (widget.isDark
                            ? Colors.white.withAlpha(10)
                            : Colors.black.withAlpha(8)),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '$messageCount',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: isFirst
                              ? Theme.of(context).colorScheme.primary
                              : null,
                        ),
                      ),
                      Text(
                        'msgs',
                        style: TextStyle(
                          fontSize: 9,
                          color: widget.isDark
                              ? AppTheme.darkTextSecondary
                              : AppTheme.lightTextSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),

                // Content
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (isFirst)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              margin: const EdgeInsets.only(right: 8),
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.primary,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const Text(
                                'LATEST',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          Expanded(
                            child: Text(
                              _formatTimestamp(lastActivity),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: isFirst
                                    ? Theme.of(context).colorScheme.primary
                                    : null,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (preview != null && preview.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          preview,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: widget.isDark
                                ? AppTheme.darkTextSecondary
                                : AppTheme.lightTextSecondary,
                          ),
                        ),
                      ] else ...[
                        const SizedBox(height: 4),
                        Text(
                          'No preview available',
                          style: TextStyle(
                            fontSize: 12,
                            fontStyle: FontStyle.italic,
                            color: (widget.isDark
                                    ? AppTheme.darkTextSecondary
                                    : AppTheme.lightTextSecondary)
                                .withAlpha(150),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                // Delete button
                IconButton(
                  icon: Icon(
                    Icons.delete_outline,
                    size: 20,
                    color: AppTheme.error.withAlpha(150),
                  ),
                  tooltip: 'Delete conversation',
                  onPressed: () => _deleteSession(sessionId),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
