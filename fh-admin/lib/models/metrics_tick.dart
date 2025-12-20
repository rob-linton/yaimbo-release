/// Real-time metrics tick received from WebSocket
class MetricsTick {
  final DateTime timestamp;
  final double rps; // requests per second (delta-based)
  final double eps; // errors per second
  final int connections; // active connections (instantaneous gauge)
  final int websockets; // active websockets
  final double avgLatencyMs;
  final double avgConnections; // average concurrent connections (computed: rps × latency)
  final Map<String, int> statusCodes;
  final int bytesIn;
  final int bytesOut;

  const MetricsTick({
    required this.timestamp,
    required this.rps,
    required this.eps,
    required this.connections,
    required this.websockets,
    required this.avgLatencyMs,
    required this.avgConnections,
    required this.statusCodes,
    required this.bytesIn,
    required this.bytesOut,
  });

  /// RPS value for display (delta-based, always accurate)
  double get displayRps => rps;

  factory MetricsTick.fromJson(Map<String, dynamic> json) {
    return MetricsTick(
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        (json['ts'] as int) * 1000,
      ),
      rps: (json['rps'] as num).toDouble(),
      eps: (json['eps'] as num).toDouble(),
      connections: json['connections'] as int? ?? 0,
      websockets: json['websockets'] as int? ?? 0,
      avgLatencyMs: (json['latency_ms'] as num?)?.toDouble() ?? 0,
      avgConnections: (json['avg_connections'] as num?)?.toDouble() ?? 0,
      statusCodes: (json['status_codes'] as Map<String, dynamic>?)
              ?.map((k, v) => MapEntry(k, v as int)) ??
          {},
      bytesIn: json['bytes_in'] as int? ?? 0,
      bytesOut: json['bytes_out'] as int? ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'ts': timestamp.millisecondsSinceEpoch ~/ 1000,
        'rps': rps,
        'eps': eps,
        'connections': connections,
        'websockets': websockets,
        'latency_ms': avgLatencyMs,
        'avg_connections': avgConnections,
        'status_codes': statusCodes,
        'bytes_in': bytesIn,
        'bytes_out': bytesOut,
      };

  MetricsTick copyWith({
    DateTime? timestamp,
    double? rps,
    double? eps,
    int? connections,
    int? websockets,
    double? avgLatencyMs,
    double? avgConnections,
    Map<String, int>? statusCodes,
    int? bytesIn,
    int? bytesOut,
  }) {
    return MetricsTick(
      timestamp: timestamp ?? this.timestamp,
      rps: rps ?? this.rps,
      eps: eps ?? this.eps,
      connections: connections ?? this.connections,
      websockets: websockets ?? this.websockets,
      avgLatencyMs: avgLatencyMs ?? this.avgLatencyMs,
      avgConnections: avgConnections ?? this.avgConnections,
      statusCodes: statusCodes ?? this.statusCodes,
      bytesIn: bytesIn ?? this.bytesIn,
      bytesOut: bytesOut ?? this.bytesOut,
    );
  }

  /// Create an empty tick (for initial state)
  static MetricsTick empty() => MetricsTick(
        timestamp: DateTime.now(),
        rps: 0,
        eps: 0,
        connections: 0,
        websockets: 0,
        avgLatencyMs: 0,
        avgConnections: 0,
        statusCodes: const {},
        bytesIn: 0,
        bytesOut: 0,
      );

  @override
  String toString() =>
      'MetricsTick(rps: $rps, eps: $eps, conn: $connections, ws: $websockets)';
}

/// Connection state for the metrics WebSocket
enum MetricsConnectionState {
  disconnected,
  connecting,
  connected,
  reconnecting,
}
