import 'package:flutter/material.dart';

import '../../../providers/screen_context_provider.dart';
import '../../theme/app_theme.dart';

/// Shows the current screen context in a compact bar.
class DrawerContextBar extends StatelessWidget {
  final ScreenContext context;
  final bool isDark;

  const DrawerContextBar({
    super.key,
    required this.context,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isDark
            ? AppTheme.primary.withAlpha(15)
            : AppTheme.primary.withAlpha(10),
        border: Border(
          bottom: BorderSide(
            color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
          ),
        ),
      ),
      child: Row(
        children: [
          Icon(
            _getScreenIcon(this.context.screenType),
            size: 14,
            color: AppTheme.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              this.context.displayString,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: AppTheme.primary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (this.context.focusData.isNotEmpty)
            Tooltip(
              message: _formatFocusData(this.context.focusData),
              child: Icon(
                Icons.info_outline,
                size: 14,
                color: AppTheme.primary.withAlpha(180),
              ),
            ),
        ],
      ),
    );
  }

  IconData _getScreenIcon(ScreenType type) {
    switch (type) {
      case ScreenType.dashboard:
        return Icons.dashboard;
      case ScreenType.tenants:
      case ScreenType.tenantDetail:
        return Icons.business;
      case ScreenType.domains:
      case ScreenType.domainDetail:
        return Icons.dns;
      case ScreenType.routes:
      case ScreenType.routeDetail:
      case ScreenType.routeEditor:
        return Icons.alt_route;
      case ScreenType.metrics:
      case ScreenType.metricsWall:
        return Icons.insights;
      case ScreenType.connections:
        return Icons.device_hub;
      case ScreenType.blockRules:
        return Icons.block;
      case ScreenType.botProtection:
        return Icons.smart_toy;
      case ScreenType.dosProtection:
        return Icons.shield;
      case ScreenType.trust:
        return Icons.verified_user;
      case ScreenType.owaspRules:
        return Icons.security;
      case ScreenType.aiAssistant:
        return Icons.auto_awesome;
      case ScreenType.settings:
        return Icons.settings;
      case ScreenType.audit:
        return Icons.history;
      case ScreenType.billing:
        return Icons.receipt_long;
      case ScreenType.notifications:
        return Icons.notifications;
      case ScreenType.unknown:
        return Icons.help_outline;
    }
  }

  String _formatFocusData(Map<String, dynamic> data) {
    return data.entries
        .map((e) => '${_formatKey(e.key)}: ${e.value}')
        .join('\n');
  }

  String _formatKey(String key) {
    return key
        .replaceAll('_', ' ')
        .split(' ')
        .map((word) => word.isEmpty
            ? word
            : '${word[0].toUpperCase()}${word.substring(1)}')
        .join(' ');
  }
}
