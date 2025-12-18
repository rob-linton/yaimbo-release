import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A smoothly animating circular gauge for displaying metrics.
///
/// Features:
/// - Smooth animation between value changes
/// - Configurable min/max range
/// - Optional glow effect when value increases
/// - Graceful stale state handling
class AnimatedGauge extends StatefulWidget {
  /// Current value to display
  final double value;

  /// Minimum value (gauge empty)
  final double minValue;

  /// Maximum value (gauge full)
  final double maxValue;

  /// Primary color of the gauge
  final Color color;

  /// Label shown above the value
  final String? label;

  /// Unit shown after the value
  final String? unit;

  /// Whether data is stale
  final bool isStale;

  /// Size of the gauge
  final double size;

  /// Width of the gauge arc
  final double strokeWidth;

  /// Duration of the animation
  final Duration animationDuration;

  const AnimatedGauge({
    super.key,
    required this.value,
    this.minValue = 0,
    this.maxValue = 100,
    this.color = Colors.blue,
    this.label,
    this.unit,
    this.isStale = false,
    this.size = 120,
    this.strokeWidth = 10,
    this.animationDuration = const Duration(milliseconds: 500),
  });

  @override
  State<AnimatedGauge> createState() => _AnimatedGaugeState();
}

class _AnimatedGaugeState extends State<AnimatedGauge>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _valueAnimation;
  double _previousValue = 0;
  bool _isIncreasing = false;

  @override
  void initState() {
    super.initState();
    _previousValue = widget.value;
    _controller = AnimationController(
      duration: widget.animationDuration,
      vsync: this,
    );
    _valueAnimation = Tween<double>(
      begin: widget.value,
      end: widget.value,
    ).animate(CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    ));
  }

  @override
  void didUpdateWidget(AnimatedGauge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      _isIncreasing = widget.value > _previousValue;
      _previousValue = widget.value;
      _valueAnimation = Tween<double>(
        begin: _valueAnimation.value,
        end: widget.value,
      ).animate(CurvedAnimation(
        parent: _controller,
        curve: Curves.easeOutCubic,
      ));
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return AnimatedBuilder(
      animation: _valueAnimation,
      builder: (context, child) {
        final currentValue = _valueAnimation.value;
        final percentage = ((currentValue - widget.minValue) /
                (widget.maxValue - widget.minValue))
            .clamp(0.0, 1.0);

        return SizedBox(
          width: widget.size,
          height: widget.size + 40, // Extra space for label
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Label
              if (widget.label != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    widget.label!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                    ),
                  ),
                ),

              // Gauge
              SizedBox(
                width: widget.size,
                height: widget.size,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // Gauge arc
                    CustomPaint(
                      size: Size(widget.size, widget.size),
                      painter: _GaugePainter(
                        percentage: percentage,
                        color: widget.isStale ? Colors.grey : widget.color,
                        strokeWidth: widget.strokeWidth,
                        isDark: isDark,
                        showGlow: _isIncreasing && !widget.isStale,
                        animationProgress: _controller.value,
                      ),
                    ),

                    // Value text
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _formatValue(currentValue),
                          style: theme.textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: widget.isStale
                                ? Colors.grey
                                : widget.color,
                          ),
                        ),
                        if (widget.unit != null)
                          Text(
                            widget.unit!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: Colors.grey,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  String _formatValue(double value) {
    if (value >= 1000000) {
      return '${(value / 1000000).toStringAsFixed(1)}M';
    } else if (value >= 1000) {
      return '${(value / 1000).toStringAsFixed(1)}K';
    } else if (value == value.truncateToDouble()) {
      return value.toInt().toString();
    }
    return value.toStringAsFixed(1);
  }
}

class _GaugePainter extends CustomPainter {
  final double percentage;
  final Color color;
  final double strokeWidth;
  final bool isDark;
  final bool showGlow;
  final double animationProgress;

  _GaugePainter({
    required this.percentage,
    required this.color,
    required this.strokeWidth,
    required this.isDark,
    required this.showGlow,
    required this.animationProgress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width - strokeWidth) / 2;

    // Start and sweep angles (270 degrees arc, starting from bottom-left)
    const startAngle = 135 * math.pi / 180; // 135 degrees
    const sweepAngle = 270 * math.pi / 180; // 270 degrees

    // Background arc
    final bgPaint = Paint()
      ..color = (isDark ? Colors.grey[800] : Colors.grey[200])!
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      sweepAngle,
      false,
      bgPaint,
    );

    // Foreground arc
    final fgPaint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final arcSweep = sweepAngle * percentage;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      arcSweep,
      false,
      fgPaint,
    );

    // Glow effect when increasing
    if (showGlow && animationProgress < 1.0) {
      final glowOpacity = (1.0 - animationProgress) * 0.5;
      final glowAlpha = (glowOpacity * 255).round();
      final glowPaint = Paint()
        ..color = color.withAlpha(glowAlpha)
        ..strokeWidth = strokeWidth + 8
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);

      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        arcSweep,
        false,
        glowPaint,
      );
    }

    // End cap indicator
    if (percentage > 0) {
      final endAngle = startAngle + arcSweep;
      final endX = center.dx + radius * math.cos(endAngle);
      final endY = center.dy + radius * math.sin(endAngle);

      canvas.drawCircle(
        Offset(endX, endY),
        strokeWidth / 2 + 2,
        Paint()
          ..color = color
          ..style = PaintingStyle.fill,
      );

      canvas.drawCircle(
        Offset(endX, endY),
        strokeWidth / 4,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.fill,
      );
    }
  }

  @override
  bool shouldRepaint(_GaugePainter oldDelegate) {
    return oldDelegate.percentage != percentage ||
        oldDelegate.color != color ||
        oldDelegate.showGlow != showGlow ||
        oldDelegate.animationProgress != animationProgress;
  }
}

