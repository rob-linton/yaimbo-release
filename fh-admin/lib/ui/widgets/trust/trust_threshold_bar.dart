import 'package:flutter/material.dart';

/// A visual bar showing how WAF thresholds work with trust adjustments
///
/// Shows a horizontal bar with:
/// - Base threshold marker
/// - Trust adjustment visualization
/// - Effective threshold marker
/// - Score indicator (if provided)
class TrustThresholdBar extends StatelessWidget {
  /// The base WAF anomaly threshold (typically 5)
  final int baseThreshold;

  /// The trust level adjustment (positive = more lenient, negative = stricter)
  final int adjustment;

  /// Optional: current WAF score to show on the bar
  final int? currentScore;

  /// Maximum score to display (for scaling)
  final int maxScore;

  /// Height of the bar
  final double height;

  /// Color for the threshold zone
  final Color thresholdColor;

  /// Color for the adjustment zone
  final Color adjustmentColor;

  /// Whether to show labels
  final bool showLabels;

  const TrustThresholdBar({
    super.key,
    required this.baseThreshold,
    required this.adjustment,
    this.currentScore,
    this.maxScore = 15,
    this.height = 32,
    this.thresholdColor = Colors.blue,
    this.adjustmentColor = Colors.green,
    this.showLabels = true,
  });

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final effectiveThreshold = baseThreshold + adjustment;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Labels row
        if (showLabels)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: [
                Text(
                  'WAF Score',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: isDarkMode ? Colors.grey.shade400 : Colors.grey.shade700,
                  ),
                ),
                const Spacer(),
                Text(
                  'Effective: $effectiveThreshold',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: adjustment > 0
                        ? Colors.green
                        : (adjustment < 0 ? Colors.orange : Colors.grey),
                  ),
                ),
              ],
            ),
          ),

        // The bar
        SizedBox(
          height: height,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final basePosition = (baseThreshold / maxScore) * width;
              final effectivePosition = (effectiveThreshold / maxScore).clamp(0.0, 1.0) * width;
              final scorePosition = currentScore != null
                  ? ((currentScore! / maxScore).clamp(0.0, 1.0) * width)
                  : null;

              return Stack(
                children: [
                  // Background track
                  Container(
                    decoration: BoxDecoration(
                      color: isDarkMode ? Colors.grey.shade800 : Colors.grey.shade200,
                      borderRadius: BorderRadius.circular(height / 2),
                    ),
                  ),

                  // Base threshold zone (0 to base)
                  Positioned(
                    left: 0,
                    child: Container(
                      width: basePosition,
                      height: height,
                      decoration: BoxDecoration(
                        color: Colors.green.withAlpha(60),
                        borderRadius: BorderRadius.horizontal(
                          left: Radius.circular(height / 2),
                          right: adjustment <= 0 ? Radius.zero : Radius.circular(height / 2),
                        ),
                      ),
                    ),
                  ),

                  // Adjustment zone (between base and effective)
                  if (adjustment != 0)
                    Positioned(
                      left: adjustment > 0 ? basePosition : effectivePosition,
                      child: Container(
                        width: (effectivePosition - basePosition).abs(),
                        height: height,
                        decoration: BoxDecoration(
                          color: adjustment > 0
                              ? Colors.green.withAlpha(100)
                              : Colors.orange.withAlpha(100),
                          borderRadius: adjustment > 0
                              ? BorderRadius.horizontal(right: Radius.circular(height / 2))
                              : BorderRadius.horizontal(left: Radius.circular(height / 2)),
                        ),
                      ),
                    ),

                  // Block zone (beyond effective threshold)
                  Positioned(
                    left: effectivePosition,
                    right: 0,
                    child: Container(
                      height: height,
                      decoration: BoxDecoration(
                        color: Colors.red.withAlpha(40),
                        borderRadius: BorderRadius.horizontal(
                          right: Radius.circular(height / 2),
                        ),
                      ),
                    ),
                  ),

                  // Base threshold marker
                  Positioned(
                    left: basePosition - 1,
                    child: Container(
                      width: 2,
                      height: height,
                      color: thresholdColor.withAlpha(150),
                    ),
                  ),

                  // Effective threshold marker
                  Positioned(
                    left: effectivePosition - 1.5,
                    child: Container(
                      width: 3,
                      height: height,
                      decoration: BoxDecoration(
                        color: adjustment > 0
                            ? Colors.green
                            : (adjustment < 0 ? Colors.orange : thresholdColor),
                        borderRadius: BorderRadius.circular(1.5),
                      ),
                    ),
                  ),

                  // Current score indicator
                  if (scorePosition != null)
                    Positioned(
                      left: scorePosition - 6,
                      top: 0,
                      bottom: 0,
                      child: Container(
                        width: 12,
                        decoration: BoxDecoration(
                          color: currentScore! >= effectiveThreshold
                              ? Colors.red
                              : Colors.grey.shade700,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white,
                            width: 2,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withAlpha(40),
                              blurRadius: 4,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                      ),
                    ),

                  // Number labels on the bar
                  Positioned(
                    left: 4,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: Text(
                        '0',
                        style: TextStyle(
                          fontSize: 9,
                          color: isDarkMode ? Colors.grey.shade400 : Colors.grey.shade600,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: basePosition - 6,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: Text(
                        '$baseThreshold',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w600,
                          color: thresholdColor,
                        ),
                      ),
                    ),
                  ),
                  if (adjustment != 0)
                    Positioned(
                      left: effectivePosition - 8,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: Text(
                          '$effectiveThreshold',
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                            color: adjustment > 0 ? Colors.green : Colors.orange,
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    right: 4,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: Text(
                        '$maxScore',
                        style: TextStyle(
                          fontSize: 9,
                          color: isDarkMode ? Colors.grey.shade400 : Colors.grey.shade600,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),

        // Legend
        if (showLabels)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                _buildLegendItem('Allowed', Colors.green, isDarkMode),
                const SizedBox(width: 16),
                if (adjustment > 0)
                  _buildLegendItem('+$adjustment buffer', Colors.green.shade300, isDarkMode),
                if (adjustment < 0)
                  _buildLegendItem('$adjustment stricter', Colors.orange, isDarkMode),
                const Spacer(),
                _buildLegendItem('Blocked', Colors.red, isDarkMode),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildLegendItem(String label, Color color, bool isDarkMode) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color.withAlpha(100),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 10,
            color: isDarkMode ? Colors.grey.shade400 : Colors.grey.shade600,
          ),
        ),
      ],
    );
  }
}

/// A compact inline threshold indicator
class TrustThresholdIndicator extends StatelessWidget {
  final int baseThreshold;
  final int adjustment;
  final double width;

  const TrustThresholdIndicator({
    super.key,
    required this.baseThreshold,
    required this.adjustment,
    this.width = 60,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveThreshold = baseThreshold + adjustment;
    final color = adjustment > 0
        ? Colors.green
        : (adjustment < 0 ? Colors.orange : Colors.grey);

    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withAlpha(25),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withAlpha(80)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$baseThreshold',
            style: TextStyle(
              fontSize: 12,
              color: Colors.grey.shade600,
              decoration: adjustment != 0 ? TextDecoration.lineThrough : null,
            ),
          ),
          if (adjustment != 0) ...[
            Icon(
              adjustment > 0 ? Icons.arrow_forward : Icons.arrow_forward,
              size: 10,
              color: color,
            ),
            Text(
              '$effectiveThreshold',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
