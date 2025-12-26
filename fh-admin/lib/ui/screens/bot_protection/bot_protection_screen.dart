import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../providers/auth_provider.dart';
import '../../../providers/bot_protection_provider.dart';
import '../../../providers/tenant_provider.dart';
import '../../theme/app_theme.dart';
import 'category_details.dart';

class BotProtectionScreen extends ConsumerStatefulWidget {
  const BotProtectionScreen({super.key});

  @override
  ConsumerState<BotProtectionScreen> createState() => _BotProtectionScreenState();
}

class _BotProtectionScreenState extends ConsumerState<BotProtectionScreen> {
  String? _selectedTenantId;
  final Set<String> _expandedCategories = {};

  void _toggleExpanded(String categoryId) {
    setState(() {
      if (_expandedCategories.contains(categoryId)) {
        _expandedCategories.remove(categoryId);
      } else {
        _expandedCategories.add(categoryId);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final authState = ref.read(authProvider);
      if (authState.isSuperAdmin) {
        ref.read(tenantListProvider.notifier).loadTenants();
      } else if (authState.tenantId != null) {
        setState(() => _selectedTenantId = authState.tenantId);
        ref.read(botProtectionProvider(authState.tenantId!).notifier).load();
      }
    });
  }

  void _onTenantChanged(String? tenantId) {
    setState(() => _selectedTenantId = tenantId);
    if (tenantId != null) {
      ref.read(botProtectionProvider(tenantId).notifier).load();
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
                      'Bot Protection',
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Automatically block malicious bots using signature-based detection',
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
                    ref.read(botProtectionProvider(_selectedTenantId!).notifier).load();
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
            Expanded(
              child: _buildMainContent(_selectedTenantId!, isDark),
            ),
        ],
      ),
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
            Icons.security_outlined,
            size: 64,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
          const SizedBox(height: 16),
          Text(
            'Select a tenant to configure bot protection',
            style: TextStyle(
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMainContent(String tenantId, bool isDark) {
    final state = ref.watch(botProtectionProvider(tenantId));

    if (state.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (state.error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, color: AppTheme.error, size: 48),
            const SizedBox(height: 16),
            Text('Error: ${state.error}'),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () {
                ref.read(botProtectionProvider(tenantId).notifier).load();
              },
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Categories section (main)
        Expanded(
          flex: 3,
          child: _buildCategoriesSection(tenantId, state, isDark),
        ),
        const SizedBox(width: 16),
        // Sidebar
        SizedBox(
          width: 320,
          child: Column(
            children: [
              // Recent blocks
              Expanded(
                child: _buildRecentBlocksPanel(state, isDark),
              ),
              const SizedBox(height: 16),
              // Auto-block settings
              _buildAutoBlockSettingsCard(tenantId, state, isDark),
              const SizedBox(height: 16),
              // Whitelist
              _buildWhitelistPanel(tenantId, state, isDark),
              const SizedBox(height: 16),
              // Stats
              _buildStatsPanel(state, isDark),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCategoriesSection(String tenantId, BotProtectionState state, bool isDark) {
    if (state.categories.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(40),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.warning_amber,
                  size: 48,
                  color: Colors.orange,
                ),
                const SizedBox(height: 16),
                Text(
                  'No Bot Protection Signatures Found',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Run the init-bot-signatures.sh script to populate the signature database.',
                  style: TextStyle(
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white10 : Colors.grey[100],
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    './fh-admin/scripts/init-bot-signatures.sh',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      color: AppTheme.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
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
                    color: AppTheme.primary.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(Icons.shield, color: AppTheme.primary, size: 20),
                ),
                const SizedBox(width: 12),
                Text(
                  'Protection Categories',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                // Help badge with legend
                InkWell(
                  onTap: () => _showBadgeLegend(context, isDark),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: (isDark ? Colors.white : Colors.black).withAlpha(15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.help_outline,
                          size: 14,
                          color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Badge legend',
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                // Stats badge
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppTheme.success.withAlpha(25),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    '${state.enabledCategories.length}/${state.categories.length} enabled',
                    style: TextStyle(
                      color: AppTheme.success,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Toggle categories to enable/disable automatic blocking of matching requests.',
              style: TextStyle(
                fontSize: 13,
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: ListView.separated(
                itemCount: state.categories.length,
                separatorBuilder: (_, __) => const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  final category = state.categories[index];
                  return _buildCategoryCard(tenantId, category, isDark);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryCard(String tenantId, BotCategory category, bool isDark) {
    final performanceColor = _getPerformanceColor(category.performance);
    final performanceIcon = _getPerformanceIcon(category.performance);
    final isExpanded = _expandedCategories.contains(category.id);
    final details = categoryDetails[category.id];

    return Container(
      decoration: BoxDecoration(
        color: category.enabled
            ? AppTheme.primary.withAlpha(isDark ? 20 : 10)
            : (isDark ? Colors.white.withAlpha(5) : Colors.grey[50]),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: category.enabled
              ? AppTheme.primary.withAlpha(100)
              : (isDark ? Colors.white12 : Colors.grey[300]!),
        ),
      ),
      child: Column(
        children: [
          // Main row content
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                // Toggle
                Switch(
                  value: category.enabled,
                  onChanged: (enabled) async {
                    await ref
                        .read(botProtectionProvider(tenantId).notifier)
                        .toggleCategory(category.id, enabled);
                  },
                  activeTrackColor: AppTheme.primary.withAlpha(100),
                  activeThumbColor: AppTheme.primary,
                ),
                const SizedBox(width: 12),
                // Info
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        category.name,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: category.enabled
                              ? AppTheme.primary
                              : (isDark ? Colors.white70 : Colors.black87),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        category.description,
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                        ),
                      ),
                      if (category.enabled && category.blockCount > 0) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Icon(Icons.block, size: 14, color: AppTheme.error),
                            const SizedBox(width: 4),
                            Text(
                              '${_formatNumber(category.blockCount)} blocked',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: AppTheme.error,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                // Badges row - all on one line
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Performance badge
                    Tooltip(
                      message: _getPerformanceTooltip(category.performance),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: performanceColor.withAlpha(25),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(performanceIcon, size: 12, color: performanceColor),
                            const SizedBox(width: 4),
                            Text(
                              category.performance,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: performanceColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    // Pattern count badges
                    if (category.uaPatterns.isNotEmpty)
                      _buildPatternBadgeInline('UA', category.uaPatterns.length, Colors.amber, isDark),
                    if (category.pathPatterns.isNotEmpty)
                      _buildPatternBadgeInline('Path', category.pathPatterns.length, Colors.blue, isDark),
                    if (category.headerRules.isNotEmpty)
                      _buildPatternBadgeInline('Header', category.headerRules.length, Colors.cyan, isDark),
                  ],
                ),
                // Expand/collapse button
                if (details != null) ...[
                  const SizedBox(width: 8),
                  IconButton(
                    icon: Icon(
                      isExpanded ? Icons.expand_less : Icons.expand_more,
                      color: isDark ? Colors.white54 : Colors.black45,
                    ),
                    onPressed: () => _toggleExpanded(category.id),
                    tooltip: isExpanded ? 'Show less' : 'Show details',
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ],
            ),
          ),
          // Expandable detail section
          AnimatedCrossFade(
            firstChild: const SizedBox.shrink(),
            secondChild: _buildExpandedDetails(category, details, isDark),
            crossFadeState: isExpanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            duration: const Duration(milliseconds: 200),
          ),
        ],
      ),
    );
  }

  Widget _buildPatternBadgeInline(String label, int count, Color color, bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: color.withAlpha(isDark ? 40 : 25),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          '$count $label',
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w500,
            color: color,
          ),
        ),
      ),
    );
  }

  Widget _buildExpandedDetails(
    BotCategory category,
    CategoryDetailInfo? details,
    bool isDark,
  ) {
    if (details == null) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      decoration: BoxDecoration(
        color: (isDark ? Colors.white : Colors.black).withAlpha(5),
        border: Border(
          top: BorderSide(
            color: (isDark ? Colors.white : Colors.black).withAlpha(10),
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),

          // What it protects against
          _buildDetailSection(
            'What this protects against',
            details.detailedDescription,
            Icons.shield,
            AppTheme.primary,
            isDark,
          ),

          const SizedBox(height: 12),

          // Risks
          _buildDetailSection(
            'Risks if unprotected',
            details.risks,
            Icons.warning_amber,
            Colors.orange,
            isDark,
          ),

          const SizedBox(height: 12),

          // Vulnerable apps
          _buildVulnerableAppsSection(details.vulnerableApps, isDark),

          // Example attacks (optional, if data exists)
          if (details.exampleAttacks.isNotEmpty) ...[
            const SizedBox(height: 12),
            _buildExampleAttacksSection(details.exampleAttacks, isDark),
          ],

          // Pattern preview - show actual patterns from the category
          const SizedBox(height: 12),
          _buildPatternPreview(category, isDark),
        ],
      ),
    );
  }

  Widget _buildDetailSection(
    String title,
    String content,
    IconData icon,
    Color color,
    bool isDark,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 8),
            Text(
              title,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
                color: color,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          content.trim(),
          style: TextStyle(
            fontSize: 12,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            height: 1.5,
          ),
        ),
      ],
    );
  }

  Widget _buildVulnerableAppsSection(List<String> apps, bool isDark) {
    final blueColor = isDark ? Colors.blue.shade300 : Colors.blue.shade700;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.apps, size: 16, color: blueColor),
            const SizedBox(width: 8),
            Text(
              'Commonly affected apps',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
                color: blueColor,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: apps.map((app) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.blue.withAlpha(isDark ? 40 : 20),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              app,
              style: TextStyle(
                fontSize: 11,
                color: blueColor,
              ),
            ),
          )).toList(),
        ),
      ],
    );
  }

