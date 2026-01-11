import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/attack_provider.dart';
import '../../services/api_service.dart';
import '../widgets/attack_map/attack_map_widget.dart';
import '../widgets/attack_map/map_config.dart';
import '../widgets/public_layout.dart';

/// Public attack map screen for marketing/demo purposes
/// Shows real-time attack visualization without requiring authentication
class AttackMapScreen extends ConsumerStatefulWidget {
  const AttackMapScreen({super.key});

  @override
  ConsumerState<AttackMapScreen> createState() => _AttackMapScreenState();
}

class _AttackMapScreenState extends ConsumerState<AttackMapScreen> {
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    // Load data on mount
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(publicAttackStateProvider.notifier).loadAll();
    });
    // Auto-refresh every 60 seconds (less frequent for public page)
    _refreshTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      ref.read(publicAttackStateProvider.notifier).loadMapData();
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(publicAttackStateProvider);
    final theme = Theme.of(context);

    return PublicLayout(
      child: Column(
        children: [
          // Hero header
          _buildHeader(context, state, theme),
          // Map and stats
          Expanded(
            child: state.isLoading && state.mapData == null
                ? const Center(child: CircularProgressIndicator())
                : state.mapData == null
                    ? _buildEmptyState(context, theme)
                    : _buildContent(context, state, theme),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context, AttackState state, ThemeData theme) {
    final stats = state.stats;
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 900;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: isWide ? 64 : 24,
        vertical: 32,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            theme.colorScheme.primary.withAlpha(30),
            theme.colorScheme.surface,
          ],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.security,
                size: 32,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 12),
              Text(
                'Live Attack Map',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Real-time visualization of attacks blocked by Yaimbo',
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurface.withAlpha(180),
            ),
          ),
          const SizedBox(height: 24),
          // Stats row
          if (stats != null)
            Wrap(
              spacing: 32,
              runSpacing: 16,
              alignment: WrapAlignment.center,
              children: [
                _buildHeaderStat(
                  context,
                  'Attacks Blocked Today',
                  _formatNumber(stats.attacksToday),
                  Icons.shield,
                  MapColors.city,
                ),
                _buildHeaderStat(
                  context,
                  'This Week',
                  _formatNumber(stats.attacksThisWeek),
                  Icons.trending_up,
                  MapColors.wafCrs,
                ),
                _buildHeaderStat(
                  context,
                  'This Month',
                  _formatNumber(stats.attacksThisMonth),
                  Icons.calendar_month,
                  MapColors.dosProtection,
                ),
                _buildHeaderStat(
                  context,
                  'Attack Origins',
                  _formatNumber(stats.uniqueOrigins),
                  Icons.public,
                  MapColors.botProtection,
                ),
              ],
            ),
          const SizedBox(height: 16),
          // CTA
          ElevatedButton.icon(
            onPressed: () => context.go('/pricing'),
            icon: const Icon(Icons.rocket_launch),
            label: const Text('Protect Your Site'),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeaderStat(
    BuildContext context,
    String label,
    String value,
    IconData icon,
    Color color,
  ) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(10),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withAlpha(30),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                value,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
              Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurface.withAlpha(150),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context, ThemeData theme) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.shield_outlined,
            size: 64,
            color: theme.colorScheme.primary.withAlpha(100),
          ),
          const SizedBox(height: 16),
          Text(
            'Loading Attack Data...',
            style: theme.textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            'Fetching real-time attack data from Yaimbo instances.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface.withAlpha(150),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(BuildContext context, AttackState state, ThemeData theme) {
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 900;

    return Padding(
      padding: EdgeInsets.all(isWide ? 32 : 16),
      child: isWide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Map
                Expanded(
                  flex: 3,
                  child: _buildMapCard(context, state, theme),
                ),
                const SizedBox(width: 24),
                // Sidebar
                SizedBox(
                  width: 320,
                  child: Column(
                    children: [
                      _buildCategoryBreakdown(context, state, theme),
                      const SizedBox(height: 16),
                      Expanded(
                        child: _buildTopOrigins(context, state, theme),
                      ),
                    ],
                  ),
                ),
              ],
            )
          : SingleChildScrollView(
              child: Column(
                children: [
                  SizedBox(
                    height: 400,
                    child: _buildMapCard(context, state, theme),
                  ),
                  const SizedBox(height: 16),
                  _buildCategoryBreakdown(context, state, theme),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 400,
                    child: _buildTopOrigins(context, state, theme),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildMapCard(BuildContext context, AttackState state, ThemeData theme) {
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // Interactive world map
          Positioned.fill(
            child: AttackMapWidget(
              mapData: state.mapData,
              selectedAttackType: null,
            ),
          ),
          // Legend
          Positioned(
            left: 12,
            bottom: 12,
            child: _buildLegend(context, theme),
          ),
          // Time indicator
          Positioned(
            right: 12,
            top: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface.withAlpha(230),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: Colors.green,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Live - Last 24 Hours',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLegend(BuildContext context, ThemeData theme) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface.withAlpha(230),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildLegendItem(MapColors.attackOrigin, 'Attack Origins'),
          _buildLegendItem(MapColors.destination, 'Protected Regions'),
          const SizedBox(height: 4),
          Text(
            'Lines show attack flows',
            style: theme.textTheme.bodySmall?.copyWith(
              fontStyle: FontStyle.italic,
              color: theme.colorScheme.onSurface.withAlpha(150),
              fontSize: 10,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLegendItem(Color color, String label) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(label, style: const TextStyle(fontSize: 11)),
        ],
      ),
    );
  }

  Widget _buildCategoryBreakdown(BuildContext context, AttackState state, ThemeData theme) {
    final totals = state.mapData?.totals ?? AttackTotals();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Protection Breakdown',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 16),
          _buildCategoryRow(
            context,
            'Bot Protection',
            totals.bot,
            totals.attacks,
            MapColors.botProtection,
            Icons.smart_toy,
          ),
          const SizedBox(height: 12),
          _buildCategoryRow(
            context,
            'WAF/CRS Rules',
            totals.waf,
            totals.attacks,
            MapColors.wafCrs,
            Icons.shield,
          ),
          const SizedBox(height: 12),
          _buildCategoryRow(
            context,
            'DoS Protection',
            totals.dos,
            totals.attacks,
            MapColors.dosProtection,
            Icons.block,
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryRow(
    BuildContext context,
    String label,
    int count,
    int total,
    Color color,
    IconData icon,
  ) {
    final theme = Theme.of(context);
    final percentage = total > 0 ? (count / total * 100) : 0.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodyMedium,
              ),
            ),
            Text(
              _formatNumber(count),
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        LinearProgressIndicator(
          value: percentage / 100,
          backgroundColor: color.withAlpha(30),
          valueColor: AlwaysStoppedAnimation(color),
        ),
      ],
    );
  }

  Widget _buildTopOrigins(BuildContext context, AttackState state, ThemeData theme) {
    final origins = state.mapData?.origins ?? [];
    if (origins.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
        ),
        child: Center(
          child: Text(
            'No attack origins to display',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface.withAlpha(150),
            ),
          ),
        ),
      );
    }

    // Sort by total attacks descending
    final sortedOrigins = List<AttackOrigin>.from(origins)
      ..sort((a, b) => b.total.compareTo(a.total));

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'Top Attack Origins',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: sortedOrigins.length.clamp(0, 10),
              itemBuilder: (context, index) {
                final origin = sortedOrigins[index];
                return ListTile(
                  dense: true,
                  leading: CircleAvatar(
                    radius: 14,
                    backgroundColor: MapColors.attackOrigin.withAlpha(30),
                    child: Text(
                      '${index + 1}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: MapColors.attackOrigin,
                      ),
                    ),
                  ),
                  title: Text(
                    origin.city,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  subtitle: Text(
                    origin.country,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurface.withAlpha(150),
                    ),
                  ),
                  trailing: Text(
                    _formatNumber(origin.total),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: MapColors.attackOrigin,
                    ),
                  ),
                );
              },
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
}
