import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/auth_provider.dart';
import '../../providers/license_provider.dart';
import '../theme/app_theme.dart';

/// Banner widget that displays license status warnings/errors
class LicenseBanner extends ConsumerStatefulWidget {
  const LicenseBanner({super.key});

  @override
  ConsumerState<LicenseBanner> createState() => _LicenseBannerState();
}

class _LicenseBannerState extends ConsumerState<LicenseBanner> {
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    // Load license status on init
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final authState = ref.read(authProvider);
      if (authState.isSuperAdmin) {
        ref.read(licenseProvider.notifier).loadLicenseStatus();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_dismissed) return const SizedBox.shrink();

    final authState = ref.watch(authProvider);
    if (!authState.isSuperAdmin) return const SizedBox.shrink();

    final licenseState = ref.watch(licenseProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Don't show if loading
    if (licenseState.isLoading) return const SizedBox.shrink();

    // Don't show if license is active
    if (licenseState.status == LicenseStatusType.active) {
      return const SizedBox.shrink();
    }

    // Only show warning for trial < 7 days
    if (licenseState.status == LicenseStatusType.trial &&
        licenseState.trialDaysRemaining > 7) {
      return const SizedBox.shrink();
    }

    // Determine banner type
    final bool isError = licenseState.status.isError;
    final bool isWarning = licenseState.status.isWarning;

    if (!isError && !isWarning) return const SizedBox.shrink();

    final Color bannerColor = isError ? AppTheme.error : AppTheme.warning;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: bannerColor.withAlpha(25),
        border: Border(
          bottom: BorderSide(color: bannerColor.withAlpha(50)),
        ),
      ),
      child: Row(
        children: [
          Icon(
            isError ? Icons.error_outline : Icons.warning_amber_rounded,
            color: bannerColor,
            size: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _getBannerTitle(licenseState),
                  style: TextStyle(
                    color: isDark ? AppTheme.darkText : AppTheme.lightText,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  licenseState.message ?? _getDefaultMessage(licenseState),
                  style: TextStyle(
                    color: isDark
                        ? AppTheme.darkTextSecondary
                        : AppTheme.lightTextSecondary,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => context.go('/settings'),
            child: Text(
              'Manage License',
              style: TextStyle(
                color: bannerColor,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          IconButton(
            icon: Icon(
              Icons.close,
              size: 18,
              color: isDark
                  ? AppTheme.darkTextSecondary
                  : AppTheme.lightTextSecondary,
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

  String _getBannerTitle(LicenseState state) {
    switch (state.status) {
      case LicenseStatusType.trial:
        return 'Trial Period';
      case LicenseStatusType.expired:
        return 'License Expired';
      case LicenseStatusType.expiredNoGrace:
        return 'License Expired';
      case LicenseStatusType.exceeded:
        return 'Domain Limit Exceeded';
      case LicenseStatusType.unlicensed:
        return 'License Required';
      case LicenseStatusType.released:
        return 'License Released';
      case LicenseStatusType.active:
        return 'License Active';
    }
  }

  String _getDefaultMessage(LicenseState state) {
    switch (state.status) {
      case LicenseStatusType.trial:
        return '${state.trialDaysRemaining} days remaining in trial.';
      case LicenseStatusType.expired:
        return '${state.graceDaysRemaining} grace days remaining. Renew to avoid service disruption.';
      case LicenseStatusType.expiredNoGrace:
        return 'Please renew your license to restore full functionality.';
      case LicenseStatusType.exceeded:
        return 'Using ${state.currentDomains}/${state.maxDomains} domains. Upgrade to add more.';
      case LicenseStatusType.unlicensed:
        return 'Trial period has ended. Please add a license.';
      case LicenseStatusType.released:
        return 'License was transferred. Please activate a new license.';
      case LicenseStatusType.active:
        return '';
    }
  }
}
