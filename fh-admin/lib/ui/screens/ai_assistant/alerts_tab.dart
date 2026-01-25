import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/ai_alerts_provider.dart';
import '../../../providers/auth_provider.dart';
import '../../theme/app_theme.dart';
import 'widgets/alert_rule_card.dart';

/// Tab widget for configuring AI Assistant alert rules
///
/// Allows users to:
/// - Enable/disable alerts globally
/// - Configure alert recipients
/// - Manage alert rules (create, edit, delete, toggle)
/// - View alert history
/// - Send test alerts
class AlertsTab extends ConsumerStatefulWidget {
  final String tenantId;
  final bool isDark;

  const AlertsTab({
    super.key,
    required this.tenantId,
    required this.isDark,
  });

  @override
  ConsumerState<AlertsTab> createState() => _AlertsTabState();
}

class _AlertsTabState extends ConsumerState<AlertsTab>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _recipientController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(aiAlertsProvider(widget.tenantId).notifier).load();
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    _recipientController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(aiAlertsProvider(widget.tenantId));

    if (state.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (state.error != null) {
      return _buildErrorView(state.error!);
    }

    return Column(
      children: [
        // Sub-tabs: Configuration, Rules, History
        Container(
          decoration: BoxDecoration(
            color: widget.isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
            border: Border(
              bottom: BorderSide(
                color: widget.isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
              ),
            ),
          ),
          child: TabBar(
            controller: _tabController,
            tabs: [
              Tab(
                icon: const Icon(Icons.settings, size: 18),
                text: 'Configuration',
              ),
              Tab(
                icon: const Icon(Icons.rule, size: 18),
                text: 'Rules (${state.rules.length})',
              ),
              Tab(
                icon: const Icon(Icons.history, size: 18),
                text: 'History',
              ),
            ],
            labelColor: Theme.of(context).colorScheme.primary,
            unselectedLabelColor:
                widget.isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            indicatorColor: Theme.of(context).colorScheme.primary,
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [
              _buildConfigurationTab(state),
              _buildRulesTab(state),
              _buildHistoryTab(state),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildErrorView(String error) {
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
              color: widget.isDark ? Colors.white : Colors.black87,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            error,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: widget.isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
            onPressed: () =>
                ref.read(aiAlertsProvider(widget.tenantId).notifier).load(),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // CONFIGURATION TAB
  // ============================================================

  Widget _buildConfigurationTab(AiAlertsState state) {
    final authState = ref.watch(authProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Text(
            'Alert Configuration',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            'Configure how and when you receive AI-powered alerts about your WAF health.',
            style: TextStyle(
              color: widget.isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
          ),
          const SizedBox(height: 24),

          // Global enable/disable
          _buildEnableCard(state),
          const SizedBox(height: 16),

          // Recipients
          _buildRecipientsCard(state),
          const SizedBox(height: 16),

          // Alert settings
          _buildSettingsCard(state),
          const SizedBox(height: 16),

          // Test alert
          _buildTestAlertCard(state),

          // Seed defaults button (super-admin only, when no rules exist)
          if (authState.isSuperAdmin && state.rules.isEmpty) ...[
            const SizedBox(height: 16),
            _buildSeedDefaultsCard(),
          ],
        ],
      ),
    );
  }

  Widget _buildEnableCard(AiAlertsState state) {
    final enabled = state.config.enabled;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: enabled
                    ? AppTheme.success.withAlpha(30)
                    : (widget.isDark ? Colors.white : Colors.black).withAlpha(10),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                enabled
                    ? Icons.notifications_active
                    : Icons.notifications_off,
                color: enabled
                    ? AppTheme.success
                    : (widget.isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'AI Alerts',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    enabled
                        ? 'Alerts are enabled. You will receive notifications based on your rules.'
                        : 'Alerts are disabled. Enable to receive AI-powered notifications.',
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
            Switch.adaptive(
              value: state.config.enabled,
              onChanged: (enabled) {
                ref
                    .read(aiAlertsProvider(widget.tenantId).notifier)
                    .updateConfig(state.config.copyWith(enabled: enabled));
              },
              activeTrackColor: AppTheme.success.withAlpha(128),
              activeThumbColor: AppTheme.success,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecipientsCard(AiAlertsState state) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.email,
                  color: widget.isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                ),
                const SizedBox(width: 12),
                Text(
                  'Email Recipients',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Add email addresses to receive alert notifications.',
              style: TextStyle(
                fontSize: 13,
                color: widget.isDark
                    ? AppTheme.darkTextSecondary
                    : AppTheme.lightTextSecondary,
              ),
            ),
            const SizedBox(height: 16),

            // Add recipient form
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _recipientController,
                    decoration: const InputDecoration(
                      labelText: 'Email Address',
                      hintText: 'admin@example.com',
                      prefixIcon: Icon(Icons.person_add),
                    ),
                    keyboardType: TextInputType.emailAddress,
                    onSubmitted: (_) => _addRecipient(),
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('Add'),
                  onPressed: _addRecipient,
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Recipients list
            if (state.recipients.isEmpty)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: (widget.isDark ? Colors.white : Colors.black).withAlpha(5),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: widget.isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 16,
                      color: widget.isDark
                          ? AppTheme.darkTextSecondary
                          : AppTheme.lightTextSecondary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'No recipients configured. Add an email address to receive alerts.',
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
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: state.recipients.map((email) {
                  return Chip(
                    avatar: const Icon(Icons.email, size: 18),
                    label: Text(email),
                    deleteIcon: const Icon(Icons.close, size: 18),
                    onDeleted: () => _removeRecipient(email),
                  );
                }).toList(),
              ),

            // Include super-admin option
            const SizedBox(height: 16),
            CheckboxListTile(
              title: const Text('Also notify super-admin'),
              subtitle: const Text(
                'Send a copy of alerts to the instance administrator',
              ),
              value: state.config.includeSuperAdmin,
              onChanged: (value) {
                ref
                    .read(aiAlertsProvider(widget.tenantId).notifier)
                    .updateConfig(state.config.copyWith(includeSuperAdmin: value));
              },
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
            ),
          ],
        ),
      ),
    );
  }

  void _addRecipient() {
    final email = _recipientController.text.trim();
    if (email.isEmpty) return;

    // Basic email validation
    if (!email.contains('@') || !email.contains('.')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a valid email address'),
          backgroundColor: AppTheme.error,
        ),
      );
      return;
    }

    final state = ref.read(aiAlertsProvider(widget.tenantId));
    final newRecipients = [...state.recipients, email];
    ref
        .read(aiAlertsProvider(widget.tenantId).notifier)
        .updateRecipients(newRecipients);
    _recipientController.clear();
  }

  void _removeRecipient(String email) {
    final state = ref.read(aiAlertsProvider(widget.tenantId));
    final newRecipients = state.recipients.where((e) => e != email).toList();
    ref
        .read(aiAlertsProvider(widget.tenantId).notifier)
        .updateRecipients(newRecipients);
  }

  Widget _buildSettingsCard(AiAlertsState state) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.tune,
                  color: widget.isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                ),
                const SizedBox(width: 12),
                Text(
                  'Alert Settings',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Minimum severity
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Minimum Severity',
                        style: TextStyle(fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Only send alerts at or above this severity level',
                        style: TextStyle(
                          fontSize: 12,
                          color: widget.isDark
                              ? AppTheme.darkTextSecondary
                              : AppTheme.lightTextSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                SegmentedButton<AlertSeverity>(
                  segments: AlertSeverity.values.map((severity) {
                    return ButtonSegment(
                      value: severity,
                      label: Text(severity.displayName),
                    );
                  }).toList(),
                  selected: {state.config.minSeverity},
                  onSelectionChanged: (severities) {
                    ref
                        .read(aiAlertsProvider(widget.tenantId).notifier)
                        .updateConfig(state.config.copyWith(minSeverity: severities.first));
                  },
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Digest mode
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Delivery Mode',
                        style: TextStyle(fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'How alerts are delivered to you',
                        style: TextStyle(
                          fontSize: 12,
                          color: widget.isDark
                              ? AppTheme.darkTextSecondary
                              : AppTheme.lightTextSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                SegmentedButton<DigestMode>(
                  segments: DigestMode.values.map((mode) {
                    return ButtonSegment(
                      value: mode,
                      label: Text(mode.displayName),
                      icon: Icon(
                        mode == DigestMode.immediate
                            ? Icons.flash_on
                            : Icons.schedule,
                        size: 16,
                      ),
                    );
                  }).toList(),
                  selected: {state.config.digestMode},
                  onSelectionChanged: (modes) {
                    ref
                        .read(aiAlertsProvider(widget.tenantId).notifier)
                        .updateConfig(state.config.copyWith(digestMode: modes.first));
                  },
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Global cooldown
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Default Cooldown',
                        style: TextStyle(fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Minimum time between similar alerts',
                        style: TextStyle(
                          fontSize: 12,
                          color: widget.isDark
                              ? AppTheme.darkTextSecondary
                              : AppTheme.lightTextSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 120,
                  child: DropdownButtonFormField<int>(
                    initialValue: state.config.cooldownHours,
                    decoration: const InputDecoration(
                      suffixText: 'hours',
                      contentPadding: EdgeInsets.symmetric(horizontal: 12),
                    ),
                    items: [1, 2, 4, 8, 12, 24].map((hours) {
                      return DropdownMenuItem(
                        value: hours,
                        child: Text('$hours'),
                      );
                    }).toList(),
                    onChanged: (hours) {
                      if (hours != null) {
                        ref
                            .read(aiAlertsProvider(widget.tenantId).notifier)
                            .updateConfig(state.config.copyWith(cooldownHours: hours));
                      }
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTestAlertCard(AiAlertsState state) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.info.withAlpha(30),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(Icons.send, color: AppTheme.info),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Test Alert',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Send a test alert to verify your configuration.',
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
            OutlinedButton.icon(
              icon: const Icon(Icons.send),
              label: const Text('Send Test'),
              onPressed: state.recipients.isEmpty || !state.config.enabled
                  ? null
                  : () => _sendTestAlert(),
            ),
          ],
        ),
      ),
    );
  }

  void _sendTestAlert() async {
    try {
      final results = await ref
          .read(aiAlertsProvider(widget.tenantId).notifier)
          .sendTestAlert();

      final successCount = results.values.where((v) => v).length;
      final totalCount = results.length;

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              totalCount > 0
                  ? 'Test alert sent to $successCount of $totalCount recipients'
                  : 'No recipients configured',
            ),
            backgroundColor: successCount > 0 ? AppTheme.success : AppTheme.warning,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to send test alert: $e'),
            backgroundColor: AppTheme.error,
          ),
        );
      }
    }
  }

  Widget _buildSeedDefaultsCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.warning.withAlpha(30),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(Icons.auto_fix_high, color: AppTheme.warning),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'No Alert Rules',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Create default alert rules to get started with AI monitoring.',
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
            FilledButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Create Defaults'),
              onPressed: () => _seedDefaults(),
            ),
          ],
        ),
      ),
    );
  }

  void _seedDefaults() async {
    try {
      await ref
          .read(aiAlertsProvider(widget.tenantId).notifier)
          .seedDefaults();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Default alert rules created!'),
            backgroundColor: AppTheme.success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to create default rules: $e'),
            backgroundColor: AppTheme.error,
          ),
        );
      }
    }
  }

  // ============================================================
  // RULES TAB
  // ============================================================

  Widget _buildRulesTab(AiAlertsState state) {
    if (state.rules.isEmpty) {
      return _buildEmptyRulesView();
    }

    return Column(
      children: [
        // Header with add button
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Text(
                'Alert Rules',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const Spacer(),
              FilledButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Add Rule'),
                onPressed: () => _showRuleEditor(null),
              ),
            ],
          ),
        ),

        // Rules list
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: state.rules.length,
            itemBuilder: (context, index) {
              final rule = state.rules[index];
              return AlertRuleCard(
                rule: rule,
                onToggle: () => _toggleRule(rule),
                onEdit: () => _showRuleEditor(rule),
                onDelete: () => _deleteRule(rule),
                isDark: widget.isDark,
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyRulesView() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: (widget.isDark ? Colors.white : Colors.black).withAlpha(10),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.rule,
              size: 48,
              color: widget.isDark
                  ? AppTheme.darkTextSecondary
                  : AppTheme.lightTextSecondary,
            ),
          ),
          const SizedBox(height: 24),
          Text(
            'No alert rules configured',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            'Create rules to define when you should be notified\nabout WAF health issues.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: widget.isDark
                  ? AppTheme.darkTextSecondary
                  : AppTheme.lightTextSecondary,
            ),
          ),
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.auto_fix_high),
                label: const Text('Create Defaults'),
                onPressed: () => _seedDefaults(),
              ),
              const SizedBox(width: 16),
              FilledButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Add Rule'),
                onPressed: () => _showRuleEditor(null),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _toggleRule(AlertRule rule) {
    ref.read(aiAlertsProvider(widget.tenantId).notifier).toggleRule(rule.id);
  }

  void _deleteRule(AlertRule rule) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Alert Rule'),
        content: Text('Are you sure you want to delete "${rule.name}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(backgroundColor: AppTheme.error),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      ref.read(aiAlertsProvider(widget.tenantId).notifier).deleteRule(rule.id);
    }
  }

  void _showRuleEditor(AlertRule? rule) {
    showDialog(
      context: context,
      builder: (context) => _AlertRuleEditorDialog(
        tenantId: widget.tenantId,
        rule: rule,
        isDark: widget.isDark,
      ),
    );
  }

  // ============================================================
  // HISTORY TAB
  // ============================================================

  Widget _buildHistoryTab(AiAlertsState state) {
    // Load history if not yet loaded
    if (!state.historyLoaded) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref.read(aiAlertsProvider(widget.tenantId).notifier).loadHistory();
      });
      // Show loading indicator while fetching
      return const Center(child: CircularProgressIndicator());
    }

    if (state.recentHistory.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: (widget.isDark ? Colors.white : Colors.black).withAlpha(10),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.history,
                size: 48,
                color: widget.isDark
                    ? AppTheme.darkTextSecondary
                    : AppTheme.lightTextSecondary,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'No alert history',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              'Alerts that have been triggered will appear here.',
              style: TextStyle(
                color: widget.isDark
                    ? AppTheme.darkTextSecondary
                    : AppTheme.lightTextSecondary,
              ),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: state.recentHistory.length,
      itemBuilder: (context, index) {
        final entry = state.recentHistory[index];
        return _buildHistoryCard(entry);
      },
    );
  }

  Widget _buildHistoryCard(AlertHistoryEntry entry) {
    final severityColor = _getSeverityColor(entry.severity);
    final formattedDate = _formatDate(entry.sentAt);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                // Severity badge
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: severityColor.withAlpha(30),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    entry.severity.displayName.toUpperCase(),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: severityColor,
                    ),
                  ),
                ),
                const Spacer(),
                // Timestamp
                Text(
                  formattedDate,
                  style: TextStyle(
                    fontSize: 12,
                    color: widget.isDark
                        ? AppTheme.darkTextSecondary
                        : AppTheme.lightTextSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Rule name
            Text(
              entry.ruleName,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 4),
            // Message
            Text(
              entry.message,
              style: TextStyle(
                fontSize: 13,
                color: widget.isDark
                    ? AppTheme.darkTextSecondary
                    : AppTheme.lightTextSecondary,
              ),
            ),
            // Recipients indicator (if any)
            if (entry.recipients.isNotEmpty) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    Icons.email,
                    size: 14,
                    color: AppTheme.success,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Sent to ${entry.recipients.join(", ")}',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.success,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Color _getSeverityColor(AlertSeverity severity) {
    switch (severity) {
      case AlertSeverity.critical:
        return AppTheme.error;
      case AlertSeverity.warning:
        return AppTheme.warning;
      case AlertSeverity.info:
        return AppTheme.info;
    }
  }

  String _formatDate(DateTime date) {
    final now = DateTime.now();
    final diff = now.difference(date);

    if (diff.inMinutes < 60) {
      return '${diff.inMinutes}m ago';
    } else if (diff.inHours < 24) {
      return '${diff.inHours}h ago';
    } else if (diff.inDays < 7) {
      return '${diff.inDays}d ago';
    } else {
      return '${date.month}/${date.day}/${date.year}';
    }
  }
}

