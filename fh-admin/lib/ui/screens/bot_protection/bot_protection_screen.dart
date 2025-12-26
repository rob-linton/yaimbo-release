import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../providers/auth_provider.dart';
import '../../../providers/bot_protection_provider.dart';
import '../../../providers/tenant_provider.dart';
import '../../theme/app_theme.dart';

class BotProtectionScreen extends ConsumerStatefulWidget {
  const BotProtectionScreen({super.key});

  @override
  ConsumerState<BotProtectionScreen> createState() => _BotProtectionScreenState();
}

class _BotProtectionScreenState extends ConsumerState<BotProtectionScreen> {
  String? _selectedTenantId;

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

    return Container(
      padding: const EdgeInsets.all(16),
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
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        category.name,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: category.enabled
                              ? AppTheme.primary
                              : (isDark ? Colors.white70 : Colors.black87),
                        ),
                      ),
                    ),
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
                  ],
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
          // Pattern count
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (category.uaPatterns.isNotEmpty)
                _buildPatternBadge('UA', category.uaPatterns.length, Colors.amber, isDark),
              if (category.pathPatterns.isNotEmpty)
                _buildPatternBadge('Path', category.pathPatterns.length, Colors.blue, isDark),
              if (category.headerRules.isNotEmpty)
                _buildPatternBadge('Header', category.headerRules.length, Colors.cyan, isDark),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPatternBadge(String label, int count, Color color, bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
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
                Text(
                  'Whitelist',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.add, size: 18),
                  onPressed: () => _showAddWhitelistDialog(context, tenantId),
                  tooltip: 'Add exception',
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (state.whitelist.isEmpty)
              Text(
                'No exceptions configured',
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? Colors.white38 : Colors.black38,
                ),
              )
            else
              ...state.whitelist.map((entry) {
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
              'Whitelist Entries',
              '${state.whitelist.length}',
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

  String _formatNumber(int number) {
    if (number >= 1000000) {
      return '${(number / 1000000).toStringAsFixed(1)}M';
    } else if (number >= 1000) {
      return '${(number / 1000).toStringAsFixed(1)}K';
    }
    return '$number';
  }

  Future<void> _showAddWhitelistDialog(BuildContext context, String tenantId) async {
    final typeController = TextEditingController(text: 'ip');
    final patternController = TextEditingController();

    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add Whitelist Exception'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              initialValue: 'ip',
              decoration: const InputDecoration(
                labelText: 'Type',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: 'ip', child: Text('IP Address')),
                DropdownMenuItem(value: 'path', child: Text('Path')),
                DropdownMenuItem(value: 'ua', child: Text('User-Agent')),
              ],
              onChanged: (value) {
                typeController.text = value ?? 'ip';
              },
            ),
            const SizedBox(height: 16),
            TextField(
              controller: patternController,
              decoration: const InputDecoration(
                labelText: 'Pattern',
                hintText: 'e.g., 192.168.1.1 or /api/health',
                border: OutlineInputBorder(),
              ),
              autofocus: true,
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
