import 'package:flutter/material.dart';

import '../../models/domain.dart';
import '../theme/app_theme.dart';

class TlsStatusBadge extends StatelessWidget {
  final DomainTlsConfig? tlsConfig;
  final bool compact;

  const TlsStatusBadge({
    super.key,
    required this.tlsConfig,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final (icon, color, label) = _getStatusInfo();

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
          Icon(icon, size: 14, color: color),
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

  (IconData, Color, String) _getStatusInfo() {
    if (tlsConfig == null || tlsConfig!.mode == TlsMode.off) {
      // fh-client auto-generates a self-signed certificate when TLS mode is off
      return (Icons.lock_outlined, AppTheme.darkTextSecondary, 'Self-Signed');
    }

    final status = tlsConfig!.status;
    final mode = tlsConfig!.mode;
    final modeLabel = mode == TlsMode.acme ? 'LE' : 'Custom';

    switch (status) {
      case TlsStatus.active:
        final days = tlsConfig!.daysUntilExpiry;
        final expiryText = days != null ? ' ($days days)' : '';
        return (Icons.lock_outlined, AppTheme.success, '$modeLabel$expiryText');

      case TlsStatus.expiringSoon:
        final days = tlsConfig!.daysUntilExpiry ?? 0;
        return (Icons.warning_amber_outlined, AppTheme.warning, 'Expiring ($days days)');

      case TlsStatus.expired:
        return (Icons.error_outline, AppTheme.error, 'Expired');

      case TlsStatus.pending:
        return (Icons.hourglass_empty, AppTheme.info, 'Pending');

      case TlsStatus.error:
        return (Icons.error_outline, AppTheme.error, 'Error');

      case TlsStatus.notConfigured:
        return (Icons.lock_open_outlined, AppTheme.darkTextSecondary, 'Not Configured');
    }
  }
}

class TlsModeBadge extends StatelessWidget {
  final TlsMode mode;

  const TlsModeBadge({
    super.key,
    required this.mode,
  });

  @override
  Widget build(BuildContext context) {
    final (icon, color, label) = _getModeInfo();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withAlpha(25),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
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

  (IconData, Color, String) _getModeInfo() {
    switch (mode) {
      case TlsMode.off:
        // fh-client auto-generates a self-signed certificate when TLS mode is off
        return (Icons.lock_outlined, AppTheme.darkTextSecondary, 'Self-Signed');
      case TlsMode.acme:
        return (Icons.auto_awesome, AppTheme.success, "Let's Encrypt");
      case TlsMode.custom:
        return (Icons.upload_file, AppTheme.info, 'Custom');
    }
  }
}

class TlsExpiryChip extends StatelessWidget {
  final DomainTlsConfig tlsConfig;

  const TlsExpiryChip({
    super.key,
    required this.tlsConfig,
  });

  @override
  Widget build(BuildContext context) {
    final days = tlsConfig.daysUntilExpiry;
    if (days == null) return const SizedBox.shrink();

    final Color color;
    if (days < 0) {
      color = AppTheme.error;
    } else if (days <= 7) {
      color = AppTheme.error;
    } else if (days <= 30) {
      color = AppTheme.warning;
    } else {
      color = AppTheme.darkTextSecondary;
    }

    return Text(
      tlsConfig.expiryDisplay,
      style: TextStyle(
        fontSize: 12,
        color: color,
        fontWeight: days <= 30 ? FontWeight.w600 : FontWeight.normal,
      ),
    );
  }
}