/// A simpler metric card with smooth value transitions
class AnimatedMetricCard extends StatefulWidget {
  final String label;
  final double value;
  final String? unit;
  final Color? color;
  final IconData? icon;
  final bool isStale;
  final Duration animationDuration;

  const AnimatedMetricCard({
    super.key,
    required this.label,
    required this.value,
    this.unit,
    this.color,
    this.icon,
    this.isStale = false,
    this.animationDuration = const Duration(milliseconds: 300),
  });

  @override
  State<AnimatedMetricCard> createState() => _AnimatedMetricCardState();
}

class _AnimatedMetricCardState extends State<AnimatedMetricCard>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _valueAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: widget.animationDuration,
      vsync: this,
    );
    _valueAnimation = Tween<double>(
      begin: widget.value,
      end: widget.value,
    ).animate(CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    ));
  }

  @override
  void didUpdateWidget(AnimatedMetricCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      _valueAnimation = Tween<double>(
        begin: _valueAnimation.value,
        end: widget.value,
      ).animate(CurvedAnimation(
        parent: _controller,
        curve: Curves.easeOutCubic,
      ));
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final displayColor = widget.isStale ? Colors.grey : (widget.color ?? theme.primaryColor);

    return AnimatedBuilder(
      animation: _valueAnimation,
      builder: (context, child) {
        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isDark ? Colors.grey[900] : Colors.grey[50],
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isDark ? Colors.grey[800]! : Colors.grey[200]!,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  if (widget.icon != null) ...[
                    Icon(
                      widget.icon,
                      size: 16,
                      color: displayColor,
                    ),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    widget.label,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    _formatValue(_valueAnimation.value),
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: displayColor,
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
        );
      },
    );
  }

  String _formatValue(double value) {
    if (value >= 1000000) {
      return '${(value / 1000000).toStringAsFixed(1)}M';
    } else if (value >= 1000) {
      return '${(value / 1000).toStringAsFixed(1)}K';
    } else if (value == value.truncateToDouble()) {
      return value.toInt().toString();
    }
    return value.toStringAsFixed(1);
  }
}