// ============================================================
// ALERT RULE EDITOR DIALOG
// ============================================================

class _AlertRuleEditorDialog extends ConsumerStatefulWidget {
  final String tenantId;
  final AlertRule? rule;
  final bool isDark;

  const _AlertRuleEditorDialog({
    required this.tenantId,
    required this.rule,
    required this.isDark,
  });

  @override
  ConsumerState<_AlertRuleEditorDialog> createState() =>
      _AlertRuleEditorDialogState();
}

class _AlertRuleEditorDialogState extends ConsumerState<_AlertRuleEditorDialog> {
  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _valueController = TextEditingController();

  late AlertType _selectedType;
  late AlertSeverity _selectedSeverity;
  late String _selectedMetric;
  late String _selectedOperator;
  late int _cooldownHours;
  late bool _enabled;

  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final rule = widget.rule;
    if (rule != null) {
      _nameController.text = rule.name;
      _descriptionController.text = rule.description;
      _valueController.text = rule.conditions.value.toString();
      _selectedType = rule.type;
      _selectedSeverity = rule.severity;
      _selectedMetric = rule.conditions.metric;
      _selectedOperator = rule.conditions.operator;
      _cooldownHours = rule.cooldownHours;
      _enabled = rule.enabled;
    } else {
      _selectedType = AlertType.healthScoreDrop;
      _selectedSeverity = AlertSeverity.warning;
      _selectedMetric = 'health_score';
      _selectedOperator = 'lt';
      _cooldownHours = 4;
      _enabled = true;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    _valueController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.rule != null;

    return AlertDialog(
      title: Text(isEditing ? 'Edit Alert Rule' : 'Create Alert Rule'),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Name
              TextField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: 'Rule Name',
                  hintText: 'e.g., High false positive rate',
                ),
              ),
              const SizedBox(height: 16),

