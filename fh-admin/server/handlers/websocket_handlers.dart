import 'dart:async';
import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../auth_service.dart';
import '../services/metrics_stream_service.dart';

/// WebSocket handler for real-time metrics streaming
class WebSocketHandlers {
  final MetricsStreamService metricsStreamService;
  final AuthService authService;

  /// Timeout for authentication (5 seconds)
  static const authTimeout = Duration(seconds: 5);

  /// Ping interval for keep-alive (30 seconds)
  static const pingInterval = Duration(seconds: 30);

  WebSocketHandlers({
    required this.metricsStreamService,
    required this.authService,
  });

  /// Creates the shelf handler for WebSocket upgrades at /api/ws/metrics
  Handler createHandler() {
    return webSocketHandler((WebSocketChannel channel, String? protocol) {
      _handleConnection(channel);
    });
  }

  Future<void> _handleConnection(WebSocketChannel channel) async {
    AuthSession? session;
    StreamSubscription<MetricsTick>? metricsSubscription;
    String? subscribedTenant;
    Timer? pingTimer;
    Timer? authTimer;

    // Set up auth timeout
    authTimer = Timer(authTimeout, () {
      if (session == null) {
        _sendError(channel, 'AUTH_TIMEOUT', 'Authentication timeout');
        channel.sink.close(4001, 'Authentication timeout');
      }
    });

    // Set up ping/pong for keep-alive
    pingTimer = Timer.periodic(pingInterval, (_) {
      try {
        _sendPing(channel);
      } catch (_) {
        // Connection closed
      }
    });

    // Handle incoming messages
    channel.stream.listen(
      (message) async {
        try {
          final data = jsonDecode(message as String) as Map<String, dynamic>;
          final type = data['type'] as String?;

          switch (type) {
            case 'auth':
              authTimer?.cancel();
              final token = data['token'] as String?;
              if (token == null) {
                _sendError(channel, 'AUTH_FAILED', 'Token required');
                return;
              }

              // Remove 'Bearer ' prefix if present
              final cleanToken =
                  token.startsWith('Bearer ') ? token.substring(7) : token;

              session = authService.verifyToken(cleanToken);
              if (session == null) {
                _sendError(channel, 'AUTH_FAILED', 'Invalid token');
                channel.sink.close(4002, 'Invalid token');
                return;
              }

              _sendAuthSuccess(channel, session!);
              // ignore: avoid_print
              print(
                  '[WebSocket] Authenticated: ${session!.isSuperAdmin ? "super-admin" : session!.tenantId}');
              break;

            case 'subscribe':
              if (session == null) {
                _sendError(channel, 'NOT_AUTHENTICATED', 'Please authenticate first');
                return;
              }

              final tenantId = data['tenant_id'] as String?;
              if (tenantId == null) {
                _sendError(channel, 'INVALID_REQUEST', 'tenant_id required');
                return;
              }

              // Check access
              if (!session!.isSuperAdmin && session!.tenantId != tenantId) {
                _sendError(channel, 'ACCESS_DENIED', 'Access denied to tenant $tenantId');
                return;
              }

              // Unsubscribe from previous tenant if any
              if (subscribedTenant != null) {
                metricsSubscription?.cancel();
                metricsStreamService.unsubscribe(subscribedTenant!);
              }

              // Subscribe to new tenant
              subscribedTenant = tenantId;
              final stream = metricsStreamService.subscribe(tenantId, session!);

              metricsSubscription = stream.listen(
                (tick) {
                  try {
                    channel.sink.add(jsonEncode(tick.toJson()));
                  } catch (_) {
                    // Connection closed
                  }
                },
                onError: (error) {
                  _sendError(channel, 'STREAM_ERROR', error.toString());
                },
              );

              _sendSubscribed(channel, tenantId);
              // ignore: avoid_print
              print('[WebSocket] Subscribed to tenant: $tenantId');
              break;

            case 'unsubscribe':
              if (subscribedTenant != null) {
                metricsSubscription?.cancel();
                metricsStreamService.unsubscribe(subscribedTenant!);
                _sendUnsubscribed(channel, subscribedTenant!);
                subscribedTenant = null;
              }
              break;

            case 'pong':
              // Client responded to ping, connection is alive
              break;

            default:
              _sendError(channel, 'UNKNOWN_MESSAGE', 'Unknown message type: $type');
          }
        } catch (e) {
          _sendError(channel, 'PARSE_ERROR', 'Failed to parse message: $e');
        }
      },
      onDone: () {
        // Cleanup on disconnect
        authTimer?.cancel();
        pingTimer?.cancel();
        metricsSubscription?.cancel();
        if (subscribedTenant != null) {
          metricsStreamService.unsubscribe(subscribedTenant!);
        }
        // ignore: avoid_print
        print('[WebSocket] Connection closed');
      },
      onError: (error) {
        // ignore: avoid_print
        print('[WebSocket] Error: $error');
      },
    );
  }

  void _sendError(WebSocketChannel channel, String code, String message) {
    try {
      channel.sink.add(jsonEncode({
        'type': 'error',
        'code': code,
        'message': message,
      }));
    } catch (_) {
      // Connection closed
    }
  }

  void _sendAuthSuccess(WebSocketChannel channel, AuthSession session) {
    try {
      channel.sink.add(jsonEncode({
        'type': 'auth_success',
        'is_super_admin': session.isSuperAdmin,
        'tenant_id': session.tenantId,
      }));
    } catch (_) {
      // Connection closed
    }
  }

  void _sendSubscribed(WebSocketChannel channel, String tenantId) {
    try {
      channel.sink.add(jsonEncode({
        'type': 'subscribed',
        'tenant_id': tenantId,
      }));
    } catch (_) {
      // Connection closed
    }
  }

  void _sendUnsubscribed(WebSocketChannel channel, String tenantId) {
    try {
      channel.sink.add(jsonEncode({
        'type': 'unsubscribed',
        'tenant_id': tenantId,
      }));
    } catch (_) {
      // Connection closed
    }
  }

  void _sendPing(WebSocketChannel channel) {
    try {
      channel.sink.add(jsonEncode({
        'type': 'ping',
        'ts': DateTime.now().millisecondsSinceEpoch,
      }));
    } catch (_) {
      // Connection closed
    }
  }
}
