import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../providers/auth_provider.dart';
import '../../../providers/metrics_provider.dart';
import '../../../providers/tenant_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/stat_card.dart';
import '../../widgets/time_series_chart.dart';
import '../../widgets/donut_chart.dart';

class MetricsDashboardScreen extends ConsumerStatefulWidget {
  const MetricsDashboardScreen({super.key});

  @override
  ConsumerState<MetricsDashboardScreen> createState() =>
      _MetricsDashboardScreenState();
}

class _MetricsDashboardScreenState
    extends ConsumerState<MetricsDashboardScreen> {
  String? _selectedTenantId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final authState = ref.read(authProvider);
      if (authState.isSuperAdmin) {
        ref.read(tenantListProvider.notifier).loadTenants();
      } else if (authState.tenantId != null) {
        setState(() => _selectedTenantId = authState.tenantId);
        _loadMetrics();
      }
    });
  }

  void _loadMetrics() {
    if (_selectedTenantId != null) {
      final notifier = ref.read(metricsProvider(_selectedTenantId!).notifier);
      notifier.loadAllMetrics();
      notifier.startAutoRefresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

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
                      'Metrics Dashboard',
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Real-time traffic and performance metrics',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: isDark
                                ? AppTheme.darkTextSecondary
                                : AppTheme.lightTextSecondary,
                          ),
                    ),
                  ],
                ),
              ),
              if (_selectedTenantId != null) ...[
                _buildPeriodSelector(isDark),
                const SizedBox(width: 12),
                FilledButton.icon(
                  onPressed: () {
                    context.push('/metrics/wall/$_selectedTenantId');
                  },
                  icon: const Icon(Icons.monitor, size: 18),
                  label: const Text('Wall Monitor'),
                  style: FilledButton.styleFrom(
                    backgroundColor: isDark ? Colors.blue[700] : Colors.blue,
                  ),
                ),
                const SizedBox(width: 12),
                IconButton(
                  icon: const Icon(Icons.refresh),
                  onPressed: _loadMetrics,
                  tooltip: 'Refresh',
                ),
                const SizedBox(width: 4),
                IconButton(
                  icon: Icon(Icons.delete_outline, color: AppTheme.error),
                  onPressed: () => _showResetMetricsDialog(context, isDark),
                  tooltip: 'Reset Metrics',
                ),
              ],
            ],
          ),
          const SizedBox(height: 24),

          // Tenant selector for super admin
          if (authState.isSuperAdmin) ...[
            _buildTenantSelector(isDark),
            const SizedBox(height: 24),
          ],

          // Dashboard content
          Expanded(
            child: _selectedTenantId == null
                ? _buildSelectTenantPrompt(isDark)
                : _buildDashboard(_selectedTenantId!, isDark),
          ),
        ],
      ),
    );
  }

  Widget _buildTenantSelector(bool isDark) {
    final tenantListState = ref.watch(tenantListProvider);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(
              Icons.business,
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
            const SizedBox(width: 12),
            Text(
              'Tenant:',
              style: TextStyle(
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: tenantListState.isLoading
                  ? const LinearProgressIndicator()
                  : DropdownButtonFormField<String>(
                      initialValue: _selectedTenantId,
                      decoration: InputDecoration(
                        hintText: 'Select a tenant',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                      ),
                      items: tenantListState.tenantIds.map((id) {
                        return DropdownMenuItem(
                          value: id,
                          child: Text(id),
                        );
                      }).toList(),
                      onChanged: (value) {
                        if (value != null) {
                          setState(() => _selectedTenantId = value);
                          _loadMetrics();
                        }
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPeriodSelector(bool isDark) {
    if (_selectedTenantId == null) return const SizedBox.shrink();

    final metricsState = ref.watch(metricsProvider(_selectedTenantId!));

    return Container(
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: MetricsPeriod.values.map((period) {
          final isSelected = metricsState.selectedPeriod == period;
          return InkWell(
            onTap: () {
              ref.read(metricsProvider(_selectedTenantId!).notifier).setPeriod(period);
            },
            borderRadius: BorderRadius.circular(6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: isSelected ? AppTheme.primary.withAlpha(25) : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                period.label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                  color: isSelected ? AppTheme.primary : null,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildSelectTenantPrompt(bool isDark) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.analytics_outlined,
            size: 64,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
          const SizedBox(height: 16),
          Text(
            'Select a tenant',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            'Choose a tenant from the dropdown above to view metrics',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                ),
          ),
        ],
      ),
    );
  }

  Widget _buildDashboard(String tenantId, bool isDark) {
    final metricsState = ref.watch(metricsProvider(tenantId));
    final summary = metricsState.summary;
    final isLoading = metricsState.isLoading;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Last updated indicator
          if (metricsState.lastUpdated != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: AppTheme.success,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Last updated: ${_formatTime(metricsState.lastUpdated!)}',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark
                          ? AppTheme.darkTextSecondary
                          : AppTheme.lightTextSecondary,
                    ),
                  ),
                ],
              ),
            ),

          // Error message
          if (metricsState.error != null)
            Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppTheme.error.withAlpha(25),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppTheme.error.withAlpha(50)),
              ),
              child: Row(
                children: [
                  Icon(Icons.error_outline, color: AppTheme.error),
                  const SizedBox(width: 12),
                  Expanded(child: Text(metricsState.error!)),
                  TextButton(
                    onPressed: _loadMetrics,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),

          // Stat cards row 1 - IntrinsicHeight ensures all cards have same height
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: StatCard(
                    title: 'Total Requests',
                    value: formatNumber(summary?.totalRequests ?? 0),
                    icon: Icons.swap_horiz,
                    color: AppTheme.primary,
                    delta: summary?.requestsDelta.toDouble(),
                    deltaIsGood: true,
                    deltaFormatter: (v) => '${v >= 0 ? '+' : ''}${v.toInt()}',
                    sparkline: metricsState.requestsTimeSeries
                        .map((p) => p.value)
                        .toList(),
                    isLoading: isLoading,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: StatCard(
                    title: 'Error Rate',
                    value: '${(summary?.errorRate ?? 0).toStringAsFixed(2)}%',
                    subtitle: summary?.proxyErrors != null && summary!.proxyErrors > 0
                        ? '${summary.proxyErrors} proxy errors'
                        : null,
                    icon: Icons.error_outline,
                    color: AppTheme.error,
                    deltaIsGood: false,
                    isLoading: isLoading,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: StatCard(
                    title: 'Avg Latency',
                    value: formatDuration(summary?.avgLatencyMs ?? 0),
                    subtitle: 'p50 response time',
                    icon: Icons.speed,
                    color: AppTheme.warning,
                    delta: summary?.latencyDelta,
                    deltaIsGood: false,
                    deltaFormatter: (v) => '${v >= 0 ? '+' : ''}${v.toInt()}ms',
                    isLoading: isLoading,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: StatCard(
                    title: 'Active Connections',
                    value: '${summary?.activeConnections ?? 0}',
                    subtitle: '${summary?.activeWebSockets ?? 0} WebSockets',
                    icon: Icons.cable,
                    color: AppTheme.info,
                    isLoading: isLoading,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Stat cards row 2 - Bytes in/out
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: StatCard(
                    title: 'Bytes In',
                    value: formatBytes(summary?.bytesIn ?? 0),
                    subtitle: 'Total ingress',
                    icon: Icons.download,
                    color: const Color(0xFF10B981), // Green
                    isLoading: isLoading,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: StatCard(
                    title: 'Bytes Out',
                    value: formatBytes(summary?.bytesOut ?? 0),
                    subtitle: 'Total egress',
                    icon: Icons.upload,
                    color: const Color(0xFF8B5CF6), // Purple
                    isLoading: isLoading,
                  ),
                ),
                const SizedBox(width: 16),
                // Empty slots to maintain grid alignment
                const Expanded(child: SizedBox()),
                const SizedBox(width: 16),
                const Expanded(child: SizedBox()),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Charts row 1 - Requests time series and distribution charts
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Time series chart
                Expanded(
                  flex: 2,
                  child: TimeSeriesChart(
                    title: 'Requests Over Time',
                    data: metricsState.requestsTimeSeries,
                    color: AppTheme.primary,
                    valueFormatter: (v) => formatNumber(v),
                    isLoading: isLoading,
                    trailing: _buildPeriodSelector(isDark),
                  ),
                ),
                const SizedBox(width: 16),
                // Status code chart
                Expanded(
                  child: StatusCodeChart(
                    status2xx: summary?.status2xx ?? 0,
                    status3xx: summary?.status3xx ?? 0,
                    status4xx: summary?.status4xx ?? 0,
                    status5xx: summary?.status5xx ?? 0,
                    isLoading: isLoading,
                  ),
                ),
                const SizedBox(width: 16),
                // Method distribution chart
                Expanded(
                  child: MethodDistributionChart(
                    methods: summary?.methods ?? {},
                    isLoading: isLoading,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Charts row 2 - Latency time series
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 2,
                  child: TimeSeriesChart(
                    title: 'Latency Over Time',
                    data: metricsState.latencyTimeSeries,
                    color: AppTheme.warning,
                    valueFormatter: (v) => formatDuration(v),
                    isLoading: isLoading,
                  ),
                ),
                const SizedBox(width: 16),
                // Empty slots to maintain grid alignment
                const Expanded(child: SizedBox()),
                const SizedBox(width: 16),
                const Expanded(child: SizedBox()),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Bottom row - IntrinsicHeight ensures both panels have same height
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top routes
                Expanded(
                  flex: 2,
                  child: _buildTopRoutes(metricsState, isDark),
                ),
                const SizedBox(width: 16),
                // Recent errors
                Expanded(
                  child: _buildRecentErrors(metricsState, isDark),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopRoutes(MetricsState metricsState, bool isDark) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Top Routes',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 16),
            if (metricsState.isLoading)
              const Center(child: CircularProgressIndicator())
            else if (metricsState.routeMetrics.isEmpty)
              Text(
                'No route data available',
                style: TextStyle(
                  color: isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                  fontStyle: FontStyle.italic,
                ),
              )
            else
              ...metricsState.routeMetrics.take(5).map((route) {
                final maxRequests = metricsState.routeMetrics
                    .map((r) => r.requests)
                    .reduce((a, b) => a > b ? a : b);

                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              route.routeId,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 13,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            formatNumber(route.requests),
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: AppTheme.primary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: maxRequests > 0 ? route.requests / maxRequests : 0,
                          backgroundColor: AppTheme.primary.withAlpha(25),
                          valueColor: AlwaysStoppedAnimation(AppTheme.primary),
                          minHeight: 4,
                        ),
                      ),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  Widget _buildRecentErrors(MetricsState metricsState, bool isDark) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Recent Errors',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                if (metricsState.recentErrors.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppTheme.error.withAlpha(25),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${metricsState.recentErrors.length}',
                      style: TextStyle(
                        color: AppTheme.error,
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            if (metricsState.isLoading)
              const Center(child: CircularProgressIndicator())
            else if (metricsState.recentErrors.isEmpty)
              Row(
                children: [
                  Icon(
                    Icons.check_circle,
                    color: AppTheme.success,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'No recent errors',
                    style: TextStyle(
                      color: AppTheme.success,
                    ),
                  ),
                ],
              )
            else
              ...metricsState.recentErrors.take(5).map((error) {
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.error.withAlpha(10),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppTheme.error.withAlpha(25)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.error,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              '${error.statusCode}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              error.path,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            _formatTimeAgo(error.timestamp),
                            style: TextStyle(
                              fontSize: 11,
                              color: isDark
                                  ? AppTheme.darkTextSecondary
                                  : AppTheme.lightTextSecondary,
                            ),
                          ),
                        ],
                      ),
                      if (error.message.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          error.message,
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark
                                ? AppTheme.darkTextSecondary
                                : AppTheme.lightTextSecondary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  String _formatTime(DateTime time) {
    return '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}:'
        '${time.second.toString().padLeft(2, '0')}';
  }

  String _formatTimeAgo(DateTime time) {
    final now = DateTime.now();
    final diff = now.difference(time);

    if (diff.inMinutes < 1) {
      return 'just now';
    } else if (diff.inMinutes < 60) {
      return '${diff.inMinutes}m ago';
    } else if (diff.inHours < 24) {
      return '${diff.inHours}h ago';
    } else {
      return '${diff.inDays}d ago';
    }
  }

  void _showResetMetricsDialog(BuildContext context, bool isDark) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: AppTheme.warning),
            const SizedBox(width: 12),
            const Text('Reset Metrics'),
          ],
        ),
        content: const Text(
          'This will permanently delete all metrics data for this tenant. '
          'This action cannot be undone.\n\n'
          'Are you sure you want to continue?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.error,
            ),
            onPressed: () async {
              final scaffoldMessenger = ScaffoldMessenger.of(context);
              Navigator.of(context).pop();
              if (_selectedTenantId != null) {
                final notifier = ref.read(metricsProvider(_selectedTenantId!).notifier);
                final keysDeleted = await notifier.resetMetrics();
                if (mounted) {
                  scaffoldMessenger.showSnackBar(
                    SnackBar(
                      content: Text(
                        keysDeleted >= 0
                            ? 'Metrics reset. $keysDeleted keys deleted.'
                            : 'Failed to reset metrics.',
                      ),
                      backgroundColor: keysDeleted >= 0 ? AppTheme.success : AppTheme.error,
                    ),
                  );
                }
              }
            },
            child: const Text('Reset'),
          ),
        ],
      ),
    );
  }
}
