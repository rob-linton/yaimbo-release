import 'package:flutter/material.dart';
import '../../providers/metrics_provider.dart';
import '../theme/app_theme.dart';

/// Animated time series line chart for metrics
class TimeSeriesChart extends StatefulWidget {
  final String title;
  final List<TimeSeriesPoint> data;
  final Color color;
  final String Function(double)? valueFormatter;
  final bool isLoading;
  final Widget? trailing;

  const TimeSeriesChart({
    super.key,
    required this.title,
    required this.data,
    this.color = const Color(0xFF3B82F6),
    this.valueFormatter,
    this.isLoading = false,
    this.trailing,
  });

  @override
  State<TimeSeriesChart> createState() => _TimeSeriesChartState();
}

class _TimeSeriesChartState extends State<TimeSeriesChart>
    with SingleTickerProviderStateMixin {
  late AnimationController _animationController;
  late Animation<double> _drawAnimation;
  Offset? _hoverPosition;
  int? _hoveredIndex;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );
    _drawAnimation = CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeOutCubic,
    );
    _animationController.forward();
  }

  @override
  void didUpdateWidget(TimeSeriesChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data) {
      _animationController.reset();
      _animationController.forward();
    }
  }

  @override
  void dispose() {
    _animationController.dispose();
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
            Row(
              children: [
                Text(
                  widget.title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                if (widget.trailing != null) widget.trailing!,
              ],
            ),
            const SizedBox(height: 20),
            SizedBox(
              height: 200,
              child: widget.isLoading
                  ? _buildLoadingState(isDark)
                  : widget.data.isEmpty
                      ? _buildEmptyState(isDark)
                      : _buildChart(isDark),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoadingState(bool isDark) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          CircularProgressIndicator(color: widget.color),
          const SizedBox(height: 16),
          Text(
            'Loading data...',
            style: TextStyle(
              color: isDark
                  ? AppTheme.darkTextSecondary
                  : AppTheme.lightTextSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(bool isDark) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.show_chart,
            size: 48,
            color: isDark
                ? AppTheme.darkTextSecondary
                : AppTheme.lightTextSecondary,
          ),
          const SizedBox(height: 16),
          Text(
            'No data available',
            style: TextStyle(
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
      onHover: (event) {
        setState(() {
          _hoverPosition = event.localPosition;
          _hoveredIndex = _calculateHoveredIndex(event.localPosition);
        });
      },
      onExit: (_) {
        setState(() {
          _hoverPosition = null;
          _hoveredIndex = null;
        });
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          return Stack(
            children: [
              AnimatedBuilder(
                animation: _drawAnimation,
                builder: (context, _) {
                  return CustomPaint(
                    size: Size(constraints.maxWidth, constraints.maxHeight),
                    painter: _TimeSeriesChartPainter(
                      data: widget.data,
                      color: widget.color,
                      isDark: isDark,
                      animationProgress: _drawAnimation.value,
                      hoveredIndex: _hoveredIndex,
                    ),
                  );
                },
              ),
              if (_hoveredIndex != null && _hoverPosition != null)
                Positioned(
                  left: _calculateTooltipX(constraints.maxWidth),
                  top: 0,
                  child: _buildTooltip(isDark),
                ),
            ],
          );
        },
      ),
    );
  }

  int? _calculateHoveredIndex(Offset position) {
    if (widget.data.isEmpty) return null;
    // Approximate calculation based on x position
    return null; // Simplified - full implementation would calculate based on width
  }

  double _calculateTooltipX(double width) {
    if (_hoverPosition == null || widget.data.isEmpty) return 0;
    return _hoverPosition!.dx.clamp(0, width - 120);
  }

  Widget _buildTooltip(bool isDark) {
    if (_hoveredIndex == null || _hoveredIndex! >= widget.data.length) {
      return const SizedBox.shrink();
    }

    final point = widget.data[_hoveredIndex!];
    final formattedValue = widget.valueFormatter?.call(point.value) ??
        point.value.toStringAsFixed(1);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(25),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            formattedValue,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: widget.color,
            ),
          ),
          Text(
            _formatTime(point.timestamp),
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

  String _formatTime(DateTime time) {
    return '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  }
}

class _TimeSeriesChartPainter extends CustomPainter {
  final List<TimeSeriesPoint> data;
  final Color color;
  final bool isDark;
  final double animationProgress;
  final int? hoveredIndex;

  _TimeSeriesChartPainter({
    required this.data,
    required this.color,
    required this.isDark,
    required this.animationProgress,
    this.hoveredIndex,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (data.isEmpty) return;

    final chartArea = Rect.fromLTWH(
      40, // Left padding for Y axis
      10, // Top padding
      size.width - 50, // Right padding
      size.height - 40, // Bottom padding for X axis
    );

    _drawGrid(canvas, chartArea);
    _drawAxes(canvas, chartArea);
    _drawChart(canvas, chartArea);
  }

  void _drawGrid(Canvas canvas, Rect chartArea) {
    final gridPaint = Paint()
      ..color = (isDark ? AppTheme.darkBorder : AppTheme.lightBorder).withAlpha(50)
      ..strokeWidth = 1;

    // Horizontal grid lines
    for (var i = 0; i <= 4; i++) {
      final y = chartArea.top + (chartArea.height / 4) * i;
      canvas.drawLine(
        Offset(chartArea.left, y),
        Offset(chartArea.right, y),
        gridPaint,
      );
    }
  }

  void _drawAxes(Canvas canvas, Rect chartArea) {
    if (data.isEmpty) return;

    final textStyle = TextStyle(
      color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
      fontSize: 10,
    );

    final maxValue = data.map((p) => p.value).reduce((a, b) => a > b ? a : b);
    final minValue = data.map((p) => p.value).reduce((a, b) => a < b ? a : b);

    // Y axis labels
    for (var i = 0; i <= 4; i++) {
      final value = minValue + (maxValue - minValue) * (4 - i) / 4;
      final y = chartArea.top + (chartArea.height / 4) * i;

      final textPainter = TextPainter(
        text: TextSpan(text: _formatValue(value), style: textStyle),
        textDirection: TextDirection.ltr,
      );
      textPainter.layout();
      textPainter.paint(
        canvas,
        Offset(chartArea.left - textPainter.width - 8, y - textPainter.height / 2),
      );
    }

    // X axis labels (time)
    if (data.length >= 2) {
      final first = data.first.timestamp;
      final last = data.last.timestamp;

      final firstPainter = TextPainter(
        text: TextSpan(text: _formatTime(first), style: textStyle),
        textDirection: TextDirection.ltr,
      );
      firstPainter.layout();
      firstPainter.paint(
        canvas,
        Offset(chartArea.left, chartArea.bottom + 8),
      );

      final lastPainter = TextPainter(
        text: TextSpan(text: _formatTime(last), style: textStyle),
        textDirection: TextDirection.ltr,
      );
      lastPainter.layout();
      lastPainter.paint(
        canvas,
        Offset(chartArea.right - lastPainter.width, chartArea.bottom + 8),
      );
    }
  }

  void _drawChart(Canvas canvas, Rect chartArea) {
    if (data.isEmpty) return;

    final maxValue = data.map((p) => p.value).reduce((a, b) => a > b ? a : b);
    final minValue = data.map((p) => p.value).reduce((a, b) => a < b ? a : b);
    final range = maxValue - minValue;

    final linePaint = Paint()
      ..color = color
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [color.withAlpha(75), color.withAlpha(0)],
      ).createShader(chartArea);

    final path = Path();
    final fillPath = Path();

    final visiblePointCount = (data.length * animationProgress).ceil();

    for (var i = 0; i < visiblePointCount && i < data.length; i++) {
      final x = chartArea.left +
          (i / (data.length - 1)) * chartArea.width;
      final normalizedValue = range > 0
          ? (data[i].value - minValue) / range
          : 0.5;
      final y = chartArea.bottom - (normalizedValue * chartArea.height);

      if (i == 0) {
        path.moveTo(x, y);
        fillPath.moveTo(x, chartArea.bottom);
        fillPath.lineTo(x, y);
      } else {
        path.lineTo(x, y);
        fillPath.lineTo(x, y);
      }
    }

    if (visiblePointCount > 0) {
      final lastX = chartArea.left +
          ((visiblePointCount - 1) / (data.length - 1)) * chartArea.width;
      fillPath.lineTo(lastX, chartArea.bottom);
      fillPath.close();

      canvas.drawPath(fillPath, fillPaint);
      canvas.drawPath(path, linePaint);

      // Draw end point
      final lastPoint = data[visiblePointCount - 1];
      final lastNormalized = range > 0
          ? (lastPoint.value - minValue) / range
          : 0.5;
      final lastY = chartArea.bottom - (lastNormalized * chartArea.height);

      final dotPaint = Paint()
        ..color = color
        ..style = PaintingStyle.fill;

      final dotOuterPaint = Paint()
        ..color = color.withAlpha(50)
        ..style = PaintingStyle.fill;

      canvas.drawCircle(Offset(lastX, lastY), 6, dotOuterPaint);
      canvas.drawCircle(Offset(lastX, lastY), 4, dotPaint);
    }
  }

  String _formatValue(double value) {
    if (value >= 1000000) {
      return '${(value / 1000000).toStringAsFixed(1)}M';
    } else if (value >= 1000) {
      return '${(value / 1000).toStringAsFixed(1)}K';
    }
    return value.toStringAsFixed(0);
  }

  String _formatTime(DateTime time) {
    return '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  }

  @override
  bool shouldRepaint(_TimeSeriesChartPainter oldDelegate) {
    return oldDelegate.data != data ||
        oldDelegate.color != color ||
        oldDelegate.animationProgress != animationProgress ||
        oldDelegate.hoveredIndex != hoveredIndex;
  }
}
