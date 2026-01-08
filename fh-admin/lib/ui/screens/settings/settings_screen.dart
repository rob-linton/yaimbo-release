import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/auth_provider.dart';
import '../../../providers/config_provider.dart';
import '../../../providers/license_provider.dart';
import '../../../providers/plan_provider.dart';
import '../../../providers/tenant_provider.dart';
import '../../../providers/users_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/api_keys_card.dart';
import '../../widgets/confirmation_dialog.dart';
import '../../widgets/plans_management_card.dart';
import '../../widgets/quota_usage_bar.dart';
import '../../../providers/route_provider.dart';
import '../../../providers/domain_provider.dart';
import '../../../providers/crs_provider.dart';

// Define which fields belong to which section
const _loadBalancerFields = [
  'dead_upstream_cooldown',
  'failures_until_dead',
  'health_check_timeout',
  'default_health_check_interval',
  'max_retries',
];

const _requestLimitsFields = [
  'max_body_size',
];

const _webSocketFields = [
  'ws_sticky_enabled',
  'ws_sticky_ttl_seconds',
];

const _httpStickyFields = [
  'http_sticky_enabled',
  'http_sticky_ttl_seconds',
];

/// Special value for "Default Settings" selection in dropdown
const String _defaultsSelection = '__defaults__';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen>
    with SingleTickerProviderStateMixin {
  TabController? _tabController;
  String? _selectedTenantId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final authState = ref.read(authProvider);
      if (authState.isSuperAdmin) {
        // Set default selection to "Default Settings"
        setState(() => _selectedTenantId = _defaultsSelection);
        // Super-admin: load global settings
        ref.read(geoIpProvider.notifier).load();
        // Load CRS global state (releases and status)
        ref.read(crsGlobalProvider.notifier).loadStatus();
        ref.read(crsGlobalProvider.notifier).loadReleases();
        // Load global defaults
        ref.read(globalConfigDefaultsProvider.notifier).loadDefaults();
        // Load DoS protection defaults
        ref.read(dosDefaultsProvider.notifier).loadDefaults();
        // Load license status
        ref.read(licenseProvider.notifier).loadAll();
        // Also load tenant list for tenant selector
        ref.read(tenantListProvider.notifier).loadTenants();
      } else if (authState.tenantId != null) {
        // Tenant user: load their own config
        ref.read(configProvider(authState.tenantId!).notifier).loadConfig();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final authState = ref.read(authProvider);
    if (authState.isSuperAdmin && _tabController == null) {
      _tabController = TabController(length: 2, vsync: this);
    }
  }

  @override
  void dispose() {
    _tabController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (authState.isSuperAdmin) {
      return _buildSuperAdminView(isDark);
    } else if (authState.tenantId != null) {
      return _buildTenantView(authState.tenantId!, isDark);
    } else {
      return const Center(child: Text('Not authenticated'));
    }
  }

  // ============================================================
  // SUPER-ADMIN VIEW (with tabs)
  // ============================================================

  Widget _buildSuperAdminView(bool isDark) {
    return Column(
      children: [
        // Tab bar header
        Container(
          color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
          child: TabBar(
            controller: _tabController,
            tabs: const [
              Tab(text: 'Global Settings', icon: Icon(Icons.public)),
              Tab(text: 'Tenant Settings', icon: Icon(Icons.business)),
            ],
            labelColor: AppTheme.primary,
            unselectedLabelColor: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            indicatorColor: AppTheme.primary,
          ),
        ),
        // Tab content
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [
              _buildGlobalSettingsTab(isDark),
              _buildTenantSettingsTab(isDark),
            ],
          ),
        ),
      ],
    );
  }

  // ============================================================
  // TAB 0: Global Settings (super-admin only, non-overridable)
  // ============================================================

  Widget _buildGlobalSettingsTab(bool isDark) {
    final geoIpState = ref.watch(geoIpProvider);
    final crsGlobalState = ref.watch(crsGlobalProvider);
    final dosDefaultsState = ref.watch(dosDefaultsProvider);
    final licenseState = ref.watch(licenseProvider);

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Global Settings',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                'System-wide settings that cannot be overridden at the tenant level',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Content
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  // License Management Card (at top for visibility)
                  _LicenseManagementCard(
                    licenseState: licenseState,
                    isDark: isDark,
                  ),
                  const SizedBox(height: 16),

                  // Super-Admin API Keys Card
                  const AdminApiKeysCard(),
                  const SizedBox(height: 16),

                  // Plans Management Card
                  const PlansManagementCard(),
                  const SizedBox(height: 16),

                  // GeoIP Database Card
                  _GeoIpDatabaseCard(
                    geoIpState: geoIpState,
                    isDark: isDark,
                  ),
                  const SizedBox(height: 16),

                  // CRS/WAF Database Card
                  _CrsDatabaseCard(
                    crsGlobalState: crsGlobalState,
                    isDark: isDark,
                  ),
                  const SizedBox(height: 16),

                  // DoS Protection Defaults Card
                  _DoSDefaultsCard(
                    dosDefaultsState: dosDefaultsState,
                    isDark: isDark,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _saveGlobalDefaults() async {
    final configSuccess =
        await ref.read(globalConfigDefaultsProvider.notifier).saveDefaults();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(configSuccess
              ? 'Global defaults saved'
              : 'Failed to save defaults'),
          backgroundColor: configSuccess ? AppTheme.success : AppTheme.error,
        ),
      );
    }
  }

  // ============================================================
  // TAB 2: Tenant Settings (super-admin editing per-tenant)
  // ============================================================

  Widget _buildTenantSettingsTab(bool isDark) {
    final tenantsState = ref.watch(tenantListProvider);
    final isDefaultsSelected = _selectedTenantId == _defaultsSelection;

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header with tenant selector
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isDefaultsSelected ? 'System Defaults' : 'Tenant Settings',
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isDefaultsSelected
                          ? 'Configure global defaults that apply to all tenants unless overridden'
                          : 'Configure settings for a specific tenant',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                          ),
                    ),
                  ],
                ),
              ),
              // Save button (if dirty)
              if (isDefaultsSelected)
                _buildDefaultsSaveButton()
              else if (_selectedTenantId != null)
                _buildTenantSaveButton(),
            ],
          ),
          const SizedBox(height: 16),

          // Tenant selector
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Icon(
                    isDefaultsSelected ? Icons.settings_applications : Icons.business,
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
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
                    child: tenantsState.isLoading
                        ? const LinearProgressIndicator()
                        : DropdownButtonFormField<String>(
                            initialValue: _selectedTenantId,
                            decoration: InputDecoration(
                              hintText: 'Select a view',
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                            ),
                            items: [
                              // Default Settings option (always first)
                              const DropdownMenuItem(
                                value: _defaultsSelection,
                                child: Row(
                                  children: [
                                    Icon(Icons.settings_applications, size: 18, color: Colors.blue),
                                    SizedBox(width: 8),
                                    Text('Default Settings'),
                                  ],
                                ),
                              ),
                              // Individual tenants
                              ...tenantsState.tenantIds.map((tenantId) {
                                return DropdownMenuItem(
                                  value: tenantId,
                                  child: Row(
                                    children: [
                                      const Icon(Icons.apartment, size: 18, color: Colors.grey),
                                      const SizedBox(width: 8),
                                      Text(tenantId),
                                    ],
                                  ),
                                );
                              }),
                            ],
                            onChanged: (value) {
                              setState(() => _selectedTenantId = value);
                              if (value != null && value != _defaultsSelection) {
                                // Load tenant config and quota
                                ref.read(configProvider(value).notifier).loadConfig();
                                ref.read(quotaProvider(value).notifier).loadQuota();
                              }
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Content
          Expanded(
            child: _selectedTenantId == null
                ? _buildSelectTenantMessage(isDark)
                : isDefaultsSelected
                    ? _buildDefaultsContent(isDark)
                    : _buildTenantSettingsContent(_selectedTenantId!, isDark),
          ),
        ],
      ),
    );
  }

  Widget _buildTenantSaveButton() {
    if (_selectedTenantId == null || _selectedTenantId == _defaultsSelection) {
      return const SizedBox.shrink();
    }

    final configState = ref.watch(configProvider(_selectedTenantId!));
    final quotaState = ref.watch(quotaProvider(_selectedTenantId!));

    final isDirty = configState.isDirty || quotaState.isDirty;
    final isLoading = configState.isLoading || quotaState.isLoading;

    if (!isDirty) return const SizedBox.shrink();

    return FilledButton(
      onPressed: isLoading ? null : () => _saveTenantSettings(_selectedTenantId!),
      child: isLoading
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Text('Save All'),
    );
  }

  Widget _buildDefaultsSaveButton() {
    final configDefaultsState = ref.watch(globalConfigDefaultsProvider);

    final isDirty = configDefaultsState.isDirty;
    final isLoading = configDefaultsState.isLoading;

    if (!isDirty) return const SizedBox.shrink();

    return FilledButton(
      onPressed: isLoading ? null : _saveGlobalDefaults,
      child: isLoading
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Text('Save All'),
    );
  }

  Future<void> _saveTenantSettings(String tenantId) async {
    final configSuccess = await ref.read(configProvider(tenantId).notifier).saveConfig();
    final quotaSuccess = await ref.read(quotaProvider(tenantId).notifier).saveQuota();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(configSuccess && quotaSuccess
              ? 'Tenant settings saved'
              : 'Failed to save some settings'),
          backgroundColor: configSuccess && quotaSuccess ? AppTheme.success : AppTheme.error,
        ),
      );
    }
  }

  Widget _buildSelectTenantMessage(bool isDark) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.settings_outlined,
            size: 64,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
          const SizedBox(height: 16),
          Text(
            'Select a tenant to view and edit settings',
            style: TextStyle(
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDefaultsContent(bool isDark) {
    return SingleChildScrollView(
      child: Column(
        children: [
          // Default Load Balancer Config
          _GlobalConfigDefaultsCard(
            title: 'Default Load Balancer Config',
            icon: Icons.balance,
            description: 'These defaults apply to all tenants unless they override them',
            isDark: isDark,
          ),
        ],
      ),
    );
  }

  Widget _buildTenantSettingsContent(String tenantId, bool isDark) {
    final configState = ref.watch(configProvider(tenantId));
    final quotaState = ref.watch(quotaProvider(tenantId));

    return SingleChildScrollView(
      child: Column(
        children: [
          // Plan Management Card (Super-Admin only)
          _SuperAdminPlanCard(tenantId: tenantId, isDark: isDark),
          const SizedBox(height: 16),

          // Admin-Only: Quotas section
          _buildAdminQuotaCard(tenantId, quotaState, isDark),
          const SizedBox(height: 16),

          // Tenant Config section (also editable by tenant)
          _ConfigSectionCard(
            tenantId: tenantId,
            configState: configState,
            isDark: isDark,
            title: 'Load Balancer Config',
            icon: Icons.balance,
            fieldKeys: _loadBalancerFields,
          ),
          const SizedBox(height: 16),

          _ConfigSectionCard(
            tenantId: tenantId,
            configState: configState,
            isDark: isDark,
            title: 'Request Limits',
            icon: Icons.data_usage,
            fieldKeys: _requestLimitsFields,
          ),
          const SizedBox(height: 16),

          _ConfigSectionCard(
            tenantId: tenantId,
            configState: configState,
            isDark: isDark,
            title: 'WebSocket Settings',
            icon: Icons.sync_alt,
            fieldKeys: _webSocketFields,
          ),

          const SizedBox(height: 16),

          // HTTP Sticky Sessions
          _ConfigSectionCard(
            tenantId: tenantId,
            configState: configState,
            isDark: isDark,
            title: 'HTTP Sticky Sessions',
            icon: Icons.http,
            fieldKeys: _httpStickyFields,
          ),
        ],
      ),
    );
  }

  Widget _buildAdminQuotaCard(String tenantId, QuotaState quotaState, bool isDark) {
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
                    color: Colors.orange.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.admin_panel_settings, color: Colors.orange, size: 20),
                ),
                const SizedBox(width: 12),
                Text(
                  'Quotas (Admin Only)',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.orange.withAlpha(50),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text(
                    'Super-Admin Only',
                    style: TextStyle(fontSize: 10, color: Colors.orange),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (quotaState.error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.error.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, color: AppTheme.error, size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text(quotaState.error!)),
                    ],
                  ),
                ),
              ),
            if (quotaState.isLoading && quotaState.quota.isEmpty)
              const Center(child: CircularProgressIndicator())
            else
              ...QuotaState.quotaFields.values.map((field) {
                final currentValue = quotaState.quota[field.key] ?? '';
                return _QuotaFieldEditor(
                  tenantId: tenantId,
                  field: field,
                  value: currentValue,
                  isDark: isDark,
                );
              }),
          ],
        ),
      ),
    );
  }

  // ============================================================
  // TENANT USER VIEW (simplified - no quotas)
  // ============================================================

  Widget _buildTenantView(String tenantId, bool isDark) {
    final configState = ref.watch(configProvider(tenantId));
    final authState = ref.watch(authProvider);
    final hasWriteAccess = authState.hasWriteAccess;
    final isOperator = authState.isOperator;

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
                    Row(
                      children: [
                        Text(
                          'Settings',
                          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                        ),
                        if (isOperator) ...[
                          const SizedBox(width: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.orange.withAlpha(25),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: Colors.orange.withAlpha(100)),
                            ),
                            child: const Text(
                              'View Only',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.orange,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isOperator
                          ? 'View settings (operators can manage IP blocks)'
                          : 'Manage your account and configure proxy behavior',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                          ),
                    ),
                  ],
                ),
              ),
              // Save button
              if (configState.isDirty && hasWriteAccess)
                FilledButton(
                  onPressed: configState.isLoading
                      ? null
                      : () async {
                          final success =
                              await ref.read(configProvider(tenantId).notifier).saveConfig();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content:
                                    Text(success ? 'Settings saved' : 'Failed to save settings'),
                                backgroundColor: success ? AppTheme.success : AppTheme.error,
                              ),
                            );
                          }
                        },
                  child: configState.isLoading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Save All'),
                ),
            ],
          ),
          const SizedBox(height: 24),

          // Self-service sections
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  // API Keys Card
                  if (hasWriteAccess)
                    ApiKeysCard(tenantId: tenantId, readOnly: !hasWriteAccess),
                  if (hasWriteAccess) const SizedBox(height: 16),

                  // Plan Selection Card (admin only)
                  if (hasWriteAccess)
                    _PlanSelectionCard(tenantId: tenantId, isDark: isDark),
                  if (hasWriteAccess) const SizedBox(height: 16),

                  // User Management Card (admin only)
                  if (hasWriteAccess && !authState.isOperationalUser)
                    _UserManagementCard(tenantId: tenantId, isDark: isDark),
                  if (hasWriteAccess && !authState.isOperationalUser) const SizedBox(height: 16),

                  // Load Balancer Config
                  _ConfigSectionCard(
                    tenantId: tenantId,
                    configState: configState,
                    isDark: isDark,
                    title: 'Load Balancer',
                    icon: Icons.balance,
                    fieldKeys: _loadBalancerFields,
                  ),
                  const SizedBox(height: 16),
                  _ConfigSectionCard(
                    tenantId: tenantId,
                    configState: configState,
                    isDark: isDark,
                    title: 'Request Limits',
                    icon: Icons.data_usage,
                    fieldKeys: _requestLimitsFields,
                  ),
                  const SizedBox(height: 16),
                  _ConfigSectionCard(
                    tenantId: tenantId,
                    configState: configState,
                    isDark: isDark,
                    title: 'WebSocket Settings',
                    icon: Icons.sync_alt,
                    fieldKeys: _webSocketFields,
                  ),

                  const SizedBox(height: 16),

                  // HTTP Sticky Sessions
                  _ConfigSectionCard(
                    tenantId: tenantId,
                    configState: configState,
                    isDark: isDark,
                    title: 'HTTP Sticky Sessions',
                    icon: Icons.http,
                    fieldKeys: _httpStickyFields,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// REUSABLE WIDGETS
// ============================================================

// Global Config Defaults Card (super-admin only)
class _GlobalConfigDefaultsCard extends ConsumerWidget {
  final String title;
  final IconData icon;
  final String description;
  final bool isDark;

  const _GlobalConfigDefaultsCard({
    required this.title,
    required this.icon,
    required this.description,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(globalConfigDefaultsProvider);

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
                  child: Icon(icon, color: AppTheme.primary, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                      Text(
                        description,
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (state.error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.error.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, color: AppTheme.error, size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text(state.error!)),
                    ],
                  ),
                ),
              ),
            if (state.isLoading && state.defaults.isEmpty)
              const Center(child: CircularProgressIndicator())
            else
              ...ConfigState.configFields.values.map((field) {
                final currentValue = state.defaults[field.key] ?? '';
                return _GlobalConfigFieldEditor(
                  field: field,
                  value: currentValue,
                  isDark: isDark,
                );
              }),
          ],
        ),
      ),
    );
  }
}