              // Description
              TextField(
                controller: _descriptionController,
                decoration: const InputDecoration(
                  labelText: 'Description',
                  hintText: 'What does this alert monitor?',
                ),
                maxLines: 2,
              ),
              const SizedBox(height: 16),

              // Alert type
              DropdownButtonFormField<AlertType>(
                value: _selectedType,
                decoration: const InputDecoration(
                  labelText: 'Alert Type',
                ),
                items: AlertType.values.map((type) {
                  return DropdownMenuItem(
                    value: type,
                    child: Text(type.displayName),
                  );
                }).toList(),
                onChanged: (type) {
                  if (type != null) {
                    setState(() => _selectedType = type);
                  }
                },
              ),
              const SizedBox(height: 16),

              // Severity
              DropdownButtonFormField<AlertSeverity>(
                value: _selectedSeverity,
                decoration: const InputDecoration(
                  labelText: 'Severity',
                ),
                items: AlertSeverity.values.map((severity) {
                  return DropdownMenuItem(
                    value: severity,
                    child: Row(
                      children: [
                        Icon(
                          _getSeverityIcon(severity),
                          size: 18,
                          color: _getSeverityColor(severity),
                        ),
                        const SizedBox(width: 8),
                        Text(severity.displayName),
                      ],
                    ),
                  );
                }).toList(),
                onChanged: (severity) {
                  if (severity != null) {
                    setState(() => _selectedSeverity = severity);
                  }
                },
              ),
              const SizedBox(height: 16),

