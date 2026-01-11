import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

/// Reusable bar chart widget for categorical analytics data
class AnalyticsBarChart extends StatelessWidget {
  final List<double> values;
  final List<String> labels;
  final Color barColor;
  final String? tooltipSuffix;
  final double? maxY;
  final String Function(double)? formatValue;

  const AnalyticsBarChart({
    super.key,
    required this.values,
    required this.labels,
    required this.barColor,
    this.tooltipSuffix,
    this.maxY,
    this.formatValue,
  });

  @override
  Widget build(BuildContext context) {
    if (values.isEmpty) {
      return _buildEmptyState();
    }

    final calculatedMaxY = maxY ?? _calculateMaxY();
    final interval = _calculateInterval(calculatedMaxY);

    return BarChart(
      BarChartData(
        alignment: BarChartAlignment.spaceAround,
        maxY: calculatedMaxY,
        barTouchData: BarTouchData(
          enabled: true,
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (group) => Colors.grey[800]!,
            tooltipRoundedRadius: 8,
            getTooltipItem: (group, groupIndex, rod, rodIndex) {
              final label = groupIndex < labels.length ? labels[groupIndex] : '';
              final value = formatValue?.call(rod.toY) ?? _defaultFormatValue(rod.toY);
              final suffix = tooltipSuffix ?? '';
              return BarTooltipItem(
                '$label\n$value $suffix',
                const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              );
            },
          ),
        ),
        titlesData: FlTitlesData(
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 30,
              getTitlesWidget: (value, meta) {
                final index = value.toInt();
                if (index < 0 || index >= labels.length) {
                  return const SizedBox.shrink();
                }
                // Show every nth label depending on data size
                final interval = _calculateLabelInterval();
                if (index % interval != 0) {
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
              reservedSize: 40,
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
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: interval,
          getDrawingHorizontalLine: (value) => FlLine(
            color: Colors.grey.withAlpha(50),
            strokeWidth: 1,
          ),
        ),
        borderData: FlBorderData(show: false),
        barGroups: values.asMap().entries.map((entry) {
          return BarChartGroupData(
            x: entry.key,
            barRods: [
              BarChartRodData(
                toY: entry.value,
                color: barColor,
                width: _calculateBarWidth(),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(4),
                ),
              ),
            ],
          );
        }).toList(),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.bar_chart,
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
    if (values.isEmpty) return 10;
    final maxValue = values.reduce(max);
    if (maxValue == 0) return 10;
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

  int _calculateLabelInterval() {
    if (labels.length <= 7) return 1;
    if (labels.length <= 14) return 2;
    if (labels.length <= 30) return 5;
    return 10;
  }

  double _calculateBarWidth() {
    if (values.length <= 7) return 16;
    if (values.length <= 14) return 12;
    if (values.length <= 30) return 8;
    return 6;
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
