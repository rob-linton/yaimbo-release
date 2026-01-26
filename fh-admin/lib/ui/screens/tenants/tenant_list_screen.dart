import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../models/tenant.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/license_provider.dart';
import '../../../providers/tenant_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/status_badge.dart';
import '../../widgets/confirmation_dialog.dart';

class TenantListScreen extends ConsumerStatefulWidget {
  const TenantListScreen({super.key});

  @override
  ConsumerState<TenantListScreen> createState() => _TenantListScreenState();
}

class _TenantListScreenState extends ConsumerState<TenantListScreen> {
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    // Load tenants on init
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(tenantListProvider.notifier).loadTenants();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tenantListState = ref.watch(tenantListProvider);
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
                      'Tenants',
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Manage tenant accounts and configurations',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: isDark
                                ? AppTheme.darkTextSecondary
                                : AppTheme.lightTextSecondary,
                          ),
                    ),
                  ],
                ),
              ),
              if (authState.isSuperAdmin && ref.watch(licenseProvider).hasTenantLicensing)
                Semantics(
                  identifier: 'tenants-create-button',
                  child: FilledButton.icon(
                    onPressed: () => context.go('/tenants/create'),
                    icon: const Icon(Icons.add),
                    label: const Text('Create Tenant'),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 24),

          // Search and Filter bar
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  // Search field
                  Expanded(
                    flex: 2,
                    child: Semantics(
                      identifier: 'tenants-search-input',
                      child: TextField(
                        controller: _searchController,
                        decoration: InputDecoration(
                          labelText: 'Search',
                          hintText: 'Search by tenant ID...',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: _searchController.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear),
                                  onPressed: () {
                                    _searchController.clear();
                                    ref
                                        .read(tenantListProvider.notifier)
                                        .setSearchQuery('');
                                  },
                                )
                              : null,
                        ),
                        onChanged: (value) {
                          ref
                              .read(tenantListProvider.notifier)
                              .setSearchQuery(value);
                        },
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),

                  // Status filter
                  Expanded(
                    child: DropdownButtonFormField<TenantStatus>(
                      initialValue: tenantListState.statusFilter,
                      decoration: const InputDecoration(
                        labelText: 'Status',
                        hintText: 'Filter by status',
                      ),
                      items: TenantStatus.values.map((status) {
                        return DropdownMenuItem(
                          value: status,
                          child: Text(status.displayName),
                        );
                      }).toList(),
                      onChanged: (value) {
                        if (value != null) {
                          ref
                              .read(tenantListProvider.notifier)
                              .setStatusFilter(value);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 16),

                  // Refresh button
                  IconButton(
                    onPressed: tenantListState.isLoading
                        ? null
                        : () {
                            ref.read(tenantListProvider.notifier).loadTenants();
                          },
                    icon: tenantListState.isLoading
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh),
                    tooltip: 'Refresh',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Error message
          if (tenantListState.error != null)
            Card(
              color: AppTheme.error.withAlpha(25),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Icon(Icons.error_outline, color: AppTheme.error),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        tenantListState.error!,
                        style: TextStyle(color: AppTheme.error),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        ref.read(tenantListProvider.notifier).loadTenants();
                      },
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),

          // Tenant list
          Expanded(
            child: tenantListState.isLoading && tenantListState.tenantIds.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : tenantListState.filteredTenantIds.isEmpty
                    ? _buildEmptyState(context, isDark)
                    : _buildTenantList(context, tenantListState, isDark),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context, bool isDark) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.business_outlined,
            size: 64,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
          const SizedBox(height: 16),
          Text(
            'No tenants found',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            'Create your first tenant to get started',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                ),
          ),
          if (ref.watch(licenseProvider).hasTenantLicensing) ...[
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () => context.go('/tenants/create'),
              icon: const Icon(Icons.add),
              label: const Text('Create Tenant'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTenantList(
    BuildContext context,
    TenantListState state,
    bool isDark,
  ) {
    return Card(
      child: Column(
        children: [
          // Table header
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
                Expanded(
                  flex: 2,
                  child: Text(
                    'Tenant ID',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                ),
                Expanded(
                  child: Text(
                    'Status',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                ),
                const SizedBox(
                  width: 100,
                  child: Text(
                    'Actions',
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          ),

          // Tenant rows
          Expanded(
            child: ListView.builder(
              itemCount: state.filteredTenantIds.length,
              itemBuilder: (context, index) {
                final tenantId = state.filteredTenantIds[index];
                return _TenantRow(
                  tenantId: tenantId,
                  isDark: isDark,
                  onDelete: () => _confirmDelete(tenantId),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(String tenantId) async {
    final confirmed = await showConfirmationDialog(
      context: context,
      title: 'Delete Tenant',
      message:
          'Are you sure you want to delete tenant "$tenantId"? This will delete all associated domains, routes, and data. This action cannot be undone.',
      confirmText: 'Delete',
      isDestructive: true,
    );

    if (confirmed == true) {
      final success =
          await ref.read(tenantListProvider.notifier).deleteTenant(tenantId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              success
                  ? 'Tenant "$tenantId" deleted successfully'
                  : 'Failed to delete tenant',
            ),
            backgroundColor: success ? AppTheme.success : AppTheme.error,
          ),
        );
      }
    }
  }
}

class _TenantRow extends ConsumerWidget {
  final String tenantId;
  final bool isDark;
  final VoidCallback onDelete;

  const _TenantRow({
    required this.tenantId,
    required this.isDark,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detailState = ref.watch(tenantDetailProvider(tenantId));

    // Load tenant details if not loaded
    if (detailState.tenant == null && !detailState.isLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref.read(tenantDetailProvider(tenantId).notifier).loadTenant();
      });
    }

    return Semantics(
      identifier: 'tenant-row-$tenantId',
      child: InkWell(
        onTap: () => context.go('/tenants/$tenantId'),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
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
            // Tenant ID
            Expanded(
              flex: 2,
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withAlpha(25),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Center(
                      child: Text(
                        tenantId.isNotEmpty ? tenantId[0].toUpperCase() : '?',
                        style: TextStyle(
                          color: AppTheme.primary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tenantId,
                          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        if (detailState.tenant != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            '${detailState.tenant!.routeCount} routes • ${detailState.tenant!.domainCount} domains',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: isDark
                                      ? AppTheme.darkTextSecondary
                                      : AppTheme.lightTextSecondary,
                                ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Status
            Expanded(
              child: detailState.isLoading
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : detailState.tenant != null
                      ? Row(
                          children: [
                            StatusBadge(
                              status: detailState.tenant!.status,
                              enabled: detailState.tenant!.enabled,
                            ),
                          ],
                        )
                      : const Text('—'),
            ),

            // Actions
            SizedBox(
              width: 100,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    icon: const Icon(Icons.visibility, size: 20),
                    onPressed: () => context.go('/tenants/$tenantId'),
                    tooltip: 'View Details',
                  ),
                  IconButton(
                    icon: Icon(Icons.delete_outline, size: 20, color: AppTheme.error),
                    onPressed: onDelete,
                    tooltip: 'Delete',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}
