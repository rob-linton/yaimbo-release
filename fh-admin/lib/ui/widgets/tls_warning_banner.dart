import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/tls_provider.dart';
import '../theme/app_theme.dart';

class TlsWarningBanner extends ConsumerStatefulWidget {
  const TlsWarningBanner({super.key});

  @override
  ConsumerState<TlsWarningBanner> createState() => _TlsWarningBannerState();
}

class _TlsWarningBannerState extends ConsumerState<TlsWarningBanner> {
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    // Load TLS summary on init
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(tlsSummaryProvider.notifier).loadSummary();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_dismissed) return const SizedBox.shrink();

    final tlsSummary = ref.watch(tlsSummaryProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Don't show if loading or if there are active TLS certificates
    if (tlsSummary.isLoading) return const SizedBox.shrink();
    if (tlsSummary.activeCount > 0 && !tlsSummary.hasIssues) return const SizedBox.shrink();

    // Show warning if no TLS or if there are issues
    final bool showWarning = tlsSummary.totalConfigured == 0;
    final bool showIssues = tlsSummary.hasIssues;

    if (!showWarning && !showIssues) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: showIssues ? AppTheme.warning.withAlpha(25) : AppTheme.info.withAlpha(25),
        border: Border(
          bottom: BorderSide(
            color: showIssues ? AppTheme.warning.withAlpha(50) : AppTheme.info.withAlpha(50),
          ),
        ),
      ),
      child: Row(
        children: [
          Icon(
            showIssues ? Icons.warning_amber_rounded : Icons.info_outline,
            color: showIssues ? AppTheme.warning : AppTheme.info,
            size: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showWarning && !showIssues)
                  Text(
                    'TLS Not Configured',
                    style: TextStyle(
                      color: isDark ? AppTheme.darkText : AppTheme.lightText,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                if (showIssues)
                  Text(
                    'TLS Certificate Issues',
                    style: TextStyle(
                      color: isDark ? AppTheme.darkText : AppTheme.lightText,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                const SizedBox(height: 2),
                Text(
                  _buildMessage(tlsSummary, showWarning, showIssues),
                  style: TextStyle(
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => context.go('/domains'),
            child: Text(
              'Configure TLS',
              style: TextStyle(
                color: showIssues ? AppTheme.warning : AppTheme.primary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          IconButton(
            icon: Icon(
              Icons.close,
              size: 18,
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
            onPressed: () => setState(() => _dismissed = true),
            tooltip: 'Dismiss',
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            padding: EdgeInsets.zero,
          ),
        ],
      ),
    );
  }

  String _buildMessage(TlsSummaryState summary, bool showWarning, bool showIssues) {
    if (showWarning && !showIssues) {
      return 'Running with self-signed certificate. Configure TLS for production use.';
    }

    final issues = <String>[];
    if (summary.expiringSoonCount > 0) {
      issues.add('${summary.expiringSoonCount} expiring soon');
    }
    if (summary.errorCount > 0) {
      issues.add('${summary.errorCount} failed');
    }

    return '${issues.join(', ')}. View Domains to resolve.';
  }
}
