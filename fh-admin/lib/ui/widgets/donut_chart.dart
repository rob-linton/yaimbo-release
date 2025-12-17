import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Data segment for donut chart
class DonutSegment {
  final String label;
  final double value;
  final Color color;

  const DonutSegment({
    required this.label,
    required this.value,
    required this.color,
  });
}

/// Animated donut chart for displaying proportional data
class DonutChart extends StatefulWidget {
  final String title;
  final List<DonutSegment> segments;
  final String? centerLabel;
  final String? centerValue;
  final bool isLoading;
  final double size;

  const DonutChart({
    super.key,
    required this.title,
    required this.segments,
    this.centerLabel,
    this.centerValue,
    this.isLoading = false,
    this.size = 160,
  });

  @override
  State<DonutChart> createState() => _DonutChartState();
}

class _DonutChartState extends State<DonutChart>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;
  int? _hoveredIndex;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );
    _animation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    _controller.forward();
  }

  @override
  void didUpdateWidget(DonutChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Don't replay draw animation on data updates - causes flicker during auto-refresh
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                // Chart
                SizedBox(
                  width: widget.size,
                  height: widget.size,
                  child: widget.isLoading
                      ? _buildLoadingState(isDark)
                      : widget.segments.isEmpty ||
                              widget.segments.every((s) => s.value == 0)
                          ? _buildEmptyState(isDark)
                          : _buildChart(isDark),
                ),
                const SizedBox(width: 24),
                // Legend
                Expanded(
                  child: _buildLegend(isDark),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoadingState(bool isDark) {
    return Center(
      child: CircularProgressIndicator(
        strokeWidth: 2,
        color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
      ),
    );
  }

  Widget _buildEmptyState(bool isDark) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.pie_chart_outline,
            size: 40,
            color: isDark
                ? AppTheme.darkTextSecondary
                : AppTheme.lightTextSecondary,
          ),
          const SizedBox(height: 8),
          Text(
            'No data',
            style: TextStyle(
              fontSize: 12,
              color: isDark
                  ? AppTheme.darkTextSecondary
                  : AppTheme.lightTextSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChart(bool isDark) {
    return MouseRegion(
      onExit: (_) => setState(() => _hoveredIndex = null),
      child: GestureDetector(
        child: AnimatedBuilder(
          animation: _animation,
          builder: (context, _) {
            return CustomPaint(
              size: Size(widget.size, widget.size),
              painter: _DonutChartPainter(
                segments: widget.segments,
                animationProgress: _animation.value,
                hoveredIndex: _hoveredIndex,
                centerLabel: widget.centerLabel,
                centerValue: widget.centerValue,
                isDark: isDark,
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildLegend(bool isDark) {
    final total = widget.segments.fold(0.0, (sum, s) => sum + s.value);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: widget.segments.map((segment) {
        final percentage = total > 0
            ? (segment.value / total * 100).toStringAsFixed(1)
            : '0.0';
        final isHovered = widget.segments.indexOf(segment) == _hoveredIndex;

        return MouseRegion(
          onEnter: (_) =>
              setState(() => _hoveredIndex = widget.segments.indexOf(segment)),
          onExit: (_) => setState(() => _hoveredIndex = null),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
            decoration: BoxDecoration(
              color: isHovered ? segment.color.withAlpha(25) : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: segment.color,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    segment.label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: isHovered ? FontWeight.w600 : FontWeight.normal,
                    ),
                  ),
                ),
                Text(
                  '$percentage%',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: segment.color,
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}

class _DonutChartPainter extends CustomPainter {
  final List<DonutSegment> segments;
  final double animationProgress;
  final int? hoveredIndex;
  final String? centerLabel;
  final String? centerValue;
  final bool isDark;

  _DonutChartPainter({
    required this.segments,
    required this.animationProgress,
    this.hoveredIndex,
    this.centerLabel,
    this.centerValue,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2;
    final strokeWidth = radius * 0.35;

    final total = segments.fold(0.0, (sum, s) => sum + s.value);
    if (total == 0) return;

    double startAngle = -math.pi / 2; // Start from top

    for (var i = 0; i < segments.length; i++) {
      final segment = segments[i];
      final sweepAngle = (segment.value / total) * 2 * math.pi * animationProgress;
      final isHovered = i == hoveredIndex;

      final paint = Paint()
        ..color = segment.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = isHovered ? strokeWidth + 4 : strokeWidth
        ..strokeCap = StrokeCap.butt;

      final arcRadius = isHovered ? radius + 2 : radius - strokeWidth / 2;

      canvas.drawArc(
        Rect.fromCircle(center: center, radius: arcRadius),
        startAngle,
        sweepAngle,
        false,
        paint,
      );

      startAngle += sweepAngle;
    }

    // Draw center text
    if (centerValue != null) {
      final valuePainter = TextPainter(
        text: TextSpan(
          text: centerValue,
          style: TextStyle(
            fontSize: radius * 0.28,
            fontWeight: FontWeight.bold,
            color: isDark ? Colors.white : Colors.black87,
          ),
        ),
        textDirection: TextDirection.ltr,
      );
      valuePainter.layout();
      valuePainter.paint(
        canvas,
        center - Offset(valuePainter.width / 2, valuePainter.height / 2 + 6),
      );
    }

    if (centerLabel != null) {
      final labelPainter = TextPainter(
        text: TextSpan(
          text: centerLabel,
          style: TextStyle(
            fontSize: radius * 0.14,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
        ),
        textDirection: TextDirection.ltr,
      );
      labelPainter.layout();
      labelPainter.paint(
        canvas,
        center - Offset(labelPainter.width / 2, -radius * 0.15),
      );
    }
  }

  @override
  bool shouldRepaint(_DonutChartPainter oldDelegate) {
    return oldDelegate.segments != segments ||
        oldDelegate.animationProgress != animationProgress ||
        oldDelegate.hoveredIndex != hoveredIndex;
  }
}

/// Pre-configured status code donut chart
class StatusCodeChart extends StatelessWidget {
  final int status2xx;
  final int status3xx;
  final int status4xx;
  final int status5xx;
  final bool isLoading;

  const StatusCodeChart({
    super.key,
    required this.status2xx,
    required this.status3xx,
    required this.status4xx,
    required this.status5xx,
    this.isLoading = false,
  });

  @override
  Widget build(BuildContext context) {
    final total = status2xx + status3xx + status4xx + status5xx;

    return DonutChart(
      title: 'Response Codes',
      segments: [
        DonutSegment(
          label: '2xx Success',
          value: status2xx.toDouble(),
          color: AppTheme.success,
        ),
        DonutSegment(
          label: '3xx Redirect',
          value: status3xx.toDouble(),
          color: AppTheme.info,
        ),
        DonutSegment(
          label: '4xx Client Error',
          value: status4xx.toDouble(),
          color: AppTheme.warning,
        ),
        DonutSegment(
          label: '5xx Server Error',
          value: status5xx.toDouble(),
          color: AppTheme.error,
        ),
      ],
      centerValue: _formatNumber(total),
      centerLabel: 'Total',
      isLoading: isLoading,
    );
  }

  String _formatNumber(int value) {
    if (value >= 1000000) {
      return '${(value / 1000000).toStringAsFixed(1)}M';
    } else if (value >= 1000) {
      return '${(value / 1000).toStringAsFixed(1)}K';
    }
    return value.toString();
  }
}

/// Pre-configured HTTP method distribution donut chart
class MethodDistributionChart extends StatelessWidget {
  final Map<String, int> methods;
  final bool isLoading;

  const MethodDistributionChart({
    super.key,
    required this.methods,
    this.isLoading = false,
  });

  static const _methodColors = {
    'GET': Color(0xFF3B82F6),     // Blue
    'POST': Color(0xFF10B981),    // Green
    'PUT': Color(0xFFF59E0B),     // Amber
    'DELETE': Color(0xFFEF4444),  // Red
    'PATCH': Color(0xFF8B5CF6),   // Purple
    'OPTIONS': Color(0xFF6B7280), // Gray
    'HEAD': Color(0xFF6366F1),    // Indigo
  };

  @override
  Widget build(BuildContext context) {
    final total = methods.values.fold(0, (sum, v) => sum + v);

    // Filter out methods with 0 requests and sort by count
    final sortedMethods = methods.entries
        .where((e) => e.value > 0)
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return DonutChart(
      title: 'HTTP Methods',
      segments: sortedMethods.map((entry) {
        return DonutSegment(
          label: entry.key,
          value: entry.value.toDouble(),
          color: _methodColors[entry.key] ?? const Color(0xFF6B7280),
        );
      }).toList(),
      centerValue: _formatNumber(total),
      centerLabel: 'Requests',
      isLoading: isLoading,
    );
  }

  String _formatNumber(int value) {
    if (value >= 1000000) {
      return '${(value / 1000000).toStringAsFixed(1)}M';
    } else if (value >= 1000) {
      return '${(value / 1000).toStringAsFixed(1)}K';
    }
    return value.toString();
  }
}