  Widget _buildExampleAttacksSection(List<String> attacks, bool isDark) {
    final redColor = isDark ? Colors.red.shade300 : Colors.red.shade700;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.pest_control, size: 16, color: redColor),
            const SizedBox(width: 8),
            Text(
              'Example attack patterns',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
                color: redColor,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: attacks.map((attack) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.red.withAlpha(isDark ? 40 : 20),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              attack,
              style: TextStyle(
                fontSize: 11,
                fontFamily: 'monospace',
                color: redColor,
              ),
            ),
          )).toList(),
        ),
      ],
    );
  }

  Widget _buildPatternPreview(BotCategory category, bool isDark) {
    // Collect patterns to show
    final patterns = <String, List<String>>{};

    if (category.uaPatterns.isNotEmpty) {
      patterns['User-Agent patterns'] = category.uaPatterns;
    }
    if (category.pathPatterns.isNotEmpty) {
      patterns['Path patterns'] = category.pathPatterns;
    }
    if (category.headerRules.isNotEmpty) {
      patterns['Header rules'] = category.headerRules;
    }

    if (patterns.isEmpty) return const SizedBox.shrink();

    final purpleColor = isDark ? Colors.purple.shade300 : Colors.purple.shade700;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.code, size: 16, color: purpleColor),
            const SizedBox(width: 8),
            Text(
              'Detection patterns',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
                color: purpleColor,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ...patterns.entries.map((e) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                e.key,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: isDark ? Colors.white70 : Colors.black54,
                ),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: e.value.map((pattern) => Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.purple.withAlpha(isDark ? 35 : 15),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    pattern,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      color: isDark ? Colors.purple.shade200 : Colors.purple.shade900,
                    ),
                  ),
                )).toList(),
              ),
            ],
          ),
        )),
      ],
    );
  }

  Color _getPerformanceColor(String performance) {
    switch (performance.toLowerCase()) {
      case 'low':
        return Colors.green;
      case 'medium':
        return Colors.orange;
      case 'high':
        return Colors.red;
      default:
        return Colors.grey;
    }
  }

  IconData _getPerformanceIcon(String performance) {
    switch (performance.toLowerCase()) {
      case 'low':
        return Icons.bolt;
      case 'medium':
        return Icons.warning_amber;
      case 'high':
        return Icons.speed;
      default:
        return Icons.help;
    }
  }

  String _getPerformanceTooltip(String performance) {
    switch (performance.toLowerCase()) {
      case 'low':
        return 'Low impact: Simple string matches, <1μs per request';
      case 'medium':
        return 'Medium impact: Multiple pattern matches, 1-10μs per request';
      case 'high':
        return 'High impact: Complex regex or header checks, 10-50μs per request';
      default:
        return 'Unknown performance impact';
    }
  }

  void _showBadgeLegend(BuildContext context, bool isDark) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.help_outline, color: AppTheme.primary),
            const SizedBox(width: 8),
            const Text('Badge Legend'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Performance section
            Text(
              'Performance Impact',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white : Colors.black87,
              ),
            ),
            const SizedBox(height: 8),
            _buildLegendItem(Icons.bolt, 'low', Colors.green, 'Simple matches, <1μs/request'),
            _buildLegendItem(Icons.warning, 'medium', Colors.orange, 'Pattern matching, 1-10μs/request'),
            _buildLegendItem(Icons.error, 'high', Colors.red, 'Complex checks, 10-50μs/request'),
            const SizedBox(height: 16),
            // Pattern types section
            Text(
              'Pattern Types',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white : Colors.black87,
              ),
            ),
            const SizedBox(height: 8),
            _buildLegendBadge('UA', Colors.amber, 'User-Agent patterns to match'),
            _buildLegendBadge('Path', Colors.blue, 'URL path patterns to match'),
            _buildLegendBadge('Header', Colors.cyan, 'HTTP header rules to check'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _buildLegendItem(IconData icon, String label, Color color, String description) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: color.withAlpha(25),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 12, color: color),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: color),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              description,
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLegendBadge(String label, Color color, String description) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: color.withAlpha(40),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              '5 $label',
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w500, color: color),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              description,
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecentBlocksPanel(BotProtectionState state, bool isDark) {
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
                    color: AppTheme.error.withAlpha(25),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Icon(Icons.block, color: AppTheme.error, size: 16),
                ),
                const SizedBox(width: 8),
                Text(
                  'Recent Blocks',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white12 : Colors.black12,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${state.recentBlocks.length}',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (state.recentBlocks.isEmpty)
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.check_circle_outline,
                        size: 32,
                        color: isDark ? Colors.white24 : Colors.black26,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'No recent blocks',
                        style: TextStyle(
                          color: isDark ? Colors.white38 : Colors.black38,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              Expanded(
                child: ListView.separated(
                  itemCount: state.recentBlocks.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final block = state.recentBlocks[index];
                    return _buildBlockEntry(block, isDark);
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBlockEntry(BotBlockEntry block, bool isDark) {
    final timeFormat = DateFormat('HH:mm:ss');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                timeFormat.format(block.timestamp),
                style: TextStyle(
                  fontSize: 11,
                  fontFamily: 'monospace',
                  color: isDark ? Colors.white54 : Colors.black54,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  block.ip,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    fontFamily: 'monospace',
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withAlpha(25),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  block.category,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                    color: AppTheme.primary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  block.path,
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark ? Colors.white38 : Colors.black38,
                    fontFamily: 'monospace',
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildWhitelistPanel(String tenantId, BotProtectionState state, bool isDark) {
    // Filter out IP entries - those are now managed globally via Block Rules
    final botProtectionWhitelist = state.whitelist
        .where((e) => !e.startsWith('ip:'))
        .toList();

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
                    color: AppTheme.success.withAlpha(25),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Icon(Icons.verified_user, color: AppTheme.success, size: 16),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Bot Bypass Rules',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.add, size: 18),
                  onPressed: () => _showAddWhitelistDialog(context, tenantId),
                  tooltip: 'Add path or user-agent exception',
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 4),
            // Info about IP whitelisting moved to Block Rules
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.blue.withAlpha(isDark ? 30 : 15),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: Colors.blue.withAlpha(50)),
              ),
              child: Row(
                children: [
                  Icon(Icons.info_outline, size: 14, color: Colors.blue),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'IP whitelisting is now in Block Rules',
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.blue,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            if (botProtectionWhitelist.isEmpty)
              Text(
                'No path or user-agent exceptions',
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? Colors.white38 : Colors.black38,
                ),
              )
            else
              ...botProtectionWhitelist.map((entry) {
                final parts = entry.split(':');
                final type = parts.isNotEmpty ? parts[0] : '';
                final pattern = parts.length > 1 ? parts.sublist(1).join(':') : '';
                return Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: _getWhitelistTypeColor(type).withAlpha(25),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          type.toUpperCase(),
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                            color: _getWhitelistTypeColor(type),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          pattern,
                          style: TextStyle(
                            fontSize: 12,
                            fontFamily: 'monospace',
                            color: isDark ? Colors.white70 : Colors.black87,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.close, size: 14, color: Colors.grey),
                        onPressed: () async {
                          await ref
                              .read(botProtectionProvider(tenantId).notifier)
                              .removeWhitelist(entry);
                        },
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        visualDensity: VisualDensity.compact,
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

  Color _getWhitelistTypeColor(String type) {
    switch (type.toLowerCase()) {
      case 'ip':
        return Colors.red;
      case 'path':
        return Colors.blue;
      case 'ua':
        return Colors.amber;
      default:
        return Colors.grey;
    }
  }

  Widget _buildStatsPanel(BotProtectionState state, bool isDark) {
    // Count only path and UA bypass rules (not IP, which is now global)
    final bypassRuleCount = state.whitelist
        .where((e) => !e.startsWith('ip:'))
        .length;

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
                    color: Colors.purple.withAlpha(25),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Icon(Icons.analytics, color: Colors.purple, size: 16),
                ),
                const SizedBox(width: 8),
                Text(
                  'Statistics',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _buildStatRow(
              'Total Blocks',
              _formatNumber(state.totalBlocks),
              Icons.block,
              AppTheme.error,
              isDark,
            ),
            const SizedBox(height: 8),
            _buildStatRow(
              'Categories Active',
              '${state.enabledCategories.length}',
              Icons.category,
              AppTheme.primary,
              isDark,
            ),
            const SizedBox(height: 8),
            _buildStatRow(
              'Bypass Rules',
              '$bypassRuleCount',
              Icons.verified_user,
              AppTheme.success,
              isDark,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatRow(String label, String value, IconData icon, Color color, bool isDark) {
    return Row(
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 8),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: isDark ? Colors.white54 : Colors.black54,
          ),
        ),
        const Spacer(),
        Text(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.bold,
            color: isDark ? Colors.white : Colors.black87,
          ),
        ),
      ],
    );
  }

  Widget _buildAutoBlockSettingsCard(String tenantId, BotProtectionState state, bool isDark) {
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
                    color: Colors.orange.withAlpha(25),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Icon(Icons.auto_fix_high, color: Colors.orange, size: 16),
                ),
                const SizedBox(width: 8),
                Text(
                  'Auto-Block',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                // Mode selector: Off / Warn / Block
                _buildModeSelector(tenantId, config, isDark),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              config.isWarnMode
                  ? 'Monitoring mode: see what would be blocked without blocking.'
                  : 'Automatically block IPs that exceed the bot block threshold.',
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
                _buildThresholdDropdown(tenantId, config, isDark),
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
                _buildDurationDropdown(tenantId, config, isDark),
              ],
            ),
            const SizedBox(height: 12),
            // Reset counts button
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _showResetCountsDialog(context, tenantId),
                icon: const Icon(Icons.restart_alt, size: 16),
                label: const Text('Reset Block Counts'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.orange,
                  side: BorderSide(color: Colors.orange.withAlpha(100)),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModeSelector(String tenantId, AutoBlockConfig config, bool isDark) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? Colors.white10 : Colors.grey[200],
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildModeButton(
            tenantId,
            config,
            AutoBlockMode.off,
            'Off',
            Colors.grey,
            isDark,
          ),
          _buildModeButton(
            tenantId,
            config,
            AutoBlockMode.warn,
            'Warn',
            Colors.amber,
            isDark,
          ),
          _buildModeButton(
            tenantId,
            config,
            AutoBlockMode.block,
            'Block',
            Colors.deepOrange,
            isDark,
          ),
        ],
      ),
    );
  }

  Widget _buildModeButton(
    String tenantId,
    AutoBlockConfig config,
    AutoBlockMode mode,
    String label,
    Color color,
    bool isDark,
  ) {
    final isSelected = config.mode == mode;
    return GestureDetector(
      onTap: () async {
        if (!isSelected) {
          await ref
              .read(botProtectionProvider(tenantId).notifier)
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
            color: isSelected ? color : (isDark ? Colors.white54 : Colors.black54),
          ),
        ),
      ),
    );
  }

  Widget _buildThresholdDropdown(String tenantId, AutoBlockConfig config, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: isDark ? Colors.white10 : Colors.grey[100],
        borderRadius: BorderRadius.circular(6),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: _getThresholdPresetValue(config.threshold),
          isDense: true,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: isDark ? Colors.white : Colors.black87,
          ),
          items: const [
            DropdownMenuItem(value: 10, child: Text('Strict (10)')),
            DropdownMenuItem(value: 25, child: Text('Moderate (25)')),
            DropdownMenuItem(value: 50, child: Text('Permissive (50)')),
            DropdownMenuItem(value: 100, child: Text('Very Permissive (100)')),
          ],
          onChanged: (value) async {
            if (value != null) {
              await ref
                  .read(botProtectionProvider(tenantId).notifier)
                  .updateAutoBlockConfig(config.copyWith(threshold: value));
            }
          },
        ),
      ),
    );
  }

  int _getThresholdPresetValue(int threshold) {
    // Map custom thresholds to nearest preset
    if (threshold <= 10) return 10;
    if (threshold <= 25) return 25;
    if (threshold <= 50) return 50;
    return 100;
  }

  Widget _buildDurationDropdown(String tenantId, AutoBlockConfig config, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: isDark ? Colors.white10 : Colors.grey[100],
        borderRadius: BorderRadius.circular(6),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: _getDurationPresetValue(config.durationHours),
          isDense: true,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: isDark ? Colors.white : Colors.black87,
          ),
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
                  .read(botProtectionProvider(tenantId).notifier)
                  .updateAutoBlockConfig(config.copyWith(durationHours: value));
            }
          },
        ),
      ),
    );
  }

  int _getDurationPresetValue(int durationHours) {
    // Map custom durations to nearest preset
    if (durationHours <= 1) return 1;
    if (durationHours <= 6) return 6;
    if (durationHours <= 24) return 24;
    if (durationHours <= 168) return 168;
    return 720;
  }

  Future<void> _showResetCountsDialog(BuildContext context, String tenantId) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset Block Counts'),
        content: const Text(
          'This will reset all bot block counts for all IPs. '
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
            style: FilledButton.styleFrom(backgroundColor: Colors.orange),
            child: const Text('Reset Counts'),
          ),
        ],
      ),
    );

    if (result == true) {
      await ref.read(botProtectionProvider(tenantId).notifier).resetAutoBlockCounts();
    }
  }

  String _formatNumber(int number) {
    if (number >= 1000000) {
      return '${(number / 1000000).toStringAsFixed(1)}M';
    } else if (number >= 1000) {
      return '${(number / 1000).toStringAsFixed(1)}K';
    }
    return '$number';
  }

  Future<void> _showAddWhitelistDialog(BuildContext context, String tenantId) async {
    final typeController = TextEditingController(text: 'path');
    final patternController = TextEditingController();

    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add Bot Bypass Rule'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              initialValue: 'path',
              decoration: const InputDecoration(
                labelText: 'Type',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: 'path', child: Text('Path')),
                DropdownMenuItem(value: 'ua', child: Text('User-Agent')),
              ],
              onChanged: (value) {
                typeController.text = value ?? 'path';
              },
            ),
            const SizedBox(height: 16),
            TextField(
              controller: patternController,
              decoration: const InputDecoration(
                labelText: 'Pattern',
                hintText: 'e.g., /api/health or Googlebot*',
                border: OutlineInputBorder(),
              ),
              autofocus: true,
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.blue.withAlpha(20),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                children: [
                  Icon(Icons.info_outline, size: 14, color: Colors.blue),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'To whitelist IP addresses, use Block Rules.',
                      style: TextStyle(fontSize: 11, color: Colors.blue),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Add'),
          ),
        ],
      ),
    );

    if (result == true && patternController.text.isNotEmpty) {
      await ref
          .read(botProtectionProvider(tenantId).notifier)
          .addWhitelist(typeController.text, patternController.text);
    }
  }
}
