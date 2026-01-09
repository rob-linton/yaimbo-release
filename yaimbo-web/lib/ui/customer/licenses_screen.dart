import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../providers/auth_provider.dart';
import '../../providers/license_provider.dart';
import '../../services/api_service.dart';
import 'customer_layout.dart';

class LicensesScreen extends ConsumerStatefulWidget {
  const LicensesScreen({super.key});

  @override
  ConsumerState<LicensesScreen> createState() => _LicensesScreenState();
}

class _LicensesScreenState extends ConsumerState<LicensesScreen> {
  bool _isOpeningBillingPortal = false;
  bool _isProcessingAction = false;

  // Tier display names and descriptions
  static const _tierInfo = {
    'free': {'name': 'Free', 'domains': 1, 'tenants': 1},
    'personal': {'name': 'Personal', 'domains': 3, 'tenants': 1},
    'professional': {'name': 'Professional', 'domains': 10, 'tenants': 2},
    'business': {'name': 'Business', 'domains': 50, 'tenants': 5},
    'agency': {'name': 'Agency', 'domains': 0, 'tenants': 0}, // 0 = unlimited
  };

  static const _tierOrder = ['free', 'personal', 'professional', 'business', 'agency'];

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      ref.read(licenseStateProvider.notifier).loadLicenses();
    });
  }

  Future<void> _openBillingPortal() async {
    if (_isOpeningBillingPortal) return;

    setState(() => _isOpeningBillingPortal = true);

    try {
      final apiService = ref.read(apiServiceProvider);
      final portalUrl = await apiService.createBillingPortalSession();

      final uri = Uri.parse(portalUrl);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        throw Exception('Could not open billing portal');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to open billing portal: ${e.toString()}'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isOpeningBillingPortal = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final licenseState = ref.watch(licenseStateProvider);

    return CustomerLayout(
      title: 'Licenses',
      currentPath: '/portal/licenses',
      actions: [
        OutlinedButton.icon(
          onPressed: _isOpeningBillingPortal ? null : _openBillingPortal,
          icon: _isOpeningBillingPortal
              ? const SizedBox(
                  height: 16,
                  width: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.credit_card),
          label: const Text('Manage Billing'),
        ),
        const SizedBox(width: 12),
        ElevatedButton.icon(
          onPressed: () => context.go('/portal/upgrade'),
          icon: const Icon(Icons.add),
          label: const Text('New License'),
        ),
      ],
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Manage your Yaimbo licenses',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurface.withAlpha(180),
              ),
            ),
            const SizedBox(height: 24),

            // Error message
            if (licenseState.error != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: theme.colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(Icons.error_outline, color: theme.colorScheme.error),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        licenseState.error!,
                        style: TextStyle(color: theme.colorScheme.onErrorContainer),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => ref.read(licenseStateProvider.notifier).clearError(),
                    ),
                  ],
                ),
              ),

            // Loading state
            if (licenseState.isLoading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(48),
                  child: CircularProgressIndicator(),
                ),
              )
            // Empty state
            else if (licenseState.licenses.isEmpty)
              _buildEmptyState(context)
            // License list
            else
              Column(
                children: licenseState.licenses.map((license) =>
                  _buildLicenseCard(context, license),
                ).toList(),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildLicenseCard(BuildContext context, License license) {
    final theme = Theme.of(context);
    final isExpired = license.isExpired;
    final statusColor = _getStatusColor(license.status, isExpired);

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Column(
        children: [
          // Header
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: statusColor.withAlpha(10),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
            ),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: statusColor.withAlpha(30),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(Icons.key, color: statusColor),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${license.tier.toUpperCase()} License',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'ID: ${license.id.substring(0, 8)}...',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurface.withAlpha(180),
                          fontFamily: 'monospace',
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    color: statusColor.withAlpha(30),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    isExpired ? 'EXPIRED' : license.status.toUpperCase(),
                    style: TextStyle(
                      color: statusColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Details
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                _buildDetailRow(
                  context,
                  icon: Icons.dns,
                  label: 'Max Domains',
                  value: license.maxDomains.toString(),
                ),
                const SizedBox(height: 12),
                _buildDetailRow(
                  context,
                  icon: Icons.calendar_today,
                  label: 'Expires',
                  value: _formatDate(license.expiresAt),
                  valueColor: license.daysUntilExpiry <= 14
                      ? (license.daysUntilExpiry <= 0 ? Colors.red : Colors.orange)
                      : null,
                ),
                if (license.isBound) ...[
                  const SizedBox(height: 12),
                  _buildBoundInstanceRow(context, license),
                ],
                // Show cancellation notice if scheduled
                if (license.isCancelledAtPeriodEnd && license.cancelsAt != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.orange.withAlpha(20),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.orange.withAlpha(100)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.schedule, color: Colors.orange, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Subscription cancels on ${_formatDateWithMonthName(license.cancelsAt!)}',
                            style: const TextStyle(color: Colors.orange),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                // Actions
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _showLicenseKey(context, license),
                        icon: const Icon(Icons.visibility),
                        label: const Text('View Key'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _copyLicenseKey(context, license),
                        icon: const Icon(Icons.copy),
                        label: const Text('Copy Key'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    // Actions menu
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.more_vert),
                      tooltip: 'More actions',
                      enabled: !_isProcessingAction,
                      onSelected: (action) => _handleLicenseAction(license, action),
                      itemBuilder: (context) => [
                        if (license.canUpgrade)
                          const PopupMenuItem(
                            value: 'upgrade',
                            child: ListTile(
                              leading: Icon(Icons.arrow_upward, color: Colors.green),
                              title: Text('Upgrade'),
                              contentPadding: EdgeInsets.zero,
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                        if (license.canDowngrade)
                          const PopupMenuItem(
                            value: 'downgrade',
                            child: ListTile(
                              leading: Icon(Icons.arrow_downward, color: Colors.orange),
                              title: Text('Downgrade'),
                              contentPadding: EdgeInsets.zero,
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                        if (license.isBound)
                          const PopupMenuItem(
                            value: 'release',
                            child: ListTile(
                              leading: Icon(Icons.link_off, color: Colors.orange),
                              title: Text('Release'),
                              contentPadding: EdgeInsets.zero,
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                        if (license.canCancel)
                          const PopupMenuItem(
                            value: 'cancel',
                            child: ListTile(
                              leading: Icon(Icons.cancel, color: Colors.red),
                              title: Text('Cancel Subscription'),
                              contentPadding: EdgeInsets.zero,
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailRow(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String value,
    Color? valueColor,
  }) {
    final theme = Theme.of(context);

    return Row(
      children: [
        Icon(icon, size: 20, color: theme.colorScheme.onSurface.withAlpha(150)),
        const SizedBox(width: 12),
        Text(
          label,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurface.withAlpha(180),
          ),
        ),
        const Spacer(),
        Text(
          value,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.bold,
            color: valueColor,
          ),
        ),
      ],
    );
  }

  Widget _buildBoundInstanceRow(BuildContext context, License license) {
    final theme = Theme.of(context);

    return Row(
      children: [
        const Icon(Icons.computer, size: 20, color: Colors.orange),
        const SizedBox(width: 12),
        Text(
          'Bound to Instance',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: Colors.orange,
          ),
        ),
        const Spacer(),
        Text(
          license.boundInstanceId?.substring(0, 8) ?? '',
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.bold,
            color: Colors.orange,
          ),
        ),
        const SizedBox(width: 8),
        IconButton(
          onPressed: () => _confirmRelease(context, license),
          icon: const Icon(Icons.link_off, size: 18),
          color: Colors.orange,
          tooltip: 'Release license',
          constraints: const BoxConstraints(),
          padding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
        ),
      ],
    );
  }

  Color _getStatusColor(String status, bool isExpired) {
    if (isExpired) return Colors.red;
    switch (status.toLowerCase()) {
      case 'active':
        return Colors.green;
      case 'expired':
        return Colors.red;
      case 'pending':
        return Colors.orange;
      case 'revoked':
        return Colors.red;
      default:
        return Colors.grey;
    }
  }

  String _formatDate(DateTime date) {
    final now = DateTime.now();
    final diff = date.difference(now).inDays;

    if (diff < 0) {
      return 'Expired ${-diff} days ago';
    } else if (diff == 0) {
      return 'Expires today';
    } else if (diff == 1) {
      return 'Expires tomorrow';
    } else if (diff < 30) {
      return 'Expires in $diff days';
    } else {
      return _formatDateWithMonthName(date);
    }
  }

  String _formatDateWithMonthName(DateTime date) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }

  Future<void> _showLicenseKey(BuildContext context, License license) async {
    final theme = Theme.of(context);

    // Try to download the full license key
    final download = await ref.read(licenseStateProvider.notifier).downloadLicense(license.id);

    if (!mounted) return;

    final keyToShow = download?.licenseKey ?? license.licenseKey ?? 'License key not available';

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.key),
            SizedBox(width: 12),
            Text('License Key'),
          ],
        ),
        content: Container(
          width: 500,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(8),
          ),
          child: SelectableText(
            keyToShow,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 12,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
          ElevatedButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: keyToShow));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('License key copied to clipboard')),
              );
              Navigator.of(context).pop();
            },
            icon: const Icon(Icons.copy),
            label: const Text('Copy'),
          ),
        ],
      ),
    );
  }

  Future<void> _copyLicenseKey(BuildContext context, License license) async {
    final download = await ref.read(licenseStateProvider.notifier).downloadLicense(license.id);
    final keyToCopy = download?.licenseKey ?? license.licenseKey;

    if (keyToCopy != null) {
      await Clipboard.setData(ClipboardData(text: keyToCopy));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('License key copied to clipboard')),
        );
      }
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not retrieve license key')),
        );
      }
    }
  }

  Future<void> _confirmRelease(BuildContext context, License license) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Release License?'),
        content: const Text(
          'This will unbind the license from its current instance. '
          'The license can then be activated on a different instance. '
          'The current instance will lose access.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange,
              foregroundColor: Colors.white,
            ),
            child: const Text('Release'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      final success = await ref.read(licenseStateProvider.notifier).releaseLicense(license.id);
      if (success && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('License released successfully')),
        );
      }
    }
  }

  void _handleLicenseAction(License license, String action) {
    switch (action) {
      case 'upgrade':
        _showUpgradeDialog(license);
        break;
      case 'downgrade':
        _showDowngradeDialog(license);
        break;
      case 'release':
        _confirmRelease(context, license);
        break;
      case 'cancel':
        _showCancelDialog(license);
        break;
    }
  }

  List<String> _getAvailableTiersAbove(String currentTier) {
    final currentIndex = _tierOrder.indexOf(currentTier);
    if (currentIndex == -1) return [];
    return _tierOrder.sublist(currentIndex + 1);
  }

  List<String> _getAvailableTiersBelow(String currentTier) {
    final currentIndex = _tierOrder.indexOf(currentTier);
    if (currentIndex <= 0) return [];
    // Don't allow downgrade to free
    return _tierOrder.sublist(1, currentIndex);
  }

  Future<void> _showUpgradeDialog(License license) async {
    final theme = Theme.of(context);
    final availableTiers = _getAvailableTiersAbove(license.tier);

    if (availableTiers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Already at the highest tier')),
      );
      return;
    }

    String? selectedTier;
    bool yearly = false;

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          selectedTier ??= availableTiers.first;

          return AlertDialog(
            title: Row(
              children: [
                Icon(Icons.arrow_upward, color: theme.colorScheme.primary),
                const SizedBox(width: 12),
                const Text('Upgrade License'),
              ],
            ),
            content: SizedBox(
              width: 400,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Current tier: ${_tierInfo[license.tier]?['name'] ?? license.tier}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurface.withAlpha(180),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text('Select new tier:'),
                  const SizedBox(height: 8),
                  ...availableTiers.map((tier) {
                    final info = _tierInfo[tier]!;
                    final domains = info['domains'] as int;
                    return RadioListTile<String>(
                      value: tier,
                      groupValue: selectedTier,
                      title: Text(info['name'] as String),
                      subtitle: Text(
                        domains == 0 ? 'Unlimited domains' : '$domains domains',
                      ),
                      onChanged: (value) {
                        setDialogState(() => selectedTier = value);
                      },
                    );
                  }),
                  const SizedBox(height: 16),
                  SwitchListTile(
                    title: const Text('Annual billing'),
                    subtitle: const Text('Save ~17% with yearly'),
                    value: yearly,
                    onChanged: (value) {
                      setDialogState(() => yearly = value);
                    },
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer.withAlpha(50),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.info_outline,
                          color: theme.colorScheme.primary,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            license.hasSubscription
                                ? 'Your subscription will be updated and prorated.'
                                : 'You\'ll be redirected to checkout.',
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              ElevatedButton.icon(
                onPressed: () => Navigator.of(context).pop({
                  'tier': selectedTier,
                  'yearly': yearly,
                }),
                icon: const Icon(Icons.arrow_upward),
                label: const Text('Upgrade'),
              ),
            ],
          );
        },
      ),
    );

    if (result != null && mounted) {
      await _performUpgrade(license, result['tier'] as String, result['yearly'] as bool);
    }
  }

  Future<void> _performUpgrade(License license, String tier, bool yearly) async {
    setState(() => _isProcessingAction = true);

    try {
      final upgradeResult = await ref.read(licenseStateProvider.notifier).upgradeLicense(
        license.id,
        tier: tier,
        yearly: yearly,
      );

      if (!mounted) return;

      if (upgradeResult.success) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('License upgraded successfully'),
            backgroundColor: Colors.green,
          ),
        );
      } else if (upgradeResult.checkoutUrl != null) {
        // Free tier upgrade - redirect to checkout
        final uri = Uri.parse(upgradeResult.checkoutUrl!);
        if (await canLaunchUrl(uri)) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(upgradeResult.error ?? 'Failed to upgrade license'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isProcessingAction = false);
      }
    }
  }

  Future<void> _showDowngradeDialog(License license) async {
    final theme = Theme.of(context);
    final availableTiers = _getAvailableTiersBelow(license.tier);

    if (availableTiers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cannot downgrade from this tier')),
      );
      return;
    }

    String? selectedTier;
    bool yearly = false;

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          selectedTier ??= availableTiers.last; // Default to closest lower tier

          return AlertDialog(
            title: Row(
              children: [
                const Icon(Icons.arrow_downward, color: Colors.orange),
                const SizedBox(width: 12),
                const Text('Downgrade License'),
              ],
            ),
            content: SizedBox(
              width: 400,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Current tier: ${_tierInfo[license.tier]?['name'] ?? license.tier}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurface.withAlpha(180),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.orange.withAlpha(20),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.orange.withAlpha(100)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.warning_amber, color: Colors.orange, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Downgrading will reduce your domain and tenant limits. '
                            'Make sure you\'re within the new tier\'s limits.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: Colors.orange.shade800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text('Select new tier:'),
                  const SizedBox(height: 8),
                  ...availableTiers.map((tier) {
                    final info = _tierInfo[tier]!;
                    final tierDomains = info['domains'] as int;
                    return RadioListTile<String>(
                      value: tier,
                      groupValue: selectedTier,
                      title: Text(info['name'] as String),
                      subtitle: Text('$tierDomains domains'),
                      onChanged: (value) {
                        setDialogState(() => selectedTier = value);
                      },
                    );
                  }),
                  const SizedBox(height: 16),
                  SwitchListTile(
                    title: const Text('Annual billing'),
                    subtitle: const Text('Save ~17% with yearly'),
                    value: yearly,
                    onChanged: (value) {
                      setDialogState(() => yearly = value);
                    },
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              ElevatedButton.icon(
                onPressed: () => Navigator.of(context).pop({
                  'tier': selectedTier,
                  'yearly': yearly,
                }),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.arrow_downward),
                label: const Text('Downgrade'),
              ),
            ],
          );
        },
      ),
    );

    if (result != null && mounted) {
      await _performDowngrade(license, result['tier'] as String, result['yearly'] as bool);
    }
  }

  Future<void> _performDowngrade(License license, String tier, bool yearly) async {
    setState(() => _isProcessingAction = true);

    try {
      final downgradeResult = await ref.read(licenseStateProvider.notifier).downgradeLicense(
        license.id,
        tier: tier,
        yearly: yearly,
      );

      if (!mounted) return;

      if (downgradeResult.success) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('License downgraded successfully'),
            backgroundColor: Colors.green,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(downgradeResult.error ?? 'Failed to downgrade license'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isProcessingAction = false);
      }
    }
  }

  Future<void> _showCancelDialog(License license) async {
    final theme = Theme.of(context);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.cancel, color: theme.colorScheme.error),
            const SizedBox(width: 12),
            const Text('Cancel Subscription?'),
          ],
        ),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Your license will remain active until:',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _formatDateWithMonthName(license.expiresAt),
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'After this date:',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              _buildCancelWarningItem('Your Yaimbo instances will show as unlicensed'),
              _buildCancelWarningItem('Domain limits will revert to free tier (1 domain)'),
              _buildCancelWarningItem('API access will be disabled'),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.errorContainer.withAlpha(50),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline,
                      color: theme.colorScheme.error,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'You can resubscribe anytime to restore your license.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep License'),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: theme.colorScheme.error,
              foregroundColor: theme.colorScheme.onError,
            ),
            icon: const Icon(Icons.cancel),
            label: const Text('Cancel Subscription'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await _performCancel(license);
    }
  }

  Widget _buildCancelWarningItem(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('• ', style: TextStyle(fontWeight: FontWeight.bold)),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }

  Future<void> _performCancel(License license) async {
    setState(() => _isProcessingAction = true);

    try {
      final cancelResult = await ref.read(licenseStateProvider.notifier).cancelLicense(license.id);

      if (!mounted) return;

      if (cancelResult.success) {
        final cancelsAt = cancelResult.cancelsAt;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              cancelsAt != null
                  ? 'Subscription will cancel on ${_formatDateWithMonthName(cancelsAt)}'
                  : 'Subscription cancelled',
            ),
            backgroundColor: Colors.green,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(cancelResult.error ?? 'Failed to cancel subscription'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isProcessingAction = false);
      }
    }
  }

  Widget _buildEmptyState(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(48),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Icon(
            Icons.key_off,
            size: 64,
            color: theme.colorScheme.onSurface.withAlpha(100),
          ),
          const SizedBox(height: 24),
          Text(
            'No Licenses Yet',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'You don\'t have any licenses yet. Purchase a license to get started.',
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurface.withAlpha(180),
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            onPressed: () => context.go('/portal/upgrade'),
            icon: const Icon(Icons.rocket_launch),
            label: const Text('View Plans'),
          ),
        ],
      ),
    );
  }
}
