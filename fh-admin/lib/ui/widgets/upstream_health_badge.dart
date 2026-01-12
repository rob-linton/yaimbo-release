import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Health status for an upstream server
enum UpstreamHealthStatus {
  healthy,
  suspected,
  dead,
  unknown,
}

/// Health status for an entire route (aggregate of all upstreams)
enum RouteHealthStatus {
  healthy,   // All upstreams healthy
  degraded,  // Some upstreams unhealthy
  down,      // All upstreams dead
  unknown,   // No health data
}

/// Badge displaying health status of an upstream server
class UpstreamHealthBadge extends StatelessWidget {
  final UpstreamHealthStatus status;
  final int? consecutiveFailures;
  final bool compact;

  const UpstreamHealthBadge({
    super.key,
    required this.status,
    this.consecutiveFailures,
    this.compact = false,
  });

  /// Parse status from API response string
  factory UpstreamHealthBadge.fromString({
    Key? key,
    required String status,
    int? consecutiveFailures,
    bool compact = false,
  }) {
    final parsed = switch (status.toLowerCase()) {
      'healthy' => UpstreamHealthStatus.healthy,
      'suspected' => UpstreamHealthStatus.suspected,
      'dead' => UpstreamHealthStatus.dead,
      _ => UpstreamHealthStatus.unknown,
    };
    return UpstreamHealthBadge(
      key: key,
      status: parsed,
      consecutiveFailures: consecutiveFailures,
      compact: compact,
    );
  }

  @override
  Widget build(BuildContext context) {
    final (color, label, icon) = _getStatusInfo();

    final tooltipText = _buildTooltip(label);

    if (compact) {
      return Tooltip(
        message: tooltipText,
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: color.withAlpha(25),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Icon(icon, size: 14, color: color),
        ),
      );
    }

    return Tooltip(
      message: tooltipText,
      child: Container(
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
            if (consecutiveFailures != null && consecutiveFailures! > 0) ...[
              const SizedBox(width: 4),
              Text(
                '($consecutiveFailures)',
                style: TextStyle(
                  color: color.withAlpha(180),
                  fontSize: 11,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  (Color, String, IconData) _getStatusInfo() {
    return switch (status) {
      UpstreamHealthStatus.healthy => (AppTheme.success, 'Healthy', Icons.check_circle_outline),
      UpstreamHealthStatus.suspected => (AppTheme.warning, 'Suspected', Icons.warning_amber_outlined),
      UpstreamHealthStatus.dead => (AppTheme.error, 'Dead', Icons.error_outline),
      UpstreamHealthStatus.unknown => (AppTheme.darkTextSecondary, 'Unknown', Icons.help_outline),
    };
  }

  String _buildTooltip(String label) {
    if (consecutiveFailures == null || consecutiveFailures == 0) {
      return label;
    }
    return '$label - $consecutiveFailures consecutive failures';
  }
}

/// Badge displaying aggregate health status of a route
class RouteHealthBadge extends StatelessWidget {
  final RouteHealthStatus status;
  final bool compact;

  const RouteHealthBadge({
    super.key,
    required this.status,
    this.compact = false,
  });

  /// Parse status from API response string
  factory RouteHealthBadge.fromString({
    Key? key,
    required String status,
    bool compact = false,
  }) {
    final parsed = switch (status.toLowerCase()) {
      'healthy' => RouteHealthStatus.healthy,
      'degraded' => RouteHealthStatus.degraded,
      'down' => RouteHealthStatus.down,
      _ => RouteHealthStatus.unknown,
    };
    return RouteHealthBadge(
      key: key,
      status: parsed,
      compact: compact,
    );
  }

  @override
  Widget build(BuildContext context) {
    final (color, label, icon) = _getStatusInfo();

    if (compact) {
      return Tooltip(
        message: label,
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: color.withAlpha(25),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Icon(icon, size: 14, color: color),
        ),
      );
    }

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

  (Color, String, IconData) _getStatusInfo() {
    return switch (status) {
      RouteHealthStatus.healthy => (AppTheme.success, 'Healthy', Icons.check_circle_outline),
      RouteHealthStatus.degraded => (AppTheme.warning, 'Degraded', Icons.warning_amber_outlined),
      RouteHealthStatus.down => (AppTheme.error, 'Down', Icons.error_outline),
      RouteHealthStatus.unknown => (AppTheme.darkTextSecondary, 'Unknown', Icons.help_outline),
    };
  }
}

/// Sort priority for route health status (used for sorting routes by health)
int routeHealthSortPriority(RouteHealthStatus status) {
  return switch (status) {
    RouteHealthStatus.down => 0,      // Show first
    RouteHealthStatus.degraded => 1,  // Show second
    RouteHealthStatus.unknown => 2,   // Show third
    RouteHealthStatus.healthy => 3,   // Show last
  };
}

/// Parse route health status from string
RouteHealthStatus parseRouteHealthStatus(String? status) {
  if (status == null) return RouteHealthStatus.unknown;
  return switch (status.toLowerCase()) {
    'healthy' => RouteHealthStatus.healthy,
    'degraded' => RouteHealthStatus.degraded,
    'down' => RouteHealthStatus.down,
    _ => RouteHealthStatus.unknown,
  };
}

/// Parse upstream health status from string
UpstreamHealthStatus parseUpstreamHealthStatus(String? status) {
  if (status == null) return UpstreamHealthStatus.unknown;
  return switch (status.toLowerCase()) {
    'healthy' => UpstreamHealthStatus.healthy,
    'suspected' => UpstreamHealthStatus.suspected,
    'dead' => UpstreamHealthStatus.dead,
    _ => UpstreamHealthStatus.unknown,
  };
}
