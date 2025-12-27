import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../providers/auth_provider.dart';
import '../../../providers/crs_provider.dart';
import '../../../providers/tenant_provider.dart';
import '../../theme/app_theme.dart';

class OwaspRulesScreen extends ConsumerStatefulWidget {
  const OwaspRulesScreen({super.key});

  @override
  ConsumerState<OwaspRulesScreen> createState() => _OwaspRulesScreenState();
}

class _OwaspRulesScreenState extends ConsumerState<OwaspRulesScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  String? _selectedTenantId;
  String? _selectedVersion;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final authState = ref.read(authProvider);
      if (authState.isSuperAdmin) {
        ref.read(tenantListProvider.notifier).loadTenants();
        ref.read(crsGlobalProvider.notifier).loadStatus();
        ref.read(crsGlobalProvider.notifier).loadReleases();
      } else if (authState.tenantId != null) {
        setState(() => _selectedTenantId = authState.tenantId);
        ref.read(crsConfigProvider(authState.tenantId!).notifier).load();
        // Non-super-admin goes directly to tenant config tab
        _tabController.index = 1;
      }
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _onTenantChanged(String? tenantId) {
    setState(() => _selectedTenantId = tenantId);
    if (tenantId != null) {
      ref.read(crsConfigProvider(tenantId).notifier).load();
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
                      'OWASP Rules',
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Web Application Firewall powered by OWASP Core Rule Set',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: isDark
                                ? AppTheme.darkTextSecondary
                                : AppTheme.lightTextSecondary,
                          ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Tab bar (super-admin only)
          if (authState.isSuperAdmin) ...[
            Container(
              decoration: BoxDecoration(
                color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
                ),
              ),
              child: TabBar(
                controller: _tabController,
                labelColor: AppTheme.primary,
                unselectedLabelColor:
                    isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                indicatorSize: TabBarIndicatorSize.tab,
                dividerColor: Colors.transparent,
                tabs: const [
                  Tab(text: 'CRS Database'),
                  Tab(text: 'Tenant Config'),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          // Tab content
          Expanded(
            child: authState.isSuperAdmin
                ? TabBarView(
                    controller: _tabController,
                    children: [
                      _buildCrsDatabaseTab(isDark),
                      _buildTenantConfigTab(isDark),
                    ],
                  )
                : _buildTenantConfigTab(isDark),
          ),
        ],
      ),
    );
  }

  // ==================== CRS Database Tab ====================

  Widget _buildCrsDatabaseTab(bool isDark) {
    final globalState = ref.watch(crsGlobalProvider);

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Status card
          _buildStatusCard(isDark, globalState),
          const SizedBox(height: 16),

          // Download card
          _buildDownloadCard(isDark, globalState),
          const SizedBox(height: 16),

          // Rule categories card (if loaded)
          if (globalState.status?.isReady == true)
            _buildCategoriesCard(isDark, globalState),
        ],
      ),
    );
  }

  Widget _buildStatusCard(bool isDark, CrsGlobalState state) {
    final status = state.status;

    IconData statusIcon;
    Color statusColor;
    String statusText;

    if (status == null || status.needsConfiguration) {
      statusIcon = Icons.warning_outlined;
      statusColor = AppTheme.warning;
      statusText = 'Not Configured';
    } else if (status.isLoading) {
      statusIcon = Icons.sync;
      statusColor = AppTheme.primary;
      statusText = 'Loading...';
    } else if (status.hasError) {
      statusIcon = Icons.error_outline;
      statusColor = AppTheme.error;
      statusText = 'Error';
    } else if (status.isReady) {
      statusIcon = Icons.check_circle_outline;
      statusColor = AppTheme.success;
      statusText = 'Ready';
    } else {
      statusIcon = Icons.info_outline;
      statusColor = AppTheme.primary;
      statusText = status.status;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: statusColor.withAlpha(25),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(statusIcon, color: statusColor, size: 28),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'CRS Status: $statusText',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  if (status?.version != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Version: ${status!.version}',
                      style: TextStyle(
                        color: isDark
                            ? AppTheme.darkTextSecondary
                            : AppTheme.lightTextSecondary,
                      ),
                    ),
                  ],
                  if (status?.totalRules != null && status!.totalRules > 0) ...[
                    const SizedBox(height: 4),
                    Text(
                      '${status.totalRules} rules loaded',
                      style: TextStyle(
                        color: isDark
                            ? AppTheme.darkTextSecondary
                            : AppTheme.lightTextSecondary,
                      ),
                    ),
                  ],
                  if (status?.error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      status!.error!,
                      style: TextStyle(color: AppTheme.error),
                    ),
                  ],
                ],
              ),
            ),
            IconButton(
              onPressed: () {
                ref.read(crsGlobalProvider.notifier).loadStatus();
              },
              icon: const Icon(Icons.refresh),
              tooltip: 'Refresh Status',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDownloadCard(bool isDark, CrsGlobalState state) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.download,
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
                const SizedBox(width: 12),
                Text(
                  'Download OWASP CRS',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Version selector
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _selectedVersion,
                    decoration: InputDecoration(
                      labelText: 'Version',
                      hintText: 'Select CRS version',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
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
                ElevatedButton.icon(
                  onPressed: state.isLoading || _selectedVersion == null
                      ? null
                      : () async {
                          await ref
                              .read(crsGlobalProvider.notifier)
                              .downloadCrs(_selectedVersion!);
                        },
                  icon: state.isLoading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.download),
                  label: const Text('Download'),
                ),
              ],
            ),

            const SizedBox(height: 16),

            // Load button (enabled after download)
            Row(
              children: [
                Expanded(
                  child: Text(
                    state.status?.status == 'downloaded'
                        ? 'CRS downloaded. Click Load to parse and store rules in Redis.'
                        : 'Download CRS rules first, then load them into the database.',
                    style: TextStyle(
                      color: isDark
                          ? AppTheme.darkTextSecondary
                          : AppTheme.lightTextSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                ElevatedButton.icon(
                  onPressed: state.isLoading ||
                          state.status?.status != 'downloaded'
                      ? null
                      : () async {
                          await ref.read(crsGlobalProvider.notifier).loadCrs();
                        },
                  icon: state.isLoading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.upload),
                  label: const Text('Load into Redis'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.success,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCategoriesCard(bool isDark, CrsGlobalState state) {
    final categories = state.status?.categoryRuleCounts ?? {};

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.category,
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
                const SizedBox(width: 12),
                Text(
                  'Rule Categories',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: categories.entries.map((entry) {
                return Chip(
                  avatar: CircleAvatar(
                    backgroundColor: _getCategoryColor(entry.key),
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
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  // ==================== Tenant Config Tab ====================

  Widget _buildTenantConfigTab(bool isDark) {
    final authState = ref.watch(authProvider);

    return Column(
      children: [
        // Tenant selector for super admin
        if (authState.isSuperAdmin) ...[
          _buildTenantSelector(isDark),
          const SizedBox(height: 16),
        ],

        // Main content
        if (_selectedTenantId == null)
          Expanded(child: _buildSelectTenantMessage(isDark))
        else
          Expanded(child: _buildTenantContent(_selectedTenantId!, isDark)),
      ],
    );
  }

  Widget _buildTenantSelector(bool isDark) {
    final tenantsState = ref.watch(tenantListProvider);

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
              child: tenantsState.isLoading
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
                      items: tenantsState.tenantIds.map((tenantId) {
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
                      }).toList(),
                      onChanged: _onTenantChanged,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectTenantMessage(bool isDark) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.shield_outlined,
            size: 64,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
          const SizedBox(height: 16),
          Text(
            'Select a tenant to configure OWASP rules',
            style: TextStyle(
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTenantContent(String tenantId, bool isDark) {
    final state = ref.watch(crsConfigProvider(tenantId));

    if (state.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (state.error != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline, size: 48, color: AppTheme.error),
            const SizedBox(height: 16),
            Text(state.error!),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () {
                ref.read(crsConfigProvider(tenantId).notifier).load();
              },
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Config card
          _buildConfigCard(tenantId, isDark, state),
          const SizedBox(height: 16),

          // Categories card
          _buildTenantCategoriesCard(tenantId, isDark, state),
          const SizedBox(height: 16),

          // Recent blocks card
          _buildRecentBlocksCard(isDark, state),
        ],
      ),
    );
  }

  Widget _buildConfigCard(String tenantId, bool isDark, CrsConfigState state) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'WAF Configuration',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 20),

            // Enable/Disable toggle
            SwitchListTile(
              title: const Text('Enable OWASP CRS'),
              subtitle: Text(
                state.enabled
                    ? 'WAF is actively evaluating requests'
                    : 'WAF is disabled for this tenant',
              ),
              value: state.enabled,
              onChanged: (value) {
                ref
                    .read(crsConfigProvider(tenantId).notifier)
                    .updateConfig(enabled: value);
              },
            ),

            const Divider(),

            // Mode selector
            ListTile(
              title: const Text('Mode'),
              subtitle: Text(_getModeDescription(state.mode)),
              trailing: SegmentedButton<CrsMode>(
                segments: const [
                  ButtonSegment(value: CrsMode.off, label: Text('Off')),
                  ButtonSegment(value: CrsMode.warn, label: Text('Warn')),
                  ButtonSegment(value: CrsMode.block, label: Text('Block')),
                ],
                selected: {state.mode},
                onSelectionChanged: (selected) {
                  ref
                      .read(crsConfigProvider(tenantId).notifier)
                      .updateConfig(mode: selected.first);
                },
              ),
            ),

            const Divider(),

            // Paranoia level slider
            ListTile(
              title: const Text('Paranoia Level'),
              subtitle: Text(state.paranoiaDescription),
              trailing: SizedBox(
                width: 200,
                child: Slider(
                  value: state.paranoiaLevel.toDouble(),
                  min: 1,
                  max: 4,
                  divisions: 3,
                  label: 'PL${state.paranoiaLevel}',
                  onChanged: (value) {
                    ref
                        .read(crsConfigProvider(tenantId).notifier)
                        .updateConfig(paranoiaLevel: value.round());
                  },
                ),
              ),
            ),

            // Stats row
            const Divider(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  _buildStatChip(
                    'Blocked',
                    state.totalBlocked.toString(),
                    AppTheme.error,
                    isDark,
                  ),
                  const SizedBox(width: 12),
                  _buildStatChip(
                    'Warned',
                    state.totalWarned.toString(),
                    AppTheme.warning,
                    isDark,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatChip(String label, String value, Color color, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: color.withAlpha(25),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withAlpha(100)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: color,
              fontSize: 16,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTenantCategoriesCard(
      String tenantId, bool isDark, CrsConfigState state) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Rule Categories',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                Text(
                  '${state.categories.where((c) => c.enabled).length}/${state.categories.length} enabled',
                  style: TextStyle(
                    color: isDark
                        ? AppTheme.darkTextSecondary
                        : AppTheme.lightTextSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            ...state.categories.map((category) {
              return SwitchListTile(
                title: Text(category.name),
                subtitle: Text(
                  '${category.ruleCount} rules - ${category.description}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                secondary: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: _getCategoryColor(category.id).withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    _getCategoryIcon(category.id),
                    color: _getCategoryColor(category.id),
                    size: 20,
                  ),
                ),
                value: category.enabled,
                onChanged: (value) {
                  ref
                      .read(crsConfigProvider(tenantId).notifier)
                      .toggleCategory(category.id, value);
                },
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildRecentBlocksCard(bool isDark, CrsConfigState state) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Recent Blocks',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 16),
            if (state.recentBlocks.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Center(
                  child: Text(
                    'No recent blocks',
                    style: TextStyle(
                      color: isDark
                          ? AppTheme.darkTextSecondary
                          : AppTheme.lightTextSecondary,
                    ),
                  ),
                ),
              )
            else
              ...state.recentBlocks.take(10).map((block) {
                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: AppTheme.error.withAlpha(25),
                    child: const Icon(Icons.block, color: AppTheme.error, size: 18),
                  ),
                  title: Text('Rule ${block.ruleId}'),
                  subtitle: Text(
                    '${block.ip} - ${block.path}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Text(
                    DateFormat('HH:mm:ss').format(block.timestamp),
                    style: TextStyle(
                      color: isDark
                          ? AppTheme.darkTextSecondary
                          : AppTheme.lightTextSecondary,
                      fontSize: 12,
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  // ==================== Helpers ====================

  String _getModeDescription(CrsMode mode) {
    switch (mode) {
      case CrsMode.off:
        return 'WAF is disabled';
      case CrsMode.warn:
        return 'Log matches but allow requests through';
      case CrsMode.block:
        return 'Block matching requests with 403 Forbidden';
    }
  }

  Color _getCategoryColor(String categoryId) {
    switch (categoryId) {
      case 'sqli':
        return Colors.red;
      case 'xss':
        return Colors.orange;
      case 'rce':
        return Colors.purple;
      case 'lfi':
        return Colors.blue;
      case 'rfi':
        return Colors.indigo;
      case 'php':
        return Colors.cyan;
      case 'java':
        return Colors.deepOrange;
      case 'protocol':
        return Colors.teal;
      case 'disclosure':
        return Colors.amber;
      case 'reputation':
        return Colors.brown;
      default:
        return Colors.grey;
    }
  }

  String _getCategoryLabel(String categoryId) {
    switch (categoryId) {
      case 'sqli':
        return 'SQL Injection';
      case 'xss':
        return 'XSS';
      case 'rce':
        return 'RCE';
      case 'lfi':
        return 'LFI';
      case 'rfi':
        return 'RFI';
      case 'php':
        return 'PHP';
      case 'java':
        return 'Java';
      case 'protocol':
        return 'Protocol';
      case 'disclosure':
        return 'Disclosure';
      case 'reputation':
        return 'Reputation';
      default:
        return categoryId.toUpperCase();
    }
  }

  IconData _getCategoryIcon(String categoryId) {
    switch (categoryId) {
      case 'sqli':
        return Icons.storage;
      case 'xss':
        return Icons.code;
      case 'rce':
        return Icons.terminal;
      case 'lfi':
        return Icons.folder_open;
      case 'rfi':
        return Icons.cloud_download;
      case 'php':
        return Icons.php;
      case 'java':
        return Icons.coffee;
      case 'protocol':
        return Icons.http;
      case 'disclosure':
        return Icons.visibility;
      case 'reputation':
        return Icons.gpp_bad;
      default:
        return Icons.shield;
    }
  }
}
