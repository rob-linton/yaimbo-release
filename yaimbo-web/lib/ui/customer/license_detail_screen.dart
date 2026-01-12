import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/auth_provider.dart';
import '../../providers/license_provider.dart';
import '../../services/api_service.dart';
import 'customer_layout.dart';

/// Detailed view for a single license
class LicenseDetailScreen extends ConsumerStatefulWidget {
  final String licenseId;

  const LicenseDetailScreen({super.key, required this.licenseId});

  @override
  ConsumerState<LicenseDetailScreen> createState() => _LicenseDetailScreenState();
}

class _LicenseDetailScreenState extends ConsumerState<LicenseDetailScreen> {
  License? _license;
  bool _isLoading = true;
  String? _error;
  bool _isReleasing = false;

  @override
  void initState() {
    super.initState();
    _loadLicense();
  }

  Future<void> _loadLicense() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final api = ref.read(apiServiceProvider);
      final license = await api.getLicense(widget.licenseId);
      if (mounted) {
        setState(() {
          _license = license;
          _isLoading = false;
        });
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to load license: $e';
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return CustomerLayout(
      title: 'License Details',
      currentPath: '/portal/licenses',
      actions: [
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: 'Refresh',
          onPressed: _loadLicense,
        ),
      ],
      child: _buildContent(context, theme),
    );
  }

  Widget _buildContent(BuildContext context, ThemeData theme) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline, size: 64, color: theme.colorScheme.error),
            const SizedBox(height: 16),
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: _loadLicense,
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    final license = _license;
    if (license == null) {
      return const Center(child: Text('License not found'));
    }

    final isExpired = license.isExpired;
    final statusColor = _getStatusColor(license.status, isExpired);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Back button and title
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => context.go('/portal/licenses'),
                tooltip: 'Back to Licenses',
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${license.type.toUpperCase()} License',
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Text(
                          'ID: ${license.id}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurface.withAlpha(180),
                            fontFamily: 'monospace',
                          ),
                        ),
                        const SizedBox(width: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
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
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 32),

          // Main info cards
          LayoutBuilder(
            builder: (context, constraints) {
              final isNarrow = constraints.maxWidth < 600;
              if (isNarrow) {
                return Column(
                  children: [
                    _buildLicenseInfoCard(context, license, statusColor),
                    const SizedBox(height: 16),
                    _buildInstanceBindingCard(context, license),
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 2,
                    child: _buildLicenseInfoCard(context, license, statusColor),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: _buildInstanceBindingCard(context, license),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 24),

          // License key section
          _buildLicenseKeyCard(context, license),
          const SizedBox(height: 24),

          // Actions section
          _buildActionsCard(context, license),
        ],
      ),
    );
  }

  Widget _buildLicenseInfoCard(BuildContext context, License license, Color statusColor) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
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
              Text(
                'License Details',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const Divider(height: 32),
          _buildDetailRow(context, icon: Icons.badge, label: 'License ID', value: license.id),
          const SizedBox(height: 16),
          _buildDetailRow(context, icon: Icons.category, label: 'Type', value: license.type.toUpperCase()),
          const SizedBox(height: 16),
          _buildDetailRow(context, icon: Icons.dns, label: 'Max Domains', value: license.maxDomains.toString()),
          const SizedBox(height: 16),
          _buildDetailRow(
            context,
            icon: Icons.calendar_today,
            label: 'Issued',
            value: license.issuedAt != null ? _formatDateTime(license.issuedAt!) : 'Unknown',
          ),
          const SizedBox(height: 16),
          _buildDetailRow(
            context,
            icon: Icons.event,
            label: 'Expires',
            value: _formatExpiryDate(license),
            valueColor: license.daysUntilExpiry <= 14
                ? (license.daysUntilExpiry <= 0 ? Colors.red : Colors.orange)
                : null,
          ),
          if (license.daysUntilExpiry > 0 && license.daysUntilExpiry <= 30) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: (license.daysUntilExpiry <= 14 ? Colors.orange : Colors.blue).withAlpha(20),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.info_outline,
                    color: license.daysUntilExpiry <= 14 ? Colors.orange : Colors.blue,
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      license.daysUntilExpiry == 1
                          ? 'This license expires tomorrow'
                          : 'This license expires in ${license.daysUntilExpiry} days',
                      style: TextStyle(
                        color: license.daysUntilExpiry <= 14 ? Colors.orange : Colors.blue,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInstanceBindingCard(BuildContext context, License license) {
    final theme = Theme.of(context);
    final isBound = license.isBound;

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: (isBound ? Colors.green : Colors.grey).withAlpha(30),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  isBound ? Icons.link : Icons.link_off,
                  color: isBound ? Colors.green : Colors.grey,
                ),
              ),
              const SizedBox(width: 16),
              Text(
                'Instance Binding',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const Divider(height: 32),
          if (isBound) ...[
            _buildDetailRow(
              context,
              icon: Icons.computer,
              label: 'Instance ID',
              value: license.boundInstanceId ?? '',
            ),
            if (license.boundAt != null) ...[
              const SizedBox(height: 16),
              _buildDetailRow(
                context,
                icon: Icons.schedule,
                label: 'Bound At',
                value: _formatDateTime(license.boundAt!),
              ),
            ],
            const SizedBox(height: 24),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.green.withAlpha(20),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  const Icon(Icons.check_circle, color: Colors.green, size: 20),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'This license is bound to an active instance',
                      style: TextStyle(color: Colors.green),
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                children: [
                  Icon(
                    Icons.dns_outlined,
                    size: 48,
                    color: theme.colorScheme.onSurface.withAlpha(100),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Not Bound',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'This license is available for activation on a Yaimbo instance.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurface.withAlpha(180),
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLicenseKeyCard(BuildContext context, License license) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withAlpha(30),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(Icons.vpn_key, color: theme.colorScheme.primary),
              ),
              const SizedBox(width: 16),
              Text(
                'License Key',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'Your license activates automatically when you click "Activate License" in your Yaimbo admin dashboard. The key below is for troubleshooting purposes only.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface.withAlpha(180),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _showLicenseKey(context, license),
                  icon: const Icon(Icons.visibility),
                  label: const Text('View License Key'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => _copyLicenseKey(context, license),
                  icon: const Icon(Icons.copy),
                  label: const Text('Copy to Clipboard'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildActionsCard(BuildContext context, License license) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: Colors.orange.withAlpha(30),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.settings, color: Colors.orange),
              ),
              const SizedBox(width: 16),
              Text(
                'Actions',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          if (license.isBound) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.orange.withAlpha(10),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.orange.withAlpha(50)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.link_off, color: Colors.orange),
                      const SizedBox(width: 12),
                      Text(
                        'Release Instance Binding',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Unbind this license from its current instance to activate it on a different server. The current instance will lose access.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurface.withAlpha(180),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _isReleasing ? null : () => _confirmRelease(context, license),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.orange,
                        side: const BorderSide(color: Colors.orange),
                      ),
                      icon: _isReleasing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.link_off),
                      label: Text(_isReleasing ? 'Releasing...' : 'Release License'),
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(Icons.info_outline, color: theme.colorScheme.onSurface.withAlpha(150)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'This license is ready for activation. Open your Yaimbo admin dashboard and click "Activate License" in Settings.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurface.withAlpha(180),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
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
        Flexible(
          child: SelectableText(
            value,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: valueColor,
              fontFamily: icon == Icons.badge || icon == Icons.computer ? 'monospace' : null,
            ),
          ),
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

  String _formatDateTime(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')} '
        '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }

  String _formatExpiryDate(License license) {
    final date = license.expiresAt;
    final days = license.daysUntilExpiry;

    if (days < 0) {
      return 'Expired ${-days} days ago';
    } else if (days == 0) {
      return 'Expires today';
    } else if (days == 1) {
      return 'Expires tomorrow';
    } else if (days < 30) {
      return 'Expires in $days days';
    }

    return _formatDateTime(date);
  }

  Future<void> _showLicenseKey(BuildContext context, License license) async {
    final theme = Theme.of(context);

    // Download the full license key
    final download = await ref.read(licenseStateProvider.notifier).downloadLicense(license.id);

    if (!mounted) return;

    final keyToShow = download?.licenseKey ?? license.licenseKey ?? 'License key not available';

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.vpn_key),
            SizedBox(width: 12),
            Text('License Key'),
          ],
        ),
        content: Container(
          width: 600,
          constraints: const BoxConstraints(maxHeight: 300),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'This key is for support/troubleshooting purposes. Normal activation uses your linked account credentials automatically.',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SelectableText(
                  keyToShow,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11,
                  ),
                ),
              ),
            ],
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
          SnackBar(
            content: const Text('Could not retrieve license key'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  Future<void> _confirmRelease(BuildContext context, License license) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.warning, color: Colors.orange),
            SizedBox(width: 12),
            Text('Release License?'),
          ],
        ),
        content: const Text(
          'This will unbind the license from its current instance. '
          'The license can then be activated on a different server. '
          'The current instance will immediately lose access.\n\n'
          'Are you sure you want to continue?',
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
      setState(() => _isReleasing = true);
      final success = await ref.read(licenseStateProvider.notifier).releaseLicense(license.id);
      if (mounted) {
        setState(() => _isReleasing = false);
        if (success) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('License released successfully')),
          );
          // Reload the license to show updated state
          _loadLicense();
        }
      }
    }
  }

}
