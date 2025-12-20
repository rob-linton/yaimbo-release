import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/metrics_tick.dart';
import '../../../providers/metrics_provider.dart';
import '../../widgets/flowing_time_series_chart.dart';

/// Full-screen wall monitor for real-time metrics display.
///
/// Designed for wall-mounted displays with:
/// - Dark mode only (better for ambient displays)
/// - Auto-hide cursor
/// - Graceful offline/stale handling
/// - No dialogs or error popups
/// - ESC key to exit
class WallMonitorScreen extends ConsumerStatefulWidget {
  final String tenantId;

  const WallMonitorScreen({
    super.key,
    required this.tenantId,
  });

  @override
  ConsumerState<WallMonitorScreen> createState() => _WallMonitorScreenState();
}

class _WallMonitorScreenState extends ConsumerState<WallMonitorScreen> {
  bool _cursorVisible = true;
  Timer? _cursorTimer;

  /// Wall monitor shows 2 minutes of history
  static const _maxPoints = 120;

  /// Slice history to match display points
  List<double> _sliceHistory(List<double> history) {
    if (history.length <= _maxPoints) return history;
    return history.sublist(history.length - _maxPoints);
  }

  @override
  void initState() {
    super.initState();
    _startCursorHideTimer();

    // Connect to real-time metrics
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(realTimeMetricsProvider(widget.tenantId).notifier).connect();
    });
  }

  @override
  void dispose() {
    _cursorTimer?.cancel();
    ref.read(realTimeMetricsProvider(widget.tenantId).notifier).disconnect();
    super.dispose();
  }

  void _startCursorHideTimer() {
    _cursorTimer?.cancel();
    _cursorTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() => _cursorVisible = false);
      }
    });
  }

  void _onMouseMove() {
    if (!_cursorVisible) {
      setState(() => _cursorVisible = true);
    }
    _startCursorHideTimer();
  }

  void _handleKeyEvent(KeyEvent event) {
    if (event is KeyDownEvent) {
      if (event.logicalKey == LogicalKeyboardKey.escape) {
        Navigator.of(context).pop();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final metricsState = ref.watch(realTimeMetricsProvider(widget.tenantId));
    final latestTick = metricsState.latestTick;

    return Theme(
      // Force dark theme for wall monitor
      data: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0D1117),
      ),
      child: KeyboardListener(
        focusNode: FocusNode()..requestFocus(),
        onKeyEvent: _handleKeyEvent,
        child: MouseRegion(
          cursor: _cursorVisible
              ? SystemMouseCursors.basic
              : SystemMouseCursors.none,
          onHover: (_) => _onMouseMove(),
          onEnter: (_) => _onMouseMove(),
          child: Scaffold(
            backgroundColor: const Color(0xFF0D1117),
            body: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    // Header with connection status
                    _buildHeader(metricsState, latestTick),
                    const SizedBox(height: 24),

                    // Main content
                    Expanded(
                      child: Column(
                        children: [
                          // RPS Chart
                          Expanded(
                            flex: 2,
                            child: FlowingTimeSeriesChart(
                              data: _sliceHistory(metricsState.rpsHistory),
                              dataTimestamp: metricsState.lastTickTime,
                              maxPoints: _maxPoints,
                              lineColor: const Color(0xFF3B82F6), // Blue
                              isStale: metricsState.isStale,
                              title: 'Requests per Second',
                              currentValue: latestTick != null
                                  ? _formatNumber(latestTick.displayRps)
                                  : '--',
                              unit: 'req/s',
                              height: double.infinity,
                            ),
                          ),
                          const SizedBox(height: 16),

                          // EPS Chart
                          Expanded(
                            flex: 2,
                            child: FlowingTimeSeriesChart(
                              data: _sliceHistory(metricsState.epsHistory),
                              dataTimestamp: metricsState.lastTickTime,
                              maxPoints: _maxPoints,
                              lineColor: const Color(0xFFEF4444), // Red
                              isStale: metricsState.isStale,
                              title: 'Errors per Second',
                              currentValue: latestTick != null
                                  ? _formatNumber(latestTick.eps)
                                  : '--',
                              unit: 'err/s',
                              height: double.infinity,
                            ),
                          ),
                          const SizedBox(height: 16),

                          // Bottom metrics row
                          SizedBox(
                            height: 140,
                            child: Row(
                              children: [
                                Expanded(
                                  child: _buildMetricCard(
                                    label: 'Avg Connections',
                                    value: latestTick?.avgConnections ?? 0,
                                    icon: Icons.link,
                                    color: const Color(0xFF10B981), // Green
                                    isStale: metricsState.isStale,
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: _buildMetricCard(
                                    label: 'WebSockets',
                                    value: latestTick?.websockets.toDouble() ?? 0,
                                    icon: Icons.sync_alt,
                                    color: const Color(0xFF8B5CF6), // Purple
                                    isStale: metricsState.isStale,
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: _buildMetricCard(
                                    label: 'Avg Latency',
                                    value: latestTick?.avgLatencyMs ?? 0,
                                    unit: 'ms',
                                    icon: Icons.speed,
                                    color: const Color(0xFFF59E0B), // Amber
                                    isStale: metricsState.isStale,
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: _buildStatusCodesSummary(
                                    latestTick,
                                    metricsState.isStale,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(RealTimeMetricsState state, MetricsTick? latestTick) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        // Tenant ID
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.grey[850],
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  const Icon(Icons.apartment, size: 16, color: Colors.grey),
                  const SizedBox(width: 8),
                  Text(
                    widget.tenantId,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            // Last update time
            if (state.lastTickTime != null)
              Text(
                'Last update: ${_formatTime(state.lastTickTime!)}',
                style: TextStyle(
                  color: state.isStale ? Colors.amber : Colors.grey,
                  fontSize: 12,
                ),
              ),
          ],
        ),

        // Connection status + Health badge
        Row(
          children: [
            _buildConnectionStatus(state.connectionState, state.isStale),
            if (latestTick?.isDegraded == true) ...[
              const SizedBox(width: 8),
              _buildHealthBadge(latestTick!.metricsHealth, latestTick.liveRps),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildHealthBadge(String health, double liveRps) {
    final color = health == 'degraded' ? Colors.amber : Colors.red;
    final label = health == 'degraded' ? 'Degraded' : 'Overloaded';
    final rpsText = liveRps > 0 ? '~${_formatNumber(liveRps)} req/s' : null;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withAlpha(40),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withAlpha(150), width: 1.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            health == 'degraded' ? Icons.warning_amber : Icons.error_outline,
            size: 16,
            color: color,
          ),
          const SizedBox(width: 6),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                ),
              ),
              if (rpsText != null)
                Text(
                  rpsText,
                  style: TextStyle(
                    color: color.withAlpha(200),
                    fontWeight: FontWeight.w500,
                    fontSize: 11,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildConnectionStatus(MetricsConnectionState state, bool isStale) {
    Color color;
    String label;
    IconData icon;
    bool showPulse = false;

    switch (state) {
      case MetricsConnectionState.connected:
        color = isStale ? Colors.amber : Colors.green;
        label = isStale ? 'Stale' : 'Live';
        icon = isStale ? Icons.warning_amber : Icons.circle;
        showPulse = !isStale;
        break;
      case MetricsConnectionState.connecting:
        color = Colors.amber;
        label = 'Connecting...';
        icon = Icons.sync;
        break;
      case MetricsConnectionState.reconnecting:
        color = Colors.amber;
        label = 'Reconnecting...';
        icon = Icons.sync;
        break;
      case MetricsConnectionState.disconnected:
        color = Colors.red;
        label = 'Offline';
        icon = Icons.cloud_off;
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withAlpha(30),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withAlpha(100)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showPulse)
            _PulsingDot(color: color)
          else
            Icon(icon, size: 12, color: color),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w500,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricCard({
    required String label,
    required double value,
    String? unit,
    required IconData icon,
    required Color color,
    required bool isStale,
  }) {
    final displayColor = isStale ? Colors.grey : color;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.grey[900],
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey[800]!),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: displayColor),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  color: Colors.grey[400],
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                _formatNumber(value),
                style: TextStyle(
                  color: displayColor,
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (unit != null) ...[
                const SizedBox(width: 4),
                Text(
                  unit,
                  style: TextStyle(
                    color: Colors.grey[500],
                    fontSize: 14,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatusCodesSummary(MetricsTick? tick, bool isStale) {
    final codes = tick?.statusCodes ?? {};

    int get2xx() => codes.entries
        .where((e) => e.key.startsWith('2'))
        .fold(0, (sum, e) => sum + e.value);
    int get4xx() => codes.entries
        .where((e) => e.key.startsWith('4'))
        .fold(0, (sum, e) => sum + e.value);
    int get5xx() => codes.entries
        .where((e) => e.key.startsWith('5'))
        .fold(0, (sum, e) => sum + e.value);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.grey[900],
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey[800]!),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Icon(
                Icons.http,
                size: 16,
                color: isStale ? Colors.grey : Colors.blue,
              ),
              const SizedBox(width: 8),
              Text(
                'Status Codes',
                style: TextStyle(
                  color: Colors.grey[400],
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildStatusBadge(
                '2xx',
                get2xx(),
                isStale ? Colors.grey : Colors.green,
              ),
              _buildStatusBadge(
                '4xx',
                get4xx(),
                isStale ? Colors.grey : Colors.amber,
              ),
              _buildStatusBadge(
                '5xx',
                get5xx(),
                isStale ? Colors.grey : Colors.red,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatusBadge(String label, int count, Color color) {
    return Column(
      children: [
        Text(
          _formatNumber(count.toDouble()),
          style: TextStyle(
            color: color,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        Text(
          label,
          style: TextStyle(
            color: Colors.grey[500],
            fontSize: 11,
          ),
        ),
      ],
    );
  }

  String _formatNumber(double value) {
    if (value >= 1000000) {
      return '${(value / 1000000).toStringAsFixed(1)}M';
    } else if (value >= 1000) {
      return '${(value / 1000).toStringAsFixed(1)}K';
    } else if (value == value.truncateToDouble()) {
      return value.toInt().toString();
    }
    return value.toStringAsFixed(1);
  }

  String _formatTime(DateTime time) {
    final now = DateTime.now();
    final diff = now.difference(time);

    if (diff.inSeconds < 5) {
      return 'just now';
    } else if (diff.inSeconds < 60) {
      return '${diff.inSeconds}s ago';
    } else if (diff.inMinutes < 60) {
      return '${diff.inMinutes}m ago';
    } else {
      return '${diff.inHours}h ago';
    }
  }
}

/// Pulsing dot animation for live indicator
class _PulsingDot extends StatefulWidget {
  final Color color;

  const _PulsingDot({required this.color});

  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 1500),
      vsync: this,
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final scale = 1.0 + 0.3 * _controller.value;
        final opacity = 1.0 - _controller.value * 0.5;

        return Stack(
          alignment: Alignment.center,
          children: [
            // Pulse ring
            Transform.scale(
              scale: scale,
              child: Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color.withAlpha((opacity * 100).round()),
                ),
              ),
            ),
            // Center dot
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: widget.color,
              ),
            ),
          ],
        );
      },
    );
  }
}
