import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/auth_provider.dart';
import '../../../providers/config_provider.dart';
import '../../../providers/tenant_provider.dart';
import '../../theme/app_theme.dart';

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
        // Super-admin: load global defaults
        ref.read(globalConfigDefaultsProvider.notifier).loadDefaults();
        ref.read(globalQuotaDefaultsProvider.notifier).loadDefaults();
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
              Tab(text: 'System Defaults', icon: Icon(Icons.settings_applications)),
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
              _buildSystemDefaultsTab(isDark),
              _buildTenantSettingsTab(isDark),
            ],
          ),
        ),
      ],
    );
  }

  // ============================================================
  // TAB 1: System Defaults (super-admin only)
  // ============================================================

  Widget _buildSystemDefaultsTab(bool isDark) {
    final configDefaultsState = ref.watch(globalConfigDefaultsProvider);
    final quotaDefaultsState = ref.watch(globalQuotaDefaultsProvider);

    final isDirty = configDefaultsState.isDirty || quotaDefaultsState.isDirty;
    final isLoading = configDefaultsState.isLoading || quotaDefaultsState.isLoading;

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
                      'System Defaults',
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Configure global defaults that apply to all tenants unless overridden',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                          ),
                    ),
                  ],
                ),
              ),
              if (isDirty)
                FilledButton(
                  onPressed: isLoading ? null : _saveGlobalDefaults,
                  child: isLoading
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

          // Content
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  // Default Load Balancer Config
                  _GlobalConfigDefaultsCard(
                    title: 'Default Load Balancer Config',
                    icon: Icons.balance,
                    description: 'These defaults apply to all tenants unless they override them',
                    isDark: isDark,
                  ),
                  const SizedBox(height: 16),

                  // Default Quotas for New Tenants
                  _GlobalQuotaDefaultsCard(
                    title: 'Default Quotas for New Tenants',
                    icon: Icons.data_usage,
                    description: 'These quotas are applied when creating new tenants',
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
    final configSuccess = await ref.read(globalConfigDefaultsProvider.notifier).saveDefaults();
    final quotaSuccess = await ref.read(globalQuotaDefaultsProvider.notifier).saveDefaults();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(configSuccess && quotaSuccess
              ? 'Global defaults saved'
              : 'Failed to save some defaults'),
          backgroundColor: configSuccess && quotaSuccess ? AppTheme.success : AppTheme.error,
        ),
      );
    }
  }

  // ============================================================
  // TAB 2: Tenant Settings (super-admin editing per-tenant)
  // ============================================================

  Widget _buildTenantSettingsTab(bool isDark) {
    final tenantsState = ref.watch(tenantListProvider);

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
                      'Tenant Settings',
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Configure settings for a specific tenant',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                          ),
                    ),
                  ],
                ),
              ),
              // Save button (if tenant selected and dirty)
              if (_selectedTenantId != null) _buildTenantSaveButton(),
            ],
          ),
          const SizedBox(height: 16),

          // Tenant selector
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  const Icon(Icons.business),
                  const SizedBox(width: 12),
                  const Text('Select Tenant:'),
                  const SizedBox(width: 16),
                  Expanded(
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: _selectedTenantId,
                        hint: const Text('Choose a tenant...'),
                        isExpanded: true,
                        items: tenantsState.tenantIds.map((tenantId) {
                          return DropdownMenuItem(
                            value: tenantId,
                            child: Text(tenantId),
                          );
                        }).toList(),
                        onChanged: (value) {
                          setState(() => _selectedTenantId = value);
                          if (value != null) {
                            // Load tenant config and quota
                            ref.read(configProvider(value).notifier).loadConfig();
                            ref.read(quotaProvider(value).notifier).loadQuota();
                          }
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Tenant content
          Expanded(
            child: _selectedTenantId == null
                ? _buildSelectTenantMessage(isDark)
                : _buildTenantSettingsContent(_selectedTenantId!, isDark),
          ),
        ],
      ),
    );
  }

  Widget _buildTenantSaveButton() {
    if (_selectedTenantId == null) return const SizedBox.shrink();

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

  Widget _buildTenantSettingsContent(String tenantId, bool isDark) {
    final configState = ref.watch(configProvider(tenantId));
    final quotaState = ref.watch(quotaProvider(tenantId));

    return SingleChildScrollView(
      child: Column(
        children: [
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
                      'Settings',
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Configure proxy behavior for your tenant',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                          ),
                    ),
                  ],
                ),
              ),
              // Save button
              if (configState.isDirty)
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

          // Sections (tenant can only see config, not quotas)
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                children: [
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

// Global Quota Defaults Card (super-admin only)
class _GlobalQuotaDefaultsCard extends ConsumerWidget {
  final String title;
  final IconData icon;
  final String description;
  final bool isDark;

  const _GlobalQuotaDefaultsCard({
    required this.title,
    required this.icon,
    required this.description,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(globalQuotaDefaultsProvider);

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
              ...QuotaState.quotaFields.values.map((field) {
                final currentValue = state.defaults[field.key] ?? '';
                return _GlobalQuotaFieldEditor(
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

// Field editors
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
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(field.label, style: const TextStyle(fontWeight: FontWeight.w500)),
                const SizedBox(height: 4),
                Text(
                  field.description,
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: TextFormField(
              initialValue: value,
              decoration: InputDecoration(
                hintText: field.defaultValue,
                suffixText: field.unit,
                border: const OutlineInputBorder(),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
              onChanged: onChanged,
              keyboardType: TextInputType.number,
            ),
          ),
        ],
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
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(field.label, style: const TextStyle(fontWeight: FontWeight.w500)),
                const SizedBox(height: 4),
                Text(
                  field.description,
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: TextFormField(
              initialValue: value,
              decoration: InputDecoration(
                hintText: field.defaultValue,
                suffixText: field.unit,
                border: const OutlineInputBorder(),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
              onChanged: (newValue) {
                ref.read(globalConfigDefaultsProvider.notifier).setValue(field.key, newValue);
              },
              keyboardType: TextInputType.number,
            ),
          ),
        ],
      ),
    );
  }
}

class _GlobalQuotaFieldEditor extends ConsumerWidget {
  final QuotaField field;
  final String value;
  final bool isDark;

  const _GlobalQuotaFieldEditor({
    required this.field,
    required this.value,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(field.label, style: const TextStyle(fontWeight: FontWeight.w500)),
                const SizedBox(height: 4),
                Text(
                  field.description,
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: TextFormField(
              initialValue: value,
              decoration: InputDecoration(
                hintText: field.defaultValue,
                suffixText: field.unit,
                border: const OutlineInputBorder(),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
              onChanged: (newValue) {
                ref.read(globalQuotaDefaultsProvider.notifier).setValue(field.key, newValue);
              },
              keyboardType: TextInputType.number,
            ),
          ),
        ],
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
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(field.label, style: const TextStyle(fontWeight: FontWeight.w500)),
                const SizedBox(height: 4),
                Text(
                  field.description,
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: TextFormField(
              initialValue: value,
              decoration: InputDecoration(
                hintText: field.defaultValue,
                suffixText: field.unit,
                border: const OutlineInputBorder(),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
              onChanged: (newValue) {
                ref.read(quotaProvider(tenantId).notifier).setValue(field.key, newValue);
              },
              keyboardType: TextInputType.number,
            ),
          ),
        ],
      ),
    );
  }
}
