import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/auth_provider.dart';
import '../../providers/metrics_provider.dart';
import '../theme/app_theme.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final authState = ref.read(authProvider);
      // Load metrics for tenant admins
      if (!authState.isSuperAdmin && authState.tenantId != null) {
        ref.read(metricsProvider(authState.tenantId!).notifier).loadAllMetrics();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Get metrics if tenant admin
    MetricsState? metricsState;
    if (!authState.isSuperAdmin && authState.tenantId != null) {
      metricsState = ref.watch(metricsProvider(authState.tenantId!));
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Welcome header
          Text(
            authState.isSuperAdmin
                ? 'Welcome, Super Admin'
                : 'Welcome back',
            style: Theme.of(context).textTheme.displaySmall,
          ),
          const SizedBox(height: 8),
          Text(
            authState.isSuperAdmin
                ? 'Manage all tenants, domains, and routes'
                : 'Manage your tenant: ${authState.tenantId}',
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                ),
          ),
          const SizedBox(height: 32),

          // Stat cards
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              _StatCard(
                title: 'Total Requests',
                value: _formatNumber(metricsState?.summary?.totalRequests ?? 0),
                icon: Icons.sync_alt,
                color: AppTheme.primary,
                isLoading: metricsState?.isLoading ?? false,
                showPlaceholder: authState.isSuperAdmin,
              ),
              _StatCard(
                title: 'Active Connections',
                value: _formatNumber(metricsState?.summary?.activeConnections ?? 0),
                icon: Icons.cable,
                color: AppTheme.success,
                isLoading: metricsState?.isLoading ?? false,
                showPlaceholder: authState.isSuperAdmin,
              ),
              _StatCard(
                title: 'Error Rate',
                value: metricsState?.summary != null
                    ? '${metricsState!.summary!.errorRate.toStringAsFixed(1)}%'
                    : '0%',
                icon: Icons.error_outline,
                color: AppTheme.warning,
                isLoading: metricsState?.isLoading ?? false,
                showPlaceholder: authState.isSuperAdmin,
              ),
              _StatCard(
                title: 'Avg Latency',
                value: metricsState?.summary != null
                    ? '${metricsState!.summary!.avgLatencyMs.toStringAsFixed(0)}ms'
                    : '0ms',
                icon: Icons.speed,
                color: AppTheme.info,
                isLoading: metricsState?.isLoading ?? false,
                showPlaceholder: authState.isSuperAdmin,
              ),
            ],
          ),
          const SizedBox(height: 32),

          // Quick actions
          Text(
            'Quick Actions',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              if (authState.isSuperAdmin)
                OutlinedButton.icon(
                  onPressed: () => context.go('/tenants/create'),
                  icon: const Icon(Icons.add_business),
                  label: const Text('Create Tenant'),
                ),
              OutlinedButton.icon(
                onPressed: () => context.go('/domains'),
                icon: const Icon(Icons.add_link),
                label: const Text('Add Domain'),
              ),
              OutlinedButton.icon(
                onPressed: () => context.go('/routes'),
                icon: const Icon(Icons.route),
                label: const Text('Create Route'),
              ),
              OutlinedButton.icon(
                onPressed: () => context.go('/metrics'),
                icon: const Icon(Icons.analytics),
                label: const Text('View Metrics'),
              ),
            ],
          ),
          const SizedBox(height: 32),

          // Getting started card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.info_outline,
                        color: AppTheme.info,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Getting Started',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'This dashboard is connected to your Redis database. '
                    'Use the sidebar to navigate between sections:\n\n'
                    '${authState.isSuperAdmin ? '• Tenants - Manage tenant accounts\n' : ''}'
                    '• Domains - Register and verify domains\n'
                    '• Routes - Configure routing rules\n'
                    '• Metrics - View traffic metrics and errors'
                    '${authState.isSuperAdmin ? '\n• Raw Keys - Direct Redis access' : ''}',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatNumber(int value) {
    if (value >= 1000000) {
      return '${(value / 1000000).toStringAsFixed(1)}M';
    } else if (value >= 1000) {
      return '${(value / 1000).toStringAsFixed(1)}K';
    }
    return value.toString();
  }
}

class _StatCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final bool isLoading;
  final bool showPlaceholder;

  const _StatCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    this.isLoading = false,
    this.showPlaceholder = false,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 200,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: color.withAlpha(25),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      icon,
                      color: color,
                      size: 20,
                    ),
                  ),
                  const Spacer(),
                  if (isLoading)
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: color,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                showPlaceholder ? '—' : value,
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                title,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (showPlaceholder) ...[
                const SizedBox(height: 4),
                Text(
                  'Select a tenant',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppTheme.info,
                        fontSize: 10,
                      ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
