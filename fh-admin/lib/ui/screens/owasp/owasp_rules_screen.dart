import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../providers/auth_provider.dart';
import '../../../providers/crs_provider.dart';
import '../../../providers/screen_context_provider.dart';
import '../../../providers/tenant_provider.dart';
import '../../theme/app_theme.dart';
import 'crs_rule_details.dart';

/// Four-state category toggle state
enum _CategoryState {
  off,     // All rules forced OFF (add all to exclusions)
  auto,    // Tier defaults (remove from BOTH inclusions AND exclusions)
  on,      // All rules forced ON (add outside-tier rules to inclusions)
  manual,  // Individual rule settings preserved (has custom inclusions/exclusions)
}

class OwaspRulesScreen extends ConsumerStatefulWidget {
  const OwaspRulesScreen({super.key});

  @override
  ConsumerState<OwaspRulesScreen> createState() => _OwaspRulesScreenState();
}

class _OwaspRulesScreenState extends ConsumerState<OwaspRulesScreen> {
  String? _selectedTenantId;
  final Set<String> _expandedCategories = {};
  // Scroll controller to preserve scroll position across rebuilds
  final ScrollController _scrollController = ScrollController();
  // Search queries per category
  final Map<String, String> _categorySearchQueries = {};
  // Global search query (searches across all categories)
  String _globalSearchQuery = '';
  // Controller for global search TextField to preserve text on rebuilds
  final TextEditingController _globalSearchController = TextEditingController();
  // Track categories that have been auto-expanded due to search matches
  final Set<String> _autoExpandedCategories = {};

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final authState = ref.read(authProvider);
      if (authState.isSuperAdmin) {
        ref.read(tenantListProvider.notifier).loadTenants();
      } else if (authState.tenantId != null) {
        setState(() => _selectedTenantId = authState.tenantId);
        ref.read(crsConfigProvider(authState.tenantId!).notifier).load();
        _updateScreenContext(authState.tenantId!);
      }
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _globalSearchController.dispose();
    // Clear screen context when leaving
    ref.read(screenContextProvider.notifier).clearContext();
    super.dispose();
  }

  void _onTenantChanged(String? tenantId) {
    setState(() => _selectedTenantId = tenantId);
    if (tenantId != null) {
      ref.read(crsConfigProvider(tenantId).notifier).load();
      _updateScreenContext(tenantId);
    }
  }

  void _updateScreenContext(String tenantId) {
    final crsState = ref.read(crsConfigProvider(tenantId));
    ref.read(screenContextProvider.notifier).setContext(
      ScreenContext(
        screenType: ScreenType.owaspRules,
        tenantId: tenantId,
        focusData: {
          'mode': crsState.mode.name,
          'paranoia_level': crsState.paranoiaLevel,
          'anomaly_threshold': crsState.anomalyThreshold,
          'performance_tier': crsState.performanceTier.name,
          'enabled_categories_count': crsState.categories.where((c) => c.enabled).length,
          'exclusions_count': crsState.exclusions.length,
        },
      ),
    );
  }

  /// Helper to check if a rule matches a search query
  bool _ruleMatchesQuery(CrsRule rule, String query) {
    final lowerQuery = query.toLowerCase();
    final details = crsRuleDetails[rule.id];
    return rule.id.toLowerCase().contains(lowerQuery) ||
        rule.msg.toLowerCase().contains(lowerQuery) ||
        (details?.title.toLowerCase().contains(lowerQuery) ?? false) ||
        (details?.description.toLowerCase().contains(lowerQuery) ?? false);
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
              // Refresh button
              if (_selectedTenantId != null)
                IconButton(
                  onPressed: () {
                    ref.read(crsConfigProvider(_selectedTenantId!).notifier).load();
                  },
                  icon: const Icon(Icons.refresh),
                  tooltip: 'Refresh',
                ),
            ],
          ),
          const SizedBox(height: 16),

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
      ),
    );
  }

  // ==================== Tenant Selector ====================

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
                      decoration: const InputDecoration(
                        labelText: 'Tenant',
                        hintText: 'Select a tenant',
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
      controller: _scrollController,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Config card
          _buildConfigCard(tenantId, isDark, state),
          const SizedBox(height: 16),

          // Auto-block settings card
          _buildCrsAutoBlockCard(tenantId, isDark, state),
          const SizedBox(height: 16),

          // Performance tier card
          _buildPerformanceTierCard(tenantId, isDark, state),
          const SizedBox(height: 16),

          // Application presets card
          _buildApplicationPresetsCard(tenantId, isDark, state),
          const SizedBox(height: 16),

          // Categories card
          _buildTenantCategoriesCard(tenantId, isDark, state),
          const SizedBox(height: 16),

          // Yaimbo Custom Rules card
          _buildYaimboCustomRulesCard(tenantId, isDark, state),
          const SizedBox(height: 16),

          // Path whitelist card
          _buildPathWhitelistCard(tenantId, isDark, state),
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
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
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
                      ),
                      // Show "Pre-loaded" badge if CRS was seeded during Docker build
                      if (state.crsSeeded) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.green.withAlpha(20),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.green.withAlpha(50)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.check_circle_outline,
                                size: 12,
                                color: Colors.green.shade700,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Pre-loaded',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: Colors.green.shade700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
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
                const SizedBox(width: 12),
                // Test WAF button
                OutlinedButton.icon(
                  onPressed: state.enabled && state.crsVersion != null
                      ? () => _showWafTestDialog(context, tenantId, isDark)
                      : null,
                  icon: const Icon(Icons.science_outlined, size: 16),
                  label: const Text('Test WAF'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // CRS Not Loaded warning banner
            if (state.crsVersion == null)
              Container(
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppTheme.warning.withAlpha(25),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppTheme.warning.withAlpha(100)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.warning_amber_rounded,
                        color: AppTheme.warning, size: 24),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'OWASP CRS Rules Not Loaded',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: AppTheme.warning,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Download and load CRS rules in Global Settings to enable WAF protection.',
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
                    const SizedBox(width: 12),
                    TextButton(
                      onPressed: () => context.go('/settings'),
                      child: const Text('Go to Settings'),
                    ),
                  ],
                ),
              ),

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

            // Enhanced paranoia level selector with stacked bar
            _buildParanoiaSelector(tenantId, isDark, state),

            const Divider(),

            // Anomaly threshold selector
            _buildAnomalyThresholdSelector(tenantId, isDark, state),

            const Divider(),

            // WAF phases (request locked, response opt-in)
            _buildWafPhasesSection(tenantId, isDark, state),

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

  // ==================== Paranoia Level Selector ====================

  /// Build enhanced paranoia level selector with descriptions and stacked bar
  Widget _buildParanoiaSelector(String tenantId, bool isDark, CrsConfigState state) {
    final levels = [
      (1, 'Low', 'Core rules only. Minimal false positives.', Colors.green),
      (2, 'Moderate', 'Additional evasion detection. May need tuning.', Colors.blue),
      (3, 'High', 'Aggressive detection. Expect false positives.', Colors.orange),
      (4, 'Paranoid', 'Maximum detection. Extensive tuning required.', Colors.red),
    ];

    // Clamp paranoia level to valid range (1-4)
    final safeParanoiaLevel = state.paranoiaLevel.clamp(1, 4);

    // Get cumulative rule counts for stacked bar
    final pl1 = state.paranoiaPl1Count;
    final pl2 = state.paranoiaPl2Count;
    final pl3 = state.paranoiaPl3Count;
    final pl4 = state.paranoiaPl4Count;
    final total = pl1 + pl2 + pl3 + pl4;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'Paranoia Level',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: levels[safeParanoiaLevel - 1].$4.withAlpha(25),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: levels[safeParanoiaLevel - 1].$4.withAlpha(100),
                  ),
                ),
                child: Text(
                  'PL$safeParanoiaLevel',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: levels[safeParanoiaLevel - 1].$4,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Four-segment selector
          Row(
            children: levels.map((level) {
              final (pl, name, desc, color) = level;
              final isSelected = state.paranoiaLevel == pl;
              final isActive = pl <= state.paranoiaLevel;

              return Expanded(
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () {
                      ref
                          .read(crsConfigProvider(tenantId).notifier)
                          .updateConfig(paranoiaLevel: pl);
                    },
                    child: Container(
                    margin: EdgeInsets.only(right: pl < 4 ? 4 : 0),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? color.withAlpha(30)
                          : (isActive ? color.withAlpha(10) : null),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isSelected
                            ? color
                            : (isActive
                                ? color.withAlpha(50)
                                : (isDark ? Colors.white12 : Colors.black12)),
                        width: isSelected ? 2 : 1,
                      ),
                    ),
                    child: Column(
                      children: [
                        Text(
                          'PL$pl',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: isActive ? color : (isDark ? Colors.white38 : Colors.black26),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          name,
                          style: TextStyle(
                            fontSize: 10,
                            color: isActive
                                ? (isDark ? AppTheme.darkText : AppTheme.lightText)
                                : (isDark ? Colors.white38 : Colors.black26),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 8),

          // Description
          Text(
            levels[safeParanoiaLevel - 1].$3,
            style: TextStyle(
              fontSize: 12,
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
          ),
          const SizedBox(height: 12),

          // Stacked bar visualization (only show if we have data)
          if (total > 0) ...[
            Row(
              children: [
                Text(
                  'Rules by Level:',
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  ),
                ),
                const Spacer(),
                Text(
                  _getCumulativeRuleCount(state),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: isDark ? AppTheme.darkText : AppTheme.lightText,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: SizedBox(
                height: 8,
                child: Row(
                  children: [
                    // PL1 segment
                    Expanded(
                      flex: pl1 > 0 ? pl1 : 1,
                      child: Container(
                        color: state.paranoiaLevel >= 1 ? Colors.green : Colors.green.withAlpha(50),
                      ),
                    ),
                    // PL2 segment
                    if (pl2 > 0)
                      Expanded(
                        flex: pl2,
                        child: Container(
                          color: state.paranoiaLevel >= 2 ? Colors.blue : Colors.blue.withAlpha(50),
                        ),
                      ),
                    // PL3 segment
                    if (pl3 > 0)
                      Expanded(
                        flex: pl3,
                        child: Container(
                          color: state.paranoiaLevel >= 3 ? Colors.orange : Colors.orange.withAlpha(50),
                        ),
                      ),
                    // PL4 segment
                    if (pl4 > 0)
                      Expanded(
                        flex: pl4,
                        child: Container(
                          color: state.paranoiaLevel >= 4 ? Colors.red : Colors.red.withAlpha(50),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 4),
            // Legend
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _buildParanoiaLegendItem('PL1', pl1, Colors.green, state.paranoiaLevel >= 1),
                _buildParanoiaLegendItem('PL2', pl2, Colors.blue, state.paranoiaLevel >= 2),
                _buildParanoiaLegendItem('PL3', pl3, Colors.orange, state.paranoiaLevel >= 3),
                _buildParanoiaLegendItem('PL4', pl4, Colors.red, state.paranoiaLevel >= 4),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildParanoiaLegendItem(String label, int count, Color color, bool isActive) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: isActive ? color : color.withAlpha(50),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          '$label: $count',
          style: TextStyle(
            fontSize: 10,
            color: isActive ? color : color.withAlpha(128),
            fontWeight: isActive ? FontWeight.w500 : FontWeight.normal,
          ),
        ),
      ],
    );
  }

  /// Get cumulative rule count description based on current paranoia level
  String _getCumulativeRuleCount(CrsConfigState state) {
    final pl1 = state.paranoiaPl1Count;
    final pl2 = state.paranoiaPl2Count;
    final pl3 = state.paranoiaPl3Count;
    final pl4 = state.paranoiaPl4Count;

    switch (state.paranoiaLevel) {
      case 1:
        return '$pl1 rules active';
      case 2:
        return '${pl1 + pl2} rules active';
      case 3:
        return '${pl1 + pl2 + pl3} rules active';
      case 4:
        return '${pl1 + pl2 + pl3 + pl4} rules active';
      default:
        return '';
    }
  }

  // ==================== Anomaly Threshold Selector ====================

  /// Build anomaly threshold selector with slider
  Widget _buildAnomalyThresholdSelector(String tenantId, bool isDark, CrsConfigState state) {
    final threshold = state.anomalyThreshold;

    // Determine sensitivity level and color
    final (levelName, levelColor, levelDescription) = switch (threshold) {
      <= 3 => ('Very Sensitive', Colors.red, 'Blocks on minor anomalies. High false positive rate.'),
      <= 5 => ('Sensitive', Colors.orange, 'Recommended for most applications.'),
      <= 10 => ('Moderate', Colors.blue, 'Balanced detection. Lower false positives.'),
      <= 20 => ('Relaxed', Colors.green, 'Only blocks significant anomalies.'),
      _ => ('Very Relaxed', Colors.grey, 'Only blocks severe attack patterns.'),
    };

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'Anomaly Threshold',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: levelColor.withAlpha(25),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: levelColor.withAlpha(100)),
                ),
                child: Text(
                  '$threshold',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: levelColor,
                  ),
                ),
              ),
              const Spacer(),
              Text(
                levelName,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: levelColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Slider
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: levelColor,
              inactiveTrackColor: levelColor.withAlpha(50),
              thumbColor: levelColor,
              overlayColor: levelColor.withAlpha(32),
              trackHeight: 4,
            ),
            child: Slider(
              value: threshold.toDouble(),
              min: 1,
              max: 50,
              divisions: 49,
              onChanged: (value) {
                ref
                    .read(crsConfigProvider(tenantId).notifier)
                    .updateConfig(anomalyThreshold: value.round());
              },
            ),
          ),

          // Labels
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '1 (strict)',
                style: TextStyle(
                  fontSize: 10,
                  color: isDark ? Colors.white54 : Colors.black45,
                ),
              ),
              Text(
                '50 (relaxed)',
                style: TextStyle(
                  fontSize: 10,
                  color: isDark ? Colors.white54 : Colors.black45,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Description
          Text(
            levelDescription,
            style: TextStyle(
              fontSize: 12,
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
          ),

          // Help text
          const SizedBox(height: 4),
          Text(
            'Requests with cumulative anomaly score ≥ $threshold will be blocked.',
            style: TextStyle(
              fontSize: 11,
              fontStyle: FontStyle.italic,
              color: isDark ? Colors.white38 : Colors.black38,
            ),
          ),
        ],
      ),
    );
  }

  // ==================== WAF Phases Section ====================

  /// Build WAF phases section showing request (locked) and response (toggleable) phases
  Widget _buildWafPhasesSection(String tenantId, bool isDark, CrsConfigState state) {
    final phase3Enabled = state.enabledPhases.contains(3);
    final phase4Enabled = state.enabledPhases.contains(4);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.reply,
                size: 20,
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
              const SizedBox(width: 8),
              const Text(
                'WAF Phases',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Request inspection is always enabled. Response inspection (Phase 3-4) is opt-in for data leakage detection.',
            style: TextStyle(
              fontSize: 12,
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
          ),
          const SizedBox(height: 12),

          // Request phases (always enabled, shown with lock)
          _buildLockedPhaseDisplay(
            isDark: isDark,
            phases: '1-2',
            title: 'Request Inspection',
            subtitle: '${state.phase1Count + state.phase2Count} rules • Always enabled',
            icon: Icons.input,
          ),

          const SizedBox(height: 8),

          // Phase 3 toggle (response headers)
          _buildPhaseToggle(
            tenantId: tenantId,
            isDark: isDark,
            phase: 3,
            enabled: phase3Enabled,
            title: 'Phase 3: Response Headers',
            subtitle: '${state.phase3Count} rules • ~1% overhead',
            icon: Icons.description_outlined,
            warningLevel: 'info',
          ),

          const SizedBox(height: 8),

          // Phase 4 toggle (response body)
          _buildPhaseToggle(
            tenantId: tenantId,
            isDark: isDark,
            phase: 4,
            enabled: phase4Enabled,
            title: 'Phase 4: Response Body',
            subtitle: '${state.phase4Count} rules • ~24% overhead (~63K RPS)',
            icon: Icons.article_outlined,
            warningLevel: 'warning',
          ),

          // Warning banner when Phase 4 is enabled
          if (phase4Enabled) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.orange.withAlpha(20),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.orange.withAlpha(60)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 20,
                    color: Colors.orange.shade700,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Performance Impact',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: Colors.orange.shade700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Response body inspection reduces throughput by ~24% (from ~76K to ~63K RPS). '
                          'Large responses, streaming content, and binary files are automatically exempted.',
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
            ),
          ],
        ],
      ),
    );
  }

  /// Build individual phase toggle
  Widget _buildPhaseToggle({
    required String tenantId,
    required bool isDark,
    required int phase,
    required bool enabled,
    required String title,
    required String subtitle,
    required IconData icon,
    required String warningLevel, // 'info' or 'warning'
  }) {
    final color = warningLevel == 'warning' ? Colors.orange : Colors.blue;

    return Container(
      decoration: BoxDecoration(
        color: enabled ? color.withAlpha(15) : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: enabled ? color.withAlpha(60) : (isDark ? Colors.white12 : Colors.black12),
        ),
      ),
      child: SwitchListTile(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
        secondary: Icon(
          icon,
          size: 20,
          color: enabled ? color : (isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary),
        ),
        title: Text(
          title,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: enabled ? color : null,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(
            fontSize: 11,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
        ),
        value: enabled,
        onChanged: (value) async {
          if (value) {
            if (warningLevel == 'warning') {
              // Show warning dialog for Phase 4
              final confirmed = await _showPhase4WarningDialog();
              if (!confirmed) return;
            } else if (warningLevel == 'info') {
              // Show info dialog for Phase 3
              final confirmed = await _showPhase3InfoDialog();
              if (!confirmed) return;
            }
          }
          ref.read(crsConfigProvider(tenantId).notifier).togglePhase(phase, value);
        },
      ),
    );
  }

  /// Build a locked phase display (always enabled, cannot toggle)
  Widget _buildLockedPhaseDisplay({
    required bool isDark,
    required String phases,
    required String title,
    required String subtitle,
    required IconData icon,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.green.withAlpha(15),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.green.withAlpha(60)),
      ),
      child: ListTile(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
        leading: Icon(
          icon,
          size: 20,
          color: Colors.green.shade700,
        ),
        title: Text(
          title,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: Colors.green.shade700,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(
            fontSize: 11,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
        ),
        trailing: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.green.withAlpha(25),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.green.withAlpha(80)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline, size: 14, color: Colors.green.shade700),
              const SizedBox(width: 4),
              Text(
                'Phase $phases',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Colors.green.shade700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Show warning dialog before enabling Phase 4
  Future<bool> _showPhase4WarningDialog() async {
    return await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.orange.shade700),
            const SizedBox(width: 8),
            const Text('Enable Response Body Inspection?'),
          ],
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Phase 4 enables inspection of response bodies to detect data leakage '
              '(SQL errors, stack traces, sensitive information).',
            ),
            SizedBox(height: 16),
            Text(
              'Performance impact (~24% reduction):',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            SizedBox(height: 8),
            Text('• Throughput drops from ~76K to ~63K RPS'),
            Text('• Latency increases by ~30%'),
            Text('• Responses must be buffered before inspection'),
            SizedBox(height: 16),
            Text(
              'Automatic exemptions:',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            SizedBox(height: 8),
            Text('• Large responses (exceed max body size)'),
            Text('• Binary content (images, video, audio)'),
            Text('• Streaming/chunked responses'),
            Text('• WebSocket upgrades'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Colors.orange,
            ),
            child: const Text('Enable Phase 4'),
          ),
        ],
      ),
    ) ?? false;
  }

  /// Show info dialog before enabling Phase 3
  Future<bool> _showPhase3InfoDialog() async {
    return await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.info_outline, color: Colors.blue.shade700),
            const SizedBox(width: 8),
            const Text('Enable Response Header Inspection?'),
          ],
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Phase 3 enables inspection of response headers to detect '
              'information disclosure (server versions, internal paths, debug headers).',
            ),
            SizedBox(height: 16),
            Text(
              'Performance impact (~1% overhead):',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            SizedBox(height: 8),
            Text('• Negligible - headers are already available'),
            Text('• No response buffering required'),
            Text('• Maintains ~76K RPS throughput'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Enable Phase 3'),
          ),
        ],
      ),
    ) ?? false;
  }

  // ==================== Performance Tier Card ====================

  Widget _buildPerformanceTierCard(
      String tenantId, bool isDark, CrsConfigState state) {
    // Treat empty string as null for preset check
    final isControlledByPreset = state.appliedPreset != null && state.appliedPreset!.isNotEmpty;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.speed,
                  color: isControlledByPreset
                    ? (isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary)
                    : AppTheme.primary),
                const SizedBox(width: 8),
                Text(
                  'Performance Mode',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: isControlledByPreset
                          ? (isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary)
                          : null,
                      ),
                ),
                const Spacer(),
                if (isControlledByPreset)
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
                        Icon(Icons.link, size: 14, color: AppTheme.primary),
                        const SizedBox(width: 4),
                        Text(
                          'Controlled by ${state.appliedPreset} preset',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.primary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  Text(
                    'Balance between speed and protection',
                    style: TextStyle(
                      color:
                          isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                      fontSize: 13,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            Opacity(
              opacity: isControlledByPreset ? 0.5 : 1.0,
              child: IgnorePointer(
                ignoring: isControlledByPreset,
                child: Row(
                  children: [
                    Expanded(
                      child: _buildTierOption(
                        tenantId,
                        isDark,
                        tier: PerformanceTier.highPerformance,
                        selected: state.performanceTier == PerformanceTier.highPerformance,
                        icon: Icons.bolt,
                        iconColor: Colors.green,
                        disabled: isControlledByPreset,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildTierOption(
                        tenantId,
                        isDark,
                        tier: PerformanceTier.standard,
                        selected: state.performanceTier == PerformanceTier.standard,
                        icon: Icons.balance,
                        iconColor: Colors.blue,
                        recommended: true,
                        disabled: isControlledByPreset,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildTierOption(
                        tenantId,
                        isDark,
                        tier: PerformanceTier.maximumSecurity,
                        selected: state.performanceTier == PerformanceTier.maximumSecurity,
                        icon: Icons.shield,
                        iconColor: Colors.orange,
                        disabled: isControlledByPreset,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (isControlledByPreset) ...[
              const SizedBox(height: 12),
              Text(
                'Click the selected preset tile below to remove it and enable manual tier selection.',
                style: TextStyle(
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTierOption(
    String tenantId,
    bool isDark, {
    required PerformanceTier tier,
    required bool selected,
    required IconData icon,
    required Color iconColor,
    bool recommended = false,
    bool disabled = false,
  }) {
    final borderColor = selected ? iconColor : (isDark ? AppTheme.darkBorder : AppTheme.lightBorder);

    return InkWell(
      onTap: () => _onTierSelected(tenantId, tier),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: selected ? iconColor.withAlpha(20) : null,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor, width: selected ? 2 : 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: iconColor, size: 24),
                const Spacer(),
                if (recommended)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.blue.withAlpha(30),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      'Recommended',
                      style: TextStyle(fontSize: 10, color: Colors.blue, fontWeight: FontWeight.w600),
                    ),
                  ),
                if (selected)
                  Icon(Icons.check_circle, color: iconColor, size: 20),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              tier.displayName,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: selected ? iconColor : null,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              tier.subtitle,
              style: TextStyle(
                fontSize: 12,
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              tier.description,
              style: TextStyle(
                fontSize: 11,
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _buildTierMetric(Icons.speed, tier.performanceEstimate, isDark),
                const Spacer(),
                _buildTierMetric(Icons.security, tier.protectionLevel, isDark),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTierMetric(IconData icon, String value, bool isDark) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary),
        const SizedBox(width: 4),
        Text(
          value,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
        ),
      ],
    );
  }

  Future<void> _onTierSelected(String tenantId, PerformanceTier tier) async {
    // Show warning for High Performance tier (reduced security)
    if (tier == PerformanceTier.highPerformance) {
      final confirmed = await _showHighPerformanceTierWarning();
      if (!confirmed) return;
    }

    // Show performance notice for Maximum Security tier
    if (tier == PerformanceTier.maximumSecurity) {
      final confirmed = await _showMaximumSecurityTierNotice();
      if (!confirmed) return;
    }

    await ref.read(crsConfigProvider(tenantId).notifier).updatePerformanceTier(tier);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Performance tier set to ${tier.displayName}. '
              'fh-client will load ${tier.ruleCountDescription} on next request.'),
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  Future<bool> _showHighPerformanceTierWarning() async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Row(
              children: [
                Icon(Icons.warning, color: Colors.orange),
                const SizedBox(width: 8),
                const Text('Reduced Security Warning'),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'High Performance mode provides basic protection only.',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  const Text('The following attacks may NOT be detected:'),
                  const SizedBox(height: 8),
                  _buildBulletPoint('Advanced SQL injection (obfuscated patterns)'),
                  _buildBulletPoint('Complex XSS attacks (event handlers, DOM-based)'),
                  _buildBulletPoint('Encoded command injection'),
                  _buildBulletPoint('PHP object injection'),
                  _buildBulletPoint('Java deserialization attacks'),
                  const SizedBox(height: 12),
                  const Text(
                    'Recommended only for:',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  _buildBulletPoint('Static websites'),
                  _buildBulletPoint('CDN edge caching'),
                  _buildBulletPoint('Rate-limited APIs with >40k RPS'),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.red.withAlpha(25),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.red.withAlpha(75)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.info_outline, color: Colors.red[700]),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Consider using Standard mode for applications that process user input.',
                            style: TextStyle(color: Colors.red[700]),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(context, true),
                style: ElevatedButton.styleFrom(backgroundColor: Colors.orange),
                child: const Text('I Understand the Risks'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<bool> _showMaximumSecurityTierNotice() async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Row(
              children: [
                Icon(Icons.info, color: Colors.blue),
                const SizedBox(width: 8),
                const Text('Performance Impact Notice'),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Maximum Security mode provides full protection but reduces throughput by approximately 75%.',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  _buildInfoRow('Expected Throughput:', '10,000-15,000 RPS'),
                  _buildInfoRow('Latency Impact:', '+5-20ms per request'),
                  _buildInfoRow('Rules Evaluated:', '~500+'),
                  const SizedBox(height: 16),
                  const Text('Recommended for:', style: TextStyle(fontWeight: FontWeight.bold)),
                  _buildBulletPoint('Banking and financial applications'),
                  _buildBulletPoint('Healthcare/HIPAA compliance'),
                  _buildBulletPoint('PCI DSS environments'),
                  _buildBulletPoint('Government systems'),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.blue.withAlpha(25),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.lightbulb, color: Colors.blue),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Tip: Monitor your error rates and latency after enabling. Some rules may need tuning for your app.',
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Enable Maximum Security'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Widget _buildBulletPoint(String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 8, top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('• ', style: TextStyle(fontWeight: FontWeight.bold)),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
          const SizedBox(width: 8),
          Text(value),
        ],
      ),
    );
  }

  // ==================== Application Presets Card ====================

  Widget _buildApplicationPresetsCard(
      String tenantId, bool isDark, CrsConfigState state) {
    final presetsAsync = ref.watch(crsPresetsProvider);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.apps, color: AppTheme.primary),
                const SizedBox(width: 8),
                Text(
                  'Application Presets',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                if (state.appliedPreset != null)
                  Chip(
                    label: Text(state.appliedPreset!),
                    deleteIcon: const Icon(Icons.close, size: 16),
                    onDeleted: () {
                      ref.read(crsConfigProvider(tenantId).notifier).clearPreset();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Quick configuration for common platforms',
              style: TextStyle(
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                fontSize: 13,
              ),
            ),
            const Divider(height: 24),
            presetsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Text('Error loading presets: $e'),
              data: (presets) => GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 140,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.0, // Square tiles
                ),
                itemCount: presets.length,
                itemBuilder: (context, index) {
                  final preset = presets[index];
                  final isSelected = state.appliedPreset == preset.id;
                  return _buildPresetTile(tenantId, preset, isSelected, isDark);
                },
              ),
            ),
            if (state.appliedPreset != null) ...[
              const SizedBox(height: 16),
              _buildAppliedPresetDetails(tenantId, isDark, state),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPresetTile(
    String tenantId,
    ApplicationPreset preset,
    bool isSelected,
    bool isDark,
  ) {
    final color = _getPresetColor(preset.id);
    final icon = _getPresetIcon(preset.id);
    final borderColor = isSelected ? color : (isDark ? AppTheme.darkBorder : AppTheme.lightBorder);

    return InkWell(
      onTap: () => _applyPreset(tenantId, preset),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        decoration: BoxDecoration(
          color: isSelected ? color.withAlpha(25) : (isDark ? AppTheme.darkSurface : Colors.white),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor, width: isSelected ? 2 : 1),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Icon with colored background circle
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: color.withAlpha(isSelected ? 50 : 25),
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                color: color,
                size: 26,
              ),
            ),
            const SizedBox(height: 8),
            // Preset name
            Text(
              preset.name,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected ? color : (isDark ? AppTheme.darkText : AppTheme.lightText),
              ),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            // Checkmark for selected
            if (isSelected) ...[
              const SizedBox(height: 4),
              Icon(Icons.check_circle, color: color, size: 16),
            ],
          ],
        ),
      ),
    );
  }

  IconData _getPresetIcon(String presetId) {
    switch (presetId) {
      case 'wordpress':
        return Icons.article;
      case 'nodejs':
        return Icons.code;
      case 'django':
        return Icons.web;
      case 'rails':
        return Icons.train;
      case 'laravel':
        return Icons.php;
      case 'nextjs':
        return Icons.javascript;
      case 'api':
        return Icons.api;
      case 'ecommerce':
        return Icons.shopping_cart;
      case 'static':
        return Icons.web_asset;
      case 'dbadmin':
        return Icons.storage;
      default:
        return Icons.apps;
    }
  }

  Color _getPresetColor(String presetId) {
    switch (presetId) {
      case 'wordpress':
        return Colors.blue;
      case 'nodejs':
        return Colors.green;
      case 'django':
        return Colors.teal;
      case 'rails':
        return Colors.red;
      case 'laravel':
        return Colors.purple;
      case 'nextjs':
        return Colors.cyan;
      case 'api':
        return Colors.indigo;
      case 'ecommerce':
        return Colors.orange;
      case 'static':
        return Colors.grey;
      case 'dbadmin':
        return Colors.brown;
      default:
        return AppTheme.primary;
    }
  }

  Future<void> _applyPreset(String tenantId, ApplicationPreset preset) async {
    // Toggle behavior: if already selected, unselect it
    final currentState = ref.read(crsConfigProvider(tenantId));
    if (currentState.appliedPreset == preset.id) {
      ref.read(crsConfigProvider(tenantId).notifier).clearPreset();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${preset.name} preset removed'),
          ),
        );
      }
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Icon(_getPresetIcon(preset.id), color: _getPresetColor(preset.id)),
            const SizedBox(width: 8),
            Text('Apply ${preset.name} Preset'),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(preset.description),
              const SizedBox(height: 16),
              _buildPresetSummary(preset),
              if (preset.warningMessage.isNotEmpty) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.orange.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.orange.withAlpha(75)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.warning, color: Colors.orange),
                      const SizedBox(width: 8),
                      Expanded(child: Text(preset.warningMessage)),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.check),
            label: const Text('Apply Preset'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      ref.read(crsConfigProvider(tenantId).notifier).applyPreset(preset.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${preset.name} preset applied'),
            action: SnackBarAction(
              label: 'UNDO',
              onPressed: () {
                ref.read(crsConfigProvider(tenantId).notifier).clearPreset();
              },
            ),
          ),
        );
      }
    }
  }

  Widget _buildPresetSummary(ApplicationPreset preset) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildInfoRow('Performance Tier:', preset.recommendedTier.toUpperCase()),
        if (preset.ruleExclusions.isNotEmpty)
          _buildInfoRow('Rule Exclusions:', '${preset.ruleExclusions.length} rules'),
        if (preset.pathWhitelist.isNotEmpty)
          _buildInfoRow('Path Whitelist:', '${preset.pathWhitelist.length} paths'),
        if (preset.disabledCategories.isNotEmpty)
          _buildInfoRow('Disabled Categories:', preset.disabledCategories.join(', ')),
      ],
    );
  }

  Widget _buildAppliedPresetDetails(
      String tenantId, bool isDark, CrsConfigState state) {
    final presetsAsync = ref.watch(crsPresetsProvider);

    return presetsAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
      data: (presets) {
        final preset = presets.where((p) => p.id == state.appliedPreset).firstOrNull;
        if (preset == null) return const SizedBox.shrink();

        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: _getPresetColor(preset.id).withAlpha(15),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: _getPresetColor(preset.id).withAlpha(50)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(_getPresetIcon(preset.id),
                      color: _getPresetColor(preset.id), size: 20),
                  const SizedBox(width: 8),
                  Text(
                    '${preset.name} Preset Applied',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: _getPresetColor(preset.id),
                    ),
                  ),
                ],
              ),
              if (preset.importantNotes.isNotEmpty) ...[
                const SizedBox(height: 8),
                ...preset.importantNotes.map((note) => Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.info_outline,
                              size: 14,
                              color: isDark
                                  ? AppTheme.darkTextSecondary
                                  : AppTheme.lightTextSecondary),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              note,
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark
                                    ? AppTheme.darkTextSecondary
                                    : AppTheme.lightTextSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )),
              ],
            ],
          ),
        );
      },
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
            // Global search field
            TextField(
              controller: _globalSearchController,
              decoration: InputDecoration(
                hintText: 'Search all rules by ID, message, or description...',
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _globalSearchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () {
                          _globalSearchController.clear();
                          setState(() {
                            _globalSearchQuery = '';
                            // Collapse all categories when clearing search
                            _expandedCategories.clear();
                            _autoExpandedCategories.clear();
                          });
                        },
                      )
                    : null,
                isDense: true,
              ),
              onChanged: (value) {
                setState(() {
                  _globalSearchQuery = value;
                  // Clear auto-expanded categories when search changes
                  // They will be re-expanded as rules load and matches are found
                  _autoExpandedCategories.clear();
                });
              },
            ),
            if (_globalSearchQuery.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Showing rules matching "$_globalSearchQuery"',
                style: TextStyle(
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
              ),
            ],
            const SizedBox(height: 16),
            ...state.categories.map((category) {
              // When global search is active, use Consumer to watch rules and auto-expand
              if (_globalSearchQuery.isNotEmpty) {
                return _buildCategoryCardWithAutoExpand(
                  tenantId,
                  category,
                  isDark,
                  state,
                );
              }

              final isExpanded = _expandedCategories.contains(category.id);

              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: Column(
                  children: [
                    // Category header with three-state toggle and expand button
                    _buildCategoryHeader(
                      tenantId,
                      category,
                      isExpanded,
                      isDark,
                      state,
                    ),

                    // Expandable rule list
                    AnimatedCrossFade(
                      firstChild: const SizedBox.shrink(),
                      secondChild: _buildRuleList(
                        tenantId,
                        category.id,
                        category.enabled,
                        isDark,
                        state.performanceTier,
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

  /// Build a category card that auto-expands when global search finds matches
  Widget _buildCategoryCardWithAutoExpand(
    String tenantId,
    CrsCategory category,
    bool isDark,
    CrsConfigState state,
  ) {
    return Consumer(
      builder: (context, ref, child) {
        final rulesAsync = ref.watch(crsCategoryRulesProvider(
          CrsCategoryRulesParams(tenantId: tenantId, category: category.id),
        ));

        // Check if this category has matching rules
        final hasMatches = rulesAsync.maybeWhen(
          data: (rules) {
            // Filter out CUSTOM- rules for OWASP categories
            final owaspRules = rules.where((r) => !r.id.startsWith('CUSTOM-')).toList();
            return owaspRules.any((rule) => _ruleMatchesQuery(rule, _globalSearchQuery));
          },
          orElse: () => false,
        );

        // Auto-expand if matches found and not already in expanded set
        final isAlreadyExpanded = _expandedCategories.contains(category.id);

        // Track auto-expansion: expand categories with matches
        if (hasMatches && !isAlreadyExpanded) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              setState(() {
                _expandedCategories.add(category.id);
                _autoExpandedCategories.add(category.id);
              });
            }
          });
        }

        final isExpanded = _expandedCategories.contains(category.id);

        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: Column(
            children: [
              _buildCategoryHeader(
                tenantId,
                category,
                isExpanded,
                isDark,
                state,
              ),
              AnimatedCrossFade(
                firstChild: const SizedBox.shrink(),
                secondChild: _buildRuleList(
                  tenantId,
                  category.id,
                  category.enabled,
                  isDark,
                  state.performanceTier,
                ),
                crossFadeState: isExpanded
                    ? CrossFadeState.showSecond
                    : CrossFadeState.showFirst,
                duration: const Duration(milliseconds: 200),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Build a custom category card that auto-expands when global search finds matches
  Widget _buildCustomCategoryCardWithAutoExpand(
    String tenantId,
    CrsCategory category,
    String customCategoryKey,
    bool isDark,
    CrsConfigState state,
  ) {
    return Consumer(
      builder: (context, ref, child) {
        final rulesAsync = ref.watch(crsCategoryRulesProvider(
          CrsCategoryRulesParams(tenantId: tenantId, category: category.id),
        ));

        // Check if this category has matching CUSTOM rules
        final hasMatches = rulesAsync.maybeWhen(
          data: (rules) {
            // Filter to only CUSTOM- rules
            final customRules = rules.where((r) => r.id.startsWith('CUSTOM-')).toList();
            return customRules.any((rule) => _ruleMatchesQuery(rule, _globalSearchQuery));
          },
          orElse: () => false,
        );

        // Auto-expand if matches found and not already in expanded set
        final isAlreadyExpanded = _expandedCategories.contains(customCategoryKey);

        // Track auto-expansion: expand categories with matches
        if (hasMatches && !isAlreadyExpanded) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              setState(() {
                _expandedCategories.add(customCategoryKey);
                _autoExpandedCategories.add(customCategoryKey);
              });
            }
          });
        }

        final isExpanded = _expandedCategories.contains(customCategoryKey);

        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: Column(
            children: [
              _buildCustomCategoryHeader(
                tenantId,
                category,
                customCategoryKey,
                isExpanded,
                isDark,
                state,
              ),
              AnimatedCrossFade(
                firstChild: const SizedBox.shrink(),
                secondChild: _buildCustomRuleList(
                  tenantId,
                  category.id,
                  category.enabled,
                  isDark,
                  state.performanceTier,
                ),
                crossFadeState: isExpanded
                    ? CrossFadeState.showSecond
                    : CrossFadeState.showFirst,
                duration: const Duration(milliseconds: 200),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Build the Yaimbo Custom Rules card with categories containing custom rules
  Widget _buildYaimboCustomRulesCard(
      String tenantId, bool isDark, CrsConfigState state) {
    // Only show categories that have custom rules
    const customRuleCategories = ['sqli', 'rce', 'lfi', 'java'];

    // Filter to only show categories that exist in the state
    final categoriesWithCustomRules = state.categories
        .where((c) => customRuleCategories.contains(c.id))
        .toList();

    if (categoriesWithCustomRules.isEmpty) {
      return const SizedBox.shrink();
    }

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
                    color: Colors.deepPurple.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.shield,
                    color: Colors.deepPurple,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Yaimbo Custom Rules',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    Text(
                      'Additional detection rules developed by Yaimbo',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark
                            ? AppTheme.darkTextSecondary
                            : AppTheme.lightTextSecondary,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.deepPurple.withAlpha(20),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    '16 rules',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.deepPurple,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            ...categoriesWithCustomRules.map((category) {
              final customCategoryKey = 'custom_${category.id}';

              // When global search is active, use Consumer to watch rules and auto-expand
              if (_globalSearchQuery.isNotEmpty) {
                return _buildCustomCategoryCardWithAutoExpand(
                  tenantId,
                  category,
                  customCategoryKey,
                  isDark,
                  state,
                );
              }

              final isExpanded = _expandedCategories.contains(customCategoryKey);

              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: Column(
                  children: [
                    // Category header with toggle and expand button
                    _buildCustomCategoryHeader(
                      tenantId,
                      category,
                      customCategoryKey,
                      isExpanded,
                      isDark,
                      state,
                    ),

                    // Expandable rule list (filtered to CUSTOM- rules only)
                    AnimatedCrossFade(
                      firstChild: const SizedBox.shrink(),
                      secondChild: _buildCustomRuleList(
                        tenantId,
                        category.id,
                        category.enabled,
                        isDark,
                        state.performanceTier,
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

  /// Build category header for custom rules section
  Widget _buildCustomCategoryHeader(
    String tenantId,
    CrsCategory category,
    String expandKey,
    bool isExpanded,
    bool isDark,
    CrsConfigState state,
  ) {
    // Reuse the same state logic as main categories
    final categoryState = _getCategoryState(category, state);

    return ListTile(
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
        _getCustomRuleCount(category.id),
        style: TextStyle(
          fontSize: 12,
          color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Four-state toggle button (same as main categories)
          _buildFourStateToggle(
            tenantId,
            category.id,
            categoryState,
            isDark,
          ),
          const SizedBox(width: 8),
          IconButton(
            icon: Icon(
              isExpanded ? Icons.expand_less : Icons.expand_more,
            ),
            onPressed: () {
              setState(() {
                if (isExpanded) {
                  _expandedCategories.remove(expandKey);
                } else {
                  _expandedCategories.add(expandKey);
                }
              });
            },
            tooltip: isExpanded ? 'Collapse' : 'Expand to see custom rules',
          ),
        ],
      ),
    );
  }

  /// Get the custom rule count description for a category
  String _getCustomRuleCount(String categoryId) {
    switch (categoryId) {
      case 'sqli':
        return '1 custom rule';
      case 'rce':
        return '6 custom rules';
      case 'lfi':
        return '8 custom rules';
      case 'java':
        return '1 custom rule';
      default:
        return 'Custom rules';
    }
  }

  /// Build the expandable list of custom rules for a category (filtered to CUSTOM- only)
  Widget _buildCustomRuleList(
    String tenantId,
    String categoryId,
    bool categoryEnabled,
    bool isDark,
    PerformanceTier currentTier,
  ) {
    final rulesAsync = ref.watch(crsCategoryRulesProvider(
      CrsCategoryRulesParams(tenantId: tenantId, category: categoryId),
    ));
    final configState = ref.watch(crsConfigProvider(tenantId));
    final customSearchKey = 'custom_$categoryId';
    final localSearchQuery = _categorySearchQueries[customSearchKey] ?? '';
    // Use global search if active, otherwise use local search
    final activeSearchQuery = _globalSearchQuery.isNotEmpty ? _globalSearchQuery : localSearchQuery;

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
      data: (allRules) {
        // Filter to only CUSTOM- prefixed rules
        final customRules = allRules.where((rule) => rule.id.startsWith('CUSTOM-')).toList();

        if (customRules.isEmpty) {
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: Text(
                'No custom rules in this category',
                style: TextStyle(
                  color: isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                ),
              ),
            ),
          );
        }

        // Filter rules based on search query (global or local)
        final rules = activeSearchQuery.isEmpty
            ? customRules
            : customRules.where((rule) => _ruleMatchesQuery(rule, activeSearchQuery)).toList();

        return Column(
          children: [
            // Per-category search field (hidden when global search is active)
            if (_globalSearchQuery.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: TextField(
                  decoration: InputDecoration(
                    hintText: 'Search custom rules...',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: localSearchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () {
                              setState(() {
                                _categorySearchQueries.remove(customSearchKey);
                              });
                            },
                          )
                        : null,
                    isDense: true,
                  ),
                  onChanged: (value) {
                    setState(() {
                      if (value.isEmpty) {
                        _categorySearchQueries.remove(customSearchKey);
                      } else {
                        _categorySearchQueries[customSearchKey] = value;
                      }
                    });
                  },
                ),
              ),
            // Results count
            if (activeSearchQuery.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 16, right: 16, bottom: 8),
                child: Row(
                  children: [
                    Text(
                      '${rules.length} of ${customRules.length} rules match',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            // Rule list
            if (rules.isEmpty && activeSearchQuery.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Center(
                  child: Text(
                    'No rules match "$activeSearchQuery"',
                    style: TextStyle(
                      color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                    ),
                  ),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 350),
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
                  itemCount: rules.length,
                  itemBuilder: (context, index) {
                    final rule = rules[index];
                    final details = crsRuleDetails[rule.id];
                    final isActiveForTier = rule.isActiveForTier(currentTier);
                    final isExcluded = rule.excluded;
                    final isIncluded = rule.included || configState.inclusions.contains(rule.id);

                    // Check if rule is active for current paranoia level
                    final isActiveForParanoia = rule.paranoiaLevel <= configState.paranoiaLevel;

                    // A rule is enabled if included or (active for tier AND paranoia AND not excluded)
                    final isEnabled = (isIncluded || (isActiveForTier && isActiveForParanoia && !isExcluded)) && !isExcluded;

                    return ListTile(
                      leading: _buildSeverityIcon(rule.severity),
                      title: Row(
                        children: [
                          // Rule ID with CUSTOM styling
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            margin: const EdgeInsets.only(right: 8),
                            decoration: BoxDecoration(
                              color: Colors.deepPurple.withAlpha(20),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: Colors.deepPurple.withAlpha(60),
                              ),
                            ),
                            child: Text(
                              rule.id,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                fontFamily: 'monospace',
                                color: !isEnabled
                                    ? (isDark
                                        ? AppTheme.darkTextSecondary
                                        : AppTheme.lightTextSecondary)
                                    : Colors.deepPurple,
                              ),
                            ),
                          ),
                          // PL badge
                          _buildPlBadge(rule.paranoiaLevel, isActiveForParanoia),
                          const SizedBox(width: 4),
                          // Tier badge
                          _buildTierBadge(rule.performanceTier, isActiveForTier),
                          const SizedBox(width: 4),
                          // FORCED badge
                          if (isIncluded) ...[
                            Tooltip(
                              message: 'Manually enabled',
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                margin: const EdgeInsets.only(right: 6),
                                decoration: BoxDecoration(
                                  color: Colors.green.withAlpha(30),
                                  borderRadius: BorderRadius.circular(3),
                                ),
                                child: const Text(
                                  'FORCED',
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.green,
                                  ),
                                ),
                              ),
                            ),
                          ],
                          // EXCLUDED badge
                          if (isExcluded) ...[
                            Tooltip(
                              message: 'Manually disabled',
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                margin: const EdgeInsets.only(right: 6),
                                decoration: BoxDecoration(
                                  color: AppTheme.warning.withAlpha(30),
                                  borderRadius: BorderRadius.circular(3),
                                ),
                                child: Text(
                                  'EXCLUDED',
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold,
                                    color: AppTheme.warning,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          details?.title ?? rule.msg,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: !isEnabled
                                ? (isDark
                                    ? AppTheme.darkTextSecondary.withAlpha(150)
                                    : AppTheme.lightTextSecondary.withAlpha(150))
                                : null,
                          ),
                        ),
                      ),
                      trailing: Switch(
                        value: isEnabled,
                        onChanged: categoryEnabled
                            ? (value) {
                                if (value) {
                                  // Enabling a rule
                                  if (!isActiveForTier) {
                                    // Rule is outside tier - add to inclusions
                                    ref.read(crsConfigProvider(tenantId).notifier).addInclusion(rule.id, categoryId);
                                  } else {
                                    // Rule is within tier - just remove exclusion
                                    ref.read(crsConfigProvider(tenantId).notifier).removeExclusion(rule.id, categoryId);
                                  }
                                } else {
                                  // Disabling a rule
                                  if (isIncluded) {
                                    // Remove from inclusions first
                                    ref.read(crsConfigProvider(tenantId).notifier).removeInclusion(rule.id, categoryId);
                                  }
                                  // Add to exclusions
                                  ref.read(crsConfigProvider(tenantId).notifier).addExclusion(rule.id, categoryId);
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
                      onTap: () => _showRuleDetails(context, tenantId, categoryId, rule, isDark),
                    );
                  },
                ),
              ),
          ],
        );
      },
    );
  }

  /// Build category header with three-state toggle
  Widget _buildCategoryHeader(
    String tenantId,
    CrsCategory category,
    bool isExpanded,
    bool isDark,
    CrsConfigState state,
  ) {
    // Determine three-state: off, partial, on
    final categoryState = _getCategoryState(category, state);

    return ListTile(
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
      subtitle: _buildCategorySubtitle(
        category,
        state.performanceTier,
        state.paranoiaLevel,
        state.exclusions,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Four-state toggle button
          _buildFourStateToggle(
            tenantId,
            category.id,
            categoryState,
            isDark,
          ),
          const SizedBox(width: 8),
          IconButton(
            icon: Icon(
              isExpanded ? Icons.expand_less : Icons.expand_more,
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
    );
  }

  /// Determine category state: off, auto, on, manual
  ///
  /// - OFF: Category disabled (all rules excluded)
  /// - AUTO: Category enabled, no manual overrides (tier defaults apply)
  /// - ON: All rules forced on (all in inclusions)
  /// - MANUAL: Has some individual rule customizations
  _CategoryState _getCategoryState(CrsCategory category, CrsConfigState state) {
    if (!category.enabled) {
      return _CategoryState.off;
    }

    // Use category-specific exclusion/inclusion counts for accurate detection
    if (category.exclusionsCount == 0 && category.inclusionsCount == 0) {
      // No manual overrides for this category - tier defaults apply
      return _CategoryState.auto;
    }

    // Check if all rules are forced ON (all in inclusions, none excluded)
    if (category.inclusionsCount == category.ruleCount && category.exclusionsCount == 0) {
      return _CategoryState.on;
    }

    // Has some manual customizations - MANUAL state
    return _CategoryState.manual;
  }

  /// Build four-state segmented toggle widget
  /// Shows all four options: OFF / AUTO / ON / MANUAL
  Widget _buildFourStateToggle(
    String tenantId,
    String categoryId,
    _CategoryState currentState,
    bool isDark,
  ) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark ? Colors.white24 : Colors.black12,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // OFF segment - disable all rules
          _buildSegment(
            tenantId: tenantId,
            categoryId: categoryId,
            targetState: _CategoryState.off,
            currentState: currentState,
            label: 'OFF',
            activeColor: Colors.grey,
            tooltip: 'Disable all rules in category',
            isFirst: true,
            isLast: false,
            isDark: isDark,
          ),
          // AUTO segment - reset to tier defaults
          _buildSegment(
            tenantId: tenantId,
            categoryId: categoryId,
            targetState: _CategoryState.auto,
            currentState: currentState,
            label: 'AUTO',
            activeColor: AppTheme.primary,
            tooltip: 'Reset to tier defaults',
            isFirst: false,
            isLast: false,
            isDark: isDark,
          ),
          // ON segment - enable all rules
          _buildSegment(
            tenantId: tenantId,
            categoryId: categoryId,
            targetState: _CategoryState.on,
            currentState: currentState,
            label: 'ON',
            activeColor: AppTheme.success,
            tooltip: 'Enable all rules in category',
            isFirst: false,
            isLast: false,
            isDark: isDark,
          ),
          // CUSTOM segment - custom settings (indicator only)
          _buildSegment(
            tenantId: tenantId,
            categoryId: categoryId,
            targetState: _CategoryState.manual,
            currentState: currentState,
            label: 'CUSTOM',
            activeColor: Colors.orange,
            tooltip: 'Has custom rule settings',
            isFirst: false,
            isLast: true,
            isDark: isDark,
            isIndicatorOnly: true, // Can't click directly to CUSTOM - expand to customize
          ),
        ],
      ),
    );
  }

  /// Build a single segment of the four-state toggle
  Widget _buildSegment({
    required String tenantId,
    required String categoryId,
    required _CategoryState targetState,
    required _CategoryState currentState,
    required String label,
    required Color activeColor,
    required String tooltip,
    required bool isFirst,
    required bool isLast,
    required bool isDark,
    bool isIndicatorOnly = false,
  }) {
    final isSelected = currentState == targetState;

    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: isIndicatorOnly
            ? null
            : () => _onSegmentTapped(tenantId, categoryId, targetState),
        borderRadius: BorderRadius.horizontal(
          left: isFirst ? const Radius.circular(7) : Radius.zero,
          right: isLast ? const Radius.circular(7) : Radius.zero,
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: isSelected
                ? activeColor.withAlpha(40)
                : (isIndicatorOnly ? Colors.transparent : null),
            borderRadius: BorderRadius.horizontal(
              left: isFirst ? const Radius.circular(7) : Radius.zero,
              right: isLast ? const Radius.circular(7) : Radius.zero,
            ),
            border: isSelected
                ? Border.all(color: activeColor, width: 2)
                : null,
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 10,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected
                    ? activeColor
                    : (isIndicatorOnly
                        ? (isDark ? Colors.white24 : Colors.black12)
                        : (isDark ? Colors.white54 : Colors.black38)),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Handle segment tap - directly set the desired state
  void _onSegmentTapped(String tenantId, String categoryId, _CategoryState targetState) async {
    switch (targetState) {
      case _CategoryState.off:
        await ref.read(crsConfigProvider(tenantId).notifier).bulkUpdateCategoryRules(categoryId, false);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('All rules in $categoryId category disabled')),
          );
        }
        break;
      case _CategoryState.auto:
        // Reset to tier defaults - remove from both exclusions and inclusions
        await ref.read(crsConfigProvider(tenantId).notifier).resetCategoryToDefaults(categoryId);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('$categoryId category reset to tier defaults')),
          );
        }
        break;
      case _CategoryState.on:
        await ref.read(crsConfigProvider(tenantId).notifier).bulkUpdateCategoryRules(categoryId, true);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('All rules in $categoryId category enabled')),
          );
        }
        break;
      case _CategoryState.manual:
        // Manual is indicator only - expand to customize individual rules
        break;
    }

    // Invalidate rules cache for this category
    ref.invalidate(crsCategoryRulesProvider(
      CrsCategoryRulesParams(tenantId: tenantId, category: categoryId),
    ));
  }

  /// Build subtitle for category showing active rule count based on tier and paranoia
  Widget _buildCategorySubtitle(
    CrsCategory category,
    PerformanceTier tier,
    int paranoiaLevel,
    List<String> exclusions,
  ) {
    final activeCount = category.activeRuleCount(tier, paranoiaLevel);
    final totalCount = category.ruleCount;

    // Check if we have tier data
    final hasTierData = category.essentialCount > 0 ||
                        category.balancedCount > 0 ||
                        category.comprehensiveCount > 0;

    if (!hasTierData) {
      // Fall back to simple display
      return Text(
        '$totalCount rules',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    // Show "X of Y rules active" with color coding
    final isFiltered = activeCount < totalCount;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        RichText(
          text: TextSpan(
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).textTheme.bodySmall?.color,
            ),
            children: [
              TextSpan(
                text: '$activeCount',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: isFiltered ? AppTheme.primary : null,
                ),
              ),
              TextSpan(text: ' of $totalCount rules active'),
            ],
          ),
        ),
        if (isFiltered) ...[
          const SizedBox(width: 8),
          Tooltip(
            message: 'Filtered by ${tier.displayName} tier',
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: AppTheme.primary.withAlpha(20),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                tier.displayName,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.primary,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// Build the expandable list of rules for a category
  Widget _buildRuleList(
    String tenantId,
    String categoryId,
    bool categoryEnabled,
    bool isDark,
    PerformanceTier currentTier,
  ) {
    final rulesAsync = ref.watch(crsCategoryRulesProvider(
      CrsCategoryRulesParams(tenantId: tenantId, category: categoryId),
    ));
    final configState = ref.watch(crsConfigProvider(tenantId));
    final localSearchQuery = _categorySearchQueries[categoryId] ?? '';
    // Use global search if active, otherwise use local search
    final activeSearchQuery = _globalSearchQuery.isNotEmpty ? _globalSearchQuery : localSearchQuery;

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
      data: (allRulesUnfiltered) {
        // Filter out custom rules (CUSTOM- prefix) - they're shown in Yaimbo Custom Rules section
        final allRules = allRulesUnfiltered.where((rule) => !rule.id.startsWith('CUSTOM-')).toList();

        if (allRules.isEmpty) {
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

        // Filter rules based on search query (global or local)
        final rules = activeSearchQuery.isEmpty
            ? allRules
            : allRules.where((rule) => _ruleMatchesQuery(rule, activeSearchQuery)).toList();

        return Column(
          children: [
            // Legend button row
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton.icon(
                    icon: const Icon(Icons.info_outline, size: 14),
                    label: const Text('Legend', style: TextStyle(fontSize: 12)),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () => _showLegendDialog(context),
                  ),
                ],
              ),
            ),
            // Per-category search field (hidden when global search is active)
            if (_globalSearchQuery.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: TextField(
                  decoration: InputDecoration(
                    hintText: 'Search rules by ID, message, or description...',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: localSearchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () {
                              setState(() {
                                _categorySearchQueries.remove(categoryId);
                              });
                            },
                          )
                        : null,
                    isDense: true,
                  ),
                  onChanged: (value) {
                    setState(() {
                      if (value.isEmpty) {
                        _categorySearchQueries.remove(categoryId);
                      } else {
                        _categorySearchQueries[categoryId] = value;
                      }
                    });
                  },
                ),
              ),
            // Results count
            if (activeSearchQuery.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 16, right: 16, bottom: 8),
                child: Row(
                  children: [
                    Text(
                      '${rules.length} of ${allRules.length} rules match',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            // Rule list
            if (rules.isEmpty && activeSearchQuery.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Center(
                  child: Text(
                    'No rules match "$activeSearchQuery"',
                    style: TextStyle(
                      color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                    ),
                  ),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 350),
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
                  itemCount: rules.length,
            itemBuilder: (context, index) {
              final rule = rules[index];
              final details = crsRuleDetails[rule.id];
              final isActiveForTier = rule.isActiveForTier(currentTier);
              final isExcluded = rule.excluded;
              final isIncluded = rule.included || configState.inclusions.contains(rule.id);

              // Check if rule is active for current paranoia level (cumulative)
              final isActiveForParanoia = rule.paranoiaLevel <= configState.paranoiaLevel;
              final requiresHigherPl = !isActiveForParanoia;

              // A rule is enabled if:
              // 1. It's in inclusions (force enabled), OR
              // 2. It's active for current tier AND paranoia AND not excluded
              final isEnabled = (isIncluded || (isActiveForTier && isActiveForParanoia && !isExcluded)) && !isExcluded;
              final isInactive = !isEnabled || requiresHigherPl;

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
                          color: !isEnabled
                              ? (isDark
                                  ? AppTheme.darkTextSecondary
                                  : AppTheme.lightTextSecondary)
                              : null,
                        ),
                      ),
                    ),
                    // PL badge with color (gray if inactive at current PL)
                    _buildPlBadge(rule.paranoiaLevel, isActiveForParanoia),
                    const SizedBox(width: 4),
                    // Tier badge (E/B/C)
                    _buildTierBadge(rule.performanceTier, isActiveForTier),
                    const SizedBox(width: 4),
                    // Show "FORCED" badge for any manually included rule
                    if (isIncluded) ...[
                      Tooltip(
                        message: 'Manually enabled',
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                          margin: const EdgeInsets.only(right: 6),
                          decoration: BoxDecoration(
                            color: Colors.green.withAlpha(30),
                            borderRadius: BorderRadius.circular(3),
                          ),
                          child: const Text(
                            'FORCED',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                              color: Colors.green,
                            ),
                          ),
                        ),
                      ),
                    ],
                    // Show "EXCLUDED" badge for any manually excluded rule
                    if (isExcluded) ...[
                      Tooltip(
                        message: 'Manually disabled',
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                          margin: const EdgeInsets.only(right: 6),
                          decoration: BoxDecoration(
                            color: AppTheme.warning.withAlpha(30),
                            borderRadius: BorderRadius.circular(3),
                          ),
                          child: Text(
                            'EXCLUDED',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.warning,
                            ),
                          ),
                        ),
                      ),
                    ],
                    Expanded(
                      child: Text(
                        details?.title ?? rule.msg,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: !isEnabled
                              ? (isDark
                                  ? AppTheme.darkTextSecondary
                                  : AppTheme.lightTextSecondary)
                              : null,
                        ),
                      ),
                    ),
                  ],
                ),
                subtitle: requiresHigherPl
                    ? Text(
                        'Phase ${rule.phase} · Requires PL${rule.paranoiaLevel} (currently PL${configState.paranoiaLevel})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontStyle: FontStyle.italic,
                          color: Colors.grey,
                        ),
                      )
                    : Text(
                        'Phase ${rule.phase}${details?.description != null ? ' · ${details!.description}' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isInactive
                              ? Colors.grey
                              : (isDark
                                  ? AppTheme.darkTextSecondary
                                  : AppTheme.lightTextSecondary),
                        ),
                      ),
                // Show lock icon for rules requiring higher PL, switch for others
                trailing: requiresHigherPl
                    ? Tooltip(
                        message: 'Increase Paranoia Level to PL${rule.paranoiaLevel} to enable',
                        child: Icon(
                          Icons.lock_outline,
                          color: Colors.grey,
                          size: 20,
                        ),
                      )
                    : Switch(
                        value: isEnabled,
                        onChanged: (value) {
                          if (value) {
                            // Enabling a rule
                            if (!isActiveForTier) {
                              // Rule is outside tier - add to inclusions
                              ref.read(crsConfigProvider(tenantId).notifier).addInclusion(rule.id, categoryId);
                            } else {
                              // Rule is within tier - just remove exclusion
                              ref.read(crsConfigProvider(tenantId).notifier).removeExclusion(rule.id, categoryId);
                            }
                          } else {
                            // Disabling a rule
                            if (isIncluded) {
                              // Remove from inclusions first
                              ref.read(crsConfigProvider(tenantId).notifier).removeInclusion(rule.id, categoryId);
                            }
                            // Add to exclusions
                            ref.read(crsConfigProvider(tenantId).notifier).addExclusion(rule.id, categoryId);
                          }
                          // Invalidate the rules provider to refresh
                          ref.invalidate(crsCategoryRulesProvider(
                            CrsCategoryRulesParams(
                              tenantId: tenantId,
                              category: categoryId,
                            ),
                          ));
                        },
                      ),
                onTap: () => _showRuleDetails(context, tenantId, categoryId, rule, isDark),
              );
            },
                ),
              ),
          ],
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

  /// Build PL (paranoia level) badge with color coding
  Widget _buildPlBadge(int paranoiaLevel, bool isActive) {
    final colors = [Colors.green, Colors.blue, Colors.orange, Colors.red];
    // Clamp paranoia level to valid range (1-4)
    final safeLevel = paranoiaLevel.clamp(1, 4);
    final color = colors[safeLevel - 1];

    return Tooltip(
      message: isActive
          ? 'Paranoia Level $paranoiaLevel (active)'
          : 'Requires PL$paranoiaLevel or higher',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        decoration: BoxDecoration(
          color: isActive ? color.withAlpha(30) : Colors.grey.withAlpha(20),
          borderRadius: BorderRadius.circular(3),
          border: Border.all(
            color: isActive ? color.withAlpha(100) : Colors.grey.withAlpha(50),
          ),
        ),
        child: Text(
          'PL$paranoiaLevel',
          style: TextStyle(
            fontSize: 9,
            fontWeight: FontWeight.bold,
            color: isActive ? color : Colors.grey,
          ),
        ),
      ),
    );
  }

  /// Build tier badge (E/S/M for Essential/Standard/Maximum)
  Widget _buildTierBadge(String tierName, bool isActive) {
    String abbrev;
    Color color;

    switch (tierName.toLowerCase()) {
      case 'essential':
        abbrev = 'HP';  // High Performance
        color = Colors.green;
        break;
      case 'balanced':
        abbrev = 'ST';  // Standard
        color = Colors.blue;
        break;
      case 'comprehensive':
        abbrev = 'MS';  // Maximum Security
        color = Colors.orange;
        break;
      default:
        abbrev = tierName.substring(0, 2).toUpperCase();
        color = Colors.grey;
    }

    return Tooltip(
      message: isActive
          ? 'Performance tier: ${_getTierDisplayName(tierName)}'
          : 'Outside current tier (${_getTierDisplayName(tierName)})',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        decoration: BoxDecoration(
          color: isActive ? color.withAlpha(30) : Colors.grey.withAlpha(20),
          borderRadius: BorderRadius.circular(3),
          border: Border.all(
            color: isActive ? color.withAlpha(100) : Colors.grey.withAlpha(50),
          ),
        ),
        child: Text(
          abbrev,
          style: TextStyle(
            fontSize: 9,
            fontWeight: FontWeight.bold,
            color: isActive ? color : Colors.grey,
          ),
        ),
      ),
    );
  }

  String _getTierDisplayName(String tierName) {
    switch (tierName.toLowerCase()) {
      case 'essential':
        return 'High Performance';
      case 'balanced':
        return 'Standard';
      case 'comprehensive':
        return 'Maximum Security';
      default:
        return tierName;
    }
  }

  void _showRuleDetails(
    BuildContext context,
    String tenantId,
    String categoryId,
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
                    .addExclusion(rule.id, categoryId);
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Rule ${rule.id} disabled'),
                    action: SnackBarAction(
                      label: 'Undo',
                      onPressed: () {
                        ref
                            .read(crsConfigProvider(tenantId).notifier)
                            .removeExclusion(rule.id, categoryId);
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
                    .removeExclusion(rule.id, categoryId);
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
                      const SizedBox(width: 4),
                      IconButton(
                        icon: const Icon(Icons.copy, size: 14),
                        iconSize: 14,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        tooltip: 'Copy rule ID',
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: block.ruleId));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Copied to clipboard')),
                          );
                        },
                      ),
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
                      // Visible disable/enable button
                      if (isExcluded)
                        TextButton.icon(
                          icon: const Icon(Icons.check_circle_outline, size: 16),
                          label: const Text('Enable', style: TextStyle(fontSize: 12)),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            foregroundColor: AppTheme.success,
                          ),
                          onPressed: () {
                            ref
                                .read(crsConfigProvider(tenantId).notifier)
                                .removeExclusion(block.ruleId, block.category);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Rule ${block.ruleId} enabled')),
                            );
                          },
                        )
                      else
                        TextButton.icon(
                          icon: const Icon(Icons.block, size: 16),
                          label: const Text('Disable', style: TextStyle(fontSize: 12)),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            foregroundColor: AppTheme.warning,
                          ),
                          onPressed: () {
                            ref
                                .read(crsConfigProvider(tenantId).notifier)
                                .addExclusion(block.ruleId, block.category);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Rule ${block.ruleId} disabled'),
                                action: SnackBarAction(
                                  label: 'Undo',
                                  onPressed: () {
                                    ref
                                        .read(crsConfigProvider(tenantId).notifier)
                                        .removeExclusion(block.ruleId, block.category);
                                  },
                                ),
                              ),
                            );
                          },
                        ),
                      const SizedBox(width: 8),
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
                                .addExclusion(block.ruleId, block.category);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Rule ${block.ruleId} disabled'),
                                action: SnackBarAction(
                                  label: 'Undo',
                                  onPressed: () {
                                    ref
                                        .read(crsConfigProvider(tenantId).notifier)
                                        .removeExclusion(block.ruleId, block.category);
                                  },
                                ),
                              ),
                            );
                          } else if (action == 'enable_rule') {
                            ref
                                .read(crsConfigProvider(tenantId).notifier)
                                .removeExclusion(block.ruleId, block.category);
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

  /// Show legend dialog explaining rule badges and icons
  void _showLegendDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.info_outline, color: AppTheme.primary),
            const SizedBox(width: 12),
            const Text('Rule Badge Legend'),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildLegendSection('Severity (left icon)', [
                _buildLegendIconItem(Icons.error, Colors.red, 'Critical'),
                _buildLegendIconItem(Icons.warning, Colors.orange, 'Error / High'),
                _buildLegendIconItem(Icons.info, Colors.amber, 'Warning / Medium'),
                _buildLegendIconItem(Icons.info_outline, Colors.blue, 'Notice / Low'),
              ]),
              const Divider(height: 24),
              _buildLegendSection('Performance Tier (tested at 200 connections)', [
                _buildLegendBadgeItem('HP', Colors.green, 'High Performance (~100 rules, ~78K RPS)'),
                _buildLegendBadgeItem('ST', Colors.blue, 'Standard (~300 rules, ~77K RPS)'),
                _buildLegendBadgeItem('MS', Colors.orange, 'Maximum Security (~500+ rules, ~76K RPS)'),
              ]),
              const Divider(height: 24),
              _buildLegendSection('Paranoia Level', [
                _buildLegendBadgeItem('PL1', Colors.green, 'Level 1 - Lowest false positives'),
                _buildLegendBadgeItem('PL2', Colors.blue, 'Level 2 - Moderate'),
                _buildLegendBadgeItem('PL3', Colors.orange, 'Level 3 - Aggressive'),
                _buildLegendBadgeItem('PL4', Colors.red, 'Level 4 - Maximum paranoia'),
              ]),
              const Divider(height: 24),
              _buildLegendSection('Manual Overrides', [
                _buildLegendBadgeItem('FORCED', Colors.green, 'Manually enabled'),
                _buildLegendBadgeItem('EXCLUDED', AppTheme.warning, 'Manually disabled'),
              ]),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _buildLegendSection(String title, List<Widget> items) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 13,
          ),
        ),
        const SizedBox(height: 8),
        ...items,
      ],
    );
  }

  Widget _buildLegendIconItem(IconData icon, Color color, String label) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: color.withAlpha(25),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Icon(icon, color: color, size: 16),
          ),
          const SizedBox(width: 12),
          Text(label),
        ],
      ),
    );
  }

  Widget _buildLegendBadgeItem(String abbrev, Color color, String label) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: color.withAlpha(30),
              borderRadius: BorderRadius.circular(3),
              border: Border.all(color: color.withAlpha(100)),
            ),
            child: Text(
              abbrev,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(label)),
        ],
      ),
    );
  }

  /// Show WAF test dialog to test rules against sample requests
  void _showWafTestDialog(BuildContext context, String tenantId, bool isDark) {
    final methodController = TextEditingController(text: 'GET');
    final pathController = TextEditingController(text: '/');
    final queryController = TextEditingController();
    final bodyController = TextEditingController();
    WafTestResult? testResult;
    bool isLoading = false;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: Row(
              children: [
                Icon(Icons.science_outlined, color: AppTheme.primary),
                const SizedBox(width: 12),
                const Text('Test WAF Rules'),
              ],
            ),
            content: SizedBox(
              width: 600,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Test how the WAF would evaluate a request with your current configuration.',
                      style: TextStyle(
                        color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Method and Path row
                    Row(
                      children: [
                        SizedBox(
                          width: 120,
                          child: DropdownButtonFormField<String>(
                            initialValue: methodController.text,
                            decoration: const InputDecoration(
                              labelText: 'Method',
                              hintText: 'Select method',
                            ),
                            items: ['GET', 'POST', 'PUT', 'DELETE', 'PATCH']
                                .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                                .toList(),
                            onChanged: (v) {
                              methodController.text = v ?? 'GET';
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: pathController,
                            decoration: const InputDecoration(
                              labelText: 'Path',
                              hintText: '/api/users',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Query string
                    TextField(
                      controller: queryController,
                      decoration: const InputDecoration(
                        labelText: 'Query String (optional)',
                        hintText: "id=1' OR '1'='1",
                        helperText: 'Enter attack payloads to test detection',
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Request body
                    TextField(
                      controller: bodyController,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Request Body (optional)',
                        hintText: '{"username": "<script>alert(1)</script>"}',
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Test button
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: isLoading
                            ? null
                            : () async {
                                setDialogState(() => isLoading = true);
                                final result = await ref
                                    .read(crsConfigProvider(tenantId).notifier)
                                    .testRules(
                                      method: methodController.text,
                                      path: pathController.text,
                                      queryString: queryController.text.isNotEmpty
                                          ? queryController.text
                                          : null,
                                      body: bodyController.text.isNotEmpty
                                          ? bodyController.text
                                          : null,
                                    );
                                setDialogState(() {
                                  testResult = result;
                                  isLoading = false;
                                });
                              },
                        icon: isLoading
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.play_arrow),
                        label: const Text('Run Test'),
                      ),
                    ),

                    // Results section
                    if (testResult != null) ...[
                      const SizedBox(height: 24),
                      const Divider(),
                      const SizedBox(height: 16),

                      // Result header
                      Row(
                        children: [
                          Icon(
                            testResult!.wouldBlock
                                ? Icons.block
                                : testResult!.matchedRules.isNotEmpty
                                    ? Icons.warning
                                    : Icons.check_circle,
                            color: testResult!.wouldBlock
                                ? AppTheme.error
                                : testResult!.matchedRules.isNotEmpty
                                    ? AppTheme.warning
                                    : AppTheme.success,
                          ),
                          const SizedBox(width: 12),
                          Text(
                            testResult!.wouldBlock
                                ? 'Request would be BLOCKED'
                                : testResult!.matchedRules.isNotEmpty
                                    ? 'Request would trigger warnings'
                                    : 'Request would PASS',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                              color: testResult!.wouldBlock
                                  ? AppTheme.error
                                  : testResult!.matchedRules.isNotEmpty
                                      ? AppTheme.warning
                                      : AppTheme.success,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Anomaly score
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: (testResult!.wouldBlock ? AppTheme.error : AppTheme.primary)
                              .withAlpha(20),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            Text(
                              'Anomaly Score: ',
                              style: TextStyle(
                                color: isDark
                                    ? AppTheme.darkTextSecondary
                                    : AppTheme.lightTextSecondary,
                              ),
                            ),
                            Text(
                              '${testResult!.anomalyScore}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 18,
                              ),
                            ),
                            Text(
                              ' / ${ref.read(crsConfigProvider(tenantId)).anomalyThreshold} threshold',
                              style: TextStyle(
                                color: isDark
                                    ? AppTheme.darkTextSecondary
                                    : AppTheme.lightTextSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Matched rules
                      if (testResult!.matchedRules.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Text(
                          'Matched Rules (${testResult!.matchedRules.length})',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        ...testResult!.matchedRules.map((match) {
                          return Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: ListTile(
                              dense: true,
                              leading: _buildSeverityIcon(match.severity),
                              title: Text('Rule ${match.ruleId}'),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(match.message, maxLines: 2, overflow: TextOverflow.ellipsis),
                                  const SizedBox(height: 4),
                                  Wrap(
                                    spacing: 8,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: AppTheme.primary.withAlpha(25),
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          '+${match.scoreDelta}',
                                          style: const TextStyle(fontSize: 11),
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.grey.withAlpha(25),
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          match.category,
                                          style: const TextStyle(fontSize: 11),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (match.matchedData.isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      'Matched: ${match.matchedVariable} = "${match.matchedData.length > 50 ? '${match.matchedData.substring(0, 50)}...' : match.matchedData}"',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontFamily: 'monospace',
                                        color: isDark
                                            ? AppTheme.darkTextSecondary
                                            : AppTheme.lightTextSecondary,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              isThreeLine: true,
                            ),
                          );
                        }),
                      ] else if (testResult!.success) ...[
                        const SizedBox(height: 16),
                        Center(
                          child: Column(
                            children: [
                              Icon(Icons.check_circle_outline,
                                  size: 48, color: AppTheme.success),
                              const SizedBox(height: 8),
                              Text(
                                'No rules matched',
                                style: TextStyle(color: AppTheme.success),
                              ),
                            ],
                          ),
                        ),
                      ],

                      // Error display
                      if (testResult!.error != null) ...[
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppTheme.error.withAlpha(20),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.error_outline, color: AppTheme.error),
                              const SizedBox(width: 12),
                              Expanded(child: Text(testResult!.error!)),
                            ],
                          ),
                        ),
                      ],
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
            ],
          );
        },
      ),
    );
  }

  Widget _buildPathWhitelistCard(String tenantId, bool isDark, CrsConfigState state) {
    final whitelistController = TextEditingController();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.verified_user_outlined,
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
                const SizedBox(width: 12),
                Text(
                  'Path Whitelist',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                if (state.whitelist.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppTheme.success.withAlpha(25),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${state.whitelist.length} path${state.whitelist.length == 1 ? '' : 's'}',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.success,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Requests matching these paths bypass WAF evaluation entirely.',
              style: TextStyle(
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 16),

            // Add path input
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: whitelistController,
                    decoration: const InputDecoration(
                      hintText: '/api/webhooks/*',
                      labelText: 'Path pattern',
                      helperText: 'Use * for wildcards (e.g., /api/internal/*)',
                      prefixIcon: Icon(Icons.link, size: 20),
                    ),
                    onSubmitted: (value) {
                      if (value.isNotEmpty) {
                        ref.read(crsConfigProvider(tenantId).notifier).addWhitelist(value);
                        whitelistController.clear();
                      }
                    },
                  ),
                ),
                const SizedBox(width: 12),
                ElevatedButton.icon(
                  onPressed: () {
                    final path = whitelistController.text.trim();
                    if (path.isNotEmpty) {
                      ref.read(crsConfigProvider(tenantId).notifier).addWhitelist(path);
                      whitelistController.clear();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Path "$path" added to whitelist')),
                      );
                    }
                  },
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add'),
                ),
              ],
            ),

            // Current whitelist entries
            if (state.whitelist.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Divider(),
              const SizedBox(height: 8),
              ...state.whitelist.map((path) {
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.success.withAlpha(25),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.check_circle_outline,
                      color: AppTheme.success, size: 18),
                  ),
                  title: Text(
                    path,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                    ),
                  ),
                  subtitle: Text(
                    'WAF bypassed for this path',
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                    ),
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline, size: 18),
                    color: AppTheme.error,
                    tooltip: 'Remove from whitelist',
                    onPressed: () {
                      ref.read(crsConfigProvider(tenantId).notifier).removeWhitelist(path);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Path "$path" removed from whitelist'),
                          action: SnackBarAction(
                            label: 'Undo',
                            onPressed: () {
                              ref.read(crsConfigProvider(tenantId).notifier).addWhitelist(path);
                            },
                          ),
                        ),
                      );
                    },
                  ),
                );
              }),
            ],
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
                    .addExclusion(block.ruleId, block.category);
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Rule ${block.ruleId} disabled'),
                    action: SnackBarAction(
                      label: 'Undo',
                      onPressed: () {
                        ref
                            .read(crsConfigProvider(tenantId).notifier)
                            .removeExclusion(block.ruleId, block.category);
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
                    .removeExclusion(block.ruleId, block.category);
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

  // ==================== CRS Auto-Block Card ====================

  Widget _buildCrsAutoBlockCard(String tenantId, bool isDark, CrsConfigState state) {
    final config = state.autoBlockConfig;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.deepPurple.withAlpha(25),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Icon(Icons.auto_fix_high, color: Colors.deepPurple, size: 16),
                ),
                const SizedBox(width: 8),
                Text(
                  'WAF Auto-Block',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                // Mode selector: Off / Warn / Block
                _buildCrsAutoBlockModeSelector(tenantId, config, isDark),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              config.isWarnMode
                  ? 'Monitoring mode: see what would be blocked without blocking.'
                  : 'Automatically block IPs that exceed the WAF violation threshold.',
              style: TextStyle(
                fontSize: 11,
                color: config.isWarnMode
                    ? Colors.amber
                    : (isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary),
              ),
            ),
            const SizedBox(height: 12),
            // Threshold setting
            Row(
              children: [
                Icon(Icons.tune, size: 14, color: isDark ? Colors.white54 : Colors.black54),
                const SizedBox(width: 6),
                Text(
                  'Threshold:',
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? Colors.white70 : Colors.black87,
                  ),
                ),
                const Spacer(),
                _buildCrsThresholdDropdown(tenantId, config, isDark),
              ],
            ),
            const SizedBox(height: 8),
            // Duration setting
            Row(
              children: [
                Icon(Icons.timer, size: 14, color: isDark ? Colors.white54 : Colors.black54),
                const SizedBox(width: 6),
                Text(
                  'Duration:',
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? Colors.white70 : Colors.black87,
                  ),
                ),
                const Spacer(),
                _buildCrsDurationDropdown(tenantId, config, isDark),
              ],
            ),
            const SizedBox(height: 12),
            // Reset counts button
            OutlinedButton.icon(
              onPressed: () => _showCrsResetCountsDialog(context, tenantId),
              icon: const Icon(Icons.restart_alt, size: 16),
              label: const Text('Reset WAF Block Counts'),
              style: OutlinedButton.styleFrom(
                foregroundColor: isDark ? Colors.deepPurple[200] : Colors.deepPurple,
                side: BorderSide(color: isDark ? Colors.deepPurple[300]! : Colors.deepPurple.withAlpha(180)),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCrsAutoBlockModeSelector(String tenantId, CrsAutoBlockConfig config, bool isDark) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? Colors.white10 : Colors.grey[200],
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildCrsModeButton(tenantId, config, CrsAutoBlockMode.off, 'Off', Colors.grey, isDark),
          _buildCrsModeButton(tenantId, config, CrsAutoBlockMode.warn, 'Warn', Colors.amber, isDark),
          _buildCrsModeButton(tenantId, config, CrsAutoBlockMode.block, 'Block', Colors.red, isDark),
        ],
      ),
    );
  }

  Widget _buildCrsModeButton(
    String tenantId,
    CrsAutoBlockConfig config,
    CrsAutoBlockMode mode,
    String label,
    Color color,
    bool isDark,
  ) {
    final isSelected = config.mode == mode;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () async {
          if (!isSelected) {
            await ref
                .read(crsConfigProvider(tenantId).notifier)
                .updateAutoBlockConfig(config.copyWith(mode: mode));
          }
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: isSelected ? color.withAlpha(isDark ? 80 : 60) : Colors.transparent,
            borderRadius: BorderRadius.circular(5),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              color: isSelected ? color : (isDark ? Colors.white60 : Colors.black54),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCrsThresholdDropdown(String tenantId, CrsAutoBlockConfig config, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: isDark ? Colors.white10 : Colors.grey[100],
        borderRadius: BorderRadius.circular(6),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: _getCrsThresholdPresetValue(config.threshold),
          isDense: true,
          style: TextStyle(fontSize: 12, color: isDark ? Colors.white : Colors.black87),
          items: const [
            DropdownMenuItem(value: 3, child: Text('Strict (3)')),
            DropdownMenuItem(value: 5, child: Text('Moderate (5)')),
            DropdownMenuItem(value: 10, child: Text('Permissive (10)')),
            DropdownMenuItem(value: 25, child: Text('Very Permissive (25)')),
          ],
          onChanged: (value) async {
            if (value != null) {
              await ref
                  .read(crsConfigProvider(tenantId).notifier)
                  .updateAutoBlockConfig(config.copyWith(threshold: value));
            }
          },
        ),
      ),
    );
  }

  int _getCrsThresholdPresetValue(int threshold) {
    if (threshold <= 3) return 3;
    if (threshold <= 5) return 5;
    if (threshold <= 10) return 10;
    return 25;
  }

  Widget _buildCrsDurationDropdown(String tenantId, CrsAutoBlockConfig config, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: isDark ? Colors.white10 : Colors.grey[100],
        borderRadius: BorderRadius.circular(6),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: _getCrsDurationPresetValue(config.durationHours),
          isDense: true,
          style: TextStyle(fontSize: 12, color: isDark ? Colors.white : Colors.black87),
          items: const [
            DropdownMenuItem(value: 1, child: Text('1 hour')),
            DropdownMenuItem(value: 6, child: Text('6 hours')),
            DropdownMenuItem(value: 24, child: Text('1 day')),
            DropdownMenuItem(value: 168, child: Text('7 days')),
            DropdownMenuItem(value: 720, child: Text('30 days')),
          ],
          onChanged: (value) async {
            if (value != null) {
              await ref
                  .read(crsConfigProvider(tenantId).notifier)
                  .updateAutoBlockConfig(config.copyWith(durationHours: value));
            }
          },
        ),
      ),
    );
  }

  int _getCrsDurationPresetValue(int durationHours) {
    if (durationHours <= 1) return 1;
    if (durationHours <= 6) return 6;
    if (durationHours <= 24) return 24;
    if (durationHours <= 168) return 168;
    return 720;
  }

  Future<void> _showCrsResetCountsDialog(BuildContext context, String tenantId) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset WAF Block Counts?'),
        content: const Text(
          'This will reset all WAF block counts for all IPs. '
          'IPs that were auto-blocked will remain blocked until their duration expires.\n\n'
          'Are you sure you want to continue?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.deepPurple),
            child: const Text('Reset'),
          ),
        ],
      ),
    );

    if (result == true) {
      await ref.read(crsConfigProvider(tenantId).notifier).resetAutoBlockCounts();
    }
  }
}