// Config Section Card (per-tenant)
class _ConfigSectionCard extends ConsumerWidget {
  final String tenantId;
  final ConfigState configState;
  final bool isDark;
  final String title;
  final IconData icon;
  final List<String> fieldKeys;

  const _ConfigSectionCard({
    required this.tenantId,
    required this.configState,
    required this.isDark,
    required this.title,
    required this.icon,
    required this.fieldKeys,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fields = fieldKeys
        .where((key) => ConfigState.configFields.containsKey(key))
        .map((key) => ConfigState.configFields[key]!)
        .toList();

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
                  child: Icon(icon, color: AppTheme.primary, size: 20),
                ),
                const SizedBox(width: 12),
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (configState.error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.error.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, color: AppTheme.error, size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text(configState.error!)),
                    ],
                  ),
                ),
              ),
            if (configState.isLoading && configState.config.isEmpty)
              const Center(child: CircularProgressIndicator())
            else
              ...fields.map((field) {
                final currentValue = configState.config[field.key] ?? '';
                return _ConfigFieldEditor(
                  field: field,
                  value: currentValue,
                  isDark: isDark,
                  onChanged: (value) {
                    ref.read(configProvider(tenantId).notifier).setValue(field.key, value);
                  },
                );
              }),
          ],
        ),
      ),
    );
  }
}

// Field editors - using floating labels
class _ConfigFieldEditor extends StatelessWidget {
  final ConfigField field;
  final String value;
  final bool isDark;
  final ValueChanged<String> onChanged;

  const _ConfigFieldEditor({
    required this.field,
    required this.value,
    required this.isDark,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    // Boolean fields use a Switch
    if (field.isBoolean) {
      final isEnabled = value.toLowerCase() == 'true';
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(field.label),
          subtitle: Text(
            field.description,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).hintColor,
                ),
          ),
          value: isEnabled,
          onChanged: (newValue) {
            onChanged(newValue ? 'true' : 'false');
          },
        ),
      );
    }

    // Numeric fields use TextFormField
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextFormField(
        initialValue: value,
        decoration: InputDecoration(
          labelText: field.label,
          helperText: field.description,
          helperMaxLines: 2,
          hintText: field.defaultValue,
          suffixText: field.unit,
        ),
        onChanged: onChanged,
        keyboardType: TextInputType.number,
        textAlign: TextAlign.end,
      ),
    );
  }
}

class _GlobalConfigFieldEditor extends ConsumerWidget {
  final ConfigField field;
  final String value;
  final bool isDark;

  const _GlobalConfigFieldEditor({
    required this.field,
    required this.value,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Boolean fields use a Switch
    if (field.isBoolean) {
      final isEnabled = value.toLowerCase() == 'true';
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(field.label),
          subtitle: Text(
            field.description,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).hintColor,
                ),
          ),
          value: isEnabled,
          onChanged: (newValue) {
            ref.read(globalConfigDefaultsProvider.notifier).setValue(field.key, newValue ? 'true' : 'false');
          },
        ),
      );
    }

    // Numeric fields use TextFormField
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextFormField(
        initialValue: value,
        decoration: InputDecoration(
          labelText: field.label,
          helperText: field.description,
          helperMaxLines: 2,
          hintText: field.defaultValue,
          suffixText: field.unit,
        ),
        onChanged: (newValue) {
          ref.read(globalConfigDefaultsProvider.notifier).setValue(field.key, newValue);
        },
        keyboardType: TextInputType.number,
        textAlign: TextAlign.end,
      ),
    );
  }
}

class _QuotaFieldEditor extends ConsumerWidget {
  final String tenantId;
  final QuotaField field;
  final String value;
  final bool isDark;

  const _QuotaFieldEditor({
    required this.tenantId,
    required this.field,
    required this.value,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextFormField(
        initialValue: value,
        decoration: InputDecoration(
          labelText: field.label,
          helperText: field.description,
          helperMaxLines: 2,
          hintText: field.defaultValue,
          suffixText: field.unit,
        ),
        onChanged: (newValue) {
          ref.read(quotaProvider(tenantId).notifier).setValue(field.key, newValue);
        },
        keyboardType: TextInputType.number,
        textAlign: TextAlign.end,
      ),
    );
  }
}

// ============================================================
// GeoIP Database Card (Global Settings)
// ============================================================

class _GeoIpDatabaseCard extends ConsumerStatefulWidget {
  final GeoIpState geoIpState;
  final bool isDark;

  const _GeoIpDatabaseCard({
    required this.geoIpState,
    required this.isDark,
  });

  @override
  ConsumerState<_GeoIpDatabaseCard> createState() => _GeoIpDatabaseCardState();
}

class _GeoIpDatabaseCardState extends ConsumerState<_GeoIpDatabaseCard> {
  final _accountIdController = TextEditingController();
  final _licenseKeyController = TextEditingController();
  final _lookupIpController = TextEditingController();
  bool _credentialsDirty = false;
  bool _obscureLicenseKey = true;

  @override
  void initState() {
    super.initState();
    _accountIdController.text = widget.geoIpState.accountId;
  }

