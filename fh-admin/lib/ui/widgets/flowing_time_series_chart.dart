import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// A smoothly flowing time-series chart that scrolls data from right to left.
///
/// Features:
/// - Ticker-based continuous animation (60fps)
/// - Catmull-Rom spline interpolation for smooth curves
/// - Gradient fill below line
/// - Pulsing endpoint indicator when live
/// - Fade effect on left edge (data scrolling off)
/// - Graceful stale/offline state handling
class FlowingTimeSeriesChart extends StatefulWidget {
  /// The data points to display (most recent at end)
  final List<double> data;

  /// Color of the line
  final Color lineColor;

  /// Whether data is stale (no recent updates)
  final bool isStale;

  /// Chart title
  final String? title;

  /// Current value to display prominently
  final String? currentValue;

  /// Unit label (e.g., "req/s", "ms")
  final String? unit;

  /// Minimum Y value (auto-calculated if null)
  final double? minY;

  /// Maximum Y value (auto-calculated if null)
  final double? maxY;

  /// Whether to show grid lines
  final bool showGrid;

  /// Whether to show Y-axis with value labels
  final bool showYAxis;

  /// Height of the chart
  final double height;

  /// Duration for one data point to scroll across the chart
  final Duration scrollDuration;

  /// Maximum number of points to display (determines scroll density)
  final int maxPoints;

  /// Timestamp of when the data was last updated (for reliable change detection)
  final DateTime? dataTimestamp;

  const FlowingTimeSeriesChart({
    super.key,
    required this.data,
    this.lineColor = Colors.blue,
    this.isStale = false,
    this.title,
    this.currentValue,
    this.unit,
    this.minY,
    this.maxY,
    this.showGrid = true,
    this.showYAxis = true,
    this.height = 200,
    this.scrollDuration = const Duration(seconds: 1),
    this.maxPoints = 120,
    this.dataTimestamp,
  });

  @override
  State<FlowingTimeSeriesChart> createState() => _FlowingTimeSeriesChartState();
}