              // Condition
              Text(
                'Condition',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  // Metric
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<String>(
                      value: _selectedMetric,
                      decoration: const InputDecoration(
                        labelText: 'Metric',
                      ),
                      items: [
                        'health_score',
                        'block_rate',
                        'false_positive_rate',
                        'attack_count',
                        'upstream_failures',
                        'tls_expiry_days',
                      ].map((metric) {
                        return DropdownMenuItem(
                          value: metric,
                          child: Text(_formatMetricName(metric)),
                        );
                      }).toList(),
                      onChanged: (metric) {
                        if (metric != null) {
                          setState(() => _selectedMetric = metric);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Operator
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _selectedOperator,
                      decoration: const InputDecoration(
                        labelText: 'Operator',
                      ),
                      items: [
                        ('lt', '<'),
                        ('lte', '≤'),
                        ('gt', '>'),
                        ('gte', '≥'),
                        ('eq', '='),
                        ('ne', '≠'),
                      ].map((op) {
                        return DropdownMenuItem(
                          value: op.$1,
                          child: Text(op.$2),
                        );
                      }).toList(),
                      onChanged: (op) {
                        if (op != null) {
                          setState(() => _selectedOperator = op);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Value
                  Expanded(
                    child: TextField(
                      controller: _valueController,
                      decoration: const InputDecoration(
                        labelText: 'Value',
                      ),
                      keyboardType: TextInputType.number,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Cooldown
              DropdownButtonFormField<int>(
                value: _cooldownHours,
                decoration: const InputDecoration(
                  labelText: 'Cooldown (hours)',
                ),
                items: [1, 2, 4, 8, 12, 24].map((hours) {
                  return DropdownMenuItem(
                    value: hours,
                    child: Text('$hours hours'),
                  );
                }).toList(),
                onChanged: (hours) {
                  if (hours != null) {
                    setState(() => _cooldownHours = hours);
                  }
                },
              ),
              const SizedBox(height: 16),

              // Enabled toggle
              SwitchListTile(
                title: const Text('Enabled'),
                subtitle: const Text('Rule will trigger alerts when enabled'),
                value: _enabled,
                onChanged: (value) => setState(() => _enabled = value),
                contentPadding: EdgeInsets.zero,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _isSaving ? null : _save,
          child: _isSaving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(isEditing ? 'Save' : 'Create'),
        ),
      ],
    );
  }

  IconData _getSeverityIcon(AlertSeverity severity) {
    switch (severity) {
      case AlertSeverity.critical:
        return Icons.error;
      case AlertSeverity.warning:
        return Icons.warning;
      case AlertSeverity.info:
        return Icons.info;
    }
  }

  Color _getSeverityColor(AlertSeverity severity) {
    switch (severity) {
      case AlertSeverity.critical:
        return AppTheme.error;
      case AlertSeverity.warning:
        return AppTheme.warning;
      case AlertSeverity.info:
        return AppTheme.info;
    }
  }

  String _formatMetricName(String metric) {
    return metric
        .split('_')
        .map((word) =>
            word.isNotEmpty ? '${word[0].toUpperCase()}${word.substring(1)}' : '')
        .join(' ');
  }

  void _save() async {
    final name = _nameController.text.trim();
    final description = _descriptionController.text.trim();
    final valueStr = _valueController.text.trim();

    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a rule name'),
          backgroundColor: AppTheme.error,
        ),
      );
      return;
    }

    dynamic value;
    if (valueStr.contains('.')) {
      value = double.tryParse(valueStr);
    } else {
      value = int.tryParse(valueStr);
    }

    if (value == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a valid numeric value'),
          backgroundColor: AppTheme.error,
        ),
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      final notifier = ref.read(aiAlertsProvider(widget.tenantId).notifier);
      final rule = AlertRule(
        id: widget.rule?.id ?? '',  // Will be replaced by server on create
        name: name,
        description: description,
        type: _selectedType,
        severity: _selectedSeverity,
        conditions: AlertCondition(
          metric: _selectedMetric,
          operator: _selectedOperator,
          value: value,
        ),
        cooldownHours: _cooldownHours,
        enabled: _enabled,
      );

      if (widget.rule != null) {
        await notifier.updateRule(widget.rule!.id, rule);
      } else {
        await notifier.createRule(rule);
      }

      if (mounted) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save rule: $e'),
            backgroundColor: AppTheme.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }
}