  @override
  void didUpdateWidget(_GeoIpDatabaseCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.geoIpState.accountId != widget.geoIpState.accountId) {
      _accountIdController.text = widget.geoIpState.accountId;
    }
  }

  @override
  void dispose() {
    _accountIdController.dispose();
    _licenseKeyController.dispose();
    _lookupIpController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.geoIpState;
    final isDark = widget.isDark;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.public, color: AppTheme.primary, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'GeoIP Database',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                      Text(
                        'MaxMind GeoLite2 integration for country and ASN blocking',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                _buildStatusChip(state.status),
              ],
            ),
            const Divider(height: 32),

            // Setup Instructions (expandable)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Row(
                children: [
                  Icon(Icons.help_outline, size: 18, color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary),
                  const SizedBox(width: 8),
                  Text(
                    'Setup Instructions',
                    style: TextStyle(
                      fontSize: 14,
                      color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                    ),
                  ),
                ],
              ),
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: isDark ? Colors.blue.withAlpha(15) : Colors.blue.withAlpha(10),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.blue.withAlpha(50)),
                    ),
                    child: SelectionArea(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '1. Get MaxMind GeoLite2 Credentials',
                            style: TextStyle(fontWeight: FontWeight.bold, color: isDark ? Colors.white : Colors.black87),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '   • Sign up for a free account at maxmind.com/en/geolite2/signup\n'
                            '   • Go to Account → Manage License Keys → Generate new license key\n'
                            '   • Copy your Account ID and License Key',
                            style: TextStyle(fontSize: 13, color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            '2. Server Requirements',
                            style: TextStyle(fontWeight: FontWeight.bold, color: isDark ? Colors.white : Colors.black87),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '   • No additional server dependencies required\n'
                            '   • MMDB files are parsed directly in Dart',
                            style: TextStyle(fontSize: 13, color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            '3. Database Setup Process',
                            style: TextStyle(fontWeight: FontWeight.bold, color: isDark ? Colors.white : Colors.black87),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '   • Enter credentials and click Save\n'
                            '   • Click "Download from MaxMind" to fetch GeoLite2-Country and GeoLite2-ASN\n'
                            '   • Click "Load into Redis" to parse and store the data\n'
                            '   • Once status shows "Ready", country and ASN blocking is enabled',
                            style: TextStyle(fontSize: 13, color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            '4. Keeping Data Updated',
                            style: TextStyle(fontWeight: FontWeight.bold, color: isDark ? Colors.white : Colors.black87),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '   • MaxMind updates GeoLite2 databases every Tuesday\n'
                            '   • Re-run Download → Load periodically to get updates\n'
                            '   • See IP.md for cron job automation examples',
                            style: TextStyle(fontSize: 13, color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),

            // Error display
            if (state.error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.error.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, color: AppTheme.error, size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text(state.error!)),
                    ],
                  ),
                ),
              ),

            // Credentials Section
            Text(
              'MaxMind Credentials',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _accountIdController,
                    decoration: const InputDecoration(
                      labelText: 'Account ID',
                      hintText: 'Your MaxMind account ID',
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    ),
                    onChanged: (_) => setState(() => _credentialsDirty = true),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: TextFormField(
                    controller: _licenseKeyController,
                    decoration: InputDecoration(
                      labelText: 'License Key',
                      hintText: state.hasLicenseKey ? '••••••••' : 'Your MaxMind license key',
                      border: const OutlineInputBorder(),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      suffixIcon: IconButton(
                        icon: Icon(_obscureLicenseKey ? Icons.visibility_off : Icons.visibility),
                        onPressed: () => setState(() => _obscureLicenseKey = !_obscureLicenseKey),
                        tooltip: _obscureLicenseKey ? 'Show license key' : 'Hide license key',
                      ),
                    ),
                    obscureText: _obscureLicenseKey,
                    onChanged: (_) => setState(() => _credentialsDirty = true),
                  ),
                ),
                const SizedBox(width: 16),
                FilledButton(
                  onPressed: _credentialsDirty ? _saveCredentials : null,
                  child: const Text('Save'),
                ),
              ],
            ),
            const SizedBox(height: 24),

            // Database Status Section
            Text(
              'Database Status',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isDark ? Colors.grey[900] : Colors.grey[100],
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                children: [
                  _buildStatusRow('Country Entries (IPv4)', '${state.countryEntriesV4}'),
                  _buildStatusRow('Country Entries (IPv6)', '${state.countryEntriesV6}'),
                  _buildStatusRow('ASN Entries (IPv4)', '${state.asnEntriesV4}'),
                  _buildStatusRow('ASN Entries (IPv6)', '${state.asnEntriesV6}'),
                  if (state.lastUpdated != null)
                    _buildStatusRow('Last Updated', _formatDateTime(state.lastUpdated!)),
                  if (state.countryVersion != null)
                    _buildStatusRow('Country Version', state.countryVersion!),
                  if (state.asnVersion != null)
                    _buildStatusRow('ASN Version', state.asnVersion!),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // Actions Section
            Text(
              'Actions',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                FilledButton.icon(
                  onPressed: _canDownload(state) ? _downloadDatabases : null,
                  icon: state.status == GeoIpStatus.downloading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.cloud_download),
                  label: Text(state.status == GeoIpStatus.downloading ? 'Downloading...' : 'Download from MaxMind'),
                ),
                const SizedBox(width: 16),
                FilledButton.icon(
                  onPressed: _canLoad(state) ? _loadDatabases : null,
                  icon: state.status == GeoIpStatus.loading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.upload),
                  label: Text(state.status == GeoIpStatus.loading ? 'Loading...' : 'Load into Redis'),
                ),
              ],
            ),
            // Progress indicator during loading
            if (state.status == GeoIpStatus.loading) ...[
              const SizedBox(height: 16),
              _buildLoadingProgress(state, isDark),
            ],
            const SizedBox(height: 24),

            // Test Lookup Section
            Text(
              'Test Lookup',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _lookupIpController,
                    decoration: const InputDecoration(
                      labelText: 'IP Address',
                      hintText: 'e.g., 8.8.8.8',
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                FilledButton(
                  onPressed: state.status == GeoIpStatus.ready ? _lookupIp : null,
                  child: const Text('Lookup'),
                ),
              ],
            ),
            if (state.lastLookup != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.success.withAlpha(25),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle, color: AppTheme.success, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      'Country: ${state.lastLookup!.countryCode ?? "N/A"}, '
                      'ASN: ${state.lastLookup!.asn ?? "N/A"}',
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStatusChip(GeoIpStatus status) {
    Color color;
    String label;

    switch (status) {
      case GeoIpStatus.ready:
        color = AppTheme.success;
        label = 'Ready';
        break;
      case GeoIpStatus.downloading:
        color = Colors.blue;
        label = 'Downloading';
        break;
      case GeoIpStatus.downloaded:
        color = Colors.orange;
        label = 'Downloaded';
        break;
      case GeoIpStatus.loading:
        color = Colors.blue;
        label = 'Loading';
        break;
      case GeoIpStatus.error:
        color = AppTheme.error;
        label = 'Error';
        break;
      case GeoIpStatus.notConfigured:
        color = Colors.grey;
        label = 'Not Configured';
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withAlpha(25),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withAlpha(100)),
      ),
      child: Text(
        label,
        style: TextStyle(color: color, fontWeight: FontWeight.w500, fontSize: 12),
      ),
    );
  }

  Widget _buildStatusRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(color: widget.isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary)),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }

  Widget _buildLoadingProgress(GeoIpState state, bool isDark) {
    String phaseText;
    switch (state.loadingPhase) {
      case 'starting':
        phaseText = 'Initializing...';
        break;
      case 'loading':
        final db = state.loadingCurrentDb == 'country' ? 'Country' : 'ASN';
        phaseText = 'Loading $db database...';
        break;
      case 'swapping':
        phaseText = 'Finalizing (atomic swap)...';
        break;
      default:
        phaseText = 'Processing...';
    }

    final entriesLoaded = state.loadingEntriesLoaded;
    final expectedTotal = state.loadingExpectedTotal;
    final formattedLoaded = _formatNumber(entriesLoaded);
    final formattedTotal = _formatNumber(expectedTotal);

    // Calculate progress (0.0 to 1.0), clamped to valid range
    final progress = expectedTotal > 0
        ? (entriesLoaded / expectedTotal).clamp(0.0, 1.0)
        : 0.0;
    final progressPercent = (progress * 100).toInt();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.blue.withAlpha(15),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.blue.withAlpha(50)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  phaseText,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
              ),
              Text(
                '$progressPercent%',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: Colors.blue.shade700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progress,
              backgroundColor: Colors.blue.withAlpha(30),
              minHeight: 8,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '$formattedLoaded / $formattedTotal entries loaded',
            style: TextStyle(
              fontSize: 12,
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Traffic is not affected during reload.',
            style: TextStyle(
              fontSize: 11,
              fontStyle: FontStyle.italic,
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
          ),
        ],
      ),
    );
  }

  String _formatNumber(int number) {
    if (number >= 1000000) {
      return '${(number / 1000000).toStringAsFixed(1)}M';
    } else if (number >= 1000) {
      return '${(number / 1000).toStringAsFixed(1)}K';
    }
    return number.toString();
  }

  String _formatDateTime(DateTime dt) {
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  bool _canDownload(GeoIpState state) {
    return state.status != GeoIpStatus.downloading &&
        state.status != GeoIpStatus.loading &&
        (state.hasLicenseKey || _licenseKeyController.text.isNotEmpty);
  }

  bool _canLoad(GeoIpState state) {
    return state.status == GeoIpStatus.downloaded || state.status == GeoIpStatus.ready;
  }

  Future<void> _saveCredentials() async {
    // First update the account ID in state
    ref.read(geoIpProvider.notifier).setAccountId(_accountIdController.text);

    // Then save with optional license key
    final success = await ref.read(geoIpProvider.notifier).saveSettings(
      licenseKey: _licenseKeyController.text.isNotEmpty ? _licenseKeyController.text : null,
    );

    if (mounted) {
      setState(() => _credentialsDirty = false);
      _licenseKeyController.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(success ? 'Credentials saved' : 'Failed to save credentials'),
          backgroundColor: success ? AppTheme.success : AppTheme.error,
        ),
      );
    }
  }

  Future<void> _downloadDatabases() async {
    final success = await ref.read(geoIpProvider.notifier).downloadDatabases();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(success ? 'Databases downloaded successfully' : 'Failed to download databases'),
          backgroundColor: success ? AppTheme.success : AppTheme.error,
        ),
      );
    }
  }

  Future<void> _loadDatabases() async {
    final success = await ref.read(geoIpProvider.notifier).loadDatabases();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(success ? 'Databases loaded into Redis' : 'Failed to load databases'),
          backgroundColor: success ? AppTheme.success : AppTheme.error,
        ),
      );
    }
  }

  Future<void> _lookupIp() async {
    final ip = _lookupIpController.text.trim();
    if (ip.isEmpty) return;

    await ref.read(geoIpProvider.notifier).lookupIp(ip);
  }
}

// ============================================================
// CRS/WAF DATABASE CARD (Super-Admin Only)
// ============================================================

class _CrsDatabaseCard extends ConsumerStatefulWidget {
  final CrsGlobalState crsGlobalState;
  final bool isDark;

  const _CrsDatabaseCard({
    required this.crsGlobalState,
    required this.isDark,
  });

  @override
  ConsumerState<_CrsDatabaseCard> createState() => _CrsDatabaseCardState();
}

class _CrsDatabaseCardState extends ConsumerState<_CrsDatabaseCard> {
  String? _selectedVersion;

  @override
  Widget build(BuildContext context) {
    final state = widget.crsGlobalState;
    final isDark = widget.isDark;
    final status = state.status;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.deepPurple.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.security, color: Colors.deepPurple, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'CRS/WAF Database',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                      Text(
                        'OWASP Core Rule Set for Web Application Firewall',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                _buildStatusChip(status),
              ],
            ),
            const Divider(height: 32),