class _FlowingTimeSeriesChartState extends State<FlowingTimeSeriesChart>
    with SingleTickerProviderStateMixin {
  late Ticker _ticker;
  DateTime _lastDataTime = DateTime.now(); // When newest data point arrived
  double _currentFractionalSecond = 0.0; // Cached elapsed time for painter
  List<double> _previousData = [];
  double _pulseAnimation = 0.0;

  @override
  void initState() {
    super.initState();
    _previousData = List.from(widget.data);
    _ticker = createTicker(_onTick);
    if (!widget.isStale) {
      _ticker.start();
    }
  }

  @override
  void didUpdateWidget(FlowingTimeSeriesChart oldWidget) {
    super.didUpdateWidget(oldWidget);

    // Detect new data by timestamp, not by comparing values
    // This is reliable even if consecutive data values are identical
    final hasNewData = widget.dataTimestamp != null &&
        widget.dataTimestamp != oldWidget.dataTimestamp;

    if (hasNewData || widget.data.length != _previousData.length) {
      _lastDataTime = DateTime.now();
      _currentFractionalSecond = 0.0; // Sync cached value with new timestamp
      _previousData = List.from(widget.data);
    }

    // Handle stale state changes
    if (widget.isStale && _ticker.isActive) {
      _ticker.stop();
    } else if (!widget.isStale && !_ticker.isActive) {
      _lastDataTime = DateTime.now();
      _currentFractionalSecond = 0.0; // Sync cached value with new timestamp
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    final now = DateTime.now();

    setState(() {
      // Calculate fractional second as time since last data arrival
      // This automatically "resets" when new data arrives (no timing mismatch)
      final elapsedSecs = now.difference(_lastDataTime).inMicroseconds / 1000000.0;
      _currentFractionalSecond = elapsedSecs;

      // Pulse animation for the live indicator (~60fps)
      _pulseAnimation = (_pulseAnimation + 0.016 * 2.0) % (2.0 * math.pi);
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      height: widget.height,
      decoration: BoxDecoration(
        color: isDark ? Colors.grey[900] : Colors.grey[50],
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? Colors.grey[800]! : Colors.grey[200]!,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          if (widget.title != null || widget.currentValue != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (widget.title != null)
                    Row(
                      children: [
                        Text(
                          widget.title!,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: isDark ? Colors.grey[300] : Colors.grey[700],
                          ),
                        ),
                        const SizedBox(width: 8),
                        _buildStatusIndicator(isDark),
                      ],
                    ),
                  if (widget.currentValue != null)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          widget.currentValue!,
                          style: theme.textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: widget.isStale
                                ? Colors.grey
                                : widget.lineColor,
                          ),
                        ),
                        if (widget.unit != null) ...[
                          const SizedBox(width: 4),
                          Text(
                            widget.unit!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: Colors.grey,
                            ),
                          ),
                        ],
                      ],
                    ),
                ],
              ),
            ),

          // Chart
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: CustomPaint(
                  painter: _FlowingChartPainter(
                    data: widget.data,
                    lineColor: widget.lineColor,
                    fractionalSecond: _currentFractionalSecond,
                    maxPoints: widget.maxPoints,
                    pulseAnimation: _pulseAnimation,
                    isStale: widget.isStale,
                    showGrid: widget.showGrid,
                    showYAxis: widget.showYAxis,
                    minY: widget.minY,
                    maxY: widget.maxY,
                    isDark: isDark,
                  ),
                  size: Size.infinite,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusIndicator(bool isDark) {
    if (widget.isStale) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.amber.withAlpha(51), // 0.2 * 255
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.warning_amber, size: 12, color: Colors.amber[700]),
            const SizedBox(width: 4),
            Text(
              'Stale',
              style: TextStyle(
                fontSize: 10,
                color: Colors.amber[700],
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      );
    }

    // Live indicator with pulse
    final pulseOpacity = 0.5 + 0.5 * math.sin(_pulseAnimation);
    final pulseAlpha = (pulseOpacity * 255).round();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.green.withAlpha(51), // 0.2 * 255
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.green.withAlpha(pulseAlpha),
              boxShadow: [
                BoxShadow(
                  color: Colors.green.withAlpha((pulseAlpha * 0.5).round()),
                  blurRadius: 4,
                  spreadRadius: 1,
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          Text(
            'Live',
            style: TextStyle(
              fontSize: 10,
              color: Colors.green[700],
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _FlowingChartPainter extends CustomPainter {
  final List<double> data;
  final Color lineColor;
  final double fractionalSecond;
  final int maxPoints;
  final double pulseAnimation;
  final bool isStale;
  final bool showGrid;
  final bool showYAxis;
  final double? minY;
  final double? maxY;
  final bool isDark;

  /// Width reserved for Y-axis labels
  static const double yAxisWidth = 45.0;

  _FlowingChartPainter({
    required this.data,
    required this.lineColor,
    required this.fractionalSecond,
    required this.maxPoints,
    required this.pulseAnimation,
    required this.isStale,
    required this.showGrid,
    required this.showYAxis,
    this.minY,
    this.maxY,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Calculate chart area (offset for Y-axis if shown)
    final leftOffset = showYAxis ? yAxisWidth : 0.0;
    final chartRect = Rect.fromLTWH(leftOffset, 0, size.width - leftOffset, size.height);

    if (data.isEmpty) {
      _drawEmptyState(canvas, chartRect);
      return;
    }

    // Calculate which data points are visible (only use these for Y-axis scaling)
    final pointWidth = chartRect.width / maxPoints;
    final visibleData = <double>[];
    for (var i = 0; i < data.length; i++) {
      final age = data.length - 1 - i;
      final x = chartRect.right - fractionalSecond * pointWidth - age * pointWidth;
      // Include points that are visible (with small margin for partial visibility)
      if (x >= chartRect.left - pointWidth && x <= chartRect.right + pointWidth) {
        visibleData.add(data[i]);
      }
    }

    // Use visible data for Y bounds, fallback to full data if nothing visible
    // Filter out negative values (can occur during metrics reset)
    final dataForBounds = visibleData.isNotEmpty ? visibleData : data;
    final positiveData = dataForBounds.where((v) => v >= 0).toList();
    final validData = positiveData.isNotEmpty ? positiveData : [0.0];
    final dataMin = validData.reduce(math.min);
    final dataMax = validData.reduce(math.max);
    final yMin = minY ?? (dataMin - (dataMax - dataMin) * 0.1).clamp(0.0, double.infinity);
    final yMax = maxY ?? (dataMax + (dataMax - dataMin) * 0.1).clamp(yMin + 0.1, double.infinity);
    final yRange = yMax - yMin;

    // Draw Y-axis labels
    if (showYAxis) {
      _drawYAxis(canvas, size, chartRect, yMin, yMax);
    }

    // Draw grid
    if (showGrid) {
      _drawGrid(canvas, chartRect, yMin, yMax);
    }

    // Calculate points using continuous time-based positioning
    // Fixed spacing based on maxPoints ensures consistent velocity regardless of data.length
    final points = <Offset>[];

    for (var i = 0; i < data.length; i++) {
      // Position based on age from newest point
      // Newest point (last in array) starts at right edge and moves left
      // Each older point is one pointWidth further left
      final age = data.length - 1 - i; // 0 for newest, higher for older
      final x = chartRect.right - fractionalSecond * pointWidth - age * pointWidth;
      final y = chartRect.height - ((data[i] - yMin) / yRange) * chartRect.height;
      points.add(Offset(x, y.clamp(0.0, chartRect.height)));
    }

    // Draw gradient fill
    _drawGradientFill(canvas, chartRect, points);

    // Draw the line using Catmull-Rom splines
    _drawSplineLine(canvas, chartRect, points);

    // Draw the current point indicator at right edge (if not stale)
    if (!isStale && points.isNotEmpty) {
      _drawCurrentPointIndicator(canvas, Offset(chartRect.right, points.last.dy));
    }

    // Draw fade effect on left edge
    _drawLeftFade(canvas, chartRect);
  }

  void _drawEmptyState(Canvas canvas, Rect chartRect) {
    final paint = Paint()
      ..color = (isDark ? Colors.grey[700] : Colors.grey[300])!
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;

    // Draw dashed horizontal line in center
    final y = chartRect.height / 2;
    const dashWidth = 5.0;
    const dashSpace = 3.0;
    var x = chartRect.left;
    while (x < chartRect.right) {
      canvas.drawLine(
        Offset(x, y),
        Offset(x + dashWidth, y),
        paint,
      );
      x += dashWidth + dashSpace;
    }
  }

  void _drawYAxis(Canvas canvas, Size size, Rect chartRect, double yMin, double yMax) {
    final textStyle = TextStyle(
      color: isDark ? Colors.grey[500] : Colors.grey[600],
      fontSize: 10,
    );

    // Format the max value
    String label;
    if (yMax >= 1000) {
      label = '${(yMax / 1000).toStringAsFixed(1)}k';
    } else if (yMax >= 100) {
      label = yMax.toStringAsFixed(0);
    } else if (yMax >= 10) {
      label = yMax.toStringAsFixed(1);
    } else if (yMax >= 1) {
      label = yMax.toStringAsFixed(1);
    } else {
      label = yMax.toStringAsFixed(2);
    }

    final textSpan = TextSpan(text: label, style: textStyle);
    final textPainter = TextPainter(
      text: textSpan,
      textDirection: ui.TextDirection.ltr,
    );
    textPainter.layout();

    // Right-align the label at the top (keep fully visible)
    final textX = chartRect.left - textPainter.width - 6;
    final textY = 0.0;
    textPainter.paint(canvas, Offset(textX, textY));
  }

  void _drawGrid(Canvas canvas, Rect chartRect, double yMin, double yMax) {
    final gridPaint = Paint()
      ..color = (isDark ? Colors.grey[800] : Colors.grey[200])!
      ..strokeWidth = 0.5;

    // Horizontal lines (4 divisions)
    for (var i = 0; i <= 4; i++) {
      final y = chartRect.height * (i / 4);
      canvas.drawLine(Offset(chartRect.left, y), Offset(chartRect.right, y), gridPaint);
    }

    // Vertical lines (time markers)
    for (var i = 0; i <= 4; i++) {
      final x = chartRect.left + chartRect.width * (i / 4);
      canvas.drawLine(Offset(x, 0), Offset(x, chartRect.height), gridPaint);
    }
  }

  void _drawGradientFill(Canvas canvas, Rect chartRect, List<Offset> points) {
    if (points.length < 2) return;

    final fillPath = Path();
    fillPath.moveTo(points.first.dx, chartRect.height);
    fillPath.lineTo(points.first.dx, points.first.dy);

    // Use Catmull-Rom spline for smooth fill path
    for (var i = 0; i < points.length; i++) {
      if (i == 0) {
        fillPath.lineTo(points[i].dx, points[i].dy);
      } else {
        final p0 = points[math.max(0, i - 2)];
        final p1 = points[math.max(0, i - 1)];
        final p2 = points[i];
        final p3 = points[math.min(points.length - 1, i + 1)];

        // Catmull-Rom to Bezier conversion
        final cp1 = Offset(
          p1.dx + (p2.dx - p0.dx) / 6,
          p1.dy + (p2.dy - p0.dy) / 6,
        );
        final cp2 = Offset(
          p2.dx - (p3.dx - p1.dx) / 6,
          p2.dy - (p3.dy - p1.dy) / 6,
        );

        fillPath.cubicTo(cp1.dx, cp1.dy, cp2.dx, cp2.dy, p2.dx, p2.dy);
      }
    }

    // Extend horizontally to right edge, then down to bottom-right
    fillPath.lineTo(chartRect.right, points.last.dy);
    fillPath.lineTo(chartRect.right, chartRect.height);
    fillPath.close();

    final fillColor = isStale ? Colors.grey : lineColor;
    final gradient = ui.Gradient.linear(
      Offset(0, 0),
      Offset(0, chartRect.height),
      [
        fillColor.withAlpha(77),  // 0.3 * 255
        fillColor.withAlpha(13),  // 0.05 * 255
      ],
    );

    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = gradient
        ..style = PaintingStyle.fill,
    );
  }

  void _drawSplineLine(Canvas canvas, Rect chartRect, List<Offset> points) {
    if (points.length < 2) return;

    final linePath = Path();
    linePath.moveTo(points.first.dx, points.first.dy);

    for (var i = 1; i < points.length; i++) {
      final p0 = points[math.max(0, i - 2)];
      final p1 = points[i - 1];
      final p2 = points[i];
      final p3 = points[math.min(points.length - 1, i + 1)];

      // Catmull-Rom to Bezier conversion
      final cp1 = Offset(
        p1.dx + (p2.dx - p0.dx) / 6,
        p1.dy + (p2.dy - p0.dy) / 6,
      );
      final cp2 = Offset(
        p2.dx - (p3.dx - p1.dx) / 6,
        p2.dy - (p3.dy - p1.dy) / 6,
      );

      linePath.cubicTo(cp1.dx, cp1.dy, cp2.dx, cp2.dy, p2.dx, p2.dy);
    }

    // Extend line horizontally to right edge
    if (points.last.dx < chartRect.right) {
      linePath.lineTo(chartRect.right, points.last.dy);
    }

    final lineColorFinal = isStale ? Colors.grey : lineColor;
    canvas.drawPath(
      linePath,
      Paint()
        ..color = lineColorFinal
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  void _drawCurrentPointIndicator(Canvas canvas, Offset point) {
    final pulseScale = 1.0 + 0.3 * math.sin(pulseAnimation);
    final pulseOpacity = 0.3 + 0.4 * math.sin(pulseAnimation);
    final glowAlpha = (pulseOpacity * 0.3 * 255).round();

    // Outer glow
    canvas.drawCircle(
      point,
      8 * pulseScale,
      Paint()
        ..color = lineColor.withAlpha(glowAlpha)
        ..style = PaintingStyle.fill,
    );

    // Inner circle
    canvas.drawCircle(
      point,
      5,
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.fill,
    );

    // White center
    canvas.drawCircle(
      point,
      2.5,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.fill,
    );
  }

  void _drawLeftFade(Canvas canvas, Rect chartRect) {
    final fadeWidth = chartRect.width * 0.1;
    final bgColor = (isDark ? Colors.grey[900] : Colors.grey[50])!;
    final fadeGradient = ui.Gradient.linear(
      Offset(chartRect.left, 0),
      Offset(chartRect.left + fadeWidth, 0),
      [
        bgColor,
        bgColor.withAlpha(0),
      ],
    );

    canvas.drawRect(
      Rect.fromLTWH(chartRect.left, 0, fadeWidth, chartRect.height),
      Paint()..shader = fadeGradient,
    );
  }

  @override
  bool shouldRepaint(_FlowingChartPainter oldDelegate) {
    return oldDelegate.data != data ||
        oldDelegate.fractionalSecond != fractionalSecond ||
        oldDelegate.pulseAnimation != pulseAnimation ||
        oldDelegate.isStale != isStale ||
        oldDelegate.maxPoints != maxPoints ||
        oldDelegate.showYAxis != showYAxis;
  }
}
