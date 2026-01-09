import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/attack_provider.dart';
import '../../services/api_service.dart';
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
                  Colors.green,
                ),
                _buildHeaderStat(
                  context,
                  'This Week',
                  _formatNumber(stats.attacksThisWeek),
                  Icons.trending_up,
                  Colors.blue,
                ),
                _buildHeaderStat(
                  context,
                  'This Month',
                  _formatNumber(stats.attacksThisMonth),
                  Icons.calendar_month,
                  Colors.purple,
                ),
                _buildHeaderStat(
                  context,
                  'Attack Origins',
                  _formatNumber(stats.uniqueOrigins),
                  Icons.public,
                  Colors.orange,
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
          // Map
          Positioned.fill(
            child: CustomPaint(
              painter: _PublicWorldMapPainter(
                theme: theme,
                mapData: state.mapData!,
              ),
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
          _buildLegendItem(Colors.red, 'Attack Origins'),
          _buildLegendItem(theme.colorScheme.primary, 'Protected Regions'),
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
            Colors.orange,
            Icons.smart_toy,
          ),
          const SizedBox(height: 12),
          _buildCategoryRow(
            context,
            'WAF/CRS Rules',
            totals.waf,
            totals.attacks,
            Colors.blue,
            Icons.shield,
          ),
          const SizedBox(height: 12),
          _buildCategoryRow(
            context,
            'DoS Protection',
            totals.dos,
            totals.attacks,
            Colors.purple,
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
                    backgroundColor: Colors.red.withAlpha(30),
                    child: Text(
                      '${index + 1}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: Colors.red,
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
                      color: Colors.red,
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

/// Simplified world map painter for public page
class _PublicWorldMapPainter extends CustomPainter {
  final ThemeData theme;
  final AttackMapData mapData;

  _PublicWorldMapPainter({
    required this.theme,
    required this.mapData,
  });

  @override
  void paint(Canvas canvas, Size size) {
    _drawMapBackground(canvas, size);
    _drawAttackFlows(canvas, size);
    _drawOriginCircles(canvas, size);
    _drawDestinationCircles(canvas, size);
  }

  void _drawMapBackground(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = theme.colorScheme.outline.withAlpha(20)
      ..style = PaintingStyle.fill;

    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), paint);

    // Grid lines
    final gridPaint = Paint()
      ..color = theme.colorScheme.outline.withAlpha(15)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    for (var lon = -180; lon <= 180; lon += 30) {
      final x = _lonToX(lon.toDouble(), size.width);
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }

    for (var lat = -60; lat <= 60; lat += 30) {
      final y = _latToY(lat.toDouble(), size.height);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // Draw continent outlines
    _drawContinents(canvas, size);
  }

  void _drawContinents(Canvas canvas, Size size) {
    final fillPaint = Paint()
      ..color = theme.colorScheme.outline.withAlpha(20)
      ..style = PaintingStyle.fill;

    final strokePaint = Paint()
      ..color = theme.colorScheme.outline.withAlpha(60)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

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
      [-168, 65],
    ],
    [
      [-141, 70], [-120, 70], [-95, 82], [-75, 83], [-61, 82],
      [-64, 75], [-73, 68], [-95, 68], [-95, 72], [-110, 72],
      [-120, 70], [-141, 70],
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
    // Indonesia
    [
      [95, 5], [100, 2], [105, -6], [108, -7], [114, -8],
      [116, -8], [120, -10], [125, -8], [128, -3], [135, -5],
      [140, -8], [141, -2], [135, 0], [128, 2], [120, 5],
      [110, 2], [105, 5], [100, 5], [95, 5],
    ],
  ];

  void _drawAttackFlows(Canvas canvas, Size size) {
    final maxVolume = mapData.flows.isEmpty
        ? 1
        : mapData.flows.map((f) => f.volume).reduce((a, b) => a > b ? a : b);

    for (final flow in mapData.flows) {
      final originX = _lonToX(flow.origin.lon, size.width);
      final originY = _latToY(flow.origin.lat, size.height);
      final destX = _lonToX(flow.destination.lon, size.width);
      final destY = _latToY(flow.destination.lat, size.height);

      final midX = (originX + destX) / 2;
      final midY = (originY + destY) / 2;
      final distance = math.sqrt(math.pow(destX - originX, 2) + math.pow(destY - originY, 2));
      final controlY = midY - (distance * 0.2);

      final strokeWidth = 1.0 + (flow.volume / maxVolume) * 2.0;

      final paint = Paint()
        ..color = Colors.red.withAlpha(100)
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
    final maxTotal = mapData.origins.isEmpty
        ? 1
        : mapData.origins.map((o) => o.total).reduce((a, b) => a > b ? a : b);

    for (final origin in mapData.origins) {
      final x = _lonToX(origin.lon, size.width);
      final y = _latToY(origin.lat, size.height);
      final radius = 4.0 + (origin.total / maxTotal) * 16.0;

      final glowPaint = Paint()
        ..color = Colors.red.withAlpha(30)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(Offset(x, y), radius + 3, glowPaint);

      final circlePaint = Paint()
        ..color = Colors.red.withAlpha(180)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(Offset(x, y), radius, circlePaint);
    }
  }

  void _drawDestinationCircles(Canvas canvas, Size size) {
    final maxTotal = mapData.destinations.isEmpty
        ? 1
        : mapData.destinations.map((d) => d.total).reduce((a, b) => a > b ? a : b);

    for (final dest in mapData.destinations) {
      final x = _lonToX(dest.lon, size.width);
      final y = _latToY(dest.lat, size.height);
      final radius = 6.0 + (dest.total / maxTotal) * 18.0;

      final glowPaint = Paint()
        ..color = theme.colorScheme.primary.withAlpha(30)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(Offset(x, y), radius + 4, glowPaint);

      final circlePaint = Paint()
        ..color = theme.colorScheme.primary.withAlpha(180)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(Offset(x, y), radius, circlePaint);

      final borderPaint = Paint()
        ..color = theme.colorScheme.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      canvas.drawCircle(Offset(x, y), radius, borderPaint);
    }
  }

  double _lonToX(double lon, double width) {
    return (lon + 180) / 360 * width;
  }

  double _latToY(double lat, double height) {
    final clampedLat = lat.clamp(-80.0, 80.0);
    return (90 - clampedLat) / 160 * height;
  }

  @override
  bool shouldRepaint(covariant _PublicWorldMapPainter oldDelegate) {
    return oldDelegate.mapData != mapData;
  }
}