            // Setup Instructions (expandable)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Row(
                children: [
                  Icon(Icons.help_outline, size: 18, color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary),
                  const SizedBox(width: 8),
                  Text(
                    'Setup Instructions',
                    style: TextStyle(
                      fontSize: 14,
                      color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                    ),
                  ),
                ],
              ),
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: isDark ? Colors.deepPurple.withAlpha(15) : Colors.deepPurple.withAlpha(10),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.deepPurple.withAlpha(50)),
                    ),
                    child: SelectionArea(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '1. Download OWASP CRS',
                            style: TextStyle(fontWeight: FontWeight.bold, color: isDark ? Colors.white : Colors.black87),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '   • Select a CRS version from the dropdown below\n'
                            '   • Click "Download from GitHub" to fetch the rules\n'
                            '   • Latest stable versions are recommended',
                            style: TextStyle(fontSize: 13, color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            '2. Load into Redis',
                            style: TextStyle(fontWeight: FontWeight.bold, color: isDark ? Colors.white : Colors.black87),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '   • After download, click "Load into Redis"\n'
                            '   • Rules are parsed and stored for fast access\n'
                            '   • This may take a few seconds',
                            style: TextStyle(fontSize: 13, color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            '3. Configure per Tenant',
                            style: TextStyle(fontWeight: FontWeight.bold, color: isDark ? Colors.white : Colors.black87),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '   • Go to OWASP Rules screen to configure per-tenant settings\n'
                            '   • Enable categories, set performance tiers, add exclusions\n'
                            '   • Each tenant can customize their WAF configuration',
                            style: TextStyle(fontSize: 13, color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),

            // Error display
            if (state.error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.error.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, color: AppTheme.error, size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text(state.error!)),
                    ],
                  ),
                ),
              ),

            // Database Status Section
            Text(
              'Database Status',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isDark ? Colors.grey[900] : Colors.grey[100],
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                children: [
                  _buildStatusRow('Status', status?.status ?? 'Not configured'),
                  if (status?.version != null)
                    _buildStatusRow('Version', status!.version!),
                  _buildStatusRow('Total Rules', '${status?.totalRules ?? 0}'),
                  if (status?.loadedAt != null)
                    _buildStatusRow('Loaded At', _formatLoadedAt(status!.loadedAt!)),
                  if (status?.categoryRuleCounts.isNotEmpty == true)
                    _buildStatusRow('Categories', '${status!.categoryRuleCounts.length}'),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // Download Section
            Text(
              'Download & Load',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _selectedVersion,
                    decoration: InputDecoration(
                      labelText: 'CRS Version',
                      hintText: 'Select version to download',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    ),
                    items: state.releases
                        .where((r) => !r.prerelease)
                        .take(10)
                        .map((release) => DropdownMenuItem(
                              value: release.tag,
                              child: Text(release.tag),
                            ))
                        .toList(),
                    onChanged: (v) => setState(() => _selectedVersion = v),
                  ),
                ),
                const SizedBox(width: 16),
                FilledButton.icon(
                  onPressed: state.isLoading || _selectedVersion == null
                      ? null
                      : _downloadCrs,
                  icon: state.isLoading && status?.status == 'downloading'
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.cloud_download),
                  label: Text(status?.status == 'downloading' ? 'Downloading...' : 'Download from GitHub'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(
                    status?.status == 'downloaded'
                        ? 'CRS downloaded. Click Load to parse and store rules in Redis.'
                        : status?.status == 'ready'
                            ? 'CRS is loaded and ready. You can re-download to update.'
                            : 'Download CRS rules first, then load them into the database.',
                    style: TextStyle(
                      color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                FilledButton.icon(
                  onPressed: state.isLoading || (status?.status != 'downloaded' && status?.status != 'ready')
                      ? null
                      : _loadCrs,
                  icon: state.isLoading && status?.status == 'loading'
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.upload),
                  label: Text(status?.status == 'loading' ? 'Loading...' : 'Load into Redis'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.success,
                  ),
                ),
              ],
            ),

            // Category counts (if loaded)
            if (status?.isReady == true && status!.categoryRuleCounts.isNotEmpty) ...[
              const SizedBox(height: 24),
              Text(
                'Rule Categories',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: status.categoryRuleCounts.entries.map((entry) {
                  return Chip(
                    avatar: CircleAvatar(
                      backgroundColor: _getCategoryColor(entry.key),
                      radius: 12,
                      child: Text(
                        entry.value.toString(),
                        style: const TextStyle(
                          fontSize: 10,
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    label: Text(_getCategoryLabel(entry.key)),
                    visualDensity: VisualDensity.compact,
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStatusChip(CrsStatus? status) {
    Color color;
    String label;

    if (status == null || status.needsConfiguration) {
      color = Colors.grey;
      label = 'Not Configured';
    } else if (status.status == 'downloading') {
      color = Colors.blue;
      label = 'Downloading';
    } else if (status.status == 'downloaded') {
      color = Colors.orange;
      label = 'Downloaded';
    } else if (status.status == 'loading') {
      color = Colors.blue;
      label = 'Loading';
    } else if (status.hasError) {
      color = AppTheme.error;
      label = 'Error';
    } else if (status.isReady) {
      color = AppTheme.success;
      label = 'Ready';
    } else {
      color = Colors.grey;
      label = status.status;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withAlpha(25),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withAlpha(100)),
      ),
      child: Text(
        label,
        style: TextStyle(color: color, fontWeight: FontWeight.w500, fontSize: 12),
      ),
    );
  }

  Widget _buildStatusRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(color: widget.isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary)),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }

  String _formatLoadedAt(String loadedAt) {
    try {
      final timestamp = int.parse(loadedAt);
      final dt = DateTime.fromMillisecondsSinceEpoch(timestamp * 1000);
      return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
          '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return loadedAt;
    }
  }

  Color _getCategoryColor(String categoryId) {
    final colors = [
      Colors.blue,
      Colors.green,
      Colors.orange,
      Colors.purple,
      Colors.red,
      Colors.teal,
      Colors.indigo,
      Colors.pink,
      Colors.amber,
      Colors.cyan,
      Colors.deepOrange,
      Colors.lightBlue,
    ];
    return colors[categoryId.hashCode.abs() % colors.length];
  }

  String _getCategoryLabel(String categoryId) {
    // Convert category IDs like "REQUEST-920-PROTOCOL-ENFORCEMENT" to readable labels
    final parts = categoryId.split('-');
    if (parts.length >= 3) {
      // Skip "REQUEST" and number, join the rest
      return parts.skip(2).join(' ').toLowerCase().split(' ').map((word) {
        if (word.isEmpty) return word;
        return word[0].toUpperCase() + word.substring(1);
      }).join(' ');
    }
    return categoryId;
  }

  Future<void> _downloadCrs() async {
    if (_selectedVersion == null) return;

    await ref.read(crsGlobalProvider.notifier).downloadCrs(_selectedVersion!);

    if (mounted) {
      final state = ref.read(crsGlobalProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(state.error == null
              ? 'CRS downloaded successfully'
              : 'Failed to download CRS: ${state.error}'),
          backgroundColor: state.error == null ? AppTheme.success : AppTheme.error,
        ),
      );
    }
  }

  Future<void> _loadCrs() async {
    await ref.read(crsGlobalProvider.notifier).loadCrs();

    if (mounted) {
      final state = ref.read(crsGlobalProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(state.error == null
              ? 'CRS loaded into Redis successfully'
              : 'Failed to load CRS: ${state.error}'),
          backgroundColor: state.error == null ? AppTheme.success : AppTheme.error,
        ),
      );
    }
  }
}

// ============================================================
// PLAN SELECTION CARD
// ============================================================

class _PlanSelectionCard extends ConsumerStatefulWidget {
  final String tenantId;
  final bool isDark;

  const _PlanSelectionCard({
    required this.tenantId,
    required this.isDark,
  });

  @override
  ConsumerState<_PlanSelectionCard> createState() => _PlanSelectionCardState();
}

class _PlanSelectionCardState extends ConsumerState<_PlanSelectionCard> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(planProvider.notifier).load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final planState = ref.watch(planProvider);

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
                    color: Colors.purple.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.workspace_premium, color: Colors.purple, size: 20),
                ),
                const SizedBox(width: 12),
                Text(
                  'Plan',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                if (planState.currentPlan != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withAlpha(25),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          planState.currentPlan!.planName,
                          style: const TextStyle(
                            color: AppTheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (planState.currentPlan!.priceMonthly != null) ...[
                          const SizedBox(width: 8),
                          Text(
                            planState.currentPlan!.priceMonthly == 0
                                ? 'Free'
                                : planState.currentPlan!.priceMonthly! < 0
                                    ? 'Custom'
                                    : '\$${(planState.currentPlan!.priceMonthly! / 100).toStringAsFixed(0)}/mo',
                            style: TextStyle(
                              color: AppTheme.primary.withAlpha(180),
                              fontWeight: FontWeight.w500,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),

            // Policy info banner
            Container(
              padding: const EdgeInsets.all(12),
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: Colors.blue.withAlpha(15),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.blue.withAlpha(50)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, color: Colors.blue.shade600, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Plan Policy',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                            color: Colors.blue.shade700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Your plan automatically upgrades if you exceed RPS or bandwidth limits. '
                          'You can upgrade anytime. Downgrades are available 30 days after your last '
                          'usage overage. Contact support for immediate downgrade assistance.',
                          style: TextStyle(
                            fontSize: 12,
                            color: widget.isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Billing cycle information
            if (planState.currentPlan != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: widget.isDark ? Colors.grey.shade800 : Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: widget.isDark ? Colors.grey.shade700 : Colors.grey.shade300,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.calendar_today,
                          size: 16,
                          color: widget.isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Billing Cycle',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                            color: widget.isDark ? AppTheme.darkText : AppTheme.lightText,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (planState.currentPlan!.billingCycleStartDate != null &&
                        planState.currentPlan!.billingCycleEndDate != null)
                      Text(
                        '${_formatDate(planState.currentPlan!.billingCycleStartDate!)} - '
                        '${_formatDate(planState.currentPlan!.billingCycleEndDate!)}',
                        style: TextStyle(
                          fontSize: 12,
                          color: widget.isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                        ),
                      )
                    else
                      Text(
                        'Billing cycle starts when usage tracking begins',
                        style: TextStyle(
                          fontSize: 12,
                          fontStyle: FontStyle.italic,
                          color: widget.isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                        ),
                      ),
                    if (planState.currentPlan!.isDowngradeBlocked) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.orange.withAlpha(25),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: Colors.orange.withAlpha(100)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.lock_clock, size: 14, color: Colors.orange.shade700),
                            const SizedBox(width: 6),
                            Text(
                              'Downgrade available in ${planState.currentPlan!.daysUntilDowngradeAllowed} days',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: Colors.orange.shade700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],

            // Usage bars section
            if (planState.currentPlan != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: widget.isDark ? Colors.grey.shade800 : Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: widget.isDark ? Colors.grey.shade700 : Colors.grey.shade300,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.bar_chart,
                          size: 16,
                          color: widget.isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Current Usage',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                            color: widget.isDark ? AppTheme.darkText : AppTheme.lightText,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    QuotaUsageBar(
                      label: 'Routes',
                      used: planState.currentPlan!.routesCount,
                      limit: planState.currentPlan!.quotas['max_routes'] ?? 0,
                    ),
                    const SizedBox(height: 10),
                    QuotaUsageBar(
                      label: 'Domains',
                      used: planState.currentPlan!.domainsCount,
                      limit: planState.currentPlan!.quotas['max_domains'] ?? 0,
                    ),
                    const SizedBox(height: 10),
                    QuotaUsageBar(
                      label: 'API Keys',
                      used: planState.currentPlan!.apikeysCount,
                      limit: planState.currentPlan!.quotas['max_apikeys'] ?? 0,
                    ),
                    const SizedBox(height: 10),
                    QuotaUsageBarDouble(
                      label: 'Bandwidth (this month)',
                      used: planState.currentPlan!.bandwidthUsedGb,
                      limit: (planState.currentPlan!.quotas['max_bandwidth'] ?? 0).toDouble(),
                      unit: ' GB',
                    ),
                    const SizedBox(height: 10),
                    QuotaUsageBar(
                      label: 'Peak RPS',
                      used: planState.currentPlan!.peakRps,
                      limit: planState.currentPlan!.quotas['max_rps'] ?? 0,
                      unit: ' req/sec',
                    ),
                  ],
                ),
              ),
            ],

            if (planState.error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.error.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, color: AppTheme.error, size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text(planState.error!)),
                    ],
                  ),
                ),
              ),

            if (planState.isLoading && planState.availablePlans.isEmpty)
              const Center(child: CircularProgressIndicator())
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  const cardWidth = 220.0;
                  const spacing = 12.0;
                  final cardsPerRow = ((constraints.maxWidth + spacing) / (cardWidth + spacing)).floor().clamp(1, 10);
                  final plans = planState.availablePlans.where((p) => p.selectable).toList();
                  final rows = <List<PlanDefinition>>[];

                  for (var i = 0; i < plans.length; i += cardsPerRow) {
                    rows.add(plans.sublist(i, (i + cardsPerRow).clamp(0, plans.length)));
                  }

                  return Column(
                    children: rows.asMap().entries.map((entry) {
                      final rowIndex = entry.key;
                      final rowPlans = entry.value;
                      return Padding(
                        padding: EdgeInsets.only(bottom: rowIndex < rows.length - 1 ? spacing : 0),
                        child: IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: rowPlans.asMap().entries.map((planEntry) {
                              final planIndex = planEntry.key;
                              final plan = planEntry.value;
                              return Padding(
                                padding: EdgeInsets.only(right: planIndex < rowPlans.length - 1 ? spacing : 0),
                                child: _PlanCard(
                                  plan: plan,
                                  isSelected: planState.currentPlan?.planId == plan.id,
                                  isLoading: planState.isLoading,
                                  onSelect: () => _selectPlan(plan),
                                  isDark: widget.isDark,
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                      );
                    }).toList(),
                  );
                },
              ),

          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime date) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    return '${months[date.month - 1]} ${date.day}, ${date.year}';
  }

  Future<void> _selectPlan(PlanDefinition plan) async {
    final confirmed = await showConfirmationDialog(
      context: context,
      title: 'Change Plan',
      message: 'Switch to ${plan.name} plan? This will update your quotas.',
      confirmText: 'Switch Plan',
    );

    if (confirmed == true) {
      final success = await ref.read(planProvider.notifier).changePlan(plan.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(success ? 'Plan changed to ${plan.name}' : 'Failed to change plan'),
            backgroundColor: success ? AppTheme.success : AppTheme.error,
          ),
        );
      }
    }
  }
}

class _PlanCard extends StatelessWidget {
  final PlanDefinition plan;
  final bool isSelected;
  final bool isLoading;
  final VoidCallback onSelect;
  final bool isDark;

