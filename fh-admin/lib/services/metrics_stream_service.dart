import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/metrics_tick.dart';

/// WebSocket client for real-time metrics streaming with auto-reconnection.
class MetricsStreamService {
  final String baseUrl;
  final String token;

  WebSocketChannel? _channel;
  StreamController<MetricsTick>? _tickController;
  StreamController<MetricsConnectionState>? _stateController;

  MetricsConnectionState _connectionState = MetricsConnectionState.disconnected;
  String? _subscribedTenant;
  Timer? _reconnectTimer;
  Timer? _pingTimer;
  int _reconnectAttempts = 0;

  /// Maximum reconnect delay (30 seconds)
  static const maxReconnectDelay = Duration(seconds: 30);

  /// Base reconnect delay (1 second)
  static const baseReconnectDelay = Duration(seconds: 1);

  /// Ping interval (30 seconds)
  static const pingInterval = Duration(seconds: 30);

  /// Stale threshold - consider data stale after this duration without ticks
  static const staleThreshold = Duration(seconds: 5);

  DateTime? _lastTickTime;

  MetricsStreamService({
    required this.baseUrl,
    required this.token,
  });

  /// Stream of connection state changes
  Stream<MetricsConnectionState> get connectionStateStream {
    _stateController ??= StreamController<MetricsConnectionState>.broadcast();
    return _stateController!.stream;
  }

  /// Current connection state
  MetricsConnectionState get connectionState => _connectionState;

  /// Whether currently connected
  bool get isConnected => _connectionState == MetricsConnectionState.connected;

  /// Time of last tick received
  DateTime? get lastTickTime => _lastTickTime;

  /// Whether data is stale (no tick received recently)
  bool get isStale {
    if (_lastTickTime == null) return true;
    return DateTime.now().difference(_lastTickTime!) > staleThreshold;
  }

  /// Connect and subscribe to real-time metrics for a tenant.
  /// Returns a stream of MetricsTick events.
  Stream<MetricsTick> connect(String tenantId) {
    _subscribedTenant = tenantId;
    _tickController?.close();
    _tickController = StreamController<MetricsTick>.broadcast(
      onCancel: () {
        // Don't disconnect on cancel - allow reconnection
      },
    );

    _doConnect();
    return _tickController!.stream;
  }

  void _doConnect() {
    if (_subscribedTenant == null) return;

    _setConnectionState(MetricsConnectionState.connecting);

    try {
      // Build WebSocket URL
      final wsUrl = baseUrl.replaceFirst('http', 'ws');
      final uri = Uri.parse('$wsUrl/api/ws/metrics');

      _channel = WebSocketChannel.connect(uri);

      _channel!.stream.listen(
        _handleMessage,
        onDone: _handleDisconnect,
        onError: _handleError,
      );

      // Send authentication
      _send({
        'type': 'auth',
        'token': 'Bearer $token',
      });
    } catch (e) {
      _handleError(e);
    }
  }

  void _handleMessage(dynamic message) {
    try {
      final data = jsonDecode(message as String) as Map<String, dynamic>;
      final type = data['type'] as String?;

      switch (type) {
        case 'auth_success':
          // Authenticated - now subscribe to tenant
          _send({
            'type': 'subscribe',
            'tenant_id': _subscribedTenant,
          });
          break;

        case 'subscribed':
          // Successfully subscribed
          _setConnectionState(MetricsConnectionState.connected);
          _reconnectAttempts = 0;
          _startPingTimer();
          break;

        case 'tick':
          // Metrics tick
          final tick = MetricsTick.fromJson(data);
          _lastTickTime = DateTime.now();
          _tickController?.add(tick);
          break;

        case 'ping':
          // Respond to server ping
          _send({'type': 'pong'});
          break;

        case 'error':
          final code = data['code'] as String?;
          final errorMessage = data['message'] as String?;
          print('[MetricsStream] Error: $code - $errorMessage');
          if (code == 'AUTH_FAILED' || code == 'ACCESS_DENIED') {
            // Don't reconnect on auth errors
            _setConnectionState(MetricsConnectionState.disconnected);
          }
          break;

        default:
          // Unknown message type - ignore
          break;
      }
    } catch (e) {
      print('[MetricsStream] Failed to parse message: $e');
    }
  }

  void _handleDisconnect() {
    _stopPingTimer();
    _channel = null;

    if (_subscribedTenant != null) {
      _setConnectionState(MetricsConnectionState.reconnecting);
      _scheduleReconnect();
    } else {
      _setConnectionState(MetricsConnectionState.disconnected);
    }
  }

  void _handleError(dynamic error) {
    print('[MetricsStream] WebSocket error: $error');
    _handleDisconnect();
  }

  void _scheduleReconnect() {
    _reconnectTimer?.cancel();

    // Exponential backoff: 1s, 2s, 4s, 8s, ... up to 30s
    final delay = Duration(
      milliseconds: min(
        baseReconnectDelay.inMilliseconds * pow(2, _reconnectAttempts).toInt(),
        maxReconnectDelay.inMilliseconds,
      ),
    );

    _reconnectAttempts++;

    _reconnectTimer = Timer(delay, () {
      if (_subscribedTenant != null &&
          _connectionState == MetricsConnectionState.reconnecting) {
        _doConnect();
      }
    });
  }

  void _startPingTimer() {
    _stopPingTimer();
    _pingTimer = Timer.periodic(pingInterval, (_) {
      if (_channel != null) {
        _send({'type': 'pong'}); // Keep connection alive
      }
    });
  }

  void _stopPingTimer() {
    _pingTimer?.cancel();
    _pingTimer = null;
  }

  void _send(Map<String, dynamic> message) {
    try {
      _channel?.sink.add(jsonEncode(message));
    } catch (e) {
      print('[MetricsStream] Failed to send message: $e');
    }
  }

  void _setConnectionState(MetricsConnectionState state) {
    if (_connectionState != state) {
      _connectionState = state;
      _stateController?.add(state);
    }
  }

  /// Disconnect from the WebSocket
  void disconnect() {
    _subscribedTenant = null;
    _reconnectTimer?.cancel();
    _stopPingTimer();

    try {
      _channel?.sink.close();
    } catch (_) {}
    _channel = null;

    _setConnectionState(MetricsConnectionState.disconnected);
  }

  /// Dispose all resources
  void dispose() {
    disconnect();
    _tickController?.close();
    _tickController = null;
    _stateController?.close();
    _stateController = null;
  }

  /// Reconnect manually (e.g., after network recovery)
  void reconnect() {
    if (_subscribedTenant != null) {
      _reconnectAttempts = 0;
      _doConnect();
    }
  }

  /// Change subscription to a different tenant
  void switchTenant(String tenantId) {
    if (_subscribedTenant == tenantId) return;

    _subscribedTenant = tenantId;
    _lastTickTime = null;

    if (_channel != null && _connectionState == MetricsConnectionState.connected) {
      // Already connected - just resubscribe
      _send({
        'type': 'subscribe',
        'tenant_id': tenantId,
      });
    } else {
      // Need to reconnect
      disconnect();
      connect(tenantId);
    }
  }
}
