import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../providers/ai_alerts_provider.dart';
import '../../../theme/app_theme.dart';
import '../../ai_assistant/widgets/alert_rule_card.dart';

/// Card displaying all alert rules with CRUD operations.
class AlertRulesCard extends ConsumerWidget {
  final AiAlertsState state;
  final String tenantId;
  final bool isDark;

  const AlertRulesCard({
    super.key,
    required this.state,
    required this.tenantId,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
                  Icons.rule,
                  color: isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                ),
                const SizedBox(width: 12),
                Text(
                  'Alert Rules',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary.withAlpha(20),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${state.rules.length}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
                const Spacer(),
                FilledButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('Add Rule'),
                  onPressed: () => _showRuleEditor(context, ref, null),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Define conditions that trigger alert notifications.',
              style: TextStyle(
                color: isDark
                    ? AppTheme.darkTextSecondary
                    : AppTheme.lightTextSecondary,
              ),
            ),
            const SizedBox(height: 24),

            // Rules list or empty state
            if (state.rules.isEmpty)
              _buildEmptyState(context, ref)
            else
              _buildRulesList(context, ref),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context, WidgetRef ref) {
    return Container(
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: (isDark ? Colors.white : Colors.black).withAlpha(5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
        ),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: (isDark ? Colors.white : Colors.black).withAlpha(10),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.rule,
              size: 32,
              color: isDark
                  ? AppTheme.darkTextSecondary
                  : AppTheme.lightTextSecondary,
            ),
          ),
          const SizedBox(height: 16),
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
              color: isDark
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
                onPressed: () => _seedDefaults(context, ref),
              ),
              const SizedBox(width: 16),
              FilledButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Add Rule'),
                onPressed: () => _showRuleEditor(context, ref, null),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRulesList(BuildContext context, WidgetRef ref) {
    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: state.rules.length,
      separatorBuilder: (context, index) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final rule = state.rules[index];
        return AlertRuleCard(
          rule: rule,
          onToggle: () => _toggleRule(ref, rule),
          onEdit: () => _showRuleEditor(context, ref, rule),
          onDelete: () => _deleteRule(context, ref, rule),
          isDark: isDark,
        );
      },
    );
  }

  void _toggleRule(WidgetRef ref, AlertRule rule) {
    ref.read(aiAlertsProvider(tenantId).notifier).toggleRule(rule.id);
  }

  void _deleteRule(BuildContext context, WidgetRef ref, AlertRule rule) async {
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
      ref.read(aiAlertsProvider(tenantId).notifier).deleteRule(rule.id);
    }
  }

  void _showRuleEditor(BuildContext context, WidgetRef ref, AlertRule? rule) {
    showDialog(
      context: context,
      builder: (context) => _AlertRuleEditorDialog(
        tenantId: tenantId,
        rule: rule,
        isDark: isDark,
      ),
    );
  }

  void _seedDefaults(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(aiAlertsProvider(tenantId).notifier).seedDefaults();

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Default alert rules created!'),
            backgroundColor: AppTheme.success,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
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

class _AlertRuleEditorDialogState
    extends ConsumerState<_AlertRuleEditorDialog> {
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
        id: widget.rule?.id ?? '', // Will be replaced by server on create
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
