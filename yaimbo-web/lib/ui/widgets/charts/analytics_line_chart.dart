import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

/// Reusable line/area chart widget for time-series analytics data
class AnalyticsLineChart extends StatelessWidget {
  final List<FlSpot> data;
  final List<String> labels;
  final Color lineColor;
  final Color? gradientColor;
  final String? tooltipSuffix;
  final double? maxY;
  final bool showGrid;
  final bool showArea;
  final String Function(double)? formatValue;

  const AnalyticsLineChart({
    super.key,
    required this.data,
    required this.labels,
    required this.lineColor,
    this.gradientColor,
    this.tooltipSuffix,
    this.maxY,
    this.showGrid = true,
    this.showArea = true,
    this.formatValue,
  });

  @override
  Widget build(BuildContext context) {
    if (data.isEmpty) {
      return _buildEmptyState(context);
    }

    final calculatedMaxY = maxY ?? _calculateMaxY();
    final interval = _calculateInterval(calculatedMaxY);

    return LineChart(
      LineChartData(
        gridData: FlGridData(
          show: showGrid,
          drawVerticalLine: false,
          horizontalInterval: interval,
          getDrawingHorizontalLine: (value) => FlLine(
            color: Colors.grey.withAlpha(50),
            strokeWidth: 1,
          ),
        ),
        titlesData: FlTitlesData(
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 30,
              interval: _calculateLabelInterval(),
              getTitlesWidget: (value, meta) {
                final index = value.toInt();
                if (index < 0 || index >= labels.length) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    labels[index],
                    style: TextStyle(
                      fontSize: 10,
                      color: Colors.grey[600],
                    ),
                  ),
                );
              },
            ),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 50,
              interval: interval,
              getTitlesWidget: (value, meta) {
                if (value == 0 && calculatedMaxY > 0) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    formatValue?.call(value) ?? _defaultFormatValue(value),
                    style: TextStyle(
                      fontSize: 10,
                      color: Colors.grey[600],
                    ),
                  ),
                );
              },
            ),
          ),
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
        ),
        borderData: FlBorderData(show: false),
        minX: 0,
        maxX: (data.length - 1).toDouble(),
        minY: 0,
        maxY: calculatedMaxY,
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (touchedSpot) => Colors.grey[800]!,
            tooltipRoundedRadius: 8,
            getTooltipItems: (touchedSpots) {
              return touchedSpots.map((spot) {
                final index = spot.x.toInt();
                final label = index < labels.length ? labels[index] : '';
                final value = formatValue?.call(spot.y) ?? _defaultFormatValue(spot.y);
                final suffix = tooltipSuffix ?? '';
                return LineTooltipItem(
                  '$label\n$value $suffix',
                  const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                );
              }).toList();
            },
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: data,
            isCurved: true,
            curveSmoothness: 0.3,
            color: lineColor,
            barWidth: 2,
            isStrokeCapRound: true,
            dotData: const FlDotData(show: false),
            belowBarData: showArea
                ? BarAreaData(
                    show: true,
                    gradient: LinearGradient(
                      colors: [
                        (gradientColor ?? lineColor).withAlpha(100),
                        (gradientColor ?? lineColor).withAlpha(20),
                      ],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  )
                : BarAreaData(show: false),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.show_chart,
            size: 48,
            color: Colors.grey[400],
          ),
          const SizedBox(height: 8),
          Text(
            'No data available',
            style: TextStyle(
              color: Colors.grey[600],
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }

  double _calculateMaxY() {
    if (data.isEmpty) return 100;
    final maxValue = data.map((s) => s.y).reduce(max);
    if (maxValue == 0) return 100;
    // Add 10% padding
    return maxValue * 1.1;
  }

  double _calculateInterval(double maxY) {
    if (maxY <= 0) return 1;
    // Target ~5 grid lines
    final rawInterval = maxY / 5;
    // Round to nice numbers
    final magnitude = pow(10, (log(rawInterval) / ln10).floor()).toDouble();
    final normalized = rawInterval / magnitude;
    double niceInterval;
    if (normalized <= 1) {
      niceInterval = 1;
    } else if (normalized <= 2) {
      niceInterval = 2;
    } else if (normalized <= 5) {
      niceInterval = 5;
    } else {
      niceInterval = 10;
    }
    return niceInterval * magnitude;
  }

  double _calculateLabelInterval() {
    if (labels.length <= 7) return 1;
    if (labels.length <= 14) return 2;
    if (labels.length <= 30) return 5;
    return 10;
  }

  String _defaultFormatValue(double value) {
    if (value >= 1000000) {
      return '${(value / 1000000).toStringAsFixed(1)}M';
    } else if (value >= 1000) {
      return '${(value / 1000).toStringAsFixed(1)}K';
    }
    return value.toInt().toString();
  }
}

/// Stacked area chart for showing multiple data series (e.g., bytes in/out)
class AnalyticsStackedAreaChart extends StatelessWidget {
  final List<FlSpot> data1;
  final List<FlSpot> data2;
  final List<String> labels;
  final Color color1;
  final Color color2;
  final String legend1;
  final String legend2;
  final String Function(double)? formatValue;

