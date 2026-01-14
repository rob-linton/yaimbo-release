import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Data for a single month's usage
class MonthlyUsageData {
  final int year;
  final int month;
  final int peakRps;
  final int bandwidthGb;

  const MonthlyUsageData({
    required this.year,
    required this.month,
    required this.peakRps,
    required this.bandwidthGb,
  });

  String get monthLabel {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    return months[month - 1];
  }

  factory MonthlyUsageData.fromJson(Map<String, dynamic> json) {
    return MonthlyUsageData(
      year: json['year'] as int,
      month: json['month'] as int,
      peakRps: json['peak_rps'] as int? ?? 0,
      bandwidthGb: json['bandwidth_gb'] as int? ?? 0,
    );
  }
}

/// Usage trends chart showing RPS and Bandwidth over time
class UsageTrendsChart extends StatefulWidget {
  final String title;
  final List<MonthlyUsageData> months;
  final int rpsLimit;
  final int bandwidthLimitGb;
  final bool isLoading;

  const UsageTrendsChart({
    super.key,
    required this.title,
    required this.months,
    this.rpsLimit = 0,
    this.bandwidthLimitGb = 0,
    this.isLoading = false,
  });

  @override
  State<UsageTrendsChart> createState() => _UsageTrendsChartState();
}

class _UsageTrendsChartState extends State<UsageTrendsChart>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;
  int? _hoveredBarIndex;
  String? _hoveredBarType; // 'rps' or 'bandwidth'

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 600),
      vsync: this,
    );
    _animation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    _controller.forward();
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
            Row(
              children: [
                Text(
                  widget.title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                // Legend
                _buildLegendItem('RPS', AppTheme.info, isDark),
                const SizedBox(width: 16),
                _buildLegendItem('Bandwidth', AppTheme.success, isDark),
              ],
            ),
            const SizedBox(height: 20),
            SizedBox(
              height: 200,
              child: widget.isLoading
                  ? _buildLoadingState(isDark)
                  : widget.months.isEmpty
                      ? _buildEmptyState(isDark)
                      : _buildChart(isDark),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLegendItem(String label, Color color, bool isDark) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
        ),
      ],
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
            Icons.bar_chart_outlined,
            size: 40,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
          const SizedBox(height: 8),
          Text(
            'No usage data yet',
            style: TextStyle(
              fontSize: 12,
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChart(bool isDark) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return MouseRegion(
          onExit: (_) => setState(() {
            _hoveredBarIndex = null;
            _hoveredBarType = null;
          }),
          child: AnimatedBuilder(
            animation: _animation,
            builder: (context, _) {
              return CustomPaint(
                size: Size(constraints.maxWidth, constraints.maxHeight),
                painter: _UsageTrendsPainter(
                  months: widget.months,
                  rpsLimit: widget.rpsLimit,
                  bandwidthLimitGb: widget.bandwidthLimitGb,
                  animationProgress: _animation.value,
                  hoveredBarIndex: _hoveredBarIndex,
                  hoveredBarType: _hoveredBarType,
                  isDark: isDark,
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _UsageTrendsPainter extends CustomPainter {
  final List<MonthlyUsageData> months;
  final int rpsLimit;
  final int bandwidthLimitGb;
  final double animationProgress;
  final int? hoveredBarIndex;
  final String? hoveredBarType;
  final bool isDark;

  _UsageTrendsPainter({
    required this.months,
    required this.rpsLimit,
    required this.bandwidthLimitGb,
    required this.animationProgress,
    this.hoveredBarIndex,
    this.hoveredBarType,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (months.isEmpty) return;

    final leftPadding = 50.0;
    final rightPadding = 50.0;
    final topPadding = 20.0;
    final bottomPadding = 30.0;

    final chartWidth = size.width - leftPadding - rightPadding;
    final chartHeight = size.height - topPadding - bottomPadding;

    // Calculate max values for scaling
    final maxRps = math.max(
      rpsLimit > 0 ? rpsLimit : 1,
      months.map((m) => m.peakRps).reduce(math.max),
    );
    final maxBw = math.max(
      bandwidthLimitGb > 0 ? bandwidthLimitGb : 1,
      months.map((m) => m.bandwidthGb).reduce(math.max),
    );

    // Bar dimensions
    final groupWidth = chartWidth / months.length;
    final barWidth = (groupWidth - 20) / 2; // Two bars per group with spacing
    final barSpacing = 4.0;

    // Colors
    final rpsColor = AppTheme.info;
    final bwColor = AppTheme.success;
    final gridColor = isDark
        ? Colors.white.withAlpha(25)
        : Colors.black.withAlpha(25);
    final textColor = isDark
        ? AppTheme.darkTextSecondary
        : AppTheme.lightTextSecondary;

    // Draw grid lines
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;

    for (var i = 0; i <= 4; i++) {
      final y = topPadding + (chartHeight * i / 4);
      canvas.drawLine(
        Offset(leftPadding, y),
        Offset(size.width - rightPadding, y),
        gridPaint,
      );
    }

    // Draw RPS bars (left side of each group)
    for (var i = 0; i < months.length; i++) {
      final month = months[i];
      final groupX = leftPadding + (groupWidth * i) + groupWidth / 2;
      final barX = groupX - barWidth - barSpacing / 2;

      final barHeight = maxRps > 0
          ? (month.peakRps / maxRps) * chartHeight * animationProgress
          : 0.0;
      final barY = topPadding + chartHeight - barHeight;

      final isHovered = hoveredBarIndex == i && hoveredBarType == 'rps';
      final paint = Paint()
        ..color = isHovered ? rpsColor : rpsColor.withAlpha(200)
        ..style = PaintingStyle.fill;

      final rect = RRect.fromRectAndCorners(
        Rect.fromLTWH(barX, barY, barWidth, barHeight),
        topLeft: const Radius.circular(4),
        topRight: const Radius.circular(4),
      );
      canvas.drawRRect(rect, paint);

      // Draw value label on top of bar
      if (barHeight > 20) {
        final valuePainter = TextPainter(
          text: TextSpan(
            text: _formatNumber(month.peakRps),
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w500,
              color: Colors.white,
            ),
          ),
          textDirection: TextDirection.ltr,
        );
        valuePainter.layout();
        valuePainter.paint(
          canvas,
          Offset(barX + (barWidth - valuePainter.width) / 2, barY + 4),
        );
      }
    }

    // Draw Bandwidth bars (right side of each group)
    for (var i = 0; i < months.length; i++) {
      final month = months[i];
      final groupX = leftPadding + (groupWidth * i) + groupWidth / 2;
      final barX = groupX + barSpacing / 2;

      final barHeight = maxBw > 0
          ? (month.bandwidthGb / maxBw) * chartHeight * animationProgress
          : 0.0;
      final barY = topPadding + chartHeight - barHeight;

      final isHovered = hoveredBarIndex == i && hoveredBarType == 'bandwidth';
      final paint = Paint()
        ..color = isHovered ? bwColor : bwColor.withAlpha(200)
        ..style = PaintingStyle.fill;

      final rect = RRect.fromRectAndCorners(
        Rect.fromLTWH(barX, barY, barWidth, barHeight),
        topLeft: const Radius.circular(4),
        topRight: const Radius.circular(4),
      );
      canvas.drawRRect(rect, paint);

      // Draw value label on top of bar
      if (barHeight > 20) {
        final valuePainter = TextPainter(
          text: TextSpan(
            text: '${month.bandwidthGb}GB',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w500,
              color: Colors.white,
            ),
          ),
          textDirection: TextDirection.ltr,
        );
        valuePainter.layout();
        valuePainter.paint(
          canvas,
          Offset(barX + (barWidth - valuePainter.width) / 2, barY + 4),
        );
      }
    }

    // Draw month labels at bottom
    for (var i = 0; i < months.length; i++) {
      final month = months[i];
      final groupX = leftPadding + (groupWidth * i) + groupWidth / 2;

      final labelPainter = TextPainter(
        text: TextSpan(
          text: month.monthLabel,
          style: TextStyle(
            fontSize: 11,
            color: textColor,
          ),
        ),
        textDirection: TextDirection.ltr,
      );
      labelPainter.layout();
      labelPainter.paint(
        canvas,
        Offset(groupX - labelPainter.width / 2, size.height - bottomPadding + 8),
      );
    }

    // Draw RPS scale on left
    for (var i = 0; i <= 4; i++) {
      final value = (maxRps * (4 - i) / 4).round();
      final y = topPadding + (chartHeight * i / 4);

      final labelPainter = TextPainter(
        text: TextSpan(
          text: _formatNumber(value),
          style: TextStyle(
            fontSize: 10,
            color: rpsColor.withAlpha(200),
          ),
        ),
        textDirection: TextDirection.ltr,
      );
      labelPainter.layout();
      labelPainter.paint(
        canvas,
        Offset(leftPadding - labelPainter.width - 8, y - labelPainter.height / 2),
      );
    }

    // Draw Bandwidth scale on right
    for (var i = 0; i <= 4; i++) {
      final value = (maxBw * (4 - i) / 4).round();
      final y = topPadding + (chartHeight * i / 4);

      final labelPainter = TextPainter(
        text: TextSpan(
          text: '${value}GB',
          style: TextStyle(
            fontSize: 10,
            color: bwColor.withAlpha(200),
          ),
        ),
        textDirection: TextDirection.ltr,
      );
      labelPainter.layout();
      labelPainter.paint(
        canvas,
        Offset(size.width - rightPadding + 8, y - labelPainter.height / 2),
      );
    }

    // Draw limit lines if set
    if (rpsLimit > 0 && rpsLimit <= maxRps) {
      final limitY = topPadding + chartHeight - (rpsLimit / maxRps * chartHeight);
      final limitPaint = Paint()
        ..color = rpsColor.withAlpha(150)
        ..strokeWidth = 1.5
        ..style = PaintingStyle.stroke;

      // Dashed line
      const dashWidth = 5.0;
      const dashSpace = 3.0;
      var startX = leftPadding;
      while (startX < size.width - rightPadding) {
        canvas.drawLine(
          Offset(startX, limitY),
          Offset(math.min(startX + dashWidth, size.width - rightPadding), limitY),
          limitPaint,
        );
        startX += dashWidth + dashSpace;
      }
    }

    if (bandwidthLimitGb > 0 && bandwidthLimitGb <= maxBw) {
      final limitY = topPadding + chartHeight - (bandwidthLimitGb / maxBw * chartHeight);
      final limitPaint = Paint()
        ..color = bwColor.withAlpha(150)
        ..strokeWidth = 1.5
        ..style = PaintingStyle.stroke;

      // Dashed line
      const dashWidth = 5.0;
      const dashSpace = 3.0;
      var startX = leftPadding;
      while (startX < size.width - rightPadding) {
        canvas.drawLine(
          Offset(startX, limitY),
          Offset(math.min(startX + dashWidth, size.width - rightPadding), limitY),
          limitPaint,
        );
        startX += dashWidth + dashSpace;
      }
    }
  }

  String _formatNumber(int value) {
    if (value >= 1000000) {
      return '${(value / 1000000).toStringAsFixed(1)}M';
    } else if (value >= 1000) {
      return '${(value / 1000).toStringAsFixed(1)}K';
    }
    return value.toString();
  }

  @override
  bool shouldRepaint(_UsageTrendsPainter oldDelegate) {
    return oldDelegate.months != months ||
        oldDelegate.animationProgress != animationProgress ||
        oldDelegate.hoveredBarIndex != hoveredBarIndex ||
        oldDelegate.hoveredBarType != hoveredBarType ||
        oldDelegate.rpsLimit != rpsLimit ||
        oldDelegate.bandwidthLimitGb != bandwidthLimitGb;
  }
}
