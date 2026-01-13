import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../redis_service.dart';
import '../middleware/auth_middleware.dart';

/// Notification data structure
class NotificationData {
  final String id;
  final String type;
  final String tenantId;
  final String? tenantName;
  final String? oldPlan;
  final String? newPlan;
  final String? reason;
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
    required this.timestamp,
    required this.read,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'tenant_id': tenantId,
        'tenant_name': tenantName,
        'old_plan': oldPlan,
        'new_plan': newPlan,
        'reason': reason,
        'timestamp': timestamp,
        'read': read,
      };

  factory NotificationData.fromRedis(Map<String, String> data) {
    return NotificationData(
      id: data['id'] ?? '',
      type: data['type'] ?? 'unknown',
      tenantId: data['tenant_id'] ?? '',
      tenantName: data['tenant_name'],
      oldPlan: data['old_plan'],
      newPlan: data['new_plan'],
      reason: data['reason'],
      timestamp: int.tryParse(data['timestamp'] ?? '0') ?? 0,
      read: data['read'] == 'true',
    );
  }
}

class NotificationHandlers {
  final RedisService redisService;

  NotificationHandlers({required this.redisService});

  /// GET /api/notifications - List notifications (paginated)
  Future<Response> listNotifications(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      // Parse query params
      final params = request.url.queryParameters;
      final limit = int.tryParse(params['limit'] ?? '20') ?? 20;
      final offset = int.tryParse(params['offset'] ?? '0') ?? 0;
      final unreadOnly = params['unread_only'] == 'true';

      // Get notification IDs from pending list
      final allIds = await redisService.lrange('fh:notifications:pending', 0, -1);

      // Fetch notification data
      final notifications = <NotificationData>[];
      for (final id in allIds) {
        final data = await redisService.hgetall('fh:notification:$id');
        if (data.isNotEmpty) {
          final notification = NotificationData.fromRedis(data);
          if (!unreadOnly || !notification.read) {
            notifications.add(notification);
          }
        }
      }

      // Apply pagination
      final total = notifications.length;
      final paginated = notifications.skip(offset).take(limit).toList();

      // Get unread count
      final unreadCountStr =
          await redisService.get('fh:notifications:unread_count');
      final unreadCount = int.tryParse(unreadCountStr ?? '0') ?? 0;

      return Response.ok(
        jsonEncode({
          'notifications': paginated.map((n) => n.toJson()).toList(),
          'total': total,
          'unread_count': unreadCount,
          'limit': limit,
          'offset': offset,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({'error': 'Failed to list notifications: $e'}));
    }
  }

  /// GET /api/notifications/unread-count - Get unread notification count
  Future<Response> getUnreadCount(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      final unreadCountStr =
          await redisService.get('fh:notifications:unread_count');
      final unreadCount = int.tryParse(unreadCountStr ?? '0') ?? 0;

      return Response.ok(
        jsonEncode({'unread_count': unreadCount}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({'error': 'Failed to get unread count: $e'}));
    }
  }

  /// PUT /api/notifications/:id/read - Mark notification as read
  Future<Response> markAsRead(Request request, String id) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      // Check if notification exists
      final exists = await redisService.exists('fh:notification:$id');
      if (!exists) {
        return Response(404,
            body: jsonEncode({'error': 'Notification not found'}));
      }

      // Check if already read
      final currentRead =
          await redisService.hget('fh:notification:$id', 'read');
      if (currentRead != 'true') {
        // Mark as read
        await redisService.hset('fh:notification:$id', 'read', 'true');

        // Decrement unread count
        final unreadCountStr =
            await redisService.get('fh:notifications:unread_count');
        final unreadCount = int.tryParse(unreadCountStr ?? '0') ?? 0;
        if (unreadCount > 0) {
          await redisService.set(
              'fh:notifications:unread_count', (unreadCount - 1).toString());
        }
      }

      return Response.ok(
        jsonEncode({'success': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({'error': 'Failed to mark as read: $e'}));
    }
  }

  /// PUT /api/notifications/read-all - Mark all notifications as read
  Future<Response> markAllAsRead(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      // Get all notification IDs
      final allIds = await redisService.lrange('fh:notifications:pending', 0, -1);

      // Mark each as read
      for (final id in allIds) {
        await redisService.hset('fh:notification:$id', 'read', 'true');
      }

      // Reset unread count
      await redisService.set('fh:notifications:unread_count', '0');

      return Response.ok(
        jsonEncode({'success': true, 'marked_count': allIds.length}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({'error': 'Failed to mark all as read: $e'}));
    }
  }

  /// DELETE /api/notifications/:id - Delete/dismiss a notification
  Future<Response> deleteNotification(Request request, String id) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      // Check if notification exists
      final exists = await redisService.exists('fh:notification:$id');
      if (!exists) {
        return Response(404,
            body: jsonEncode({'error': 'Notification not found'}));
      }

      // Check if it was unread before deleting
      final wasUnread =
          await redisService.hget('fh:notification:$id', 'read') != 'true';

      // Delete notification data
      await redisService.del('fh:notification:$id');

      // Remove from pending list
      await redisService.lrem('fh:notifications:pending', 0, id);

      // Update unread count if needed
      if (wasUnread) {
        final unreadCountStr =
            await redisService.get('fh:notifications:unread_count');
        final unreadCount = int.tryParse(unreadCountStr ?? '0') ?? 0;
        if (unreadCount > 0) {
          await redisService.set(
              'fh:notifications:unread_count', (unreadCount - 1).toString());
        }
      }

      return Response.ok(
        jsonEncode({'success': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({'error': 'Failed to delete notification: $e'}));
    }
  }
}
