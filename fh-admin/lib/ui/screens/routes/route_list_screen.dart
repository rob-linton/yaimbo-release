import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../models/tenant.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/route_provider.dart';
import '../../../providers/screen_context_provider.dart';
import '../../../providers/tenant_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/confirmation_dialog.dart';
import '../../widgets/status_badge.dart';
import '../../widgets/upstream_health_badge.dart';

class RouteListScreen extends ConsumerStatefulWidget {
  const RouteListScreen({super.key});

  @override
  ConsumerState<RouteListScreen> createState() => _RouteListScreenState();
}

class _RouteListScreenState extends ConsumerState<RouteListScreen> {
  String? _selectedTenantId;
  bool _isReordering = false;
  Timer? _healthRefreshTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final authState = ref.read(authProvider);
      if (authState.isSuperAdmin) {
        // Load tenant list for selector
        ref.read(tenantListProvider.notifier).loadTenants();
      } else if (authState.tenantId != null) {
        // Load routes for current tenant
        setState(() => _selectedTenantId = authState.tenantId);
        ref.read(routeListProvider(_selectedTenantId!).notifier).loadRoutes();
        _startHealthRefresh(_selectedTenantId!);
        _updateScreenContext(_selectedTenantId!);
      }
    });
  }

  @override
  void dispose() {
    _healthRefreshTimer?.cancel();
    // Clear screen context when leaving
    ref.read(screenContextProvider.notifier).clearContext();
    super.dispose();
  }

  void _updateScreenContext(String tenantId) {
    final routeState = ref.read(routeListProvider(tenantId));
    final healthState = ref.read(routeHealthProvider(tenantId));
    ref.read(screenContextProvider.notifier).setContext(
      ScreenContext(
        screenType: ScreenType.routes,
        tenantId: tenantId,
        focusData: {
          'route_count': routeState.routes.length,
          'has_unhealthy_upstreams': healthState.healthByRoute.values.any(
            (h) => h.overallStatus != 'healthy',
          ),
        },
      ),
    );
  }

  void _startHealthRefresh(String tenantId) {
    // Cancel any existing timer
    _healthRefreshTimer?.cancel();

    // Load health immediately
    ref.read(routeHealthProvider(tenantId).notifier).loadHealth();

    // Set up auto-refresh every 10 seconds
    _healthRefreshTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) {
        if (mounted && _selectedTenantId != null) {
          ref.read(routeHealthProvider(_selectedTenantId!).notifier).loadHealth();
        }
      },
    );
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
                      'Routes',
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Configure routing rules and upstream targets',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: isDark
                                ? AppTheme.darkTextSecondary
                                : AppTheme.lightTextSecondary,
                          ),
                    ),
                  ],
                ),
              ),
              if (_selectedTenantId != null && authState.hasWriteAccess)
                Semantics(
                  identifier: 'routes-create-button',
                  child: FilledButton.icon(
                    onPressed: () => _showRouteEditor(null),
                    icon: const Icon(Icons.add),
                    label: const Text('Create Route'),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 24),

          // Tenant selector for super admin
          if (authState.isSuperAdmin) _buildTenantSelector(isDark),

          const SizedBox(height: 16),

          // Route list
          Expanded(
            child: _selectedTenantId == null
                ? _buildSelectTenantPrompt(isDark)
                : _buildRouteList(_selectedTenantId!, isDark, authState.hasWriteAccess),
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
                      decoration: const InputDecoration(
                        labelText: 'Tenant',
                        hintText: 'Select a tenant',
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
                          ref.read(routeListProvider(value).notifier).loadRoutes();
                          _startHealthRefresh(value);
                          _updateScreenContext(value);
                        }
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectTenantPrompt(bool isDark) {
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
            'Select a tenant',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            'Choose a tenant from the dropdown above to view and manage routes',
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

  Widget _buildRouteList(String tenantId, bool isDark, bool hasWriteAccess) {
    final routeState = ref.watch(routeListProvider(tenantId));
    final healthState = ref.watch(routeHealthProvider(tenantId));

    if (routeState.isLoading && routeState.routes.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (routeState.error != null && routeState.routes.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline, size: 64, color: AppTheme.error),
            const SizedBox(height: 16),
            Text('Error loading routes', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(routeState.error!),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () =>
                  ref.read(routeListProvider(tenantId).notifier).loadRoutes(),
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    if (routeState.routes.isEmpty) {
      return _buildEmptyState(isDark, hasWriteAccess);
    }

    // Sort routes: unhealthy first (down > degraded > unknown > healthy)
    final sortedRoutes = List<TenantRoute>.from(routeState.routes);
    sortedRoutes.sort((a, b) {
      final healthA = healthState.healthByRoute[a.id];
      final healthB = healthState.healthByRoute[b.id];
      final statusA = parseRouteHealthStatus(healthA?.overallStatus);
      final statusB = parseRouteHealthStatus(healthB?.overallStatus);
      final priorityDiff = routeHealthSortPriority(statusA) - routeHealthSortPriority(statusB);
      if (priorityDiff != 0) return priorityDiff;
      // Within same health status, maintain original priority order
      return b.priority.compareTo(a.priority);
    });

    return Card(
      child: Column(
        children: [
          // Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
                ),
              ),
            ),
            child: Row(
              children: [
                const SizedBox(width: 40), // Space for drag handle
                const Expanded(
                  flex: 2,
                  child: Text('Route', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                const Expanded(
                  flex: 2,
                  child: Text('Path', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                const Expanded(
                  child: Text('Upstreams', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                const Expanded(
                  child: Text('Health', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                const Expanded(
                  child: Text('Priority', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                const Expanded(
                  child: Text('Status', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                const SizedBox(
                  width: 120,
                  child: Text('Actions', textAlign: TextAlign.center),
                ),
              ],
            ),
          ),

          // Reordering indicator
          if (_isReordering)
            const LinearProgressIndicator(),

          // Routes
          Expanded(
            child: ReorderableListView.builder(
              buildDefaultDragHandles: false,
              itemCount: sortedRoutes.length,
              onReorder: (oldIndex, newIndex) => _handleReorder(tenantId, sortedRoutes, oldIndex, newIndex),
              itemBuilder: (context, index) {
                final route = sortedRoutes[index];
                final healthData = healthState.healthByRoute[route.id];
                return _RouteRow(
                  key: ValueKey(route.id),
                  route: route,
                  tenantId: tenantId,
                  isDark: isDark,
                  index: index,
                  readOnly: !hasWriteAccess,
                  healthData: healthData,
                  onTap: () => context.go('/routes/$tenantId/${route.id}'),
                  onEdit: () => _showRouteEditor(route),
                  onDelete: () => _confirmDelete(tenantId, route),
                  onToggle: (enabled) => ref
                      .read(routeListProvider(tenantId).notifier)
                      .toggleRouteEnabled(route.id, enabled),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(bool isDark, bool hasWriteAccess) {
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
            'No routes configured',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            hasWriteAccess
                ? 'Create a route to direct traffic to your upstreams'
                : 'No routes have been configured for this tenant',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                ),
          ),
          if (hasWriteAccess) ...[
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () => _showRouteEditor(null),
              icon: const Icon(Icons.add),
              label: const Text('Create Route'),
            ),
          ],
        ],
      ),
    );
  }

  void _showRouteEditor(TenantRoute? route) {
    if (route == null) {
      ref.read(routeEditorProvider.notifier).initNewRoute();
    } else {
      ref.read(routeEditorProvider.notifier).initEditRoute(route);
    }

    context.go('/routes/edit', extra: _selectedTenantId);
  }

  Future<void> _handleReorder(String tenantId, List<TenantRoute> routes, int oldIndex, int newIndex) async {
    // Adjust newIndex for the way ReorderableListView works
    if (newIndex > oldIndex) {
      newIndex -= 1;
    }

    if (oldIndex == newIndex) return;

    setState(() => _isReordering = true);

    // Build new order list
    final reorderedRoutes = List<TenantRoute>.from(routes);
    final movedRoute = reorderedRoutes.removeAt(oldIndex);
    reorderedRoutes.insert(newIndex, movedRoute);
    final routeIds = reorderedRoutes.map((r) => r.id).toList();

    final success = await ref
        .read(routeListProvider(tenantId).notifier)
        .reorderRoutes(routeIds);

    if (mounted) {
      setState(() => _isReordering = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(success ? 'Routes reordered' : 'Failed to reorder routes'),
          backgroundColor: success ? AppTheme.success : AppTheme.error,
        ),
      );
    }
  }

  Future<void> _confirmDelete(String tenantId, TenantRoute route) async {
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
          .read(routeListProvider(tenantId).notifier)
          .deleteRoute(route.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              success ? 'Route deleted' : 'Failed to delete route',
            ),
            backgroundColor: success ? AppTheme.success : AppTheme.error,
          ),
        );
      }
    }
  }
}

class _RouteRow extends StatelessWidget {
  final TenantRoute route;
  final String tenantId;
  final bool isDark;
  final int index;
  final bool readOnly;
  final RouteHealthData? healthData;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final ValueChanged<bool> onToggle;

  const _RouteRow({
    super.key,
    required this.route,
    required this.tenantId,
    required this.isDark,
    required this.index,
    this.readOnly = false,
    this.healthData,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      identifier: 'route-row-${route.id}',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
        border: Border(
          bottom: BorderSide(
            color: isDark
                ? AppTheme.darkBorder.withAlpha(50)
                : AppTheme.lightBorder.withAlpha(50),
          ),
        ),
      ),
      child: Row(
        children: [
          // Drag handle (hidden for read-only)
          if (readOnly)
            const SizedBox(width: 40)
          else
            ReorderableDragStartListener(
              index: index,
              child: MouseRegion(
                cursor: SystemMouseCursors.grab,
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Icon(
                    Icons.drag_handle,
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  ),
                ),
              ),
            ),
          // Route ID
          Expanded(
            flex: 2,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(8),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withAlpha(25),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      Icons.route,
                      color: AppTheme.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      route.id,
                      style: TextStyle(
                        fontWeight: FontWeight.w500,
                        color: AppTheme.primary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Icon(
                    Icons.chevron_right,
                    size: 16,
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  ),
                ],
              ),
            ),
          ),

          // Path
          Expanded(
            flex: 2,
            child: Text(
              route.displayPath,
              style: const TextStyle(fontFamily: 'monospace'),
              overflow: TextOverflow.ellipsis,
            ),
          ),

          // Upstreams count
          Expanded(
            child: Row(
              children: [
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
          ),

          // Health
          Expanded(
            child: RouteHealthBadge(
              status: parseRouteHealthStatus(healthData?.overallStatus),
            ),
          ),

          // Priority
          Expanded(
            child: Text(
              '${route.priority}',
              style: TextStyle(
                color: isDark
                    ? AppTheme.darkTextSecondary
                    : AppTheme.lightTextSecondary,
              ),
            ),
          ),

          // Status
          Expanded(
            child: StatusBadge(
              status: route.enabled ? 'active' : 'disabled',
              enabled: route.enabled,
            ),
          ),

          // Actions
          SizedBox(
            width: 120,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Switch(
                  value: route.enabled,
                  onChanged: readOnly ? null : onToggle,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                IconButton(
                  icon: Icon(
                    Icons.edit_outlined,
                    size: 20,
                    color: readOnly ? (isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary).withAlpha(100) : null,
                  ),
                  onPressed: readOnly ? null : onEdit,
                  tooltip: readOnly ? 'View only' : 'Edit',
                ),
                IconButton(
                  icon: Icon(
                    Icons.delete_outline,
                    size: 20,
                    color: readOnly ? (isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary).withAlpha(100) : AppTheme.error,
                  ),
                  onPressed: readOnly ? null : onDelete,
                  tooltip: readOnly ? 'View only' : 'Delete',
                ),
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }
}
