import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/ai_assistant_provider.dart';
import '../../theme/app_theme.dart';

/// Compact actions panel that appears between chat and input in the drawer.
/// Shows pending actions from the current conversation (not automated alerts).
class DrawerActionsPanel extends ConsumerWidget {
  final String tenantId;
  final bool isDark;

  const DrawerActionsPanel({
    super.key,
    required this.tenantId,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final aiState = ref.watch(aiAssistantProvider(tenantId));
    final pendingActions = aiState.pendingActions
        .where((a) => !a.applied)
        .toList();

    if (pendingActions.isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkCard : AppTheme.lightCard,
        border: Border(
          top: BorderSide(
            color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppTheme.warning.withAlpha(20),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    '${pendingActions.length} PENDING',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.warning,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                const Spacer(),
                if (pendingActions.length > 1)
                  TextButton.icon(
                    onPressed: () => _applyAll(ref, pendingActions),
                    icon: const Icon(Icons.done_all, size: 16),
                    label: const Text('Apply All'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      textStyle: const TextStyle(fontSize: 12),
                    ),
                  ),
              ],
            ),
          ),

          // Actions list (max 3 visible, scrollable)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 180),
            child: ListView.builder(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              itemCount: pendingActions.length,
              itemBuilder: (context, index) {
                final action = pendingActions[index];
                return _CompactActionCard(
                  action: action,
                  isDark: isDark,
                  onApply: () => _applyAction(ref, action),
                  onReject: () => _rejectAction(ref, action),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  void _applyAction(WidgetRef ref, PendingAction action) {
    ref.read(aiAssistantProvider(tenantId).notifier).applyAction(action);
  }

  void _rejectAction(WidgetRef ref, PendingAction action) {
    ref.read(aiAssistantProvider(tenantId).notifier).rejectAction(action);
  }

  void _applyAll(WidgetRef ref, List<PendingAction> actions) {
    for (final action in actions) {
      ref.read(aiAssistantProvider(tenantId).notifier).applyAction(action);
    }
  }
}

/// Compact action card for drawer display.
class _CompactActionCard extends StatelessWidget {
  final PendingAction action;
  final bool isDark;
  final VoidCallback onApply;
  final VoidCallback onReject;

  const _CompactActionCard({
    required this.action,
    required this.isDark,
    required this.onApply,
    required this.onReject,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            // Tool icon
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: _getToolColor(action.tool).withAlpha(20),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Icon(
                _getToolIcon(action.tool),
                size: 16,
                color: _getToolColor(action.tool),
              ),
            ),
            const SizedBox(width: 12),

            // Description
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    action.description,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: isDark ? AppTheme.darkText : AppTheme.lightText,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (action.reason.isNotEmpty)
                    Text(
                      action.reason,
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark
                            ? AppTheme.darkTextSecondary
                            : AppTheme.lightTextSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),

            // Action buttons
            const SizedBox(width: 8),
            IconButton(
              icon: const Icon(Icons.close, size: 18),
              onPressed: onReject,
              tooltip: 'Reject',
              style: IconButton.styleFrom(
                foregroundColor: AppTheme.error,
                padding: const EdgeInsets.all(8),
                minimumSize: const Size(32, 32),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.check, size: 18),
              onPressed: onApply,
              tooltip: 'Apply',
              style: IconButton.styleFrom(
                foregroundColor: AppTheme.success,
                backgroundColor: AppTheme.success.withAlpha(20),
                padding: const EdgeInsets.all(8),
                minimumSize: const Size(32, 32),
              ),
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
      case 'create_route':
        return Icons.add_road;
      case 'update_route':
        return Icons.edit_road;
      case 'delete_route':
        return Icons.remove_road;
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
      case 'create_route':
        return AppTheme.success;
      case 'delete_route':
        return AppTheme.error;
      default:
        return AppTheme.primary;
    }
  }
}
