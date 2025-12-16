import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class StatusBadge extends StatelessWidget {
  final String status;
  final bool enabled;

  const StatusBadge({
    super.key,
    required this.status,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final (color, label) = _getStatusInfo();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withAlpha(25),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withAlpha(100)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  (Color, String) _getStatusInfo() {
    if (!enabled) {
      return (AppTheme.darkTextSecondary, 'Disabled');
    }

    switch (status.toLowerCase()) {
      case 'active':
        return (AppTheme.success, 'Active');
      case 'suspended':
        return (AppTheme.error, 'Suspended');
      case 'pending':
        return (AppTheme.warning, 'Pending');
      case 'archived':
        return (AppTheme.darkTextSecondary, 'Archived');
      default:
        return (AppTheme.info, status);
    }
  }
}

class EnabledBadge extends StatelessWidget {
  final bool enabled;

  const EnabledBadge({
    super.key,
    required this.enabled,
  });

  @override
  Widget build(BuildContext context) {
    final color = enabled ? AppTheme.success : AppTheme.darkTextSecondary;
    final label = enabled ? 'Enabled' : 'Disabled';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withAlpha(25),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
