import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../providers/auth_provider.dart';
import '../../providers/license_provider.dart';
import '../../services/api_service.dart';
import 'customer_layout.dart';

class CustomerDashboardScreen extends ConsumerStatefulWidget {
  const CustomerDashboardScreen({super.key});

  @override
  ConsumerState<CustomerDashboardScreen> createState() => _CustomerDashboardScreenState();
}

class _CustomerDashboardScreenState extends ConsumerState<CustomerDashboardScreen> {
  bool _showLicenseKey = false;
  String? _loadedLicenseKey;
  String? _cachedLicenseId; // Track which license the cached key belongs to
  bool _isOpeningBillingPortal = false;

  @override
  void initState() {
    super.initState();
    // Load licenses when dashboard opens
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
    final authState = ref.watch(authStateProvider);
    final licenseState = ref.watch(licenseStateProvider);

    // Get primary license to check if it changed
    final activeLicenses = licenseState.activeLicenses;
    final primaryLicense = activeLicenses.isNotEmpty
        ? activeLicenses.first
        : (licenseState.licenses.isNotEmpty ? licenseState.licenses.first : null);

    // Reset cached key if the primary license changed
    if (primaryLicense != null && _cachedLicenseId != primaryLicense.id) {
      _loadedLicenseKey = null;
      _showLicenseKey = false;
      _cachedLicenseId = primaryLicense.id;
    } else if (primaryLicense == null && _cachedLicenseId != null) {
      _loadedLicenseKey = null;
      _showLicenseKey = false;
      _cachedLicenseId = null;
    }

    return CustomerLayout(
      title: 'License Dashboard',
      currentPath: '/portal',
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Welcome back, ${authState.email ?? 'User'}',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurface.withAlpha(180),
              ),
            ),
            const SizedBox(height: 24),

            // Prominent license display card
            _buildProminentLicenseCard(context, licenseState),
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

                        // Stats cards
                        if (licenseState.isLoading)
                          const Center(child: CircularProgressIndicator())
                        else
                          Wrap(
                            spacing: 16,
                            runSpacing: 16,
                            children: [
                              _buildStatCard(
                                context,
                                title: 'Active Licenses',
                                value: licenseState.activeLicenses.length.toString(),
                                icon: Icons.key,
                                color: Colors.blue,
                              ),
                              _buildStatCard(
                                context,
                                title: 'Domains Licensed',
                                value: licenseState.totalDomains.toString(),
                                icon: Icons.dns,
                                color: Colors.green,
                              ),
                              _buildStatCard(
                                context,
                                title: 'Expiring Soon',
                                value: ref.watch(expiringSoonProvider).length.toString(),
                                icon: Icons.timer,
                                color: ref.watch(expiringSoonProvider).isNotEmpty
                                    ? Colors.orange
                                    : Colors.grey,
                              ),
                            ],
                          ),
                        const SizedBox(height: 32),