  const _PlanCard({
    required this.plan,
    required this.isSelected,
    required this.isLoading,
    required this.onSelect,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final secondaryColor = isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary;

    return InkWell(
      onTap: isSelected || isLoading ? null : onSelect,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 220,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? AppTheme.primary : Colors.grey.withAlpha(50),
            width: isSelected ? 2 : 1,
          ),
          color: isSelected ? AppTheme.primary.withAlpha(10) : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header: Name + Badge/Check
            Row(
              children: [
                Expanded(
                  child: Text(
                    plan.name,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: isSelected ? AppTheme.primary : null,
                    ),
                  ),
                ),
                if (plan.badge != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.orange,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      plan.badge!,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                if (isSelected)
                  const Icon(Icons.check_circle, color: AppTheme.primary, size: 20),
              ],
            ),
            const SizedBox(height: 8),

            // Price
            Text(
              plan.formattedPrice,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: plan.priceMonthly == 0
                    ? AppTheme.success
                    : plan.priceMonthly < 0
                        ? Colors.purple
                        : null,
              ),
            ),
            if (plan.formattedYearlyPrice != null)
              Text(
                '${plan.formattedYearlyPrice} billed annually',
                style: TextStyle(fontSize: 11, color: secondaryColor),
              ),
            const SizedBox(height: 12),

            // Description
            Text(
              plan.description,
              style: TextStyle(fontSize: 12, color: secondaryColor),
            ),
            const SizedBox(height: 12),

            // Key quotas
            if (plan.quotas.isNotEmpty) ...[
              Divider(color: Colors.grey.withAlpha(50)),
              const SizedBox(height: 8),
              _buildQuotaRow('Routes', plan.quotas['max_routes'], secondaryColor),
              _buildQuotaRow('Domains', plan.quotas['max_domains'], secondaryColor),
              _buildQuotaRow('RPS', plan.quotas['max_rps'], secondaryColor),
              _buildQuotaRow('API Keys', plan.quotas['max_apikeys'], secondaryColor),
              _buildQuotaRow('Bandwidth', plan.quotas['max_bandwidth'], secondaryColor, suffix: ' GB'),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildQuotaRow(String label, int? value, Color secondaryColor, {String suffix = ''}) {
    if (value == null) return const SizedBox.shrink();
    final displayValue = value == 0 ? 'Unlimited' : '$value$suffix';
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: secondaryColor)),
          Text(
            displayValue,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: value == 0 ? AppTheme.success : null,
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// USER MANAGEMENT CARD
// ============================================================

class _UserManagementCard extends ConsumerStatefulWidget {
  final String tenantId;
  final bool isDark;

  const _UserManagementCard({
    required this.tenantId,
    required this.isDark,
  });

  @override
  ConsumerState<_UserManagementCard> createState() => _UserManagementCardState();
}

class _UserManagementCardState extends ConsumerState<_UserManagementCard> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(usersProvider.notifier).loadUsers();
    });
  }

  @override
  Widget build(BuildContext context) {
    final usersState = ref.watch(usersProvider);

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
                    color: Colors.teal.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.people, color: Colors.teal, size: 20),
                ),
                const SizedBox(width: 12),
                Text(
                  'Team Members',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: usersState.isLoading ? null : () => _showAddUserDialog(context),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add User'),
                ),
              ],
            ),
            const SizedBox(height: 16),

            if (usersState.error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.error.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, color: AppTheme.error, size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text(usersState.error!)),
                    ],
                  ),
                ),
              ),

            if (usersState.isLoading && usersState.users.isEmpty)
              const Center(child: CircularProgressIndicator())
            else if (usersState.users.isEmpty)
              Text(
                'No team members added',
                style: TextStyle(
                  color: widget.isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  fontStyle: FontStyle.italic,
                ),
              )
            else
              ...usersState.users.map((user) => _UserRow(
                    user: user,
                    isDark: widget.isDark,
                    onDelete: () => _deleteUser(user),
                    onResetPassword: () => _resetPassword(user),
                    onToggleEnabled: () => _toggleEnabled(user),
                  )),
          ],
        ),
      ),
    );
  }

  Future<void> _showAddUserDialog(BuildContext context) async {
    final usernameController = TextEditingController();
    final passwordController = TextEditingController();
    String selectedRole = 'operator';
    final scaffoldMessenger = ScaffoldMessenger.of(context);

    final result = await showDialog<Map<String, String>?>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Add Team Member'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: usernameController,
                decoration: const InputDecoration(
                  labelText: 'Username',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: passwordController,
                decoration: const InputDecoration(
                  labelText: 'Password',
                  border: OutlineInputBorder(),
                ),
                obscureText: true,
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: selectedRole,
                decoration: const InputDecoration(
                  labelText: 'Role',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'operator', child: Text('Operator (View + IP Blocks)')),
                  DropdownMenuItem(value: 'admin', child: Text('Admin (Full Access)')),
                ],
                onChanged: (value) => setDialogState(() => selectedRole = value ?? 'operator'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (usernameController.text.isNotEmpty && passwordController.text.isNotEmpty) {
                  Navigator.of(context).pop({
                    'username': usernameController.text,
                    'password': passwordController.text,
                    'role': selectedRole,
                  });
                }
              },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );

    if (result != null && mounted) {
      final success = await ref.read(usersProvider.notifier).createUser(
            username: result['username']!,
            password: result['password']!,
            role: result['role']!,
          );
      if (mounted) {
        scaffoldMessenger.showSnackBar(
          SnackBar(
            content: Text(success ? 'User created' : 'Failed to create user'),
            backgroundColor: success ? AppTheme.success : AppTheme.error,
          ),
        );
      }
    }
  }

  Future<void> _deleteUser(TenantUser user) async {
    final confirmed = await showConfirmationDialog(
      context: context,
      title: 'Delete User',
      message: 'Are you sure you want to delete "${user.username}"?',
      confirmText: 'Delete',
      isDestructive: true,
    );

    if (confirmed == true) {
      final success = await ref.read(usersProvider.notifier).deleteUser(user.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(success ? 'User deleted' : 'Failed to delete user'),
            backgroundColor: success ? AppTheme.success : AppTheme.error,
          ),
        );
      }
    }
  }

  Future<void> _resetPassword(TenantUser user) async {
    final passwordController = TextEditingController();

    final newPassword = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Reset Password for ${user.username}'),
        content: TextField(
          controller: passwordController,
          decoration: const InputDecoration(
            labelText: 'New Password',
            border: OutlineInputBorder(),
          ),
          obscureText: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(passwordController.text),
            child: const Text('Reset'),
          ),
        ],
      ),
    );

    if (newPassword != null && newPassword.isNotEmpty && mounted) {
      final success = await ref.read(usersProvider.notifier).updateUserPassword(user.id, newPassword);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(success ? 'Password reset' : 'Failed to reset password'),
            backgroundColor: success ? AppTheme.success : AppTheme.error,
          ),
        );
      }
    }
  }

  Future<void> _toggleEnabled(TenantUser user) async {
    final success = await ref.read(usersProvider.notifier).setUserEnabled(user.id, !user.enabled);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(success
              ? 'User ${user.enabled ? 'disabled' : 'enabled'}'
              : 'Failed to update user'),
          backgroundColor: success ? AppTheme.success : AppTheme.error,
        ),
      );
    }
  }
}

class _UserRow extends StatelessWidget {
  final TenantUser user;
  final bool isDark;
  final VoidCallback onDelete;
  final VoidCallback onResetPassword;
  final VoidCallback onToggleEnabled;

  const _UserRow({
    required this.user,
    required this.isDark,
    required this.onDelete,
    required this.onResetPassword,
    required this.onToggleEnabled,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: isDark ? AppTheme.darkBorder.withAlpha(50) : AppTheme.lightBorder.withAlpha(50),
          ),
        ),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: user.enabled ? AppTheme.primary.withAlpha(25) : Colors.grey.withAlpha(25),
            child: Icon(
              Icons.person,
              size: 18,
              color: user.enabled ? AppTheme.primary : Colors.grey,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      user.username,
                      style: TextStyle(
                        fontWeight: FontWeight.w500,
                        color: user.enabled ? null : Colors.grey,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: user.isAdmin ? Colors.purple.withAlpha(25) : Colors.teal.withAlpha(25),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        user.isAdmin ? 'Admin' : 'Operator',
                        style: TextStyle(
                          fontSize: 10,
                          color: user.isAdmin ? Colors.purple : Colors.teal,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    if (!user.enabled) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.grey.withAlpha(25),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          'Disabled',
                          style: TextStyle(
                            fontSize: 10,
                            color: Colors.grey,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(
              user.enabled ? Icons.block : Icons.check_circle_outline,
              size: 20,
            ),
            onPressed: onToggleEnabled,
            tooltip: user.enabled ? 'Disable user' : 'Enable user',
          ),
          IconButton(
            icon: const Icon(Icons.key, size: 20),
            onPressed: onResetPassword,
            tooltip: 'Reset password',
          ),
          IconButton(
            icon: Icon(Icons.delete_outline, color: AppTheme.error, size: 20),
            onPressed: onDelete,
            tooltip: 'Delete user',
          ),
        ],
      ),
    );
  }
}

// ============================================================
// Super-Admin Plan Card (Tenant Settings)
// ============================================================

class _SuperAdminPlanCard extends ConsumerStatefulWidget {
  final String tenantId;
  final bool isDark;

  const _SuperAdminPlanCard({
    required this.tenantId,
    required this.isDark,
  });

  @override
  ConsumerState<_SuperAdminPlanCard> createState() => _SuperAdminPlanCardState();
}

class _SuperAdminPlanCardState extends ConsumerState<_SuperAdminPlanCard> {
  @override
  void initState() {
    super.initState();
    // Load plan data when card mounts
    Future.microtask(() {
      ref.read(superAdminPlanProvider(widget.tenantId).notifier).load();
      // Also load usage counts if not already loaded
      final routeState = ref.read(routeListProvider(widget.tenantId));
      if (routeState.routes.isEmpty && !routeState.isLoading) {
        ref.read(routeListProvider(widget.tenantId).notifier).loadRoutes();
      }
      final apiKeyState = ref.read(apiKeysProvider(widget.tenantId));
      if (!apiKeyState.hasLoaded && !apiKeyState.isLoading) {
        ref.read(apiKeysProvider(widget.tenantId).notifier).loadApiKeys();
      }
      final domainState = ref.read(domainListProvider);
      if (domainState.domains.isEmpty && !domainState.isLoading) {
        ref.read(domainListProvider.notifier).loadDomains();
      }
    });
  }

  @override
  void didUpdateWidget(_SuperAdminPlanCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tenantId != widget.tenantId) {
      // Tenant changed, reload plan data
      Future.microtask(() {
        ref.read(superAdminPlanProvider(widget.tenantId).notifier).load();
        ref.read(routeListProvider(widget.tenantId).notifier).loadRoutes();
        ref.read(apiKeysProvider(widget.tenantId).notifier).loadApiKeys();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final planState = ref.watch(superAdminPlanProvider(widget.tenantId));
    final quotaState = ref.watch(quotaProvider(widget.tenantId));
    final routeState = ref.watch(routeListProvider(widget.tenantId));
    final apiKeyState = ref.watch(apiKeysProvider(widget.tenantId));
    final domainState = ref.watch(domainListProvider);

    // Count domains for this tenant
    final tenantDomains = domainState.domains
        .where((d) => d.tenantId == widget.tenantId)
        .length;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header with "SUPER-ADMIN" badge
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.orange.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.workspace_premium, color: Colors.orange, size: 20),
                ),
                const SizedBox(width: 12),
                Text(
                  'Tenant Plan',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.orange.withAlpha(50),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text(
                    'SUPER-ADMIN',
                    style: TextStyle(fontSize: 10, color: Colors.orange, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Error display
            if (planState.error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.error.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, color: AppTheme.error, size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text(planState.error!)),
                    ],
                  ),
                ),
              ),

            // Plan dropdown
            if (planState.isLoading && !planState.hasLoaded)
              const Center(child: CircularProgressIndicator())
            else
              _buildPlanDropdown(planState),

            const SizedBox(height: 24),

            // Quota usage section
            Text(
              'Quota Usage',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 12),

            // Usage bars
            _buildQuotaUsageBars(
              quotaState,
              routeState.routes.length,
              tenantDomains,
              apiKeyState.keys.length,
              planState.tenantPlan,
            ),

            // Billing cycle info
            if (planState.tenantPlan?.billingCycleStartDate != null) ...[
              const SizedBox(height: 20),
              _buildBillingCycleInfo(planState.tenantPlan!),
            ],

