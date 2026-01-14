import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/api_client.dart';
import 'auth_provider.dart';

/// Notification data from the API
class NotificationData {
  final String id;
  final String type;
  final String tenantId;
  final String? tenantName;
  final String? oldPlan;
  final String? newPlan;
  final String? reason;
  final String? quotaType; // 'rps' or 'bandwidth' for quota_breach
  final String? currentValue; // Current usage value for quota_breach
  final String? maxValue; // Max limit value for quota_breach
  final int timestamp;
  final bool read;

  NotificationData({
    required this.id,
    required this.type,
    required this.tenantId,
    this.tenantName,
    this.oldPlan,
    this.newPlan,
    this.reason,
    this.quotaType,
    this.currentValue,
    this.maxValue,
    required this.timestamp,
    required this.read,
  });

  factory NotificationData.fromJson(Map<String, dynamic> json) {
    return NotificationData(
      id: json['id'] as String,
      type: json['type'] as String,
      tenantId: json['tenant_id'] as String,
      tenantName: json['tenant_name'] as String?,
      oldPlan: json['old_plan'] as String?,
      newPlan: json['new_plan'] as String?,
      reason: json['reason'] as String?,
      quotaType: json['quota_type'] as String?,
      currentValue: json['current_value'] as String?,
      maxValue: json['max_value'] as String?,
      timestamp: json['timestamp'] as int,
      read: json['read'] as bool,
    );
  }

  DateTime get timestampDateTime =>
      DateTime.fromMillisecondsSinceEpoch(timestamp * 1000);

  /// Human-readable description of the notification
  String get description {
    final name = tenantName ?? tenantId;
    switch (type) {
      case 'quota_breach':
        final quotaLabel = quotaType == 'bandwidth' ? 'bandwidth' : 'RPS';
        return '$name exceeded $quotaLabel quota ($currentValue / $maxValue)';
      case 'auto_upgrade':
        // Legacy support for old notifications
        return '$name was auto-upgraded from $oldPlan to $newPlan';
      default:
        return 'Unknown notification type: $type';
    }
  }
}

/// State for notifications
class NotificationState {
  final List<NotificationData> notifications;
  final int unreadCount;
  final int total;
  final bool isLoading;
  final String? error;

  NotificationState({
    this.notifications = const [],
    this.unreadCount = 0,
    this.total = 0,
    this.isLoading = false,
    this.error,
  });

  NotificationState copyWith({
    List<NotificationData>? notifications,
    int? unreadCount,
    int? total,
    bool? isLoading,
    String? error,
  }) {
    return NotificationState(
      notifications: notifications ?? this.notifications,
      unreadCount: unreadCount ?? this.unreadCount,
      total: total ?? this.total,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }
}

/// Notifier for managing notification state
class NotificationNotifier extends StateNotifier<NotificationState> {
  final ApiClient _apiClient;

  NotificationNotifier(this._apiClient) : super(NotificationState());

  /// Load notifications from API
  Future<void> loadNotifications({int limit = 20, int offset = 0}) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final response = await _apiClient.get(
        '/api/notifications',
        queryParams: {
          'limit': limit.toString(),
          'offset': offset.toString(),
        },
      );

      final notificationsList = (response['notifications'] as List<dynamic>)
          .map((n) => NotificationData.fromJson(n as Map<String, dynamic>))
          .toList();

      state = state.copyWith(
        notifications: notificationsList,
        unreadCount: response['unread_count'] as int,
        total: response['total'] as int,
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  /// Load only unread count (for badge)
  Future<void> loadUnreadCount() async {
    try {
      final response = await _apiClient.get('/api/notifications/unread-count');
      state = state.copyWith(unreadCount: response['unread_count'] as int);
    } catch (e) {
      // Silently fail for badge updates
    }
  }

  /// Mark a notification as read
  Future<void> markAsRead(String id) async {
    try {
      await _apiClient.put('/api/notifications/$id/read');

      // Update local state
      final updatedNotifications = state.notifications.map((n) {
        if (n.id == id && !n.read) {
          return NotificationData(
            id: n.id,
            type: n.type,
            tenantId: n.tenantId,
            tenantName: n.tenantName,
            oldPlan: n.oldPlan,
            newPlan: n.newPlan,
            reason: n.reason,
            quotaType: n.quotaType,
            currentValue: n.currentValue,
            maxValue: n.maxValue,
            timestamp: n.timestamp,
            read: true,
          );
        }
        return n;
      }).toList();

      final newUnreadCount =
          state.unreadCount > 0 ? state.unreadCount - 1 : 0;
      state = state.copyWith(
        notifications: updatedNotifications,
        unreadCount: newUnreadCount,
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Mark all notifications as read
  Future<void> markAllAsRead() async {
    try {
      await _apiClient.put('/api/notifications/read-all');

      // Update local state
      final updatedNotifications = state.notifications.map((n) {
        return NotificationData(
          id: n.id,
          type: n.type,
          tenantId: n.tenantId,
          tenantName: n.tenantName,
          oldPlan: n.oldPlan,
          newPlan: n.newPlan,
          reason: n.reason,
          quotaType: n.quotaType,
          currentValue: n.currentValue,
          maxValue: n.maxValue,
          timestamp: n.timestamp,
          read: true,
        );
      }).toList();

      state = state.copyWith(
        notifications: updatedNotifications,
        unreadCount: 0,
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Delete a notification
  Future<void> deleteNotification(String id) async {
    try {
      // Check if it was unread before deleting
      final notification = state.notifications.firstWhere((n) => n.id == id);
      final wasUnread = !notification.read;

      await _apiClient.delete('/api/notifications/$id');

      // Update local state
      final updatedNotifications =
          state.notifications.where((n) => n.id != id).toList();
      final newUnreadCount =
          wasUnread && state.unreadCount > 0 ? state.unreadCount - 1 : state.unreadCount;

      state = state.copyWith(
        notifications: updatedNotifications,
        unreadCount: newUnreadCount,
        total: state.total - 1,
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }
}

/// Provider for notification state
final notificationProvider =
    StateNotifierProvider<NotificationNotifier, NotificationState>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return NotificationNotifier(apiClient);
});

/// Provider for just the unread count (auto-refreshing)
final unreadCountProvider = FutureProvider.autoDispose<int>((ref) async {
  final apiClient = ref.watch(apiClientProvider);
  try {
    final response = await apiClient.get('/api/notifications/unread-count');
    return response['unread_count'] as int;
  } catch (e) {
    return 0;
  }
});