  const AnalyticsStackedAreaChart({
    super.key,
    required this.data1,
    required this.data2,
    required this.labels,
    required this.color1,
    required this.color2,
    required this.legend1,
    required this.legend2,
    this.formatValue,
  });

  @override
  Widget build(BuildContext context) {
    if (data1.isEmpty && data2.isEmpty) {
      return _buildEmptyState();
    }

    final maxY = _calculateMaxY();
    final interval = _calculateInterval(maxY);

    return Column(
      children: [
        // Legend
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _buildLegendItem(color1, legend1),
            const SizedBox(width: 16),
            _buildLegendItem(color2, legend2),
          ],
        ),
        const SizedBox(height: 8),
        // Chart
        Expanded(
          child: LineChart(
            LineChartData(
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                horizontalInterval: interval,
                getDrawingHorizontalLine: (value) => FlLine(
                  color: Colors.grey.withAlpha(50),
                  strokeWidth: 1,
                ),
              ),
              titlesData: FlTitlesData(
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 30,
                    interval: _calculateLabelInterval(),
                    getTitlesWidget: (value, meta) {
                      final index = value.toInt();
                      if (index < 0 || index >= labels.length) {
                        return const SizedBox.shrink();
                      }
                      return Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          labels[index],
                          style: TextStyle(
                            fontSize: 10,
                            color: Colors.grey[600],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 50,
                    interval: interval,
                    getTitlesWidget: (value, meta) {
                      if (value == 0 && maxY > 0) {
                        return const SizedBox.shrink();
                      }
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Text(
                          formatValue?.call(value) ?? _formatBytes(value),
                          style: TextStyle(
                            fontSize: 10,
                            color: Colors.grey[600],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                topTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                rightTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
              ),
              borderData: FlBorderData(show: false),
              minX: 0,
              maxX: (max(data1.length, data2.length) - 1).toDouble(),
              minY: 0,
              maxY: maxY,
              lineTouchData: LineTouchData(
                touchTooltipData: LineTouchTooltipData(
                  getTooltipColor: (touchedSpot) => Colors.grey[800]!,
                  tooltipRoundedRadius: 8,
                  getTooltipItems: (touchedSpots) {
                    return touchedSpots.map((spot) {
                      final index = spot.x.toInt();
                      final label = index < labels.length ? labels[index] : '';
                      final value = formatValue?.call(spot.y) ?? _formatBytes(spot.y);
                      final seriesName = spot.barIndex == 0 ? legend1 : legend2;
                      return LineTooltipItem(
                        '$label\n$seriesName: $value',
                        const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      );
                    }).toList();
                  },
                ),
              ),
              lineBarsData: [
                LineChartBarData(
                  spots: data1,
                  isCurved: true,
                  curveSmoothness: 0.3,
                  color: color1,
                  barWidth: 2,
                  isStrokeCapRound: true,
                  dotData: const FlDotData(show: false),
                  belowBarData: BarAreaData(
                    show: true,
                    gradient: LinearGradient(
                      colors: [
                        color1.withAlpha(100),
                        color1.withAlpha(20),
                      ],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                ),
                LineChartBarData(
                  spots: data2,
                  isCurved: true,
                  curveSmoothness: 0.3,
                  color: color2,
                  barWidth: 2,
                  isStrokeCapRound: true,
                  dotData: const FlDotData(show: false),
                  belowBarData: BarAreaData(
                    show: true,
                    gradient: LinearGradient(
                      colors: [
                        color2.withAlpha(100),
                        color2.withAlpha(20),
                      ],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLegendItem(Color color, String label) {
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
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: Colors.grey[600],
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.show_chart,
            size: 48,
            color: Colors.grey[400],
          ),
          const SizedBox(height: 8),
          Text(
            'No data available',
            style: TextStyle(
              color: Colors.grey[600],
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }

  double _calculateMaxY() {
    if (data1.isEmpty && data2.isEmpty) return 100;
    final max1 = data1.isEmpty ? 0.0 : data1.map((s) => s.y).reduce(max);
    final max2 = data2.isEmpty ? 0.0 : data2.map((s) => s.y).reduce(max);
    final maxValue = max(max1, max2);
    if (maxValue == 0) return 100;
    return maxValue * 1.1;
  }

  double _calculateInterval(double maxY) {
    if (maxY <= 0) return 1;
    final rawInterval = maxY / 5;
    final magnitude = pow(10, (log(rawInterval) / ln10).floor()).toDouble();
    final normalized = rawInterval / magnitude;
    double niceInterval;
    if (normalized <= 1) {
      niceInterval = 1;
    } else if (normalized <= 2) {
      niceInterval = 2;
    } else if (normalized <= 5) {
      niceInterval = 5;
    } else {
      niceInterval = 10;
    }
    return niceInterval * magnitude;
  }

  double _calculateLabelInterval() {
    final length = max(data1.length, data2.length);
    if (length <= 7) return 1;
    if (length <= 14) return 2;
    if (length <= 30) return 5;
    return 10;
  }

  String _formatBytes(double bytes) {
    if (bytes >= 1073741824) {
      return '${(bytes / 1073741824).toStringAsFixed(1)}GB';
    } else if (bytes >= 1048576) {
      return '${(bytes / 1048576).toStringAsFixed(1)}MB';
    } else if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)}KB';
    }
    return '${bytes.toInt()}B';
  }
}
