import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../providers/auth_provider.dart';
import '../../../providers/global_metrics_provider.dart';
import '../../../providers/metrics_provider.dart';
import '../../../providers/screen_context_provider.dart';
import '../../../providers/tenant_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/stat_card.dart';
import '../../widgets/donut_chart.dart';

/// Special value for "All Tenants (Global)" selection
const String _globalSelection = '__global__';

class MetricsDashboardScreen extends ConsumerStatefulWidget {
  const MetricsDashboardScreen({super.key});

  @override
  ConsumerState<MetricsDashboardScreen> createState() =>
      _MetricsDashboardScreenState();
}

class _MetricsDashboardScreenState
    extends ConsumerState<MetricsDashboardScreen> {
  /// Selected tenant ID for metrics display
  /// _globalSelection means global metrics (for super admin)
  /// null means not yet initialized
  String? _selectedTenantId;

  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initialize();
    });
  }

  void _initialize() {
    if (_initialized) return;
    _initialized = true;

    final authState = ref.read(authProvider);
    if (authState.isSuperAdmin) {
      // Super admin: default to global metrics
      setState(() => _selectedTenantId = _globalSelection);
      ref.read(tenantListProvider.notifier).loadTenants();
      _loadGlobalMetrics();
    } else if (authState.tenantId != null) {
      // Tenant user: use their tenant
      setState(() => _selectedTenantId = authState.tenantId);
      _loadTenantMetrics();
    }
    _updateScreenContext();
  }

  @override
  void dispose() {
    ref.read(screenContextProvider.notifier).clearContext();
    super.dispose();
  }

  void _updateScreenContext() {
    final effectiveTenantId = _isGlobalSelected ? 'global' : _selectedTenantId;
    if (effectiveTenantId == null) return;

    ref.read(screenContextProvider.notifier).setContext(
      ScreenContext(
        screenType: ScreenType.metrics,
        tenantId: effectiveTenantId,
        focusData: {
          'view': _isGlobalSelected ? 'global' : 'tenant',
        },
      ),
    );
  }

  bool get _isGlobalSelected => _selectedTenantId == _globalSelection;

  void _loadGlobalMetrics() {
    final notifier = ref.read(globalMetricsProvider.notifier);
    notifier.loadMetrics();
    notifier.startAutoRefresh();
  }

  void _loadTenantMetrics() {
    if (_selectedTenantId != null && !_isGlobalSelected) {
      final notifier = ref.read(metricsProvider(_selectedTenantId!).notifier);
      notifier.loadAllMetrics();
      notifier.startAutoRefresh();
    }
  }

  void _loadMetrics() {
    if (_isGlobalSelected) {
      _loadGlobalMetrics();
    } else {
      _loadTenantMetrics();
    }
    _updateScreenContext();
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
                if (!_isGlobalSelected) ...[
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
                ],
                IconButton(
                  icon: const Icon(Icons.refresh),
                  onPressed: _loadMetrics,
                  tooltip: 'Refresh',
                ),
                if (!_isGlobalSelected) ...[
                  const SizedBox(width: 4),
                  IconButton(
                    icon: Icon(Icons.delete_outline, color: AppTheme.error),
                    onPressed: () => _showResetMetricsDialog(context, isDark),
                    tooltip: 'Reset Metrics',
                  ),
                ],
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
                : _isGlobalSelected
                    ? _buildGlobalDashboard(isDark)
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
              _isGlobalSelected ? Icons.public : Icons.business,
              color: _isGlobalSelected
                  ? AppTheme.primary
                  : (isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary),
            ),
            const SizedBox(width: 12),
            Text(
              'View:',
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
                      decoration: const InputDecoration(
                        labelText: 'Tenant',
                        hintText: 'Select a tenant',
                      ),
                      items: [
                        // Global option at the top
                        const DropdownMenuItem(
                          value: _globalSelection,
                          child: Row(
                            children: [
                              Icon(Icons.public, size: 18, color: Colors.blue),
                              SizedBox(width: 8),
                              Text('All Tenants (Global)'),
                            ],
                          ),
                        ),
                        // Individual tenants
                        ...tenantListState.tenantIds.map((id) {
                          return DropdownMenuItem(
                            value: id,
                            child: Row(
                              children: [
                                const Icon(Icons.apartment, size: 18, color: Colors.grey),
                                const SizedBox(width: 8),
                                Text(id),
                              ],
                            ),
                          );
                        }),
                      ],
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

  Widget _buildGlobalDashboard(bool isDark) {
    final metricsState = ref.watch(globalMetricsProvider);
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
                    onPressed: _loadGlobalMetrics,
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
                    title: 'Active IPs',
                    value: '${summary?.trackedIps ?? 0}',
                    subtitle: 'Tracked in last hour',
                    icon: Icons.people,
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

          // Charts row - Status code distribution + Tenant comparison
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
                  child: _buildTenantComparisonTable(
                    summary?.tenants ?? [],
                    isDark,
                    isLoading,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Instances row
          _buildInstancesCard(metricsState, isDark),
        ],
      ),
    );
  }

  Widget _buildInstancesCard(GlobalMetricsState metricsState, bool isDark) {
    final instances = metricsState.instances;
    final isLoading = metricsState.isLoading;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(Icons.dns, color: AppTheme.primary, size: 20),
                ),
                const SizedBox(width: 12),
                Text(
                  'Proxy Instances',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(width: 12),
                if (instances != null && instances.count > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppTheme.success.withAlpha(25),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${instances.count} active',
                      style: TextStyle(
                        color: AppTheme.success,
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                      ),
                    ),
                  ),
                const Spacer(),
                if (instances != null && instances.count > 0) ...[
                  Text(
                    '${instances.totalConnections} connections',
                    style: TextStyle(
                      color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Text(
                    '${instances.totalWebsockets} websockets',
                    style: TextStyle(
                      color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 16),
            if (isLoading)
              const Center(child: CircularProgressIndicator())
            else if (instances == null || instances.count == 0)
              Text(
                'No active proxy instances',
                style: TextStyle(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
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
                    DataColumn(label: Text('Instance ID')),
                    DataColumn(label: Text('Status')),
                    DataColumn(label: Text('Connections'), numeric: true),
                    DataColumn(label: Text('WebSockets'), numeric: true),
                    DataColumn(label: Text('Last Heartbeat')),
                  ],
                  rows: instances.instances.map((instance) {
                    return DataRow(
                      cells: [
                        DataCell(
                          Tooltip(
                            message: instance.instanceId,
                            child: Text(
                              instance.shortId,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                        DataCell(_buildInstanceStatusBadge(instance.status)),
                        DataCell(
                          Text(
                            '${instance.connections}',
                            style: TextStyle(color: AppTheme.primary),
                          ),
                        ),
                        DataCell(Text('${instance.websockets}')),
                        DataCell(
                          Text(
                            instance.secondsSinceHeartbeat >= 0
                                ? '${instance.secondsSinceHeartbeat}s ago'
                                : 'Unknown',
                            style: TextStyle(
                              color: isDark
                                  ? AppTheme.darkTextSecondary
                                  : AppTheme.lightTextSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ),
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

  Widget _buildInstanceStatusBadge(String status) {
    final color = switch (status) {
      'healthy' => AppTheme.success,
      'degraded' => AppTheme.warning,
      'unhealthy' => AppTheme.error,
      _ => AppTheme.darkTextSecondary,
    };

    // Capitalize first letter safely
    final label = status.isNotEmpty
        ? status[0].toUpperCase() + status.substring(1)
        : 'Unknown';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withAlpha(25),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withAlpha(100)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w500,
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
                    DataColumn(label: Text('IPs'), numeric: true),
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
                        DataCell(Text('${tenant.trackedIps}')),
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
                    title: 'Active IPs',
                    value: '${summary?.trackedIps ?? 0}',
                    subtitle: 'Tracked in last hour',
                    icon: Icons.people,
                    color: AppTheme.info,
                    isLoading: isLoading,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Row 2: Response Codes + Bytes In/Out
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Status code chart
                Expanded(
                  flex: 2,
                  child: StatusCodeChart(
                    status2xx: summary?.status2xx ?? 0,
                    status3xx: summary?.status3xx ?? 0,
                    status4xx: summary?.status4xx ?? 0,
                    status5xx: summary?.status5xx ?? 0,
                    isLoading: isLoading,
                  ),
                ),
                const SizedBox(width: 16),
                // Bytes In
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
                // Bytes Out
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
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Row 3: Top Routes + Recent Errors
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

          // Row 4: Bot Protection Metrics (only show if there are blocks)
          if (metricsState.botMetrics != null && metricsState.botMetrics!.totalBlocks > 0) ...[
            const SizedBox(height: 16),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Bot blocks summary
                  Expanded(
                    child: StatCard(
                      title: 'Bot Blocks',
                      value: formatNumber(metricsState.botMetrics!.totalBlocks),
                      subtitle: 'Malicious requests blocked',
                      icon: Icons.security,
                      color: const Color(0xFF9333EA), // Purple
                      isLoading: isLoading,
                    ),
                  ),
                  const SizedBox(width: 16),
                  // Bot blocks by category
                  Expanded(
                    flex: 2,
                    child: _buildBotBlocksByCategory(metricsState, isDark),
                  ),
                  const SizedBox(width: 16),
                  // Top blocked IPs
                  Expanded(
                    child: _buildTopBlockedIps(metricsState, isDark),
                  ),
                ],
              ),
            ),
          ],

          // Row 5: WAF/CRS Metrics (only show if there are WAF events)
          if (metricsState.wafMetrics != null && metricsState.wafMetrics!.totalEvents > 0) ...[
            const SizedBox(height: 16),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // WAF blocks summary
                  Expanded(
                    child: StatCard(
                      title: 'WAF Blocks',
                      value: formatNumber(metricsState.wafMetrics!.totalBlocked),
                      subtitle: '${formatNumber(metricsState.wafMetrics!.totalWarned)} warned',
                      icon: Icons.shield,
                      color: const Color(0xFFEA580C), // Orange
                      isLoading: isLoading,
                    ),
                  ),
                  const SizedBox(width: 16),
                  // WAF blocks by category
                  Expanded(
                    flex: 2,
                    child: _buildWafBlocksByCategory(metricsState, isDark),
                  ),
                  const SizedBox(width: 16),
                  // Top triggered rules
                  Expanded(
                    child: _buildTopWafRules(metricsState, isDark),
                  ),
                ],
              ),
            ),
          ],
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
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  route.path,
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 13,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (route.routeId.isNotEmpty)
                                  Text(
                                    route.routeId,
                                    style: TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 11,
                                      color: isDark
                                          ? AppTheme.darkTextSecondary
                                          : AppTheme.lightTextSecondary,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                              ],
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

  Widget _buildBotBlocksByCategory(MetricsState metricsState, bool isDark) {
    final botMetrics = metricsState.botMetrics;
    final categories = botMetrics?.byCategory ?? {};

    // Sort categories by count descending
    final sortedEntries = categories.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final maxCount = sortedEntries.isNotEmpty ? sortedEntries.first.value : 1;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF9333EA).withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.category, color: Color(0xFF9333EA), size: 20),
                ),
                const SizedBox(width: 12),
                Text(
                  'Bot Blocks by Category',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (metricsState.isLoading)
              const Center(child: CircularProgressIndicator())
            else if (sortedEntries.isEmpty)
              Text(
                'No bot blocks recorded',
                style: TextStyle(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  fontStyle: FontStyle.italic,
                ),
              )
            else
              ...sortedEntries.take(6).map((entry) {
                final percentage = maxCount > 0 ? entry.value / maxCount : 0.0;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _formatCategoryName(entry.key),
                              style: const TextStyle(fontSize: 13),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            formatNumber(entry.value),
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF9333EA),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: percentage,
                          backgroundColor: const Color(0xFF9333EA).withAlpha(25),
                          valueColor: const AlwaysStoppedAnimation(Color(0xFF9333EA)),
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

  Widget _buildTopBlockedIps(MetricsState metricsState, bool isDark) {
    final botMetrics = metricsState.botMetrics;
    final topIps = botMetrics?.topIps ?? [];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.error.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(Icons.block, color: AppTheme.error, size: 20),
                ),
                const SizedBox(width: 12),
                Text(
                  'Top Blocked IPs',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (metricsState.isLoading)
              const Center(child: CircularProgressIndicator())
            else if (topIps.isEmpty)
              Text(
                'No blocked IPs',
                style: TextStyle(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  fontStyle: FontStyle.italic,
                ),
              )
            else
              ...topIps.take(5).map((blocked) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          blocked.ip,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppTheme.error.withAlpha(25),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          formatNumber(blocked.count),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.error,
                          ),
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

  Widget _buildWafBlocksByCategory(MetricsState metricsState, bool isDark) {
    final wafMetrics = metricsState.wafMetrics;
    final categories = wafMetrics?.byCategory ?? {};

    // Sort categories by count descending
    final sortedEntries = categories.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final maxCount = sortedEntries.isNotEmpty ? sortedEntries.first.value : 1;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEA580C).withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.category, color: Color(0xFFEA580C), size: 20),
                ),
                const SizedBox(width: 12),
                Text(
                  'WAF Blocks by Category',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (metricsState.isLoading)
              const Center(child: CircularProgressIndicator())
            else if (sortedEntries.isEmpty)
              Text(
                'No WAF blocks recorded',
                style: TextStyle(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  fontStyle: FontStyle.italic,
                ),
              )
            else
              ...sortedEntries.take(6).map((entry) {
                final percentage = maxCount > 0 ? entry.value / maxCount : 0.0;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _formatWafCategoryName(entry.key),
                              style: const TextStyle(fontSize: 13),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            formatNumber(entry.value),
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              color: Color(0xFFEA580C),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: percentage,
                          backgroundColor: const Color(0xFFEA580C).withAlpha(25),
                          valueColor: const AlwaysStoppedAnimation(Color(0xFFEA580C)),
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

  Widget _buildTopWafRules(MetricsState metricsState, bool isDark) {
    final wafMetrics = metricsState.wafMetrics;
    final topRules = wafMetrics?.topRules ?? [];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEA580C).withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.rule, color: Color(0xFFEA580C), size: 20),
                ),
                const SizedBox(width: 12),
                Text(
                  'Top Triggered Rules',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (metricsState.isLoading)
              const Center(child: CircularProgressIndicator())
            else if (topRules.isEmpty)
              Text(
                'No rules triggered',
                style: TextStyle(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  fontStyle: FontStyle.italic,
                ),
              )
            else
              ...topRules.take(5).map((rule) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          rule.ruleId,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEA580C).withAlpha(25),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          formatNumber(rule.count),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFEA580C),
                          ),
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

  String _formatWafCategoryName(String categoryId) {
    // Map CRS category IDs to human-readable names
    const categoryNames = {
      'sqli': 'SQL Injection',
      'xss': 'Cross-Site Scripting',
      'rce': 'Remote Code Execution',
      'lfi': 'Local File Inclusion',
      'rfi': 'Remote File Inclusion',
      'php': 'PHP Attacks',
      'java': 'Java Attacks',
      'protocol': 'Protocol Violations',
      'session': 'Session Fixation',
      'scanner': 'Scanner Detection',
      'multipart': 'Multipart Attacks',
    };
    return categoryNames[categoryId] ?? _formatCategoryName(categoryId);
  }

  String _formatCategoryName(String categoryId) {
    // Convert snake_case to Title Case
    return categoryId
        .split('_')
        .map((word) => word.isNotEmpty
            ? '${word[0].toUpperCase()}${word.substring(1)}'
            : '')
        .join(' ');
  }
}
