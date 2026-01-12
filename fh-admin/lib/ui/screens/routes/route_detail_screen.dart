import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../models/tenant.dart';
import '../../../providers/route_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/confirmation_dialog.dart';
import '../../widgets/status_badge.dart';
import '../../widgets/upstream_health_badge.dart';

class RouteDetailScreen extends ConsumerStatefulWidget {
  final String tenantId;
  final String routeId;

  const RouteDetailScreen({
    super.key,
    required this.tenantId,
    required this.routeId,
  });

  @override
  ConsumerState<RouteDetailScreen> createState() => _RouteDetailScreenState();
}

class _RouteDetailScreenState extends ConsumerState<RouteDetailScreen> {
  Timer? _healthRefreshTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(routeListProvider(widget.tenantId).notifier).loadRoutes();
      _startHealthRefresh();
    });
  }

  @override
  void dispose() {
    _healthRefreshTimer?.cancel();
    super.dispose();
  }

  void _startHealthRefresh() {
    // Load health immediately
    ref.read(routeHealthProvider(widget.tenantId).notifier).loadHealth();

    // Set up auto-refresh every 10 seconds
    _healthRefreshTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) {
        if (mounted) {
          ref.read(routeHealthProvider(widget.tenantId).notifier).loadHealth();
        }
      },
    );
  }

  TenantRoute? _findRoute(RouteListState state) {
    try {
      return state.routes.firstWhere((r) => r.id == widget.routeId);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final routeState = ref.watch(routeListProvider(widget.tenantId));
    final route = _findRoute(routeState);

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => context.go('/routes'),
                tooltip: 'Back to routes',
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Route Details',
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Tenant: ${widget.tenantId}',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: isDark
                                ? AppTheme.darkTextSecondary
                                : AppTheme.lightTextSecondary,
                          ),
                    ),
                  ],
                ),
              ),
              if (route != null) ...[
                OutlinedButton.icon(
                  onPressed: () => _editRoute(route),
                  icon: const Icon(Icons.edit),
                  label: const Text('Edit'),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: () => _confirmDelete(route),
                  icon: const Icon(Icons.delete),
                  label: const Text('Delete'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.error,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 24),

          // Content
          Expanded(
            child: routeState.isLoading
                ? const Center(child: CircularProgressIndicator())
                : route == null
                    ? _buildNotFound(isDark)
                    : _buildRouteDetails(route, isDark),
          ),
        ],
      ),
    );
  }

  Widget _buildNotFound(bool isDark) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.route_outlined,
            size: 64,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
          const SizedBox(height: 16),
          Text(
            'Route not found',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            'The route "${widget.routeId}" could not be found',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: () => context.go('/routes'),
            icon: const Icon(Icons.arrow_back),
            label: const Text('Back to Routes'),
          ),
        ],
      ),
    );
  }

  Widget _buildRouteDetails(TenantRoute route, bool isDark) {
    final healthState = ref.watch(routeHealthProvider(widget.tenantId));
    final routeHealth = healthState.healthByRoute[route.id];

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Route info card
          _buildInfoCard(route, isDark, routeHealth),
          const SizedBox(height: 16),

          // Upstreams card
          _buildUpstreamsCard(route, isDark, routeHealth),
          const SizedBox(height: 16),

          // Health check card
          if (route.hasHealthCheck) ...[
            _buildHealthCheckCard(route, isDark),
            const SizedBox(height: 16),
          ],
        ],
      ),
    );
  }

  Widget _buildInfoCard(TenantRoute route, bool isDark, RouteHealthData? routeHealth) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withAlpha(25),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.route,
                    color: AppTheme.primary,
                    size: 28,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        route.id,
                        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        route.displayPath,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 14,
                          color: isDark
                              ? AppTheme.darkTextSecondary
                              : AppTheme.lightTextSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                RouteHealthBadge(
                  status: parseRouteHealthStatus(routeHealth?.overallStatus),
                ),
                const SizedBox(width: 12),
                StatusBadge(
                  status: route.enabled ? 'active' : 'disabled',
                  enabled: route.enabled,
                ),
              ],
            ),
            const Divider(height: 32),
            _buildDetailRow('Host', route.host, isDark),
            _buildDetailRow('Path Prefix', route.pathPrefix, isDark),
            _buildDetailRow('Priority', '${route.priority}', isDark),
            _buildDetailRow('Enabled', route.enabled ? 'Yes' : 'No', isDark),
          ],
        ),
      ),
    );
  }

  Widget _buildDetailRow(String label, String value, bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: 150,
            child: Text(
              label,
              style: TextStyle(
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUpstreamsCard(TenantRoute route, bool isDark, RouteHealthData? routeHealth) {
    // Build a map of upstream URL -> health data for quick lookup
    final upstreamHealthMap = <String, UpstreamHealthData>{};
    if (routeHealth != null) {
      for (final h in routeHealth.upstreams) {
        upstreamHealthMap[h.url] = h;
      }
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.dns,
                  color: AppTheme.info,
                ),
                const SizedBox(width: 12),
                Text(
                  'Upstreams',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppTheme.info.withAlpha(25),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    '${route.upstreams.length}',
                    style: TextStyle(
                      color: AppTheme.info,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (route.upstreams.isEmpty)
              Text(
                'No upstreams configured',
                style: TextStyle(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  fontStyle: FontStyle.italic,
                ),
              )
            else
              ...route.upstreams.map((upstream) => _buildUpstreamRow(
                upstream,
                isDark,
                upstreamHealthMap[upstream.url],
              )),
          ],
        ),
      ),
    );
  }

  Widget _buildUpstreamRow(Upstream upstream, bool isDark, UpstreamHealthData? healthData) {
    final totalWeight = 100; // Simplified, could calculate from all upstreams
    final percentage = (upstream.weight / totalWeight * 100).clamp(0, 100);
    final healthStatus = parseUpstreamHealthStatus(healthData?.status);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? Colors.black.withAlpha(25) : Colors.grey.withAlpha(25),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(
            Icons.cloud_outlined,
            size: 20,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        upstream.url,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    UpstreamHealthBadge(
                      status: healthStatus,
                      consecutiveFailures: healthData?.consecutiveFailures,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: percentage / 100,
                          backgroundColor: isDark
                              ? Colors.white.withAlpha(25)
                              : Colors.black.withAlpha(25),
                          valueColor: AlwaysStoppedAnimation<Color>(AppTheme.primary),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      'Weight: ${upstream.weight}',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark
                            ? AppTheme.darkTextSecondary
                            : AppTheme.lightTextSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHealthCheckCard(TenantRoute route, bool isDark) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.health_and_safety,
                  color: AppTheme.success,
                ),
                const SizedBox(width: 12),
                Text(
                  'Health Check',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _buildDetailRow('Path', route.healthCheckPath ?? 'Not configured', isDark),
            if (route.healthCheckInterval != null)
              _buildDetailRow('Interval', '${route.healthCheckInterval}s', isDark),
          ],
        ),
      ),
    );
  }

  void _editRoute(TenantRoute route) {
    ref.read(routeEditorProvider.notifier).initEditRoute(route);
    context.go('/routes/edit', extra: widget.tenantId);
  }

  Future<void> _confirmDelete(TenantRoute route) async {
    final confirmed = await showConfirmationDialog(
      context: context,
      title: 'Delete Route',
      message:
          'Are you sure you want to delete route "${route.id}"? This action cannot be undone.',
      confirmText: 'Delete',
      isDestructive: true,
    );

    if (confirmed == true) {
      final success = await ref
          .read(routeListProvider(widget.tenantId).notifier)
          .deleteRoute(route.id);

      if (mounted) {
        if (success) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('Route deleted'),
              backgroundColor: AppTheme.success,
            ),
          );
          context.go('/routes');
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('Failed to delete route'),
              backgroundColor: AppTheme.error,
            ),
          );
        }
      }
    }
  }
}
