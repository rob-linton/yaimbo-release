import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../providers/notification_provider.dart';
import '../../theme/app_theme.dart';

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(notificationProvider.notifier).loadNotifications();
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final state = ref.watch(notificationProvider);

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Notifications',
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Quota alerts and system notifications',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: isDark
                                ? AppTheme.darkTextSecondary
                                : AppTheme.lightTextSecondary,
                          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              if (state.unreadCount > 0)
                OutlinedButton.icon(
                  onPressed: () => _markAllAsRead(),
                  icon: const Icon(Icons.done_all, size: 18),
                  label: const Text('Mark All Read'),
                ),
              const SizedBox(width: 8),
              IconButton(
                icon: const Icon(Icons.refresh),
                onPressed: () => ref.read(notificationProvider.notifier).loadNotifications(),
                tooltip: 'Refresh',
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Content
          Expanded(
            child: state.isLoading
                ? const Center(child: CircularProgressIndicator())
                : state.error != null
                    ? _buildError(state.error!, isDark)
                    : state.notifications.isEmpty
                        ? _buildEmptyState(isDark)
                        : _buildNotificationsList(state, isDark),
          ),
        ],
      ),
    );
  }

  Widget _buildError(String error, bool isDark) {
    return Center(
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: AppTheme.error.withAlpha(25),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppTheme.error.withAlpha(50)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, color: AppTheme.error, size: 48),
            const SizedBox(height: 16),
            Text(error),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => ref.read(notificationProvider.notifier).loadNotifications(),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(bool isDark) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.notifications_none,
            size: 64,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
          const SizedBox(height: 16),
          Text(
            'No notifications',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            'You\'ll be notified when tenants exceed their quota limits',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
          ),
        ],
      ),
    );
  }

  Widget _buildNotificationsList(NotificationState state, bool isDark) {
    return ListView.separated(
      itemCount: state.notifications.length,
      separatorBuilder: (context, index) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final notification = state.notifications[index];
        return _buildNotificationCard(notification, isDark);
      },
    );
  }

  Widget _buildNotificationCard(NotificationData notification, bool isDark) {
    final timestamp = DateTime.fromMillisecondsSinceEpoch(notification.timestamp * 1000);
    final timeAgo = _formatTimeAgo(timestamp);

    return Card(
      color: notification.read
          ? null
          : (isDark ? AppTheme.primary.withAlpha(15) : AppTheme.primary.withAlpha(10)),
      child: InkWell(
        onTap: () => _handleNotificationTap(notification),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Icon
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: _getNotificationColor(notification.type).withAlpha(25),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  _getNotificationIcon(notification.type),
                  color: _getNotificationColor(notification.type),
                  size: 24,
                ),
              ),
              const SizedBox(width: 16),

              // Content
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _getNotificationTitle(notification),
                            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: notification.read ? FontWeight.normal : FontWeight.bold,
                                ),
                          ),
                        ),
                        if (!notification.read)
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: AppTheme.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _getNotificationDescription(notification),
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: isDark
                                ? AppTheme.darkTextSecondary
                                : AppTheme.lightTextSecondary,
                          ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(
                          Icons.access_time,
                          size: 14,
                          color: isDark
                              ? AppTheme.darkTextSecondary
                              : AppTheme.lightTextSecondary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          timeAgo,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: isDark
                                    ? AppTheme.darkTextSecondary
                                    : AppTheme.lightTextSecondary,
                              ),
                        ),
                        const Spacer(),
                        // Action buttons
                        if (!notification.read)
                          TextButton.icon(
                            onPressed: () => _markAsRead(notification.id),
                            icon: const Icon(Icons.check, size: 16),
                            label: const Text('Mark Read'),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                        IconButton(
                          onPressed: () => _deleteNotification(notification.id),
                          icon: const Icon(Icons.close, size: 18),
                          tooltip: 'Dismiss',
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Color _getNotificationColor(String type) {
    switch (type) {
      case 'quota_breach':
        return AppTheme.error;
      case 'quota_warning':
        return AppTheme.warning;
      case 'auto_upgrade': // Legacy support
        return AppTheme.warning;
      default:
        return AppTheme.info;
    }
  }

  IconData _getNotificationIcon(String type) {
    switch (type) {
      case 'quota_breach':
        return Icons.warning_amber;
      case 'quota_warning':
        return Icons.trending_up;
      case 'auto_upgrade': // Legacy support
        return Icons.upgrade;
      default:
        return Icons.notifications;
    }
  }

  String _getNotificationTitle(NotificationData notification) {
    switch (notification.type) {
      case 'quota_breach':
        return 'Quota Exceeded';
      case 'quota_warning':
        return 'Quota Warning';
      case 'auto_upgrade': // Legacy support
        return 'Tenant Auto-Upgraded';
      default:
        return 'Notification';
    }
  }

  String _getNotificationDescription(NotificationData notification) {
    final tenantName = notification.tenantName ?? notification.tenantId;

    switch (notification.type) {
      case 'quota_breach':
        final quotaLabel = notification.quotaType == 'bandwidth' ? 'bandwidth' : 'RPS';
        final current = notification.currentValue ?? '?';
        final max = notification.maxValue ?? '?';
        return '$tenantName exceeded $quotaLabel quota ($current / $max)';
      case 'quota_warning':
        return '$tenantName is approaching their quota limit';
      case 'auto_upgrade': // Legacy support
        final oldPlan = notification.oldPlan ?? 'unknown';
        final newPlan = notification.newPlan ?? 'unknown';
        final reason = notification.reason ?? 'quota exceeded';
        return '$tenantName was upgraded from $oldPlan to $newPlan due to $reason';
      default:
        return 'Notification for $tenantName';
    }
  }

  String _formatTimeAgo(DateTime timestamp) {
    final now = DateTime.now();
    final difference = now.difference(timestamp);

    if (difference.inMinutes < 1) {
      return 'Just now';
    } else if (difference.inMinutes < 60) {
      return '${difference.inMinutes}m ago';
    } else if (difference.inHours < 24) {
      return '${difference.inHours}h ago';
    } else if (difference.inDays < 7) {
      return '${difference.inDays}d ago';
    } else {
      return DateFormat('MMM d, y').format(timestamp);
    }
  }

  void _handleNotificationTap(NotificationData notification) {
    // Mark as read if unread
    if (!notification.read) {
      ref.read(notificationProvider.notifier).markAsRead(notification.id);
    }

    // Navigate to tenant if it's a tenant-related notification
    if (notification.tenantId.isNotEmpty) {
      context.go('/tenants/${notification.tenantId}');
    }
  }

  Future<void> _markAsRead(String id) async {
    await ref.read(notificationProvider.notifier).markAsRead(id);
  }

  Future<void> _markAllAsRead() async {
    await ref.read(notificationProvider.notifier).markAllAsRead();
  }

  Future<void> _deleteNotification(String id) async {
    await ref.read(notificationProvider.notifier).deleteNotification(id);
  }
}
