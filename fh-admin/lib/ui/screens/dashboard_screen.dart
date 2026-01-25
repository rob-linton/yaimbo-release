import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/metrics_tick.dart';
import '../../providers/auth_provider.dart';
import '../../providers/metrics_provider.dart';
import '../../providers/screen_context_provider.dart';
import '../../providers/tenant_provider.dart';
import '../widgets/ai_health_card.dart';
import '../widgets/flowing_time_series_chart.dart';
import '../widgets/tls_health_card.dart';

/// Dashboard screen with embedded real-time metrics wall monitor.
///
/// - Tenant users: See metrics for their tenant
/// - Super admin: See global metrics by default, with dropdown to select individual tenant
class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  /// Selected tenant ID for metrics display
  /// null means global metrics (for super admin)
  String? _selectedTenantId;

  /// Track if we've initialized
  bool _initialized = false;

  /// Current metrics notifier (stored for safe disposal)
  RealTimeMetricsNotifier? _currentNotifier;

  /// Screen context notifier (cached for safe disposal)
  ScreenContextNotifier? _screenContextNotifier;

  /// Selected timeframe for chart display (number of points)
  int _displayPoints = 120; // Default 2 minutes

  /// Timeframe options: (label, points)
  static const _timeframeOptions = [
    (label: '1m', points: 60),
    (label: '2m', points: 120),
    (label: '5m', points: 300),
    (label: '15m', points: 900),
  ];

  /// Get the last N points from history, or all if less available
  List<double> _sliceHistory(List<double> history) {
    if (history.length <= _displayPoints) return history;
    return history.sublist(history.length - _displayPoints);
  }

  @override
  void initState() {
    super.initState();
    // Cache the screen context notifier for safe disposal
    _screenContextNotifier = ref.read(screenContextProvider.notifier);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initialize();
    });
  }

  void _initialize() {
    if (_initialized) return;
    _initialized = true;

    final authState = ref.read(authProvider);

    if (authState.isSuperAdmin) {
      // Super admin: default to global metrics, load tenant list for dropdown
      setState(() {
        _selectedTenantId = null; // null = global
      });
      ref.read(tenantListProvider.notifier).loadTenants();
    } else if (authState.tenantId != null) {
      // Tenant user: use their tenant
      setState(() {
        _selectedTenantId = authState.tenantId;
      });
    }

    // Connect to metrics stream
    _connectToMetrics();
    _updateScreenContext();
  }

  String get _effectiveTenantId =>
      _selectedTenantId ?? globalMetricsTenantId;

  void _connectToMetrics() {
    _currentNotifier = ref.read(realTimeMetricsProvider(_effectiveTenantId).notifier);
    _currentNotifier!.connect();
  }

  void _disconnectFromMetrics() {
    _currentNotifier?.disconnect();
    _currentNotifier = null;
  }

  void _onTenantSelected(String? tenantId) {
    if (tenantId == _selectedTenantId) return;

    _disconnectFromMetrics();
    setState(() {
      _selectedTenantId = tenantId;
    });
    _connectToMetrics();
    _updateScreenContext();
  }

  @override
  void dispose() {
    // Use cached notifier - ref.read() is invalid after widget disposal
    _screenContextNotifier?.clearContext();
    // Disconnect synchronously - the notifier's _disposed flag prevents state updates
    _currentNotifier?.disconnect();
    _currentNotifier = null;
    super.dispose();
  }

  void _updateScreenContext() {
    ref.read(screenContextProvider.notifier).setContext(
      ScreenContext(
        screenType: ScreenType.dashboard,
        tenantId: _selectedTenantId ?? 'global',
        focusData: {
          'view': _selectedTenantId == null ? 'global' : 'tenant',
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final metricsState = ref.watch(realTimeMetricsProvider(_effectiveTenantId));
    final latestTick = metricsState.latestTick;

    return Theme(
      // Force dark theme for wall monitor style
      data: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0D1117),
      ),
      child: Scaffold(
        backgroundColor: const Color(0xFF0D1117),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                // Header with tenant selector (super admin) or tenant name
                _buildHeader(authState, metricsState, latestTick),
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
                          maxPoints: _displayPoints,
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
                          maxPoints: _displayPoints,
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
                                label: 'Connections',
                                value: latestTick?.connections.toDouble() ?? 0,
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
                            const SizedBox(width: 16),
                            const Expanded(
                              child: TlsHealthCard(
                                height: 140,
                                darkMode: true,
                              ),
                            ),
                            const SizedBox(width: 16),
                            const Expanded(
                              child: AiHealthCard(
                                height: 140,
                                darkMode: true,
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
    );
  }

  Widget _buildHeader(AuthState authState, RealTimeMetricsState metricsState, MetricsTick? latestTick) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        // Left side: Tenant selector or tenant name
        Flexible(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (authState.isSuperAdmin) ...[
                // Super admin: dropdown to select tenant
                _buildTenantDropdown(),
              ] else ...[
                // Tenant user: show tenant name
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.grey[850],
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.apartment, size: 16, color: Colors.grey),
                      const SizedBox(width: 8),
                      Text(
                        authState.tenantId ?? 'Unknown',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(width: 16),
              // Last update time
              if (metricsState.lastTickTime != null)
                Flexible(
                  child: Text(
                    'Last update: ${_formatTime(metricsState.lastTickTime!)}',
                    style: TextStyle(
                      color: metricsState.isStale ? Colors.amber : Colors.grey,
                      fontSize: 12,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        ),

        // Right side: Timeframe selector + Connection status
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildTimeframeSelector(),
            const SizedBox(width: 16),
            _buildConnectionStatus(metricsState.connectionState, metricsState.isStale),
          ],
        ),
      ],
    );
  }

  Widget _buildTimeframeSelector() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.grey[850],
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: _timeframeOptions.map((opt) {
          final isSelected = _displayPoints == opt.points;
          return GestureDetector(
            onTap: () => setState(() => _displayPoints = opt.points),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: isSelected ? Colors.blue.withAlpha(50) : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                opt.label,
                style: TextStyle(
                  color: isSelected ? Colors.blue : Colors.grey[400],
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                  fontSize: 13,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildTenantDropdown() {
    final tenantListState = ref.watch(tenantListProvider);
    final tenantIds = tenantListState.tenantIds;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.grey[850],
        borderRadius: BorderRadius.circular(8),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String?>(
          value: _selectedTenantId,
          dropdownColor: Colors.grey[850],
          icon: const Icon(Icons.arrow_drop_down, color: Colors.grey),
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w500,
          ),
          items: [
            // Global option (default)
            const DropdownMenuItem<String?>(
              value: null,
              child: Row(
                children: [
                  Icon(Icons.public, size: 16, color: Colors.blue),
                  SizedBox(width: 8),
                  Text('All Tenants (Global)'),
                ],
              ),
            ),
            // Individual tenants
            ...tenantIds.map((tenantId) => DropdownMenuItem<String?>(
                  value: tenantId,
                  child: Row(
                    children: [
                      const Icon(Icons.apartment, size: 16, color: Colors.grey),
                      const SizedBox(width: 8),
                      Text(tenantId),
                    ],
                  ),
                )),
          ],
          onChanged: _onTenantSelected,
        ),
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
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    color: Colors.grey[400],
                    fontSize: 12,
                  ),
                  overflow: TextOverflow.ellipsis,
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
              Flexible(
                child: Text(
                  'Status Codes',
                  style: TextStyle(
                    color: Colors.grey[400],
                    fontSize: 12,
                  ),
                  overflow: TextOverflow.ellipsis,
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
    } else if (value < 1 && value > 0) {
      // Show 2 decimal places for sub-1 values (e.g., 0.09ms latency)
      return value.toStringAsFixed(2);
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