            // Breach warning
            if (planState.tenantPlan?.isDowngradeBlocked == true) ...[
              const SizedBox(height: 16),
              _buildBreachWarning(planState.tenantPlan!),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPlanDropdown(SuperAdminPlanState state) {
    final currentPlanId = state.tenantPlan?.planId ?? 'free';
    final plans = state.availablePlans;

    return Row(
      children: [
        Expanded(
          child: DropdownButtonFormField<String>(
            initialValue: plans.any((p) => p.id == currentPlanId) ? currentPlanId : null,
            decoration: const InputDecoration(
              labelText: 'Current Plan',
              border: OutlineInputBorder(),
              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            ),
            items: plans.map((plan) {
              return DropdownMenuItem<String>(
                value: plan.id,
                child: Row(
                  children: [
                    Text(plan.name),
                    const SizedBox(width: 8),
                    Text(
                      plan.formattedPrice,
                      style: TextStyle(
                        color: widget.isDark ? Colors.grey[400] : Colors.grey[600],
                        fontSize: 12,
                      ),
                    ),
                    if (plan.badge != null) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppTheme.primary.withAlpha(25),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          plan.badge!,
                          style: const TextStyle(
                            fontSize: 10,
                            color: AppTheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            }).toList(),
            onChanged: state.isLoading
                ? null
                : (newPlanId) async {
                    if (newPlanId != null && newPlanId != currentPlanId) {
                      final confirmed = await showDialog<bool>(
                        context: context,
                        builder: (context) => ConfirmationDialog(
                          title: 'Change Plan',
                          message: 'Are you sure you want to change this tenant\'s plan to "${plans.firstWhere((p) => p.id == newPlanId).name}"?\n\nThis will update their quotas immediately.',
                          confirmText: 'Change Plan',
                          isDestructive: false,
                        ),
                      );
                      if (confirmed == true) {
                        final success = await ref
                            .read(superAdminPlanProvider(widget.tenantId).notifier)
                            .changePlan(newPlanId);
                        if (success && mounted) {
                          // Reload quota to reflect new limits
                          ref.read(quotaProvider(widget.tenantId).notifier).loadQuota();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Plan updated successfully')),
                          );
                        }
                      }
                    }
                  },
          ),
        ),
        if (state.isLoading) ...[
          const SizedBox(width: 12),
          const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ],
      ],
    );
  }

  Widget _buildQuotaUsageBars(
    QuotaState quotaState,
    int routeCount,
    int domainCount,
    int apiKeyCount,
    TenantPlan? tenantPlan,
  ) {
    final quota = quotaState.quota;

    // Get limits from quota (defaults to 0 = unlimited)
    final maxRoutes = int.tryParse(quota['max_routes'] ?? '0') ?? 0;
    final maxDomains = int.tryParse(quota['max_domains'] ?? '0') ?? 0;
    final maxApiKeys = int.tryParse(quota['max_apikeys'] ?? '0') ?? 0;
    final maxBandwidth = int.tryParse(quota['max_bandwidth'] ?? '0') ?? 0;
    final maxRps = int.tryParse(quota['max_rps'] ?? '0') ?? 0;

    // Get usage from tenantPlan
    final bandwidthUsedGb = tenantPlan?.bandwidthUsedGb ?? 0.0;
    final peakRps = tenantPlan?.peakRps ?? 0;

    return Column(
      children: [
        QuotaUsageBar(
          label: 'Routes',
          used: routeCount,
          limit: maxRoutes,
        ),
        const SizedBox(height: 12),
        QuotaUsageBar(
          label: 'Domains',
          used: domainCount,
          limit: maxDomains,
        ),
        const SizedBox(height: 12),
        QuotaUsageBar(
          label: 'API Keys',
          used: apiKeyCount,
          limit: maxApiKeys,
        ),
        const SizedBox(height: 12),
        // Bandwidth usage bar
        QuotaUsageBarDouble(
          label: 'Bandwidth (this month)',
          used: bandwidthUsedGb,
          limit: maxBandwidth.toDouble(),
          unit: ' GB',
        ),
        const SizedBox(height: 12),
        // RPS usage bar (peak RPS vs limit)
        QuotaUsageBar(
          label: 'Peak RPS',
          used: peakRps,
          limit: maxRps,
          unit: ' req/sec',
        ),
      ],
    );
  }

  Widget _buildBillingCycleInfo(TenantPlan plan) {
    final startDate = plan.billingCycleStartDate;
    final endDate = plan.billingCycleEndDate;

    if (startDate == null) return const SizedBox.shrink();

    final startStr = _formatDate(startDate);
    final endStr = endDate != null ? _formatDate(endDate) : 'End of month';

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: widget.isDark ? Colors.grey[800]!.withAlpha(100) : Colors.grey[100],
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(
            Icons.calendar_today,
            size: 16,
            color: widget.isDark ? Colors.grey[400] : Colors.grey[600],
          ),
          const SizedBox(width: 8),
          Text(
            'Billing cycle: $startStr - $endStr',
            style: TextStyle(
              fontSize: 13,
              color: widget.isDark ? Colors.grey[300] : Colors.grey[700],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBreachWarning(TenantPlan plan) {
    final daysRemaining = plan.daysUntilDowngradeAllowed;
    final breachDate = plan.lastQuotaBreachDate;
    final breachDateStr = breachDate != null ? _formatDate(breachDate) : 'recently';

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.orange.withAlpha(25),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.orange.withAlpha(100)),
      ),
      child: Row(
        children: [
          const Icon(Icons.warning_amber, size: 20, color: Colors.orange),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Downgrade Blocked',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: Colors.orange,
                    fontSize: 13,
                  ),
                ),
                Text(
                  'Tenant exceeded quota on $breachDateStr. Downgrade available in $daysRemaining days.',
                  style: TextStyle(
                    fontSize: 12,
                    color: widget.isDark ? Colors.grey[300] : Colors.grey[700],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime date) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${months[date.month - 1]} ${date.day}, ${date.year}';
  }
}

// ============================================================
// DoS Protection Defaults Card (Super-Admin Only)
// ============================================================

class _DoSDefaultsCard extends ConsumerStatefulWidget {
  final DoSDefaultsState dosDefaultsState;
  final bool isDark;

  const _DoSDefaultsCard({
    required this.dosDefaultsState,
    required this.isDark,
  });

  @override
  ConsumerState<_DoSDefaultsCard> createState() => _DoSDefaultsCardState();
}

class _DoSDefaultsCardState extends ConsumerState<_DoSDefaultsCard> {
  final _ipBurstLimitController = TextEditingController();
  final _ipSustainedLimitController = TextEditingController();
  final _tenantLimitController = TextEditingController();
  final _slowlorisThresholdController = TextEditingController();
  final _autoBlockThresholdController = TextEditingController();
  final _autoBlockDurationController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _updateControllers();
  }

  @override
  void didUpdateWidget(_DoSDefaultsCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dosDefaultsState.defaults != widget.dosDefaultsState.defaults) {
      _updateControllers();
    }
  }

  void _updateControllers() {
    final defaults = widget.dosDefaultsState.defaults;
    _ipBurstLimitController.text = defaults['ip_burst_limit'] ?? '100';
    _ipSustainedLimitController.text = defaults['ip_sustained_limit'] ?? '1000';
    _tenantLimitController.text = defaults['tenant_limit'] ?? '10000';
    _slowlorisThresholdController.text = defaults['slowloris_threshold'] ?? '5';
    _autoBlockThresholdController.text = defaults['auto_block_threshold'] ?? '5';
    _autoBlockDurationController.text = defaults['auto_block_duration_secs'] ?? '3600';
  }

  @override
  void dispose() {
    _ipBurstLimitController.dispose();
    _ipSustainedLimitController.dispose();
    _tenantLimitController.dispose();
    _slowlorisThresholdController.dispose();
    _autoBlockThresholdController.dispose();
    _autoBlockDurationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.dosDefaultsState;
    final isDark = widget.isDark;
    final defaults = state.defaults;

    final mode = defaults['mode'] ?? 'block';
    final enabled = defaults['enabled'] != 'false';
    final adaptiveEnabled = defaults['adaptive_enabled'] != 'false';
    final slowlorisEnabled = defaults['slowloris_enabled'] != 'false';
    final ddosEnabled = defaults['ddos_detection_enabled'] != 'false';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.orange.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.shield_outlined, color: Colors.orange, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'DoS Protection Defaults',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                      Text(
                        'Global rate limiting and attack protection defaults for all tenants',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (state.isDirty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.orange.withAlpha(25),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'Unsaved',
                      style: TextStyle(fontSize: 11, color: Colors.orange),
                    ),
                  ),
              ],
            ),
            const Divider(height: 32),

            // Error display
            if (state.error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.error.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline, color: AppTheme.error, size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text(state.error!)),
                    ],
                  ),
                ),
              ),

            // Enabled toggle and Mode selector
            Row(
              children: [
                SizedBox(
                  width: 200,
                  child: SwitchListTile(
                    title: const Text('Enabled'),
                    value: enabled,
                    contentPadding: EdgeInsets.zero,
                    onChanged: state.isLoading
                        ? null
                        : (value) {
                            ref.read(dosDefaultsProvider.notifier).setValue('enabled', value ? 'true' : 'false');
                          },
                  ),
                ),
                const SizedBox(width: 32),
                const Text('Mode: '),
                const SizedBox(width: 8),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'off', label: Text('Off')),
                    ButtonSegment(value: 'warn', label: Text('Warn')),
                    ButtonSegment(value: 'throttle', label: Text('Throttle')),
                    ButtonSegment(value: 'block', label: Text('Block')),
                  ],
                  selected: {mode},
                  onSelectionChanged: state.isLoading
                      ? null
                      : (values) {
                          ref.read(dosDefaultsProvider.notifier).setValue('mode', values.first);
                        },
                ),
              ],
            ),
            const SizedBox(height: 24),

            // Rate Limiting Section
            Text(
              'Rate Limiting',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _ipBurstLimitController,
                    decoration: const InputDecoration(
                      labelText: 'Per-IP Burst Limit',
                      helperText: 'Max requests per second per IP',
                      suffixText: 'req/s',
                      border: OutlineInputBorder(),
                    ),
                    keyboardType: TextInputType.number,
                    enabled: !state.isLoading,
                    onChanged: (value) {
                      ref.read(dosDefaultsProvider.notifier).setValue('ip_burst_limit', value);
                    },
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: TextField(
                    controller: _ipSustainedLimitController,
                    decoration: const InputDecoration(
                      labelText: 'Per-IP Sustained Limit',
                      helperText: 'Max requests per minute per IP',
                      suffixText: 'req/min',
                      border: OutlineInputBorder(),
                    ),
                    keyboardType: TextInputType.number,
                    enabled: !state.isLoading,
                    onChanged: (value) {
                      ref.read(dosDefaultsProvider.notifier).setValue('ip_sustained_limit', value);
                    },
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: TextField(
                    controller: _tenantLimitController,
                    decoration: const InputDecoration(
                      labelText: 'Tenant Limit',
                      helperText: 'Max RPS for entire tenant',
                      suffixText: 'req/s',
                      border: OutlineInputBorder(),
                    ),
                    keyboardType: TextInputType.number,
                    enabled: !state.isLoading,
                    onChanged: (value) {
                      ref.read(dosDefaultsProvider.notifier).setValue('tenant_limit', value);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),

            // Advanced Detection Section
            Text(
              'Advanced Detection',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 24,
              runSpacing: 8,
              children: [
                SizedBox(
                  width: 240,
                  child: SwitchListTile(
                    title: const Text('Adaptive Thresholds'),
                    subtitle: const Text('Learn normal patterns', style: TextStyle(fontSize: 11)),
                    value: adaptiveEnabled,
                    contentPadding: EdgeInsets.zero,
                    onChanged: state.isLoading
                        ? null
                        : (value) {
                            ref.read(dosDefaultsProvider.notifier).setValue('adaptive_enabled', value ? 'true' : 'false');
                          },
                  ),
                ),
                SizedBox(
                  width: 240,
                  child: SwitchListTile(
                    title: const Text('Slowloris Detection'),
                    subtitle: const Text('Detect slow-read attacks', style: TextStyle(fontSize: 11)),
                    value: slowlorisEnabled,
                    contentPadding: EdgeInsets.zero,
                    onChanged: state.isLoading
                        ? null
                        : (value) {
                            ref.read(dosDefaultsProvider.notifier).setValue('slowloris_enabled', value ? 'true' : 'false');
                          },
                  ),
                ),
                SizedBox(
                  width: 240,
                  child: SwitchListTile(
                    title: const Text('DDoS Fingerprinting'),
                    subtitle: const Text('Behavioral clustering', style: TextStyle(fontSize: 11)),
                    value: ddosEnabled,
                    contentPadding: EdgeInsets.zero,
                    onChanged: state.isLoading
                        ? null
                        : (value) {
                            ref.read(dosDefaultsProvider.notifier).setValue('ddos_detection_enabled', value ? 'true' : 'false');
                          },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                SizedBox(
                  width: 200,
                  child: TextField(
                    controller: _slowlorisThresholdController,
                    decoration: const InputDecoration(
                      labelText: 'Slowloris Threshold',
                      helperText: 'Slow connections',
                      border: OutlineInputBorder(),
                    ),
                    keyboardType: TextInputType.number,
                    enabled: !state.isLoading && slowlorisEnabled,
                    onChanged: (value) {
                      ref.read(dosDefaultsProvider.notifier).setValue('slowloris_threshold', value);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),

            // Auto-Block Section
            Text(
              'Auto-Block Escalation',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                SizedBox(
                  width: 200,
                  child: TextField(
                    controller: _autoBlockThresholdController,
                    decoration: const InputDecoration(
                      labelText: 'Auto-Block Threshold',
                      helperText: 'Violations before block',
                      border: OutlineInputBorder(),
                    ),
                    keyboardType: TextInputType.number,
                    enabled: !state.isLoading,
                    onChanged: (value) {
                      ref.read(dosDefaultsProvider.notifier).setValue('auto_block_threshold', value);
                    },
                  ),
                ),
                const SizedBox(width: 16),
                SizedBox(
                  width: 200,
                  child: TextField(
                    controller: _autoBlockDurationController,
                    decoration: const InputDecoration(
                      labelText: 'Auto-Block Duration',
                      helperText: 'Duration in seconds',
                      suffixText: 'sec',
                      border: OutlineInputBorder(),
                    ),
                    keyboardType: TextInputType.number,
                    enabled: !state.isLoading,
                    onChanged: (value) {
                      ref.read(dosDefaultsProvider.notifier).setValue('auto_block_duration_secs', value);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),

            // Save Button
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (state.isDirty)
                  TextButton(
                    onPressed: state.isLoading
                        ? null
                        : () {
                            ref.read(dosDefaultsProvider.notifier).loadDefaults();
                          },
                    child: const Text('Discard'),
                  ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  onPressed: state.isLoading || !state.isDirty
                      ? null
                      : () async {
                          final success = await ref.read(dosDefaultsProvider.notifier).saveDefaults();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(success ? 'DoS defaults saved' : 'Failed to save DoS defaults'),
                                backgroundColor: success ? AppTheme.success : AppTheme.error,
                              ),
                            );
                          }
                        },
                  icon: state.isLoading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save, size: 18),
                  label: const Text('Save Defaults'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// License Management Card
// ============================================================

class _LicenseManagementCard extends ConsumerStatefulWidget {
  final LicenseState licenseState;
  final bool isDark;

  const _LicenseManagementCard({
    required this.licenseState,
    required this.isDark,
  });

  @override
  ConsumerState<_LicenseManagementCard> createState() =>
      _LicenseManagementCardState();
}

class _LicenseManagementCardState extends ConsumerState<_LicenseManagementCard> {
  final _licenseKeyController = TextEditingController();
  final _licenseIdController = TextEditingController();
  final _phoneHomeUrlController = TextEditingController();
  final _portalPasswordController = TextEditingController();
  bool _isUploading = false;
  bool _isActivating = false;
  bool _isRefreshing = false;
  bool _isEditingPhoneHomeUrl = false;
  bool _isLookingUp = false;
  bool _isLoadingAdminEmail = true;
  String? _adminEmail;
  String? _portalToken; // JWT token from portal login
  List<Map<String, dynamic>>? _foundLicenses;
  String? _selectedLicenseId;

  @override
  void initState() {
    super.initState();
    _loadAdminEmail();
  }

  Future<void> _loadAdminEmail() async {
    try {
      final profile = await ref.read(apiClientProvider).getAdminProfile();
      if (mounted) {
        setState(() {
          _adminEmail = profile['email'] as String?;
          _isLoadingAdminEmail = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoadingAdminEmail = false);
      }
    }
  }

  @override
  void dispose() {
    _licenseKeyController.dispose();
    _licenseIdController.dispose();
    _phoneHomeUrlController.dispose();
    _portalPasswordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.licenseState;
    final isDark = widget.isDark;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.verified_user,
                      color: AppTheme.primary, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'License Management',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                      Text(
                        'Manage your Yaimbo license and domain limits',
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
                _buildStatusChip(state.status),
              ],
            ),
            const Divider(height: 32),

            // Loading state
            if (state.isLoading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: CircularProgressIndicator(),
                ),
              )
            else ...[
              // License Status Section
              _buildLicenseStatusSection(state, isDark),
              const SizedBox(height: 24),

              // Domain Usage Section
              _buildDomainUsageSection(state, isDark),
              const SizedBox(height: 24),

              // Upload License Section
              _buildUploadLicenseSection(isDark),
              const SizedBox(height: 24),

              // Activate by Email Section
              _buildActivateByEmailSection(isDark),
              const SizedBox(height: 24),

              // Activate by License ID Section
              _buildActivateByIdSection(isDark),
              const SizedBox(height: 24),

              // Refresh License Button (only if has license in auto mode)
              if (state.hasLicense) ...[
                _buildRefreshLicenseSection(isDark),
                const SizedBox(height: 24),
              ],

              // Phone-Home Section
              _buildPhoneHomeSection(state, isDark),

              // Remove License (only if has license)
              if (state.hasLicense) ...[
                const SizedBox(height: 24),
                _buildRemoveLicenseSection(isDark),
              ],
            ],

            // Error display
            if (state.error != null) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.error.withAlpha(25),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppTheme.error.withAlpha(50)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline,
                        color: AppTheme.error, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        state.error!,
                        style: const TextStyle(
                            color: AppTheme.error, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStatusChip(LicenseStatusType status) {
    Color chipColor;
    IconData chipIcon;

    switch (status) {
      case LicenseStatusType.active:
        chipColor = AppTheme.success;
        chipIcon = Icons.check_circle;
        break;
      case LicenseStatusType.expired:
        chipColor = AppTheme.warning;
        chipIcon = Icons.warning_amber;
        break;
      case LicenseStatusType.expiredNoGrace:
      case LicenseStatusType.exceeded:
      case LicenseStatusType.unlicensed:
      case LicenseStatusType.released:
        chipColor = AppTheme.error;
        chipIcon = Icons.error;
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: chipColor.withAlpha(25),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: chipColor.withAlpha(100)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(chipIcon, color: chipColor, size: 14),
          const SizedBox(width: 6),
          Text(
            status.displayName,
            style: TextStyle(
              color: chipColor,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLicenseStatusSection(LicenseState state, bool isDark) {
    final license = state.license;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'License Details',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: isDark ? AppTheme.darkText : AppTheme.lightText,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isDark ? Colors.grey.withAlpha(20) : Colors.grey.withAlpha(10),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isDark ? Colors.grey.withAlpha(30) : Colors.grey.withAlpha(20),
            ),
          ),
          child: Column(
            children: [
              if (license != null) ...[
                if (license.licenseId != null)
                  _buildDetailRow('License ID', license.licenseId!, isDark),
                if (license.customer != null)
                  _buildDetailRow('Customer', license.customer!, isDark),
                if (license.email != null)
                  _buildDetailRow('Email', license.email!, isDark),
                if (license.type != null)
                  _buildDetailRow('Type', license.type!, isDark),
                if (license.expiresAtDateTime != null)
                  _buildDetailRow(
                    'Expires',
                    _formatDate(license.expiresAtDateTime!),
                    isDark,
                    valueColor: license.daysUntilExpiry < 30
                        ? AppTheme.warning
                        : null,
                  ),
                if (state.graceDaysRemaining > 0)
                  _buildDetailRow(
                    'Grace Period',
                    '${state.graceDaysRemaining} days remaining',
                    isDark,
                    valueColor: AppTheme.warning,
                  ),
              ] else ...[
                _buildDetailRow('Status', 'Free tier (no license)', isDark),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDetailRow(String label, String value, bool isDark,
      {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                color: isDark
                    ? AppTheme.darkTextSecondary
                    : AppTheme.lightTextSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: valueColor ??
                    (isDark ? AppTheme.darkText : AppTheme.lightText),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDomainUsageSection(LicenseState state, bool isDark) {
    final maxDomains = state.maxDomains;
    final currentDomains = state.currentDomains;
    final percentage =
        maxDomains > 0 ? (currentDomains / maxDomains).clamp(0.0, 1.0) : 0.0;
    final isExceeded = currentDomains > maxDomains && maxDomains > 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Domain Usage',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: isDark ? AppTheme.darkText : AppTheme.lightText,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: percentage,
                      minHeight: 8,
                      backgroundColor: isDark
                          ? Colors.grey.withAlpha(50)
                          : Colors.grey.withAlpha(30),
                      valueColor: AlwaysStoppedAnimation<Color>(
                        isExceeded
                            ? AppTheme.error
                            : percentage > 0.8
                                ? AppTheme.warning
                                : AppTheme.success,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    maxDomains > 0
                        ? '$currentDomains / $maxDomains domains used'
                        : '$currentDomains domains',
                    style: TextStyle(
                      fontSize: 13,
                      color: isExceeded
                          ? AppTheme.error
                          : isDark
                              ? AppTheme.darkTextSecondary
                              : AppTheme.lightTextSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (isExceeded) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppTheme.error.withAlpha(25),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              children: [
                const Icon(Icons.warning, color: AppTheme.error, size: 16),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Domain limit exceeded. Upgrade your license to add more domains.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.error.withAlpha(200),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildUploadLicenseSection(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Upload License Key',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: isDark ? AppTheme.darkText : AppTheme.lightText,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Paste your license key to activate or update your license.',
          style: TextStyle(
            fontSize: 13,
            color:
                isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                controller: _licenseKeyController,
                maxLines: 3,
                decoration: InputDecoration(
                  hintText: 'Paste license key here...',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  contentPadding: const EdgeInsets.all(12),
                ),
                style: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
              ),
            ),
            const SizedBox(width: 12),
            ElevatedButton.icon(
              onPressed: _isUploading ? null : _uploadLicense,
              icon: _isUploading
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.upload, size: 18),
              label: const Text('Upload'),
              style: ElevatedButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildActivateByIdSection(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Activate by License ID',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: isDark ? AppTheme.darkText : AppTheme.lightText,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Enter your license ID to automatically fetch and activate your license from the portal.',
          style: TextStyle(
            fontSize: 13,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _licenseIdController,
                decoration: InputDecoration(
                  hintText: 'Enter license ID (e.g., abc123-def456-...)',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                ),
                style: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
              ),
            ),
            const SizedBox(width: 12),
            ElevatedButton.icon(
              onPressed: _isActivating ? null : _activateLicenseById,
              icon: _isActivating
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.cloud_download, size: 18),
              label: const Text('Activate'),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildActivateByEmailSection(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Activate by Email',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: isDark ? AppTheme.darkText : AppTheme.lightText,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Log in to the license portal with your credentials to find and activate licenses associated with your account.',
          style: TextStyle(
            fontSize: 13,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
        ),
        const SizedBox(height: 12),
        // Email display (read-only from admin profile)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          decoration: BoxDecoration(
            border: Border.all(
              color: isDark ? Colors.grey[700]! : Colors.grey[400]!,
            ),
            borderRadius: BorderRadius.circular(8),
            color: isDark ? Colors.grey[850] : Colors.grey[100],
          ),
          child: _isLoadingAdminEmail
              ? const SizedBox(
                  height: 16,
                  width: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Row(
                  children: [
                    Icon(
                      Icons.email_outlined,
                      size: 16,
                      color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _adminEmail ?? 'No admin email configured',
                        style: TextStyle(
                          fontSize: 13,
                          color: _adminEmail != null
                              ? (isDark ? AppTheme.darkText : AppTheme.lightText)
                              : (isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
        const SizedBox(height: 12),
        // Password field and Find button
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _portalPasswordController,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: 'Portal Password',
                  hintText: 'Enter your license portal password',
                  prefixIcon: const Icon(Icons.lock_outline, size: 18),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                ),
                onSubmitted: (_) {
                  if (_adminEmail != null && _portalPasswordController.text.isNotEmpty) {
                    _lookupLicenseByEmail();
                  }
                },
              ),
            ),
            const SizedBox(width: 12),
            ElevatedButton.icon(
              onPressed: (_isLookingUp || _adminEmail == null || _portalPasswordController.text.isEmpty)
                  ? null
                  : _lookupLicenseByEmail,
              icon: _isLookingUp
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.search, size: 18),
              label: const Text('Find'),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              ),
            ),
          ],
        ),
        // Show found licenses for selection
        if (_foundLicenses != null && _foundLicenses!.isNotEmpty) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.primary.withAlpha(10),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppTheme.primary.withAlpha(30)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Found ${_foundLicenses!.length} license${_foundLicenses!.length > 1 ? 's' : ''}:',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: isDark ? AppTheme.darkText : AppTheme.lightText,
                  ),
                ),
                const SizedBox(height: 8),
                ..._foundLicenses!.map((license) => _buildLicenseOption(license, isDark)),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildLicenseOption(Map<String, dynamic> license, bool isDark) {
    final id = license['id'] as String? ?? '';
    final tier = license['tier'] as String? ?? 'unknown';
    final type = license['type'] as String? ?? 'unknown';
    final status = license['status'] as String? ?? 'unknown';
    final maxDomains = license['max_domains'] as int? ?? 0;
    final isBound = license['is_bound'] as bool? ?? false;
    final expiresAt = license['expires_at'] as String?;
    final isSelected = _selectedLicenseId == id;

    String expiryText = '';
    if (expiresAt != null) {
      try {
        final expiry = DateTime.parse(expiresAt);
        final daysLeft = expiry.difference(DateTime.now()).inDays;
        if (daysLeft > 0) {
          expiryText = '$daysLeft days left';
        } else {
          expiryText = 'Expired';
        }
      } catch (_) {}
    }

    return InkWell(
      onTap: isBound ? null : () {
        setState(() => _selectedLicenseId = id);
        _activateSelectedLicense();
      },
      child: Container(
        padding: const EdgeInsets.all(10),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: isSelected
              ? AppTheme.primary.withAlpha(20)
              : (isDark ? Colors.grey[800] : Colors.grey[100]),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isSelected ? AppTheme.primary : Colors.transparent,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '${tier[0].toUpperCase()}${tier.substring(1)} - $type',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: isDark ? AppTheme.darkText : AppTheme.lightText,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: status == 'active'
                              ? AppTheme.success.withAlpha(25)
                              : AppTheme.warning.withAlpha(25),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          status,
                          style: TextStyle(
                            fontSize: 11,
                            color: status == 'active' ? AppTheme.success : AppTheme.warning,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$maxDomains domains • $expiryText${isBound ? ' • Already bound' : ''}',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (!isBound)
              Icon(
                Icons.arrow_forward_ios,
                size: 14,
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
            if (isBound)
              Icon(
                Icons.lock,
                size: 14,
                color: AppTheme.warning,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildRefreshLicenseSection(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.primary.withAlpha(10),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.primary.withAlpha(30)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Refresh License',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: isDark ? AppTheme.darkText : AppTheme.lightText,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Force refresh your license from the portal to check for renewals or updates.',
                  style: TextStyle(
                    fontSize: 13,
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          ElevatedButton.icon(
            onPressed: _isRefreshing ? null : _refreshLicense,
            icon: _isRefreshing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh, size: 18),
            label: const Text('Refresh'),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhoneHomeSection(LicenseState state, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Usage Analytics',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: isDark ? AppTheme.darkText : AppTheme.lightText,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Help improve Yaimbo by sending anonymous usage statistics.',
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark
                          ? AppTheme.darkTextSecondary
                          : AppTheme.lightTextSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Switch(
              value: state.phoneHomeEnabled,
              onChanged: (value) => _updatePhoneHome(value),
            ),
          ],
        ),
        if (state.phoneHomeEnabled && state.phoneHomeLastReport != null) ...[
          const SizedBox(height: 8),
          Text(
            'Last report: ${_formatTimestamp(state.phoneHomeLastReport!)}',
            style: TextStyle(
              fontSize: 12,
              color: isDark
                  ? AppTheme.darkTextSecondary
                  : AppTheme.lightTextSecondary,
            ),
          ),
        ],
        // Phone-Home URL Editor
        if (state.phoneHomeEnabled) ...[
          const SizedBox(height: 16),
          Text(
            'Phone-Home URL',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: isDark ? AppTheme.darkText : AppTheme.lightText,
            ),
          ),
          const SizedBox(height: 8),
          if (_isEditingPhoneHomeUrl)
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _phoneHomeUrlController,
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark ? AppTheme.darkText : AppTheme.lightText,
                    ),
                    decoration: InputDecoration(
                      hintText: 'https://portal.yaimbo.example.com/api/phone-home',
                      hintStyle: TextStyle(
                        color: isDark
                            ? AppTheme.darkTextSecondary
                            : AppTheme.lightTextSecondary,
                      ),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () {
                    setState(() {
                      _isEditingPhoneHomeUrl = false;
                    });
                  },
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 4),
                FilledButton(
                  onPressed: () => _savePhoneHomeUrl(),
                  child: const Text('Save'),
                ),
              ],
            )
          else
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.white.withAlpha(5)
                          : Colors.black.withAlpha(5),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: isDark
                            ? Colors.white.withAlpha(10)
                            : Colors.black.withAlpha(10),
                      ),
                    ),
                    child: Text(
                      state.phoneHomeUrl ?? 'https://portal.yaimbo.example.com/api/phone-home',
                      style: TextStyle(
                        fontSize: 13,
                        fontFamily: 'monospace',
                        color: isDark
                            ? AppTheme.darkTextSecondary
                            : AppTheme.lightTextSecondary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton.icon(
                  onPressed: () {
                    _phoneHomeUrlController.text = state.phoneHomeUrl ??
                        'https://portal.yaimbo.example.com/api/phone-home';
                    setState(() {
                      _isEditingPhoneHomeUrl = true;
                    });
                  },
                  icon: const Icon(Icons.edit, size: 16),
                  label: const Text('Edit'),
                ),
              ],
            ),
        ],
      ],
    );
  }

  Widget _buildRemoveLicenseSection(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.error.withAlpha(10),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.error.withAlpha(30)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Remove License',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: isDark ? AppTheme.darkText : AppTheme.lightText,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Remove the current license. This will revert to trial/unlicensed state.',
                  style: TextStyle(
                    fontSize: 13,
                    color: isDark
                        ? AppTheme.darkTextSecondary
                        : AppTheme.lightTextSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          OutlinedButton.icon(
            onPressed: _confirmRemoveLicense,
            icon: const Icon(Icons.delete_outline, size: 18),
            label: const Text('Remove'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.error,
              side: const BorderSide(color: AppTheme.error),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _uploadLicense() async {
    final key = _licenseKeyController.text.trim();
    if (key.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a license key'),
          backgroundColor: AppTheme.warning,
        ),
      );
      return;
    }

    setState(() => _isUploading = true);

    try {
      final success =
          await ref.read(licenseProvider.notifier).uploadLicense(key);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content:
                Text(success ? 'License uploaded successfully' : 'Failed to upload license'),
            backgroundColor: success ? AppTheme.success : AppTheme.error,
          ),
        );

        if (success) {
          _licenseKeyController.clear();
        }
      }
    } finally {
      if (mounted) {
        setState(() => _isUploading = false);
      }
    }
  }

  Future<void> _activateLicenseById() async {
    final licenseId = _licenseIdController.text.trim();
    if (licenseId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a license ID'),
          backgroundColor: AppTheme.warning,
        ),
      );
      return;
    }

    // Check if we have a token from a previous "Activate by Email" login
    if (_portalToken == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please authenticate first using "Activate by Email" above'),
          backgroundColor: AppTheme.warning,
        ),
      );
      return;
    }

    setState(() => _isActivating = true);

    try {
      // Use the stored portal token for authentication
      final success = await ref
          .read(licenseProvider.notifier)
          .activateLicenseById(licenseId, token: _portalToken);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(success
                ? 'License activated successfully'
                : 'Failed to activate license'),
            backgroundColor: success ? AppTheme.success : AppTheme.error,
          ),
        );

        if (success) {
          _licenseIdController.clear();
          _portalToken = null; // Clear token after successful activation
          _portalPasswordController.clear();
        }
      }
    } finally {
      if (mounted) {
        setState(() => _isActivating = false);
      }
    }
  }

  Future<void> _lookupLicenseByEmail() async {
    final email = _adminEmail;
    final password = _portalPasswordController.text;

    if (email == null || email.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No admin email configured. Please set your email in Admin Profile.'),
          backgroundColor: AppTheme.warning,
        ),
      );
      return;
    }

    if (password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter your license portal password.'),
          backgroundColor: AppTheme.warning,
        ),
      );
      return;
    }

    setState(() {
      _isLookingUp = true;
      _foundLicenses = null;
      _selectedLicenseId = null;
      _portalToken = null;
    });

    try {
      final result = await ref.read(licenseProvider.notifier).lookupLicensesByEmail(email, password);
      final licenses = result['licenses'] as List<Map<String, dynamic>>? ?? [];
      _portalToken = result['token'] as String?;

      if (mounted) {
        if (licenses.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('No licenses found for this email'),
              backgroundColor: AppTheme.warning,
            ),
          );
        } else if (licenses.length == 1) {
          // Auto-activate if exactly one license found
          final license = licenses.first;
          final isBound = license['is_bound'] as bool? ?? false;
          if (isBound) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('License is already bound to another instance'),
                backgroundColor: AppTheme.warning,
              ),
            );
            setState(() => _foundLicenses = licenses);
          } else {
            final licenseId = license['id'] as String?;
            if (licenseId != null) {
              setState(() => _selectedLicenseId = licenseId);
              await _activateSelectedLicense();
            }
          }
        } else {
          // Multiple licenses - show selection UI
          setState(() => _foundLicenses = licenses);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Found ${licenses.length} licenses. Please select one to activate.'),
              backgroundColor: AppTheme.primary,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: AppTheme.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLookingUp = false);
      }
    }
  }

  Future<void> _activateSelectedLicense() async {
    if (_selectedLicenseId == null) return;

    setState(() => _isActivating = true);

    try {
      // Pass the portal token from the lookup for authentication
      final success = await ref
          .read(licenseProvider.notifier)
          .activateLicenseById(_selectedLicenseId!, token: _portalToken);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(success
                ? 'License activated successfully'
                : 'Failed to activate license'),
            backgroundColor: success ? AppTheme.success : AppTheme.error,
          ),
        );

        if (success) {
          setState(() {
            _foundLicenses = null;
            _selectedLicenseId = null;
            _portalToken = null; // Clear token after successful activation
            _portalPasswordController.clear(); // Clear password field
          });
        }
      }
    } finally {
      if (mounted) {
        setState(() => _isActivating = false);
      }
    }
  }

  Future<void> _refreshLicense() async {
    setState(() => _isRefreshing = true);

    try {
      final success =
          await ref.read(licenseProvider.notifier).refreshLicense();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(success
                ? 'License refreshed successfully'
                : 'Failed to refresh license'),
            backgroundColor: success ? AppTheme.success : AppTheme.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isRefreshing = false);
      }
    }
  }

  Future<void> _updatePhoneHome(bool enabled) async {
    await ref.read(licenseProvider.notifier).updatePhoneHome(enabled: enabled);
  }

  Future<void> _savePhoneHomeUrl() async {
    final url = _phoneHomeUrlController.text.trim();
    if (url.isEmpty) return;

    final success = await ref.read(licenseProvider.notifier).updatePhoneHome(url: url);
    if (success && mounted) {
      setState(() {
        _isEditingPhoneHomeUrl = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Phone-home URL updated')),
      );
    }
  }

  Future<void> _confirmRemoveLicense() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => ConfirmationDialog(
        title: 'Remove License',
        message:
            'Are you sure you want to remove the current license? This will revert to trial/unlicensed state.',
        confirmText: 'Remove',
        isDestructive: true,
      ),
    );

    if (confirmed == true) {
      final success = await ref.read(licenseProvider.notifier).removeLicense();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(success ? 'License removed' : 'Failed to remove license'),
            backgroundColor: success ? AppTheme.success : AppTheme.error,
          ),
        );
      }
    }
  }

  String _formatDate(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  String _formatTimestamp(int timestamp) {
    final date = DateTime.fromMillisecondsSinceEpoch(timestamp * 1000);
    return '${_formatDate(date)} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }
}
