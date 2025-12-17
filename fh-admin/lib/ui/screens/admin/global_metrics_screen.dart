import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/global_metrics_provider.dart';
import '../../../providers/metrics_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/stat_card.dart';
import '../../widgets/donut_chart.dart';

class GlobalMetricsScreen extends ConsumerStatefulWidget {
  const GlobalMetricsScreen({super.key});

  @override
  ConsumerState<GlobalMetricsScreen> createState() => _GlobalMetricsScreenState();
}

class _GlobalMetricsScreenState extends ConsumerState<GlobalMetricsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final notifier = ref.read(globalMetricsProvider.notifier);
      notifier.loadMetrics();
      notifier.startAutoRefresh();
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final metricsState = ref.watch(globalMetricsProvider);
    final summary = metricsState.summary;
    final isLoading = metricsState.isLoading;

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
                      'Global Metrics',
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'System-wide metrics across all tenants (Super-Admin only)',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: isDark
                                ? AppTheme.darkTextSecondary
                                : AppTheme.lightTextSecondary,
                          ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.refresh),
                onPressed: () => ref.read(globalMetricsProvider.notifier).loadMetrics(),
                tooltip: 'Refresh',
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Dashboard content
          Expanded(
            child: _buildDashboard(metricsState, isDark, isLoading, summary),
          ),
        ],
      ),
    );
  }

  Widget _buildDashboard(
    GlobalMetricsState metricsState,
    bool isDark,
    bool isLoading,
    GlobalMetricsSummary? summary,
  ) {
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
                    onPressed: () => ref.read(globalMetricsProvider.notifier).loadMetrics(),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),

          // Stat cards row 1 - Main metrics
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: StatCard(
                    title: 'Total Requests',
                    value: formatNumber(summary?.totalRequests ?? 0),
                    subtitle: 'Across all tenants',
                    icon: Icons.swap_horiz,
                    color: AppTheme.primary,
                    isLoading: isLoading,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: StatCard(
                    title: 'Error Rate',
                    value: '${(summary?.errorRate ?? 0).toStringAsFixed(2)}%',
                    subtitle: '${summary?.totalErrors ?? 0} total errors',
                    icon: Icons.error_outline,
                    color: AppTheme.error,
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
                const SizedBox(width: 16),
                Expanded(
                  child: StatCard(
                    title: 'Active Tenants',
                    value: '${summary?.tenantCount ?? 0}',
                    subtitle: 'Registered tenants',
                    icon: Icons.business,
                    color: AppTheme.warning,
                    isLoading: isLoading,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Stat cards row 2 - Bytes
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: StatCard(
                    title: 'Total Bytes In',
                    value: formatBytes(summary?.bytesIn ?? 0),
                    subtitle: 'Global ingress',
                    icon: Icons.download,
                    color: const Color(0xFF10B981),
                    isLoading: isLoading,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: StatCard(
                    title: 'Total Bytes Out',
                    value: formatBytes(summary?.bytesOut ?? 0),
                    subtitle: 'Global egress',
                    icon: Icons.upload,
                    color: const Color(0xFF8B5CF6),
                    isLoading: isLoading,
                  ),
                ),
                const SizedBox(width: 16),
                const Expanded(child: SizedBox()),
                const SizedBox(width: 16),
                const Expanded(child: SizedBox()),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Charts row - Status code distribution
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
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
                Expanded(
                  flex: 2,
                  child: _buildTenantComparisonTable(summary?.tenants ?? [], isDark, isLoading),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTenantComparisonTable(
    List<TenantMetricsSummary> tenants,
    bool isDark,
    bool isLoading,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tenant Comparison',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 16),
            if (isLoading)
              const Center(child: CircularProgressIndicator())
            else if (tenants.isEmpty)
              Text(
                'No tenants found',
                style: TextStyle(
                  color: isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                  fontStyle: FontStyle.italic,
                ),
              )
            else
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingTextStyle: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : Colors.black87,
                  ),
                  columns: const [
                    DataColumn(label: Text('Tenant')),
                    DataColumn(label: Text('Requests'), numeric: true),
                    DataColumn(label: Text('Errors'), numeric: true),
                    DataColumn(label: Text('Error %'), numeric: true),
                    DataColumn(label: Text('Conn'), numeric: true),
                    DataColumn(label: Text('WS'), numeric: true),
                  ],
                  rows: tenants.map((tenant) {
                    return DataRow(
                      cells: [
                        DataCell(
                          Text(
                            tenant.tenantId,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            formatNumber(tenant.requests),
                            style: TextStyle(color: AppTheme.primary),
                          ),
                        ),
                        DataCell(
                          Text(
                            '${tenant.errors}',
                            style: TextStyle(
                              color: tenant.errors > 0 ? AppTheme.error : null,
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            '${tenant.errorRate.toStringAsFixed(1)}%',
                            style: TextStyle(
                              color: tenant.errorRate > 5 ? AppTheme.error : null,
                            ),
                          ),
                        ),
                        DataCell(Text('${tenant.connections}')),
                        DataCell(Text('${tenant.websockets}')),
                      ],
                    );
                  }).toList(),
                ),
              ),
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
}
