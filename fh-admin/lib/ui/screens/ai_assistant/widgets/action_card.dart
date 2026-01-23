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
    final isApplied = action.applied;

    return Card(
      color: isApplied
          ? AppTheme.success.withAlpha(10)
          : null,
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
                    color: isApplied
                        ? AppTheme.success.withAlpha(30)
                        : _getToolColor(action.tool).withAlpha(30),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    isApplied ? Icons.check_circle : _getToolIcon(action.tool),
                    size: 20,
                    color: isApplied
                        ? AppTheme.success
                        : _getToolColor(action.tool),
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
                if (isApplied)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppTheme.success.withAlpha(30),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      'Applied',
                      style: TextStyle(
                        color: AppTheme.success,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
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

            // Impact (if present and not applied)
            if (action.impact != null && !isApplied) ...[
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

            // Action buttons (hidden if already applied)
            if (!isApplied)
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
      // Route Management Tools
      case 'create_route':
        return Icons.add_road;
      case 'update_route':
        return Icons.edit_road;
      case 'delete_route':
        return Icons.remove_road;
      case 'toggle_route':
        return Icons.toggle_on;
      case 'update_upstream_weights':
        return Icons.balance;
      case 'reorder_routes':
        return Icons.reorder;
      // Domain Management Tools
      case 'register_domain':
        return Icons.domain_add;
      case 'delete_domain':
        return Icons.domain_disabled;
      case 'request_tls_certificate':
        return Icons.https;
      case 'update_tls_mode':
        return Icons.lock;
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
      // Route Management Tools
      case 'create_route':
        return AppTheme.success;
      case 'update_route':
        return AppTheme.info;
      case 'delete_route':
        return AppTheme.error;
      case 'toggle_route':
        return AppTheme.warning;
      case 'update_upstream_weights':
        return AppTheme.info;
      case 'reorder_routes':
        return AppTheme.info;
      // Domain Management Tools
      case 'register_domain':
        return AppTheme.success;
      case 'delete_domain':
        return AppTheme.error;
      case 'request_tls_certificate':
        return AppTheme.success;
      case 'update_tls_mode':
        return AppTheme.info;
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
      // Route Management Tools
      case 'create_route':
        return 'Create Route';
      case 'update_route':
        return 'Update Route';
      case 'delete_route':
        return 'Delete Route';
      case 'toggle_route':
        return 'Toggle Route';
      case 'update_upstream_weights':
        return 'Update Upstream Weights';
      case 'reorder_routes':
        return 'Reorder Routes';
      // Domain Management Tools
      case 'register_domain':
        return 'Register Domain';
      case 'delete_domain':
        return 'Delete Domain';
      case 'request_tls_certificate':
        return 'Request TLS Certificate';
      case 'update_tls_mode':
        return 'Update TLS Mode';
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
      // Route Management Tools
      case 'create_route':
        return 'Create route ${params['host'] ?? ''}${params['path_prefix'] ?? ''}';
      case 'update_route':
        return 'Update route ${params['route_id'] ?? ''}';
      case 'delete_route':
        return 'Delete route ${params['route_id'] ?? ''}';
      case 'toggle_route':
        return '${params['enabled'] == true ? 'Enable' : 'Disable'} route ${params['route_id'] ?? ''}';
      case 'update_upstream_weights':
        return 'Update weights for route ${params['route_id'] ?? ''}';
      case 'reorder_routes':
        final priorities = params['route_priorities'] as List?;
        return 'Reorder ${priorities?.length ?? 0} routes';
      // Domain Management Tools
      case 'register_domain':
        return 'Register ${params['domain'] ?? 'domain'}';
      case 'delete_domain':
        return 'Delete ${params['domain'] ?? 'domain'}';
      case 'request_tls_certificate':
        return 'Request TLS for ${params['domain'] ?? 'domain'}';
      case 'update_tls_mode':
        return 'Set TLS mode to ${params['mode'] ?? '?'} for ${params['domain'] ?? 'domain'}';
      default:
        return params.toString();
    }
  }
}
