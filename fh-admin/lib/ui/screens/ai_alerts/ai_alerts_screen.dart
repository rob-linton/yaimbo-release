import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/ai_alerts_provider.dart';
import '../../../providers/ai_assistant_provider.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/tenant_provider.dart';
import '../../theme/app_theme.dart';
import 'widgets/alerts_configuration_card.dart';
import 'widgets/alert_rules_card.dart';
import 'widgets/alert_history_card.dart';

/// Standalone screen for AI Alerts configuration, rules, and history.
///
/// Displays three cards:
/// - Configuration Card: Enable/disable, recipients, settings
/// - Rules Card: Alert rules list with CRUD operations
/// - History Card: Recent alert history
class AiAlertsScreen extends ConsumerStatefulWidget {
  const AiAlertsScreen({super.key});

  @override
  ConsumerState<AiAlertsScreen> createState() => _AiAlertsScreenState();
}

class _AiAlertsScreenState extends ConsumerState<AiAlertsScreen> {
  // Tenant selector for super-admins (null = global view)
  String? _selectedTenantId;

  // API key management
  final _apiKeyController = TextEditingController();
  bool _isSavingApiKey = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initialize();
    });
  }

  @override
  void dispose() {
    _apiKeyController.dispose();
    super.dispose();
  }

  void _initialize() {
    final authState = ref.read(authProvider);
    if (authState.isSuperAdmin) {
      // For super-admins, default to global view (null)
      _selectedTenantId = null;
      ref.read(tenantListProvider.notifier).loadTenants();
      // Load admin settings to check API key status (uses AI Assistant provider)
      ref.read(aiAssistantProvider('default').notifier).loadAdminSettings();
    } else if (authState.tenantId != null) {
      // For tenant users, use their tenant
      setState(() => _selectedTenantId = authState.tenantId);
      ref.read(aiAlertsProvider(authState.tenantId!).notifier).load();
    }
  }

  void _onTenantChanged(String? tenantId) {
    setState(() => _selectedTenantId = tenantId);
    if (tenantId != null) {
      ref.read(aiAlertsProvider(tenantId).notifier).load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    // Super-admins use selected tenant (null = global view), tenant users use their own tenant
    final tenantId = authState.isSuperAdmin
        ? _selectedTenantId // Can be null for global view
        : authState.tenantId;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // For super-admin global view (tenantId == null), show global configuration
    if (tenantId == null && authState.isSuperAdmin) {
      final aiState = ref.watch(aiAssistantProvider('default'));
      return _buildGlobalView(context, aiState, isDark);
    }

    // No tenant selected (non-super-admin edge case)
    if (tenantId == null) {
      return _buildNoTenantView(isDark);
    }

    final alertsState = ref.watch(aiAlertsProvider(tenantId));

    return Column(
      children: [
        // Header
        _buildHeader(context, isDark),

        // Tenant selector card for super-admin
        if (authState.isSuperAdmin)
          _buildTenantSelectorCard(isDark),

        // Content
        Expanded(
          child: alertsState.isLoading
              ? const Center(child: CircularProgressIndicator())
              : alertsState.error != null
                  ? _buildErrorView(alertsState.error!, tenantId, isDark)
                  : _buildContent(alertsState, tenantId, authState, isDark),
        ),
      ],
    );
  }

  Widget _buildHeader(BuildContext context, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
        border: Border(
          bottom: BorderSide(
            color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
          ),
        ),
      ),
      child: Row(
        children: [
          // Title and icon
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary.withAlpha(25),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              Icons.notifications_active,
              color: Theme.of(context).colorScheme.primary,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Text(
            'AI Alerts',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const Spacer(),
        ],
      ),
    );
  }

  /// Build tenant selector card (matches Connections screen pattern)
  Widget _buildTenantSelectorCard(bool isDark) {
    final tenantsState = ref.watch(tenantListProvider);

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(
                Icons.business,
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
              const SizedBox(width: 12),
              Text(
                'Tenant:',
                style: TextStyle(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: tenantsState.isLoading
                    ? const LinearProgressIndicator()
                    : DropdownButtonFormField<String?>(
                        initialValue: _selectedTenantId,
                        decoration: const InputDecoration(
                          labelText: 'Tenant',
                          hintText: 'Select a tenant',
                        ),
                        items: [
                          // Global option (null value)
                          DropdownMenuItem<String?>(
                            value: null,
                            child: Row(
                              children: [
                                Icon(Icons.public, size: 18, color: Theme.of(context).colorScheme.primary),
                                const SizedBox(width: 8),
                                const Text('All Tenants (Global)'),
                              ],
                            ),
                          ),
                          // Individual tenants
                          ...tenantsState.tenantIds.map((tenantId) {
                            final isDefault = tenantId == 'default';
                            return DropdownMenuItem<String?>(
                              value: tenantId,
                              child: Row(
                                children: [
                                  Icon(
                                    isDefault ? Icons.admin_panel_settings : Icons.apartment,
                                    size: 18,
                                    color: isDefault ? Theme.of(context).colorScheme.primary : Colors.grey,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(tenantId),
                                ],
                              ),
                            );
                          }),
                        ],
                        onChanged: (value) {
                          _onTenantChanged(value);
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNoTenantView(bool isDark) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.business,
            size: 64,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
          const SizedBox(height: 16),
          Text(
            'Select a tenant to manage alerts',
            style: TextStyle(
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              fontSize: 16,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorView(String error, String tenantId, bool isDark) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.error_outline, size: 48, color: AppTheme.error),
          const SizedBox(height: 16),
          Text(
            'Failed to load alerts configuration',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white : Colors.black87,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            error,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
            onPressed: () =>
                ref.read(aiAlertsProvider(tenantId).notifier).load(),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(
    AiAlertsState state,
    String tenantId,
    AuthState authState,
    bool isDark,
  ) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Configuration Card
          AlertsConfigurationCard(
            state: state,
            tenantId: tenantId,
            authState: authState,
            isDark: isDark,
          ),
          const SizedBox(height: 24),

          // Alert Rules Card
          AlertRulesCard(
            state: state,
            tenantId: tenantId,
            isDark: isDark,
          ),
          const SizedBox(height: 24),

          // Alert History Card
          AlertHistoryCard(
            state: state,
            tenantId: tenantId,
            isDark: isDark,
          ),
        ],
      ),
    );
  }

  /// Build global view showing API key configuration (super-admin only)
  Widget _buildGlobalView(BuildContext context, AiAssistantState aiState, bool isDark) {
    return Column(
      children: [
        // Header
        _buildHeader(context, isDark),

        // Tenant selector card
        _buildTenantSelectorCard(isDark),

        // API Key Configuration Card
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: _buildApiKeyConfigurationCard(context, aiState, isDark),
          ),
        ),
      ],
    );
  }

  /// Build API Key Configuration Card with detailed instructions
  Widget _buildApiKeyConfigurationCard(BuildContext context, AiAssistantState state, bool isDark) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Card header
            Row(
              children: [
                Icon(
                  Icons.settings,
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
                const SizedBox(width: 12),
                Text(
                  'AI Configuration',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                // Status badge
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: state.hasApiKey
                        ? AppTheme.success.withAlpha(30)
                        : AppTheme.warning.withAlpha(30),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        state.hasApiKey ? Icons.check_circle : Icons.warning,
                        size: 16,
                        color: state.hasApiKey ? AppTheme.success : AppTheme.warning,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        state.hasApiKey ? 'Active' : 'Not Configured',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: state.hasApiKey ? AppTheme.success : AppTheme.warning,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Configure your Claude API key to enable AI-powered alerts.',
              style: TextStyle(
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
            ),
            const SizedBox(height: 24),

            // API Key section
            Text(
              'Claude API Key',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),
            if (state.hasApiKey) ...[
              // Show masked key with update button
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isDark ? Colors.black26 : Colors.grey.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.key, size: 20),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        state.apiKeyPreview ?? 'sk-ant-••••••••',
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 14,
                        ),
                      ),
                    ),
                    FilledButton.icon(
                      icon: const Icon(Icons.edit, size: 18),
                      label: const Text('Update'),
                      onPressed: () => _showApiKeyDialog(context),
                    ),
                  ],
                ),
              ),
            ] else ...[
              // Show input field for new key
              TextField(
                controller: _apiKeyController,
                decoration: const InputDecoration(
                  labelText: 'API Key',
                  hintText: 'sk-ant-...',
                  prefixIcon: Icon(Icons.key),
                ),
                obscureText: true,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                icon: _isSavingApiKey
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.save),
                label: const Text('Save API Key'),
                onPressed: _isSavingApiKey ? null : _saveApiKey,
              ),
            ],

            const SizedBox(height: 32),
            Divider(color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder),
            const SizedBox(height: 24),

            // Instructions section
            Row(
              children: [
                Icon(
                  Icons.help_outline,
                  size: 20,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'How to get an API key',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            _buildInstructionStep(
              context,
              isDark,
              number: '1',
              title: 'Visit the Anthropic Console',
              description: 'Go to console.anthropic.com and click "Sign Up" or "Log In"',
              link: 'https://console.anthropic.com',
            ),
            _buildInstructionStep(
              context,
              isDark,
              number: '2',
              title: 'Create an account or sign in',
              description: 'You\'ll need to verify your email address. Anthropic may have a waitlist for new accounts in some regions.',
            ),
            _buildInstructionStep(
              context,
              isDark,
              number: '3',
              title: 'Add billing information',
              description: 'Navigate to Settings \u2192 Billing and add a payment method. API access requires billing to be configured, though new accounts often receive free credits.',
            ),
            _buildInstructionStep(
              context,
              isDark,
              number: '4',
              title: 'Navigate to API Keys',
              description: 'In the console sidebar, go to Settings \u2192 API Keys',
            ),
            _buildInstructionStep(
              context,
              isDark,
              number: '5',
              title: 'Create a new key',
              description: 'Click "Create Key", give it a descriptive name (e.g., "Yaimbo WAF Assistant"), and copy the key immediately. Keys start with "sk-ant-".',
              warning: 'The key is only shown once - save it securely!',
            ),

            const SizedBox(height: 24),
            Divider(color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder),
            const SizedBox(height: 24),

            // Tips section
            Row(
              children: [
                Icon(
                  Icons.lightbulb_outline,
                  size: 20,
                  color: AppTheme.warning,
                ),
                const SizedBox(width: 8),
                Text(
                  'Tips',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _buildTip(isDark, 'New accounts typically receive \$5 in free credits'),
            _buildTip(isDark, 'Set spending limits in Settings \u2192 Limits to control costs'),
            _buildTip(isDark, 'Claude 3.5 Sonnet offers excellent speed and capability for WAF assistance'),
            _buildTip(isDark, 'The AI Assistant uses approximately \$0.003-0.01 per request'),
            _buildTip(isDark, 'Monitor your usage in the Anthropic Console dashboard'),

            const SizedBox(height: 32),

            // Select tenant prompt
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer.withAlpha(50),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: Theme.of(context).colorScheme.primary.withAlpha(50),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.arrow_upward,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Select a tenant above to configure alerts for that tenant.',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInstructionStep(
    BuildContext context,
    bool isDark, {
    required String number,
    required String title,
    required String description,
    String? link,
    String? warning,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Text(
                number,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onPrimary,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: TextStyle(
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                    fontSize: 14,
                  ),
                ),
                if (link != null) ...[
                  const SizedBox(height: 4),
                  SelectableText(
                    link,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      decoration: TextDecoration.underline,
                      fontSize: 14,
                    ),
                  ),
                ],
                if (warning != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppTheme.warning.withAlpha(20),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.warning_amber, size: 16, color: AppTheme.warning),
                        const SizedBox(width: 6),
                        Text(
                          warning,
                          style: TextStyle(
                            color: AppTheme.warning,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTip(bool isDark, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '\u2022',
            style: TextStyle(
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              fontSize: 16,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                fontSize: 14,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Show dialog to update API key
  void _showApiKeyDialog(BuildContext context) {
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
                'Enter your Anthropic API key to enable AI Alerts.',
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
              _saveApiKey();
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  /// Save the API key
  Future<void> _saveApiKey() async {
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
          await ref.read(aiAssistantProvider('default').notifier).updateApiKey(apiKey);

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
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error saving API key: $e'),
            backgroundColor: AppTheme.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSavingApiKey = false);
      }
    }
  }
}
