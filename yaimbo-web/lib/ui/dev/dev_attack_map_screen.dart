import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/attack_provider.dart';
import '../../services/api_service.dart';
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
            Colors.red,
          ),
          const SizedBox(width: 24),
          _buildStatItem(
            context,
            'Bot Protection',
            _formatNumber(totals.bot),
            Icons.smart_toy,
            Colors.orange,
          ),
          const SizedBox(width: 24),
          _buildStatItem(
            context,
            'WAF/CRS',
            _formatNumber(totals.waf),
            Icons.shield,
            Colors.blue,
          ),
          const SizedBox(width: 24),
          _buildStatItem(
            context,
            'DoS Protection',
            _formatNumber(totals.dos),
            Icons.block,
            Colors.purple,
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
    return LayoutBuilder(
      builder: (context, constraints) {
        return Stack(
          children: [
            // World map background
            CustomPaint(
              size: Size(constraints.maxWidth, constraints.maxHeight),
              painter: _WorldMapPainter(
                theme: theme,
                mapData: state.mapData!,
                selectedAttackType: state.selectedAttackType,
              ),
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
      },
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
          _buildLegendItem(Colors.orange, 'Bot Protection'),
          _buildLegendItem(Colors.blue, 'WAF/CRS'),
          _buildLegendItem(Colors.purple, 'DoS Protection'),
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
              color: Colors.red,
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if ((origin.bot ?? 0) > 0)
                _buildMiniStat(Icons.smart_toy, Colors.orange, origin.bot!),
              if ((origin.waf ?? 0) > 0)
                _buildMiniStat(Icons.shield, Colors.blue, origin.waf!),
              if ((origin.dos ?? 0) > 0)
                _buildMiniStat(Icons.block, Colors.purple, origin.dos!),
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

/// Custom painter for the world map with attack flows
class _WorldMapPainter extends CustomPainter {
  final ThemeData theme;
  final AttackMapData mapData;
  final String? selectedAttackType;

  _WorldMapPainter({
    required this.theme,
    required this.mapData,
    this.selectedAttackType,
  });

  @override
  void paint(Canvas canvas, Size size) {
    _drawMapBackground(canvas, size);
    _drawAttackFlows(canvas, size);
    _drawOriginCircles(canvas, size);
    _drawDestinationCircles(canvas, size);
  }

  void _drawMapBackground(Canvas canvas, Size size) {
    // Draw a simple world map outline using equirectangular projection
    final paint = Paint()
      ..color = theme.colorScheme.outline.withAlpha(30)
      ..style = PaintingStyle.fill;

    // Background
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), paint);

    // Draw grid lines
    final gridPaint = Paint()
      ..color = theme.colorScheme.outline.withAlpha(20)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    // Longitude lines
    for (var lon = -180; lon <= 180; lon += 30) {
      final x = _lonToX(lon.toDouble(), size.width);
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }

    // Latitude lines
    for (var lat = -60; lat <= 60; lat += 30) {
      final y = _latToY(lat.toDouble(), size.height);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // Draw equator slightly stronger
    final equatorPaint = Paint()
      ..color = theme.colorScheme.outline.withAlpha(40)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final equatorY = _latToY(0, size.height);
    canvas.drawLine(Offset(0, equatorY), Offset(size.width, equatorY), equatorPaint);

    // Draw prime meridian slightly stronger
    final primeX = _lonToX(0, size.width);
    canvas.drawLine(Offset(primeX, 0), Offset(primeX, size.height), equatorPaint);

    // Draw continent outlines
    _drawContinents(canvas, size);
  }

  void _drawContinents(Canvas canvas, Size size) {
    final fillPaint = Paint()
      ..color = theme.colorScheme.outline.withAlpha(25)
      ..style = PaintingStyle.fill;

    final strokePaint = Paint()
      ..color = theme.colorScheme.outline.withAlpha(80)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    // Draw each continent
    for (final continent in _continentPaths) {
      final path = Path();
      bool first = true;
      for (final point in continent) {
        final x = _lonToX(point[0], size.width);
        final y = _latToY(point[1], size.height);
        if (first) {
          path.moveTo(x, y);
          first = false;
        } else {
          path.lineTo(x, y);
        }
      }
      path.close();
      canvas.drawPath(path, fillPaint);
      canvas.drawPath(path, strokePaint);
    }
  }

  // Simplified continent outlines [lon, lat] pairs
  static const List<List<List<double>>> _continentPaths = [
    // North America
    [
      [-168, 65], [-166, 60], [-141, 60], [-141, 70], [-156, 71],
      [-168, 65], // Alaska
    ],
    [
      [-141, 70], [-120, 70], [-95, 82], [-75, 83], [-61, 82],
      [-64, 75], [-73, 68], [-95, 68], [-95, 72], [-110, 72],
      [-120, 70], [-141, 70], // Northern Canada
    ],
    [
      [-130, 55], [-125, 48], [-124, 40], [-117, 32], [-105, 25],
      [-97, 25], [-97, 19], [-87, 15], [-83, 10], [-77, 8],
      [-80, 15], [-87, 22], [-91, 19], [-97, 22], [-97, 28],
      [-82, 25], [-80, 32], [-75, 35], [-70, 42], [-67, 45],
      [-60, 47], [-55, 50], [-57, 52], [-63, 47], [-66, 44],
      [-70, 41], [-74, 40], [-77, 39], [-76, 37], [-77, 35],
      [-81, 32], [-81, 25], [-83, 29], [-88, 30], [-94, 30],
      [-97, 26], [-100, 28], [-104, 29], [-107, 31], [-111, 31],
      [-114, 32], [-117, 32], [-121, 34], [-122, 37], [-124, 42],
      [-125, 48], [-123, 49], [-130, 55], [-140, 60], [-141, 60],
      [-130, 55],
    ],
    // South America
    [
      [-80, 10], [-75, 12], [-72, 12], [-67, 10], [-63, 10],
      [-60, 5], [-52, 5], [-50, 0], [-50, -5], [-42, -3],
      [-35, -5], [-35, -10], [-37, -15], [-40, -20], [-45, -23],
      [-48, -28], [-53, -33], [-58, -38], [-63, -40], [-65, -42],
      [-67, -46], [-66, -52], [-68, -55], [-72, -52], [-75, -48],
      [-75, -42], [-73, -38], [-71, -33], [-71, -28], [-70, -23],
      [-70, -18], [-76, -14], [-81, -5], [-80, 0], [-77, 2],
      [-80, 10],
    ],
    // Europe
    [
      [-10, 36], [-6, 37], [-5, 44], [-2, 44], [3, 43], [5, 44],
      [8, 44], [14, 45], [15, 42], [19, 42], [20, 40], [26, 41],
      [29, 41], [42, 42], [40, 44], [32, 46], [34, 50], [28, 52],
      [22, 55], [21, 57], [28, 60], [31, 63], [28, 69], [25, 71],
      [16, 69], [11, 64], [5, 62], [-1, 61], [-5, 58], [-6, 54],
      [-10, 51], [-5, 49], [-4, 48], [-2, 47], [-1, 44], [-5, 43],
      [-9, 43], [-10, 36],
    ],
    // Africa
    [
      [-17, 21], [-17, 15], [-12, 15], [-5, 10], [10, 5], [10, 0],
      [15, -5], [20, -5], [25, -10], [30, -15], [35, -20], [40, -25],
      [35, -35], [28, -34], [20, -35], [17, -30], [15, -25],
      [12, -17], [10, -10], [5, -5], [8, 5], [5, 10], [-5, 15],
      [-17, 21], [-17, 27], [-13, 28], [-5, 36], [0, 36], [10, 37],
      [10, 32], [25, 32], [35, 30], [35, 25], [40, 15], [52, 12],
      [43, 12], [40, 0], [42, -5], [40, -12], [35, -12], [30, -10],
      [25, -5], [15, 0], [10, 5], [0, 6], [-5, 10], [-17, 15],
    ],
    // Asia
    [
      [26, 41], [30, 41], [35, 37], [40, 37], [45, 40], [50, 37],
      [55, 37], [60, 37], [65, 37], [70, 37], [75, 35], [80, 28],
      [88, 22], [92, 22], [95, 28], [100, 22], [105, 22], [110, 20],
      [118, 25], [122, 25], [130, 35], [130, 40], [135, 35],
      [140, 42], [145, 44], [145, 50], [143, 52], [140, 55],
      [135, 55], [130, 50], [125, 53], [130, 60], [140, 60],
      [160, 60], [170, 63], [175, 65], [180, 67], [180, 72],
      [170, 70], [160, 69], [150, 70], [140, 70], [130, 72],
      [120, 73], [105, 78], [95, 80], [75, 80], [60, 75], [70, 73],
      [65, 66], [60, 68], [55, 70], [45, 68], [50, 60], [55, 55],
      [65, 55], [70, 55], [75, 50], [70, 45], [65, 45], [52, 45],
      [50, 48], [45, 50], [40, 48], [32, 46], [26, 41],
    ],
    // Australia
    [
      [113, -22], [115, -20], [120, -18], [127, -15], [130, -12],
      [136, -12], [140, -18], [142, -11], [145, -15], [150, -24],
      [153, -28], [151, -34], [147, -38], [143, -39], [140, -38],
      [137, -35], [135, -35], [130, -32], [125, -34], [118, -35],
      [114, -34], [114, -28], [113, -22],
    ],
    // Japan
    [
      [130, 33], [132, 34], [135, 34], [137, 35], [140, 36],
      [141, 39], [140, 42], [145, 44], [145, 42], [142, 39],
      [141, 35], [139, 35], [136, 34], [132, 32], [130, 33],
    ],
    // UK & Ireland
    [
      [-10, 51], [-6, 51], [-5, 54], [-3, 56], [-5, 58], [-7, 58],
      [-8, 55], [-10, 54], [-10, 51],
    ],
    [
      [-3, 51], [0, 51], [2, 53], [0, 55], [0, 58], [-2, 59],
      [-4, 58], [-5, 56], [-3, 54], [-3, 51],
    ],
    // New Zealand
    [
      [166, -46], [168, -44], [173, -41], [175, -41], [178, -38],
      [178, -36], [175, -37], [173, -40], [170, -43], [168, -46],
      [166, -46],
    ],
    [
      [166, -46], [168, -46], [170, -44], [168, -44], [166, -46],
    ],
    // Indonesia (simplified)
    [
      [95, 5], [100, 2], [105, -6], [108, -7], [114, -8],
      [116, -8], [120, -10], [125, -8], [128, -3], [135, -5],
      [140, -8], [141, -2], [135, 0], [128, 2], [120, 5],
      [110, 2], [105, 5], [100, 5], [95, 5],
    ],
  ];

  void _drawAttackFlows(Canvas canvas, Size size) {
    // Filter flows based on attack type
    final flows = mapData.flows.where((flow) {
      if (selectedAttackType == null) return true;
      switch (selectedAttackType) {
        case 'bot':
          return flow.bot > 0;
        case 'waf':
          return flow.waf > 0;
        case 'dos':
          return flow.dos > 0;
        default:
          return true;
      }
    }).toList();

    // Find max volume for scaling
    final maxVolume = flows.isEmpty
        ? 1
        : flows.map((f) => f.volume).reduce((a, b) => a > b ? a : b);

    for (final flow in flows) {
      final originX = _lonToX(flow.origin.lon, size.width);
      final originY = _latToY(flow.origin.lat, size.height);
      final destX = _lonToX(flow.destination.lon, size.width);
      final destY = _latToY(flow.destination.lat, size.height);

      // Calculate control point for curve (arc above the midpoint)
      final midX = (originX + destX) / 2;
      final midY = (originY + destY) / 2;
      final distance = math.sqrt(math.pow(destX - originX, 2) + math.pow(destY - originY, 2));
      final controlY = midY - (distance * 0.2); // Arc height

      // Stroke width based on volume (1-4 pixels)
      final strokeWidth = 1.0 + (flow.volume / maxVolume) * 3.0;

      // Color based on dominant attack type
      Color flowColor;
      if (selectedAttackType != null) {
        flowColor = _getAttackTypeColor(selectedAttackType!);
      } else if (flow.bot >= flow.waf && flow.bot >= flow.dos) {
        flowColor = Colors.orange;
      } else if (flow.waf >= flow.dos) {
        flowColor = Colors.blue;
      } else {
        flowColor = Colors.purple;
      }

      final paint = Paint()
        ..color = flowColor.withAlpha(150)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round;

      final path = Path()
        ..moveTo(originX, originY)
        ..quadraticBezierTo(midX, controlY, destX, destY);

      canvas.drawPath(path, paint);
    }
  }

  void _drawOriginCircles(Canvas canvas, Size size) {
    // Find max total for scaling
    final maxTotal = mapData.origins.isEmpty
        ? 1
        : mapData.origins.map((o) => o.total).reduce((a, b) => a > b ? a : b);

    for (final origin in mapData.origins) {
      final x = _lonToX(origin.lon, size.width);
      final y = _latToY(origin.lat, size.height);

      // Circle size based on total attacks (5-25 pixels radius)
      final radius = 5.0 + (origin.total / maxTotal) * 20.0;

      // Draw glow
      final glowPaint = Paint()
        ..color = Colors.red.withAlpha(30)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(Offset(x, y), radius + 5, glowPaint);

      // Draw circle
      final circlePaint = Paint()
        ..color = Colors.red.withAlpha(180)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(Offset(x, y), radius, circlePaint);

      // Draw border
      final borderPaint = Paint()
        ..color = Colors.red
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1;
      canvas.drawCircle(Offset(x, y), radius, borderPaint);
    }
  }

  void _drawDestinationCircles(Canvas canvas, Size size) {
    // Find max total for scaling
    final maxTotal = mapData.destinations.isEmpty
        ? 1
        : mapData.destinations.map((d) => d.total).reduce((a, b) => a > b ? a : b);

    for (final dest in mapData.destinations) {
      final x = _lonToX(dest.lon, size.width);
      final y = _latToY(dest.lat, size.height);

      // Circle size based on total attacks (8-30 pixels radius)
      final radius = 8.0 + (dest.total / maxTotal) * 22.0;

      // Draw glow
      final glowPaint = Paint()
        ..color = theme.colorScheme.primary.withAlpha(30)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(Offset(x, y), radius + 5, glowPaint);

      // Draw circle
      final circlePaint = Paint()
        ..color = theme.colorScheme.primary.withAlpha(180)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(Offset(x, y), radius, circlePaint);

      // Draw border
      final borderPaint = Paint()
        ..color = theme.colorScheme.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      canvas.drawCircle(Offset(x, y), radius, borderPaint);

      // Draw region label
      final textPainter = TextPainter(
        text: TextSpan(
          text: dest.name,
          style: TextStyle(
            color: theme.colorScheme.onSurface,
            fontSize: 10,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      textPainter.paint(canvas, Offset(x - textPainter.width / 2, y + radius + 4));
    }
  }

  Color _getAttackTypeColor(String type) {
    switch (type) {
      case 'bot':
        return Colors.orange;
      case 'waf':
        return Colors.blue;
      case 'dos':
        return Colors.purple;
      default:
        return Colors.red;
    }
  }

  // Equirectangular projection: lon → x
  double _lonToX(double lon, double width) {
    return (lon + 180) / 360 * width;
  }

  // Equirectangular projection: lat → y
  double _latToY(double lat, double height) {
    // Clamp latitude to avoid distortion at poles
    final clampedLat = lat.clamp(-80.0, 80.0);
    return (90 - clampedLat) / 160 * height;
  }

  @override
  bool shouldRepaint(covariant _WorldMapPainter oldDelegate) {
    return oldDelegate.mapData != mapData ||
        oldDelegate.selectedAttackType != selectedAttackType;
  }
}
