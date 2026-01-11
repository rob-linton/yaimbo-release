import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/attack_provider.dart';
import '../../services/api_service.dart';
import '../widgets/attack_map/attack_map_widget.dart';
import '../widgets/attack_map/map_config.dart';
import 'dev_layout.dart';

/// Developer attack map screen showing real-time attack visualization
class DevAttackMapScreen extends ConsumerStatefulWidget {
  const DevAttackMapScreen({super.key});

  @override
  ConsumerState<DevAttackMapScreen> createState() => _DevAttackMapScreenState();
}

class _DevAttackMapScreenState extends ConsumerState<DevAttackMapScreen> {
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    // Load data on mount
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(devAttackStateProvider.notifier).loadAll();
    });
    // Auto-refresh every 30 seconds
    _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      ref.read(devAttackStateProvider.notifier).loadMapData();
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(devAttackStateProvider);
    final theme = Theme.of(context);

    return DevLayout(
      title: 'Attack Map',
      currentPath: '/dev/attacks',
      actions: [
        // Time range selector
        PopupMenuButton<String>(
          initialValue: state.selectedTimeRange,
          tooltip: 'Time Range',
          onSelected: (value) {
            ref.read(devAttackStateProvider.notifier).setTimeRange(value);
          },
          itemBuilder: (context) => attackTimeRanges.entries
              .map((e) => PopupMenuItem(
                    value: e.key,
                    child: Text(e.value),
                  ))
              .toList(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.schedule, size: 18),
                const SizedBox(width: 8),
                Text(attackTimeRanges[state.selectedTimeRange] ?? '24h'),
                const Icon(Icons.arrow_drop_down),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        // Attack type filter
        PopupMenuButton<String?>(
          initialValue: state.selectedAttackType,
          tooltip: 'Attack Type',
          onSelected: (value) {
            ref.read(devAttackStateProvider.notifier).setAttackType(value);
          },
          itemBuilder: (context) => attackTypeFilters.entries
              .map((e) => PopupMenuItem(
                    value: e.key,
                    child: Text(e.value),
                  ))
              .toList(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.filter_alt, size: 18),
                const SizedBox(width: 8),
                Text(attackTypeFilters[state.selectedAttackType] ?? 'All'),
                const Icon(Icons.arrow_drop_down),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        // Refresh button
        IconButton(
          icon: state.isLoading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.refresh),
          onPressed: state.isLoading
              ? null
              : () => ref.read(devAttackStateProvider.notifier).loadAll(),
          tooltip: 'Refresh',
        ),
      ],
      child: Column(
        children: [
          // Stats bar
          if (state.stats != null || state.mapData != null)
            _buildStatsBar(context, state, theme),
          // Error message
          if (state.error != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              color: theme.colorScheme.errorContainer,
              child: Row(
                children: [
                  Icon(Icons.error_outline, color: theme.colorScheme.error),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      state.error!,
                      style: TextStyle(color: theme.colorScheme.onErrorContainer),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () =>
                        ref.read(devAttackStateProvider.notifier).clearError(),
                  ),
                ],
              ),
            ),
          // Map
          Expanded(
            child: state.isLoading && state.mapData == null
                ? const Center(child: CircularProgressIndicator())
                : state.mapData == null
                    ? _buildEmptyState(context, theme)
                    : _buildMapView(context, state, theme),
          ),
        ],
      ),
    );
  }

  Widget _buildStatsBar(BuildContext context, AttackState state, ThemeData theme) {
    final totals = state.mapData?.totals ?? AttackTotals();
    final stats = state.stats;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          bottom: BorderSide(color: theme.colorScheme.outline.withAlpha(50)),
        ),
      ),
      child: Row(
        children: [
          _buildStatItem(
            context,
            'Total Attacks',
            _formatNumber(totals.attacks),
            Icons.warning_amber,
            MapColors.attackOrigin,
          ),
          const SizedBox(width: 24),
          _buildStatItem(
            context,
            'Bot Protection',
            _formatNumber(totals.bot),
            Icons.smart_toy,
            MapColors.botProtection,
          ),
          const SizedBox(width: 24),
          _buildStatItem(
            context,
            'WAF/CRS',
            _formatNumber(totals.waf),
            Icons.shield,
            MapColors.wafCrs,
          ),
          const SizedBox(width: 24),
          _buildStatItem(
            context,
            'DoS Protection',
            _formatNumber(totals.dos),
            Icons.block,
            MapColors.dosProtection,
          ),
          const Spacer(),
          if (stats != null) ...[
            _buildStatItem(
              context,
              'Origins',
              _formatNumber(stats.uniqueOrigins),
              Icons.public,
              theme.colorScheme.primary,
            ),
            const SizedBox(width: 24),
            _buildStatItem(
              context,
              'This Month',
              _formatNumber(stats.attacksThisMonth),
              Icons.calendar_month,
              theme.colorScheme.secondary,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStatItem(
    BuildContext context,
    String label,
    String value,
    IconData icon,
    Color color,
  ) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              value,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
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
            'No Attack Data',
            style: theme.textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            'Attack data will appear here once instances start reporting.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface.withAlpha(150),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMapView(BuildContext context, AttackState state, ThemeData theme) {
    return Stack(
      children: [
        // Interactive world map with attack visualization
        AttackMapWidget(
          mapData: state.mapData,
          selectedAttackType: state.selectedAttackType,
        ),
        // Legend
        Positioned(
          left: 16,
          bottom: 16,
          child: _buildLegend(context, theme),
        ),
        // Top attacking origins list
        Positioned(
          right: 16,
          top: 16,
          bottom: 16,
          width: 280,
          child: _buildOriginsList(context, state, theme),
        ),
      ],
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
          Text(
            'Attack Types',
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          _buildLegendItem(MapColors.botProtection, 'Bot Protection'),
          _buildLegendItem(MapColors.wafCrs, 'WAF/CRS'),
          _buildLegendItem(MapColors.dosProtection, 'DoS Protection'),
          const SizedBox(height: 12),
          Text(
            'Circle size = attack volume',
            style: theme.textTheme.bodySmall?.copyWith(
              fontStyle: FontStyle.italic,
              color: theme.colorScheme.onSurface.withAlpha(150),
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
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Text(label),
        ],
      ),
    );
  }

  Widget _buildOriginsList(BuildContext context, AttackState state, ThemeData theme) {
    final origins = state.mapData?.origins ?? [];
    if (origins.isEmpty) return const SizedBox.shrink();

    // Sort by total attacks descending
    final sortedOrigins = List<AttackOrigin>.from(origins)
      ..sort((a, b) => b.total.compareTo(a.total));

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface.withAlpha(230),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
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
              padding: const EdgeInsets.symmetric(vertical: 4),
              itemCount: sortedOrigins.length.clamp(0, 20),
              itemBuilder: (context, index) {
                final origin = sortedOrigins[index];
                return _buildOriginItem(context, origin, theme, index);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOriginItem(
    BuildContext context,
    AttackOrigin origin,
    ThemeData theme,
    int index,
  ) {
    return ListTile(
      dense: true,
      leading: CircleAvatar(
        radius: 14,
        backgroundColor: theme.colorScheme.primary.withAlpha(50),
        child: Text(
          '${index + 1}',
          style: theme.textTheme.labelSmall?.copyWith(
            fontWeight: FontWeight.bold,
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
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            _formatNumber(origin.total),
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: MapColors.attackOrigin,
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if ((origin.bot ?? 0) > 0)
                _buildMiniStat(Icons.smart_toy, MapColors.botProtection, origin.bot!),
              if ((origin.waf ?? 0) > 0)
                _buildMiniStat(Icons.shield, MapColors.wafCrs, origin.waf!),
              if ((origin.dos ?? 0) > 0)
                _buildMiniStat(Icons.block, MapColors.dosProtection, origin.dos!),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMiniStat(IconData icon, Color color, int count) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 2),
          Text(
            _formatNumber(count),
            style: TextStyle(fontSize: 10, color: color),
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
