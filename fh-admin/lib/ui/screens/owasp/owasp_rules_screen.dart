import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../providers/auth_provider.dart';
import '../../../providers/crs_provider.dart';
import '../../../providers/tenant_provider.dart';
import '../../theme/app_theme.dart';
import 'crs_rule_details.dart';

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
  final Set<String> _expandedCategories = {};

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
          _buildRecentBlocksCard(tenantId, isDark, state),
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
            Row(
              children: [
                Text(
                  'WAF Configuration',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                // Display CRS version
                if (state.crsVersion != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withAlpha(20),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.primary.withAlpha(50)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.verified_outlined,
                          size: 14,
                          color: AppTheme.primary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'OWASP CRS ${state.crsVersion}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.primary,
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppTheme.warning.withAlpha(20),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.warning.withAlpha(50)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.warning_outlined,
                          size: 14,
                          color: AppTheme.warning,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'CRS Not Loaded',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.warning,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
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
    // Count exclusions per category
    final exclusionsByCategory = <String, int>{};
    for (final category in state.categories) {
      exclusionsByCategory[category.id] = 0;
    }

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
              final isExpanded = _expandedCategories.contains(category.id);

              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: Column(
                  children: [
                    // Category header with toggle and expand button
                    ListTile(
                      leading: Container(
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
                      title: Text(category.name),
                      subtitle: Text(
                        '${category.ruleCount} rules${state.exclusions.isNotEmpty ? ' (${_countExclusionsForCategory(tenantId, category.id)} disabled)' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Switch(
                            value: category.enabled,
                            onChanged: (value) {
                              ref
                                  .read(crsConfigProvider(tenantId).notifier)
                                  .toggleCategory(category.id, value);
                            },
                          ),
                          IconButton(
                            icon: Icon(
                              isExpanded
                                  ? Icons.expand_less
                                  : Icons.expand_more,
                            ),
                            onPressed: () {
                              setState(() {
                                if (isExpanded) {
                                  _expandedCategories.remove(category.id);
                                } else {
                                  _expandedCategories.add(category.id);
                                }
                              });
                            },
                            tooltip: isExpanded ? 'Collapse' : 'Expand to see individual rules',
                          ),
                        ],
                      ),
                    ),

                    // Expandable rule list
                    AnimatedCrossFade(
                      firstChild: const SizedBox.shrink(),
                      secondChild: _buildRuleList(
                        tenantId,
                        category.id,
                        category.enabled,
                        isDark,
                      ),
                      crossFadeState: isExpanded
                          ? CrossFadeState.showSecond
                          : CrossFadeState.showFirst,
                      duration: const Duration(milliseconds: 200),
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

  /// Count how many rules in a category are excluded
  int _countExclusionsForCategory(String tenantId, String categoryId) {
    // This is a simple approximation - we'd need the actual rules to count accurately
    // For now, return total exclusions count (will be refined when rules are loaded)
    final state = ref.read(crsConfigProvider(tenantId));
    return state.exclusions.length;
  }

  /// Build the expandable list of rules for a category
  Widget _buildRuleList(
    String tenantId,
    String categoryId,
    bool categoryEnabled,
    bool isDark,
  ) {
    final rulesAsync = ref.watch(crsCategoryRulesProvider(
      CrsCategoryRulesParams(tenantId: tenantId, category: categoryId),
    ));

    return rulesAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => Padding(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Text(
            'Error loading rules: $error',
            style: TextStyle(color: AppTheme.error),
          ),
        ),
      ),
      data: (rules) {
        if (rules.isEmpty) {
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: Text(
                'No rules in this category',
                style: TextStyle(
                  color: isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                ),
              ),
            ),
          );
        }

        return ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 400),
          child: ListView.builder(
            shrinkWrap: true,
            padding: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
            itemCount: rules.length,
            itemBuilder: (context, index) {
              final rule = rules[index];
              final details = crsRuleDetails[rule.id];
              final isActive = !rule.excluded && categoryEnabled;

              return ListTile(
                leading: _buildSeverityIcon(rule.severity),
                title: Row(
                  children: [
                    // Always show rule ID prominently
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      margin: const EdgeInsets.only(right: 8),
                      decoration: BoxDecoration(
                        color: (isDark ? Colors.white : Colors.black).withAlpha(15),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: (isDark ? Colors.white : Colors.black).withAlpha(30),
                        ),
                      ),
                      child: Text(
                        rule.id,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          fontFamily: 'monospace',
                          color: rule.excluded
                              ? (isDark
                                  ? AppTheme.darkTextSecondary
                                  : AppTheme.lightTextSecondary)
                              : null,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        details?.title ?? rule.msg,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: rule.excluded
                              ? (isDark
                                  ? AppTheme.darkTextSecondary
                                  : AppTheme.lightTextSecondary)
                              : null,
                        ),
                      ),
                    ),
                  ],
                ),
                subtitle: Text(
                  details?.description ?? 'PL${rule.paranoiaLevel} • Phase ${rule.phase}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isDark
                        ? AppTheme.darkTextSecondary
                        : AppTheme.lightTextSecondary,
                  ),
                ),
                trailing: Switch(
                  value: isActive,
                  onChanged: categoryEnabled
                      ? (value) {
                          if (value) {
                            // Enable = remove exclusion
                            ref
                                .read(crsConfigProvider(tenantId).notifier)
                                .removeExclusion(rule.id);
                          } else {
                            // Disable = add exclusion
                            ref
                                .read(crsConfigProvider(tenantId).notifier)
                                .addExclusion(rule.id);
                          }
                          // Invalidate the rules provider to refresh
                          ref.invalidate(crsCategoryRulesProvider(
                            CrsCategoryRulesParams(
                              tenantId: tenantId,
                              category: categoryId,
                            ),
                          ));
                        }
                      : null,
                ),
                onTap: () => _showRuleDetails(context, tenantId, rule, isDark),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildSeverityIcon(String severity) {
    IconData icon;
    Color color;

    switch (severity.toLowerCase()) {
      case 'critical':
        icon = Icons.error;
        color = Colors.red;
        break;
      case 'error':
      case 'high':
        icon = Icons.warning;
        color = Colors.orange;
        break;
      case 'warning':
      case 'medium':
        icon = Icons.info;
        color = Colors.amber;
        break;
      case 'notice':
      case 'low':
        icon = Icons.info_outline;
        color = Colors.blue;
        break;
      default:
        icon = Icons.shield;
        color = Colors.grey;
    }

    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: color.withAlpha(25),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Icon(icon, color: color, size: 18),
    );
  }

  void _showRuleDetails(
    BuildContext context,
    String tenantId,
    CrsRule rule,
    bool isDark,
  ) {
    final details = crsRuleDetails[rule.id];

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            _buildSeverityIcon(rule.severity),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Rule ${rule.id}',
                style: const TextStyle(fontSize: 18),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 500,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  details?.title ?? rule.msg,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 16),

                if (details != null) ...[
                  _buildDetailSection(
                    'What it detects',
                    details.description,
                    isDark,
                  ),
                  const SizedBox(height: 12),
                  _buildDetailSection(
                    'Why it matters',
                    details.importance,
                    isDark,
                  ),
                  if (details.commonFalsePositives.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _buildDetailSection(
                      'Common false positives',
                      details.commonFalsePositives.map((e) => '• $e').join('\n'),
                      isDark,
                    ),
                  ],
                ] else ...[
                  Text(
                    rule.msg,
                    style: TextStyle(
                      color: isDark
                          ? AppTheme.darkTextSecondary
                          : AppTheme.lightTextSecondary,
                    ),
                  ),
                ],

                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Chip(
                      label: Text('Severity: ${rule.severity}'),
                      backgroundColor: _getSeverityColor(rule.severity).withAlpha(25),
                    ),
                    Chip(
                      label: Text('PL${rule.paranoiaLevel}'),
                      backgroundColor: AppTheme.primary.withAlpha(25),
                    ),
                    Chip(
                      label: Text('Phase ${rule.phase}'),
                      backgroundColor: Colors.grey.withAlpha(25),
                    ),
                    if (rule.excluded)
                      Chip(
                        label: const Text('Disabled'),
                        backgroundColor: AppTheme.warning.withAlpha(25),
                        avatar: const Icon(Icons.block, size: 16),
                      ),
                  ],
                ),

                // Original rule definition
                if (rule.operatorType.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  const Divider(),
                  const SizedBox(height: 12),
                  Text(
                    'Original Rule Definition',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isDark ? Colors.black26 : Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isDark ? Colors.white12 : Colors.grey.shade300,
                      ),
                    ),
                    child: SelectableText(
                      _formatSecRule(rule),
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        color: isDark ? Colors.white70 : Colors.black87,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
          if (!rule.excluded)
            ElevatedButton.icon(
              onPressed: () {
                ref
                    .read(crsConfigProvider(tenantId).notifier)
                    .addExclusion(rule.id);
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Rule ${rule.id} disabled'),
                    action: SnackBarAction(
                      label: 'Undo',
                      onPressed: () {
                        ref
                            .read(crsConfigProvider(tenantId).notifier)
                            .removeExclusion(rule.id);
                      },
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.block),
              label: const Text('Disable Rule'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.warning,
              ),
            )
          else
            ElevatedButton.icon(
              onPressed: () {
                ref
                    .read(crsConfigProvider(tenantId).notifier)
                    .removeExclusion(rule.id);
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Rule ${rule.id} enabled')),
                );
              },
              icon: const Icon(Icons.check),
              label: const Text('Enable Rule'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.success,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDetailSection(String title, String content, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
        ),
        const SizedBox(height: 4),
        Text(content),
      ],
    );
  }

  Color _getSeverityColor(String severity) {
    switch (severity.toLowerCase()) {
      case 'critical':
        return Colors.red;
      case 'error':
      case 'high':
        return Colors.orange;
      case 'warning':
      case 'medium':
        return Colors.amber;
      case 'notice':
      case 'low':
        return Colors.blue;
      default:
        return Colors.grey;
    }
  }

  Widget _buildRecentBlocksCard(String tenantId, bool isDark, CrsConfigState state) {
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
                final isExcluded = state.exclusions.contains(block.ruleId);
                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: AppTheme.error.withAlpha(25),
                    child: const Icon(Icons.block, color: AppTheme.error, size: 18),
                  ),
                  title: Row(
                    children: [
                      Text('Rule ${block.ruleId}'),
                      if (isExcluded) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppTheme.warning.withAlpha(25),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'Disabled',
                            style: TextStyle(
                              fontSize: 10,
                              color: AppTheme.warning,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  subtitle: Text(
                    '${block.ip} - ${block.path}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        DateFormat('HH:mm:ss').format(block.timestamp),
                        style: TextStyle(
                          color: isDark
                              ? AppTheme.darkTextSecondary
                              : AppTheme.lightTextSecondary,
                          fontSize: 12,
                        ),
                      ),
                      PopupMenuButton<String>(
                        icon: const Icon(Icons.more_vert, size: 18),
                        onSelected: (action) {
                          if (action == 'view_details') {
                            _showBlockRuleDetails(context, tenantId, block, isDark);
                          } else if (action == 'disable_rule') {
                            ref
                                .read(crsConfigProvider(tenantId).notifier)
                                .addExclusion(block.ruleId);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Rule ${block.ruleId} disabled'),
                                action: SnackBarAction(
                                  label: 'Undo',
                                  onPressed: () {
                                    ref
                                        .read(crsConfigProvider(tenantId).notifier)
                                        .removeExclusion(block.ruleId);
                                  },
                                ),
                              ),
                            );
                          } else if (action == 'enable_rule') {
                            ref
                                .read(crsConfigProvider(tenantId).notifier)
                                .removeExclusion(block.ruleId);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Rule ${block.ruleId} enabled')),
                            );
                          }
                        },
                        itemBuilder: (context) => [
                          const PopupMenuItem(
                            value: 'view_details',
                            child: Row(
                              children: [
                                Icon(Icons.info_outline, size: 18),
                                SizedBox(width: 8),
                                Text('View Rule Details'),
                              ],
                            ),
                          ),
                          if (!isExcluded)
                            const PopupMenuItem(
                              value: 'disable_rule',
                              child: Row(
                                children: [
                                  Icon(Icons.block, size: 18, color: Colors.orange),
                                  SizedBox(width: 8),
                                  Text('Disable This Rule'),
                                ],
                              ),
                            )
                          else
                            const PopupMenuItem(
                              value: 'enable_rule',
                              child: Row(
                                children: [
                                  Icon(Icons.check_circle, size: 18, color: Colors.green),
                                  SizedBox(width: 8),
                                  Text('Enable This Rule'),
                                ],
                              ),
                            ),
                        ],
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

  /// Show rule details from a recent block entry
  void _showBlockRuleDetails(
    BuildContext context,
    String tenantId,
    CrsBlockEntry block,
    bool isDark,
  ) {
    final details = crsRuleDetails[block.ruleId];
    final isExcluded = ref.read(crsConfigProvider(tenantId)).exclusions.contains(block.ruleId);

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            _buildSeverityIcon(block.severity),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Rule ${block.ruleId}',
                style: const TextStyle(fontSize: 18),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 500,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  details?.title ?? block.message,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 16),

                // Block-specific info
                _buildDetailSection(
                  'Blocked Request',
                  '${block.ip} → ${block.path}',
                  isDark,
                ),
                const SizedBox(height: 12),

                if (details != null) ...[
                  _buildDetailSection(
                    'What it detects',
                    details.description,
                    isDark,
                  ),
                  const SizedBox(height: 12),
                  _buildDetailSection(
                    'Why it matters',
                    details.importance,
                    isDark,
                  ),
                  if (details.commonFalsePositives.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _buildDetailSection(
                      'Common false positives',
                      details.commonFalsePositives.map((e) => '• $e').join('\n'),
                      isDark,
                    ),
                  ],
                ] else if (block.message.isNotEmpty) ...[
                  _buildDetailSection(
                    'Rule Message',
                    block.message,
                    isDark,
                  ),
                ],

                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Chip(
                      label: Text('Severity: ${block.severity}'),
                      backgroundColor: _getSeverityColor(block.severity).withAlpha(25),
                    ),
                    Chip(
                      label: Text('Category: ${block.category}'),
                      backgroundColor: _getCategoryColor(block.category).withAlpha(25),
                    ),
                    if (isExcluded)
                      Chip(
                        label: const Text('Disabled'),
                        backgroundColor: AppTheme.warning.withAlpha(25),
                        avatar: const Icon(Icons.block, size: 16),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
          if (!isExcluded)
            ElevatedButton.icon(
              onPressed: () {
                ref
                    .read(crsConfigProvider(tenantId).notifier)
                    .addExclusion(block.ruleId);
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Rule ${block.ruleId} disabled'),
                    action: SnackBarAction(
                      label: 'Undo',
                      onPressed: () {
                        ref
                            .read(crsConfigProvider(tenantId).notifier)
                            .removeExclusion(block.ruleId);
                      },
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.block),
              label: const Text('Disable Rule'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.warning,
              ),
            )
          else
            ElevatedButton.icon(
              onPressed: () {
                ref
                    .read(crsConfigProvider(tenantId).notifier)
                    .removeExclusion(block.ruleId);
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Rule ${block.ruleId} enabled')),
                );
              },
              icon: const Icon(Icons.check),
              label: const Text('Enable Rule'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.success,
              ),
            ),
        ],
      ),
    );
  }

  // ==================== Helpers ====================

  /// Format a CRS rule into SecRule-style syntax for display
  String _formatSecRule(CrsRule rule) {
    // Build variables string
    final varsStr = rule.variables.map((v) {
      final type = v['type'] as String? ?? '';
      final name = v['name'] as String?;
      if (name != null && name.isNotEmpty) {
        return '$type:$name';
      }
      return type;
    }).join('|');

    // Build operator string
    final negation = rule.operatorNegated ? '!' : '';
    final opValue = _truncateForDisplay(rule.operatorValue, 60);
    final opStr = '@${rule.operatorType} $opValue';

    // Build transformations string
    final tStr = rule.transformations.isNotEmpty
        ? rule.transformations.map((t) => 't:$t').join(',')
        : '';

    // Format as readable SecRule
    final buffer = StringBuffer();
    buffer.writeln('SecRule $varsStr \\');
    buffer.writeln('    "$negation$opStr" \\');
    buffer.write('    "id:${rule.id},');
    buffer.write('phase:${rule.phase},');
    if (tStr.isNotEmpty) {
      buffer.write('$tStr,');
    }
    buffer.write('...');
    buffer.write('"');

    return buffer.toString();
  }

  /// Truncate a string for display
  String _truncateForDisplay(String value, int maxLen) {
    if (value.length <= maxLen) return value;
    return '${value.substring(0, maxLen - 3)}...';
  }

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
