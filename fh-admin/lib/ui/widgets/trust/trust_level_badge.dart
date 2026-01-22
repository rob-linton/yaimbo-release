import 'package:flutter/material.dart';

import '../../../providers/trust_provider.dart';

/// Compact badge showing trust level with color coding
///
/// Used in connection table rows to show at-a-glance trust status.
/// Colors: grey=Unknown, blue=Establishing, green=Trusted, orange=Suspect, red=Malicious
class TrustLevelBadge extends StatelessWidget {
  final int? trustLevel;
  final bool compact;
  final bool showIcon;

  const TrustLevelBadge({
    super.key,
    required this.trustLevel,
    this.compact = false,
    this.showIcon = true,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final level = trustLevel ?? 0;
    final color = _getColor(level);
    final name = _getName(level);
    final icon = _getIcon(level);

    if (compact) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isDark ? 0.2 : 0.1),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: color.withValues(alpha: 0.5),
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showIcon) ...[
              Icon(icon, size: 12, color: color),
              const SizedBox(width: 4),
            ],
            Text(
              name,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.2 : 0.1),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: color.withValues(alpha: 0.6),
          width: 1.5,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showIcon) ...[
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 6),
          ],
          Text(
            name,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Color _getColor(int level) {
    switch (level) {
      case 0:
        return Colors.grey;
      case 1:
        return Colors.blue;
      case 2:
        return Colors.green;
      case 3:
        return Colors.orange;
      case 4:
        return Colors.red;
      default:
        return Colors.grey;
    }
  }

  String _getName(int level) {
    return getTrustLevelName(level);
  }

  IconData _getIcon(int level) {
    switch (level) {
      case 0:
        return Icons.help_outline;
      case 1:
        return Icons.trending_up;
      case 2:
        return Icons.verified;
      case 3:
        return Icons.warning_amber;
      case 4:
        return Icons.block;
      default:
        return Icons.help_outline;
    }
  }
}

/// Loading placeholder for trust badge
class TrustLevelBadgeLoading extends StatelessWidget {
  final bool compact;

  const TrustLevelBadgeLoading({super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 10,
        vertical: compact ? 2 : 4,
      ),
      decoration: BoxDecoration(
        color: (isDark ? Colors.grey.shade800 : Colors.grey.shade200)
            .withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(compact ? 4 : 6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: compact ? 10 : 12,
            height: compact ? 10 : 12,
            child: CircularProgressIndicator(
              strokeWidth: 1.5,
              color: isDark ? Colors.grey.shade600 : Colors.grey.shade400,
            ),
          ),
          SizedBox(width: compact ? 4 : 6),
          Text(
            '...',
            style: TextStyle(
              fontSize: compact ? 11 : 12,
              color: isDark ? Colors.grey.shade500 : Colors.grey.shade600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Badge that shows "Not tracked" when trust system is disabled or IP not found
class TrustLevelBadgeNotTracked extends StatelessWidget {
  final bool compact;

  const TrustLevelBadgeNotTracked({super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 10,
        vertical: compact ? 2 : 4,
      ),
      decoration: BoxDecoration(
        color: (isDark ? Colors.grey.shade800 : Colors.grey.shade200)
            .withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(compact ? 4 : 6),
        border: Border.all(
          color: (isDark ? Colors.grey.shade700 : Colors.grey.shade300),
          width: 1,
        ),
      ),
      child: Text(
        compact ? '—' : 'Not tracked',
        style: TextStyle(
          fontSize: compact ? 11 : 12,
          color: isDark ? Colors.grey.shade500 : Colors.grey.shade600,
          fontStyle: FontStyle.italic,
        ),
      ),
    );
  }
}
