import 'package:flutter/material.dart';

/// A reusable progress bar widget for displaying quota usage.
///
/// Shows "X of Y used" with a color-coded progress bar:
/// - Normal (primary): < 80% used
/// - Warning (orange): >= 80% used
/// - Over limit (red): > 100% used
/// - Unlimited: Shows just the used count with "(unlimited)" label
class QuotaUsageBar extends StatelessWidget {
  final String label;
  final int used;
  final int limit;
  final String? unit;

  const QuotaUsageBar({
    super.key,
    required this.label,
    required this.used,
    required this.limit,
    this.unit,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    // Calculate ratio and determine color
    final ratio = limit > 0 ? (used / limit).clamp(0.0, 1.0) : 0.0;
    final isNearLimit = ratio >= 0.8;
    final isOverLimit = used > limit && limit > 0;

    final color = isOverLimit
        ? Colors.red
        : isNearLimit
            ? Colors.orange
            : theme.colorScheme.primary;

    // Format the usage text
    final usageText = limit == 0
        ? '$used${unit ?? ''} (unlimited)'
        : '$used of $limit${unit ?? ''}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                color: isDark ? Colors.grey[400] : Colors.grey[700],
              ),
            ),
            Text(
              usageText,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: isOverLimit
                    ? Colors.red
                    : (isDark ? Colors.grey[300] : Colors.grey[800]),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: limit > 0 ? ratio : 0,
            backgroundColor: color.withAlpha(40),
            valueColor: AlwaysStoppedAnimation(color),
            minHeight: 6,
          ),
        ),
      ],
    );
  }
}

/// A variant that accepts double values (useful for bandwidth in GB)
class QuotaUsageBarDouble extends StatelessWidget {
  final String label;
  final double used;
  final double limit;
  final String? unit;
  final int decimalPlaces;

  const QuotaUsageBarDouble({
    super.key,
    required this.label,
    required this.used,
    required this.limit,
    this.unit,
    this.decimalPlaces = 1,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    // Calculate ratio and determine color
    final ratio = limit > 0 ? (used / limit).clamp(0.0, 1.0) : 0.0;
    final isNearLimit = ratio >= 0.8;
    final isOverLimit = used > limit && limit > 0;

    final color = isOverLimit
        ? Colors.red
        : isNearLimit
            ? Colors.orange
            : theme.colorScheme.primary;

    // Format the usage text
    final usedStr = used.toStringAsFixed(decimalPlaces);
    final limitStr = limit.toStringAsFixed(decimalPlaces);
    final usageText = limit == 0
        ? '$usedStr${unit ?? ''} (unlimited)'
        : '$usedStr of $limitStr${unit ?? ''}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                color: isDark ? Colors.grey[400] : Colors.grey[700],
              ),
            ),
            Text(
              usageText,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: isOverLimit
                    ? Colors.red
                    : (isDark ? Colors.grey[300] : Colors.grey[800]),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: limit > 0 ? ratio : 0,
            backgroundColor: color.withAlpha(40),
            valueColor: AlwaysStoppedAnimation(color),
            minHeight: 6,
          ),
        ),
      ],
    );
  }
}
