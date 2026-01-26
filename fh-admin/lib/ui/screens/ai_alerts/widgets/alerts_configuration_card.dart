import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../providers/ai_alerts_provider.dart';
import '../../../../providers/auth_provider.dart';
import '../../../theme/app_theme.dart';

/// Configuration card for AI Alerts settings.
///
/// Includes:
/// - Enable/disable toggle
/// - Email recipients management
/// - Alert settings (severity, delivery mode, cooldown)
/// - Test alert button
/// - Seed defaults button (super-admin only)
class AlertsConfigurationCard extends ConsumerStatefulWidget {
  final AiAlertsState state;
  final String tenantId;
  final AuthState authState;
  final bool isDark;

  const AlertsConfigurationCard({
    super.key,
    required this.state,
    required this.tenantId,
    required this.authState,
    required this.isDark,
  });

  @override
  ConsumerState<AlertsConfigurationCard> createState() =>
      _AlertsConfigurationCardState();
}

class _AlertsConfigurationCardState
    extends ConsumerState<AlertsConfigurationCard> {
  final _recipientController = TextEditingController();

  @override
  void dispose() {
    _recipientController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
                  color: widget.isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                ),
                const SizedBox(width: 12),
                Text(
                  'Alert Configuration',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                // Status badge
                _buildStatusBadge(),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Configure how and when you receive AI-powered alerts about your WAF health.',
              style: TextStyle(
                color: widget.isDark
                    ? AppTheme.darkTextSecondary
                    : AppTheme.lightTextSecondary,
              ),
            ),
            const SizedBox(height: 24),

            // Enable/disable toggle
            _buildEnableSection(),
            const Divider(height: 32),

            // Recipients section
            _buildRecipientsSection(),
            const Divider(height: 32),

            // Settings section
            _buildSettingsSection(),
            const Divider(height: 32),

            // Test alert section
            _buildTestAlertSection(),

            // Seed defaults button (super-admin only, when no rules exist)
            if (widget.authState.isSuperAdmin && widget.state.rules.isEmpty) ...[
              const SizedBox(height: 16),
              _buildSeedDefaultsSection(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStatusBadge() {
    final enabled = widget.state.config.enabled;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: enabled ? AppTheme.success.withAlpha(30) : Colors.grey.withAlpha(30),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: enabled ? AppTheme.success : Colors.grey,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            enabled ? 'Enabled' : 'Disabled',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: enabled ? AppTheme.success : Colors.grey,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEnableSection() {
    final enabled = widget.state.config.enabled;
    return Row(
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
            enabled ? Icons.notifications_active : Icons.notifications_off,
            color: enabled
                ? AppTheme.success
                : (widget.isDark
                    ? AppTheme.darkTextSecondary
                    : AppTheme.lightTextSecondary),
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
          value: widget.state.config.enabled,
          onChanged: (enabled) {
            ref
                .read(aiAlertsProvider(widget.tenantId).notifier)
                .updateConfig(widget.state.config.copyWith(enabled: enabled));
          },
          activeTrackColor: AppTheme.success.withAlpha(128),
          activeThumbColor: AppTheme.success,
        ),
      ],
    );
  }

  Widget _buildRecipientsSection() {
    return Column(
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
        if (widget.state.recipients.isEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: (widget.isDark ? Colors.white : Colors.black).withAlpha(5),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color:
                    widget.isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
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
            children: widget.state.recipients.map((email) {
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
          value: widget.state.config.includeSuperAdmin,
          onChanged: (value) {
            ref
                .read(aiAlertsProvider(widget.tenantId).notifier)
                .updateConfig(
                    widget.state.config.copyWith(includeSuperAdmin: value));
          },
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
        ),
      ],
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

    final newRecipients = [...widget.state.recipients, email];
    ref
        .read(aiAlertsProvider(widget.tenantId).notifier)
        .updateRecipients(newRecipients);
    _recipientController.clear();
  }

  void _removeRecipient(String email) {
    final newRecipients =
        widget.state.recipients.where((e) => e != email).toList();
    ref
        .read(aiAlertsProvider(widget.tenantId).notifier)
        .updateRecipients(newRecipients);
  }

  Widget _buildSettingsSection() {
    return Column(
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
              selected: {widget.state.config.minSeverity},
              onSelectionChanged: (severities) {
                ref
                    .read(aiAlertsProvider(widget.tenantId).notifier)
                    .updateConfig(
                        widget.state.config.copyWith(minSeverity: severities.first));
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
                    mode == DigestMode.immediate ? Icons.flash_on : Icons.schedule,
                    size: 16,
                  ),
                );
              }).toList(),
              selected: {widget.state.config.digestMode},
              onSelectionChanged: (modes) {
                ref
                    .read(aiAlertsProvider(widget.tenantId).notifier)
                    .updateConfig(
                        widget.state.config.copyWith(digestMode: modes.first));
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
                value: widget.state.config.cooldownHours,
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
                        .updateConfig(
                            widget.state.config.copyWith(cooldownHours: hours));
                  }
                },
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildTestAlertSection() {
    return Row(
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
          onPressed:
              widget.state.recipients.isEmpty || !widget.state.config.enabled
                  ? null
                  : () => _sendTestAlert(),
        ),
      ],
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

  Widget _buildSeedDefaultsSection() {
    return Row(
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
}
