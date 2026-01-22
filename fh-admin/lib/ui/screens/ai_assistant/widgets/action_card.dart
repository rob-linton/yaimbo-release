import 'package:flutter/material.dart';

import '../../../../providers/ai_assistant_provider.dart';
import '../../../theme/app_theme.dart';

/// Card widget for displaying a pending AI action with apply/reject buttons.
class ActionCard extends StatelessWidget {
  final PendingAction action;
  final VoidCallback onApply;
  final VoidCallback onReject;
  final bool isDark;

  const ActionCard({
    super.key,
    required this.action,
    required this.onApply,
    required this.onReject,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header with tool icon and name
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: _getToolColor(action.tool).withAlpha(30),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    _getToolIcon(action.tool),
                    size: 20,
                    color: _getToolColor(action.tool),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _getToolDisplayName(action.tool),
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      Text(
                        _getToolDescription(action),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),
            const Divider(),
            const SizedBox(height: 12),

            // Reason
            Text(
              'Reason',
              style: Theme.of(context).textTheme.labelMedium,
            ),
            const SizedBox(height: 4),
            Text(
              action.reason,
              style: Theme.of(context).textTheme.bodyMedium,
            ),

            // Impact (if present)
            if (action.impact != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.warning.withAlpha(20),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppTheme.warning.withAlpha(50)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 16,
                      color: AppTheme.warning,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        action.impact!,
                        style: TextStyle(
                          color: AppTheme.warning,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 16),

            // Action buttons
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: onReject,
                  child: const Text('Reject'),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: onApply,
                  icon: const Icon(Icons.check, size: 18),
                  label: const Text('Apply'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  IconData _getToolIcon(String tool) {
    switch (tool) {
      case 'apply_preset':
        return Icons.tune;
      case 'exclude_rule':
        return Icons.remove_circle_outline;
      case 'include_rule':
        return Icons.add_circle_outline;
      case 'add_path_whitelist':
        return Icons.playlist_add;
      case 'update_threshold':
        return Icons.trending_up;
      case 'update_paranoia_level':
        return Icons.security;
      case 'update_mode':
        return Icons.toggle_on;
      case 'toggle_category':
        return Icons.category;
      case 'block_ip':
        return Icons.block;
      case 'update_trust_config':
        return Icons.verified_user;
      default:
        return Icons.settings;
    }
  }

  Color _getToolColor(String tool) {
    switch (tool) {
      case 'apply_preset':
        return AppTheme.info;
      case 'exclude_rule':
        return AppTheme.warning;
      case 'include_rule':
        return AppTheme.success;
      case 'add_path_whitelist':
        return AppTheme.info;
      case 'update_threshold':
        return AppTheme.warning;
      case 'update_paranoia_level':
        return AppTheme.error;
      case 'update_mode':
        return AppTheme.info;
      case 'toggle_category':
        return AppTheme.primary;
      case 'block_ip':
        return AppTheme.error;
      case 'update_trust_config':
        return AppTheme.success;
      default:
        return AppTheme.primary;
    }
  }

  String _getToolDisplayName(String tool) {
    switch (tool) {
      case 'apply_preset':
        return 'Apply Preset';
      case 'exclude_rule':
        return 'Exclude Rule';
      case 'include_rule':
        return 'Include Rule';
      case 'add_path_whitelist':
        return 'Add Path Whitelist';
      case 'update_threshold':
        return 'Update Threshold';
      case 'update_paranoia_level':
        return 'Update Paranoia Level';
      case 'update_mode':
        return 'Update WAF Mode';
      case 'toggle_category':
        return 'Toggle Category';
      case 'block_ip':
        return 'Block IP Address';
      case 'update_trust_config':
        return 'Update Trust Config';
      default:
        return tool.replaceAll('_', ' ').split(' ').map((s) =>
          s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}'
        ).join(' ');
    }
  }

  String _getToolDescription(PendingAction action) {
    final params = action.parameters;
    switch (action.tool) {
      case 'apply_preset':
        return 'Apply ${params['preset_id'] ?? 'preset'}';
      case 'exclude_rule':
        return 'Exclude rule ${params['rule_id'] ?? ''}';
      case 'include_rule':
        return 'Include rule ${params['rule_id'] ?? ''}';
      case 'add_path_whitelist':
        return 'Whitelist ${params['path_pattern'] ?? 'path'}';
      case 'update_threshold':
        return 'Set threshold to ${params['new_threshold'] ?? '?'}';
      case 'update_paranoia_level':
        return 'Set level to ${params['level'] ?? '?'}';
      case 'update_mode':
        return 'Set mode to ${params['mode'] ?? '?'}';
      case 'toggle_category':
        return '${params['enabled'] == true ? 'Enable' : 'Disable'} ${params['category'] ?? 'category'}';
      case 'block_ip':
        return 'Block ${params['ip'] ?? 'IP'} for ${params['duration_hours'] ?? '?'}h';
      case 'update_trust_config':
        return 'Update trust system settings';
      default:
        return params.toString();
    }
  }
}