                        // Expiring soon warning
                        if (ref.watch(expiringSoonProvider).isNotEmpty) ...[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(16),
                            margin: const EdgeInsets.only(bottom: 24),
                            decoration: BoxDecoration(
                              color: Colors.orange.withAlpha(30),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.orange.withAlpha(100)),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.warning_amber, color: Colors.orange),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Licenses Expiring Soon',
                                        style: theme.textTheme.titleSmall?.copyWith(
                                          fontWeight: FontWeight.bold,
                                          color: Colors.orange.shade800,
                                        ),
                                      ),
                                      Text(
                                        '${ref.watch(expiringSoonProvider).length} license(s) will expire within 14 days. Renew now to avoid service interruption.',
                                        style: TextStyle(color: Colors.orange.shade800),
                                      ),
                                    ],
                                  ),
                                ),
                                TextButton(
                                  onPressed: () => context.go('/portal/licenses'),
                                  child: const Text('View'),
                                ),
                              ],
                            ),
                          ),
                        ],

                        // Quick actions
                        Text(
                          'Quick Actions',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 16),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final width = constraints.maxWidth;
                            final int columns;
                            if (width > 1200) {
                              columns = 4;
                            } else if (width > 800) {
                              columns = 2;
                            } else {
                              columns = 1;
                            }
                            const spacing = 16.0;
                            const cardHeight = 120.0;
                            final cardWidth = (width - (columns - 1) * spacing) / columns;

                            final actions = [
                              _buildActionCard(
                                context,
                                title: 'Upgrade Plan',
                                description: 'Unlock more domains and features',
                                icon: Icons.rocket_launch,
                                onTap: () => context.go('/portal/upgrade'),
                                width: cardWidth,
                                height: cardHeight,
                              ),
                              _buildActionCard(
                                context,
                                title: 'View Licenses',
                                description: 'Manage your existing licenses',
                                icon: Icons.key,
                                onTap: () => context.go('/portal/licenses'),
                                width: cardWidth,
                                height: cardHeight,
                              ),
                              _buildActionCard(
                                context,
                                title: 'Manage Billing',
                                description: 'Update payment and subscriptions',
                                icon: Icons.credit_card,
                                onTap: _isOpeningBillingPortal ? null : _openBillingPortal,
                                width: cardWidth,
                                height: cardHeight,
                                isLoading: _isOpeningBillingPortal,
                              ),
                              _buildActionCard(
                                context,
                                title: 'Install Guide',
                                description: 'Get started with Yaimbo',
                                icon: Icons.download,
                                onTap: () => context.go('/install'),
                                width: cardWidth,
                                height: cardHeight,
                              ),
                              _buildActionCard(
                                context,
                                title: 'Documentation',
                                description: 'Learn how to use Yaimbo',
                                icon: Icons.book,
                                onTap: () => context.go('/docs'),
                                width: cardWidth,
                                height: cardHeight,
                              ),
                            ];

                            return Wrap(
                              spacing: spacing,
                              runSpacing: spacing,
                              children: actions,
                            );
                          },
                        ),

                        // Recent licenses
                        if (licenseState.licenses.isNotEmpty) ...[
                          const SizedBox(height: 32),
                          Text(
                            'Recent Licenses',
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 16),
                          ...licenseState.licenses.take(3).map((license) => Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 48,
                                  height: 48,
                                  decoration: BoxDecoration(
                                    color: _getStatusColor(license.status).withAlpha(30),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Icon(
                                    Icons.key,
                                    color: _getStatusColor(license.status),
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${license.type.toUpperCase()} License',
                                        style: theme.textTheme.titleMedium?.copyWith(
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      Text(
                                        '${license.maxDomains} domains • Expires ${_formatDate(license.expiresAt)}',
                                        style: theme.textTheme.bodySmall?.copyWith(
                                          color: theme.colorScheme.onSurface.withAlpha(180),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: _getStatusColor(license.status).withAlpha(30),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    license.isExpired ? 'Expired' : license.status.toUpperCase(),
                                    style: TextStyle(
                                      color: _getStatusColor(license.status),
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )),
                          if (licenseState.licenses.length > 3)
                            Center(
                              child: TextButton(
                                onPressed: () => context.go('/portal/licenses'),
                                child: const Text('View All Licenses'),
                              ),
                            ),
            ],
          ],
        ),
      ),
    );
  }

  Color _getStatusColor(String status) {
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
      return '${-diff} days ago';
    } else if (diff == 0) {
      return 'today';
    } else if (diff == 1) {
      return 'tomorrow';
    } else if (diff < 30) {
      return 'in $diff days';
    } else {
      return '${date.month}/${date.day}/${date.year}';
    }
  }

  Widget _buildStatCard(
    BuildContext context, {
    required String title,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 800;

    return Container(
      width: isWide ? 200 : double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 32),
          const SizedBox(height: 12),
          Text(
            value,
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            title,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface.withAlpha(180),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionCard(
    BuildContext context, {
    required String title,
    required String description,
    required IconData icon,
    VoidCallback? onTap,
    double? width,
    double? height,
    bool isLoading = false,
  }) {
    final theme = Theme.of(context);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: width,
        height: height,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
        ),
        child: Row(
          children: [
            isLoading
                ? SizedBox(
                    width: 32,
                    height: 32,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: theme.colorScheme.primary,
                    ),
                  )
                : Icon(icon, color: theme.colorScheme.primary, size: 32),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    description,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurface.withAlpha(180),
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.arrow_forward_ios,
              size: 16,
              color: theme.colorScheme.onSurface.withAlpha(100),
            ),
          ],
        ),
      ),
    );
  }

  /// Build an info chip for displaying license details
  Widget _buildInfoChip(
    BuildContext context, {
    required String label,
    required String value,
    required Color color,
  }) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withAlpha(20),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withAlpha(50)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: color.withAlpha(200),
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            value,
            style: theme.textTheme.bodySmall?.copyWith(
              color: color,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  /// Build a prominent license card at the top of the dashboard
  Widget _buildProminentLicenseCard(BuildContext context, LicenseState licenseState) {
    final theme = Theme.of(context);

    // Show loading state
    if (licenseState.isLoading) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              theme.colorScheme.primary.withAlpha(30),
              theme.colorScheme.primary.withAlpha(10),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: theme.colorScheme.primary.withAlpha(50)),
        ),
        child: const Center(
          child: Padding(
            padding: EdgeInsets.all(20),
            child: CircularProgressIndicator(),
          ),
        ),
      );
    }

    // Get the primary license (first active one, or first one if none active)
    final activeLicenses = licenseState.activeLicenses;
    final License? primaryLicense = activeLicenses.isNotEmpty
        ? activeLicenses.first
        : (licenseState.licenses.isNotEmpty ? licenseState.licenses.first : null);

    // No license - show get started card
    if (primaryLicense == null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              theme.colorScheme.primary.withAlpha(30),
              theme.colorScheme.primary.withAlpha(10),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: theme.colorScheme.primary.withAlpha(50)),
        ),
        child: Column(
          children: [
            Icon(
              Icons.rocket_launch,
              size: 48,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              'Get Started with Yaimbo',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Purchase a license to activate your Yaimbo instance',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurface.withAlpha(180),
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: () => context.go('/portal/upgrade'),
              icon: const Icon(Icons.rocket_launch),
              label: const Text('View Plans'),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              ),
            ),
          ],
        ),
      );
    }

    // Determine status color
    final isExpired = primaryLicense.isExpired;
    final statusColor = isExpired ? Colors.red : (primaryLicense.status == 'active' ? Colors.green : Colors.orange);
    final daysLeft = primaryLicense.daysUntilExpiry;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            theme.colorScheme.primary.withAlpha(25),
            theme.colorScheme.primary.withAlpha(8),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.primary.withAlpha(50)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header with license type and status
          Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                Stack(
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withAlpha(30),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.workspace_premium,
                        color: theme.colorScheme.primary,
                        size: 32,
                      ),
                    ),
                    // Status badge overlay
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surface,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          isExpired ? Icons.cancel : Icons.check_circle,
                          color: statusColor,
                          size: 18,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            'Your License',
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: statusColor.withAlpha(30),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              isExpired ? 'EXPIRED' : primaryLicense.status.toUpperCase(),
                              style: TextStyle(
                                color: statusColor,
                                fontWeight: FontWeight.bold,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${primaryLicense.type.toUpperCase()} Plan • ${primaryLicense.maxDomains} domain${primaryLicense.maxDomains != 1 ? 's' : ''}',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurface.withAlpha(180),
                        ),
                      ),
                    ],
                  ),
                ),
                // Expiry badge
                if (!isExpired && daysLeft <= 30)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: (daysLeft <= 7 ? Colors.red : Colors.orange).withAlpha(20),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: (daysLeft <= 7 ? Colors.red : Colors.orange).withAlpha(50),
                      ),
                    ),
                    child: Column(
                      children: [
                        Icon(
                          Icons.timer,
                          size: 18,
                          color: daysLeft <= 7 ? Colors.red : Colors.orange,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$daysLeft days',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: daysLeft <= 7 ? Colors.red : Colors.orange,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),

          // Info chips row
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Row(
              children: [
                _buildInfoChip(
                  context,
                  label: 'Valid',
                  value: isExpired
                      ? 'Expired'
                      : daysLeft <= 14
                          ? '$daysLeft days'
                          : '$daysLeft days',
                  color: isExpired
                      ? Colors.red
                      : daysLeft <= 14
                          ? Colors.orange
                          : Colors.green,
                ),
                const SizedBox(width: 12),
                _buildInfoChip(
                  context,
                  label: 'Domains',
                  value: '${primaryLicense.maxDomains}',
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 12),
                _buildInfoChip(
                  context,
                  label: 'Instance',
                  value: primaryLicense.boundInstanceId != null ? 'Bound' : 'Unbound',
                  color: primaryLicense.boundInstanceId != null ? Colors.green : Colors.grey,
                ),
              ],
            ),
          ),

          // License key section
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: const BorderRadius.only(
                bottomLeft: Radius.circular(16),
                bottomRight: Radius.circular(16),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.vpn_key,
                      size: 18,
                      color: theme.colorScheme.onSurface.withAlpha(150),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'License Key',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Spacer(),
                    // Toggle visibility button
                    TextButton.icon(
                      onPressed: () async {
                        if (_showLicenseKey) {
                          setState(() {
                            _showLicenseKey = false;
                          });
                        } else {
                          // Load the key if not loaded
                          if (_loadedLicenseKey == null) {
                            final api = ref.read(apiServiceProvider);
                            try {
                              final download = await api.downloadLicense(primaryLicense.id);
                              _loadedLicenseKey = download.licenseKey;
                            } catch (e) {
                              // Use the key from license if download fails
                              _loadedLicenseKey = primaryLicense.licenseKey;
                            }
                          }
                          if (mounted) {
                            setState(() {
                              _showLicenseKey = true;
                            });
                          }
                        }
                      },
                      icon: Icon(
                        _showLicenseKey ? Icons.visibility_off : Icons.visibility,
                        size: 16,
                      ),
                      label: Text(_showLicenseKey ? 'Hide' : 'Show'),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Key display
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: theme.colorScheme.outline.withAlpha(30),
                    ),
                  ),
                  child: _showLicenseKey && _loadedLicenseKey != null
                      ? SelectableText(
                          _loadedLicenseKey!,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11,
                            color: theme.colorScheme.onSurface,
                          ),
                        )
                      : Text(
                          '••••••••••••••••••••••••••••••••••••••••••••••••••••••••••••',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11,
                            color: theme.colorScheme.onSurface.withAlpha(100),
                            letterSpacing: 2,
                          ),
                        ),
                ),
                const SizedBox(height: 16),
                // Action button
                ElevatedButton.icon(
                  onPressed: () => context.go('/portal/licenses/${primaryLicense.id}'),
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: const Text('View License Details'),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 24),
                  ),
                ),
                if (licenseState.licenses.length > 1) ...[
                  const SizedBox(height: 12),
                  Center(
                    child: TextButton(
                      onPressed: () => context.go('/portal/licenses'),
                      child: Text(
                        'You have ${licenseState.licenses.length} licenses total',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
