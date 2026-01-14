import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../models/tenant.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/config_provider.dart';
import '../../../providers/license_provider.dart';
import '../../../providers/tenant_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/status_badge.dart';
import '../../widgets/confirmation_dialog.dart';
import '../../widgets/usage_trends_chart.dart';

class TenantDetailScreen extends ConsumerStatefulWidget {
  final String tenantId;

  const TenantDetailScreen({
    super.key,
    required this.tenantId,
  });

  @override
  ConsumerState<TenantDetailScreen> createState() => _TenantDetailScreenState();
}

class _TenantDetailScreenState extends ConsumerState<TenantDetailScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 5, vsync: this);

    // Load tenant details
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(tenantDetailProvider(widget.tenantId).notifier).loadTenant();
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final detailState = ref.watch(tenantDetailProvider(widget.tenantId));
    final authState = ref.watch(authProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (detailState.isLoading && detailState.tenant == null) {
      return const Center(child: CircularProgressIndicator());
    }

    if (detailState.error != null && detailState.tenant == null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.error_outline,
              size: 64,
              color: AppTheme.error,
            ),
            const SizedBox(height: 16),
            Text(
              'Failed to load tenant',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              detailState.error!,
              style: TextStyle(
                color: isDark
                    ? AppTheme.darkTextSecondary
                    : AppTheme.lightTextSecondary,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () {
                ref
                    .read(tenantDetailProvider(widget.tenantId).notifier)
                    .loadTenant();
              },
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    final tenant = detailState.tenant;
    if (tenant == null) {
      return const Center(child: Text('Tenant not found'));
    }

    return Column(
      children: [
        // Header
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Breadcrumb
              Row(
                children: [
                  TextButton.icon(
                    onPressed: () => context.go('/tenants'),
                    icon: const Icon(Icons.arrow_back, size: 18),
                    label: const Text('Tenants'),
                  ),
                  Icon(
                    Icons.chevron_right,
                    size: 20,
                    color: isDark
                        ? AppTheme.darkTextSecondary
                        : AppTheme.lightTextSecondary,
                  ),
                  Text(
                    tenant.id,
                    style: TextStyle(
                      color: isDark
                          ? AppTheme.darkTextSecondary
                          : AppTheme.lightTextSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Tenant header
              Row(
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withAlpha(25),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Center(
                      child: Text(
                        tenant.id.isNotEmpty ? tenant.id[0].toUpperCase() : '?',
                        style: TextStyle(
                          color: AppTheme.primary,
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              tenant.displayName,
                              style: Theme.of(context)
                                  .textTheme
                                  .headlineSmall
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(width: 12),
                            StatusBadge(
                              status: tenant.status,
                              enabled: tenant.enabled,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          tenant.id,
                          style: TextStyle(
                            color: isDark
                                ? AppTheme.darkTextSecondary
                                : AppTheme.lightTextSecondary,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Actions
                  if (authState.isSuperAdmin) ...[
                    _buildEnableToggle(tenant),
                    const SizedBox(width: 8),
                    PopupMenuButton<String>(
                      itemBuilder: (context) => [
                        const PopupMenuItem(
                          value: 'change_status',
                          child: Row(
                            children: [
                              Icon(Icons.flag_outlined, size: 20),
                              SizedBox(width: 8),
                              Text('Change Status'),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'change_password',
                          child: Row(
                            children: [
                              Icon(Icons.lock_outline, size: 20),
                              SizedBox(width: 8),
                              Text('Change Password'),
                            ],
                          ),
                        ),
                        const PopupMenuDivider(),
                        PopupMenuItem(
                          value: 'delete',
                          child: Row(
                            children: [
                              Icon(Icons.delete_outline,
                                  size: 20, color: AppTheme.error),
                              const SizedBox(width: 8),
                              Text('Delete Tenant',
                                  style: TextStyle(color: AppTheme.error)),
                            ],
                          ),
                        ),
                      ],
                      onSelected: (value) => _handleAction(value, tenant),
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          border: Border.all(
                            color:
                                isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.more_vert),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),

        // Tabs
        Container(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
              ),
            ),
          ),
          child: TabBar(
            controller: _tabController,
            isScrollable: true,
            tabs: const [
              Tab(text: 'Overview'),
              Tab(text: 'Routes'),
              Tab(text: 'Domains'),
              Tab(text: 'Config'),
              Tab(text: 'Metadata'),
            ],
          ),
        ),

        // Tab content
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [
              _OverviewTab(tenant: tenant),
              _RoutesTab(tenant: tenant),
              _DomainsTab(tenant: tenant),
              _ConfigTab(tenant: tenant),
              _MetadataTab(tenant: tenant, tenantId: widget.tenantId),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEnableToggle(Tenant tenant) {
    return Row(
      children: [
        Text(
          tenant.enabled ? 'Enabled' : 'Disabled',
          style: TextStyle(
            color: tenant.enabled ? AppTheme.success : AppTheme.darkTextSecondary,
          ),
        ),
        const SizedBox(width: 8),
        Switch(
          value: tenant.enabled,
          onChanged: (value) async {
            await ref
                .read(tenantDetailProvider(widget.tenantId).notifier)
                .setEnabled(value);
          },
        ),
      ],
    );
  }

  Future<void> _handleAction(String action, Tenant tenant) async {
    switch (action) {
      case 'change_status':
        await _showStatusDialog(tenant);
        break;
      case 'change_password':
        await _showPasswordDialog();
        break;
      case 'delete':
        await _confirmDelete(tenant);
        break;
    }
  }

  Future<void> _showStatusDialog(Tenant tenant) async {
    final statuses = ['active', 'suspended', 'pending', 'archived'];
    final result = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Change Status'),
        children: statuses.map((status) {
          return SimpleDialogOption(
            onPressed: () => Navigator.pop(context, status),
            child: Row(
              children: [
                Radio<String>(
                  value: status,
                  groupValue: tenant.status,
                  onChanged: (_) => Navigator.pop(context, status),
                ),
                Text(status[0].toUpperCase() + status.substring(1)),
              ],
            ),
          );
        }).toList(),
      ),
    );

    if (result != null && result != tenant.status) {
      await ref
          .read(tenantDetailProvider(widget.tenantId).notifier)
          .setStatus(result);
    }
  }

  Future<void> _showPasswordDialog() async {
    final password = await showInputDialog(
      context: context,
      title: 'Change Password',
      message: 'Enter a new password for this tenant.',
      hintText: 'New password',
      confirmText: 'Update',
      validator: (value) {
        if (value.isEmpty) return 'Password cannot be empty';
        if (value.length < 8) return 'Password must be at least 8 characters';
        return null;
      },
    );

    if (password != null && mounted) {
      try {
        final apiClient = ref.read(apiClientProvider);
        await apiClient.updateTenantPassword(widget.tenantId, password);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Password updated successfully')),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to update password: $e')),
          );
        }
      }
    }
  }

  Future<void> _confirmDelete(Tenant tenant) async {
    final confirmed = await showConfirmationDialog(
      context: context,
      title: 'Delete Tenant',
      message:
          'Are you sure you want to delete tenant "${tenant.id}"? This will delete all associated domains, routes, and data. This action cannot be undone.',
      confirmText: 'Delete',
      isDestructive: true,
    );

    if (confirmed == true && mounted) {
      final success = await ref
          .read(tenantListProvider.notifier)
          .deleteTenant(tenant.id);
      if (success && mounted) {
        context.go('/tenants');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Tenant "${tenant.id}" deleted'),
            backgroundColor: AppTheme.success,
          ),
        );
      }
    }
  }
}

// Overview Tab
class _OverviewTab extends ConsumerStatefulWidget {
  final Tenant tenant;

  const _OverviewTab({required this.tenant});

  @override
  ConsumerState<_OverviewTab> createState() => _OverviewTabState();
}

class _OverviewTabState extends ConsumerState<_OverviewTab> {
  Map<String, dynamic>? _inviteStatus;
  bool _isLoadingStatus = true;
  bool _isResending = false;
  String? _resendError;
  String? _resendSuccess;

  @override
  void initState() {
    super.initState();
    _loadInviteStatus();
  }

  Future<void> _loadInviteStatus() async {
    final authState = ref.read(authProvider);
    if (!authState.isSuperAdmin) {
      setState(() => _isLoadingStatus = false);
      return;
    }

    try {
      final apiClient = ref.read(apiClientProvider);
      final status = await apiClient.get('/api/tenants/${widget.tenant.id}/invite/status');
      setState(() {
        _inviteStatus = status;
        _isLoadingStatus = false;
      });
    } catch (e) {
      setState(() => _isLoadingStatus = false);
    }
  }

  Future<void> _resendInvite() async {
    setState(() {
      _isResending = true;
      _resendError = null;
      _resendSuccess = null;
    });

    try {
      final apiClient = ref.read(apiClientProvider);
      final result = await apiClient.post('/api/tenants/${widget.tenant.id}/invite');

      if (result['success'] == true) {
        setState(() {
          _resendSuccess = 'Invitation email sent successfully';
          _isResending = false;
        });
        // Reload status
        _loadInviteStatus();
      } else {
        setState(() {
          _resendError = result['error'] as String? ?? 'Failed to send invitation';
          _isResending = false;
        });
      }
    } catch (e) {
      setState(() {
        _resendError = e.toString().replaceAll(RegExp(r'ApiException\(\d+\): '), '');
        _isResending = false;
      });
    }
  }

  String _getPresetName(String level) {
    const presetNames = {
      '1': 'Starter',
      '2': 'Growth',
      '3': 'Business',
      '4': 'Unlimited',
      'custom': 'Custom',
    };
    return presetNames[level] ?? 'Level $level';
  }

  Future<void> _showPresetDialog() async {
    // Load presets if not already loaded
    final presetsState = ref.read(quotaPresetsProvider);
    if (presetsState.presets.isEmpty && !presetsState.isLoading) {
      await ref.read(quotaPresetsProvider.notifier).loadPresets();
    }

    if (!mounted) return;

    final result = await showDialog<String>(
      context: context,
      builder: (context) => _PresetSelectionDialog(
        currentPreset: widget.tenant.quotaPreset,
      ),
    );

    if (result != null && result != widget.tenant.quotaPreset && mounted) {
      try {
        final apiClient = ref.read(apiClientProvider);
        await apiClient.updateQuota(widget.tenant.id, {'preset': result});

        // Reload tenant to reflect the change
        ref.read(tenantDetailProvider(widget.tenant.id).notifier).loadTenant();

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Quota preset updated to ${_getPresetName(result)}'),
              backgroundColor: AppTheme.success,
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to update preset: $e'),
              backgroundColor: AppTheme.error,
            ),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final licenseState = ref.watch(licenseProvider);

    // Per-tenant quotas are ONLY available for Agency tier
    final hasQuotaSystem = licenseState.hasQuotaSystem;

    // Can edit preset if super-admin AND has Agency tier license
    final canEditPreset = authState.isSuperAdmin && hasQuotaSystem;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Stats row
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              _StatCard(
                title: 'Routes',
                value: widget.tenant.routeCount.toString(),
                icon: Icons.route,
                color: AppTheme.primary,
              ),
              _StatCard(
                title: 'Domains',
                value: widget.tenant.domainCount.toString(),
                icon: Icons.dns,
                color: AppTheme.info,
              ),
              _StatCard(
                title: 'Password',
                value: widget.tenant.hasPassword ? 'Set' : 'Not set',
                icon: Icons.lock,
                color: widget.tenant.hasPassword ? AppTheme.success : AppTheme.error,
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Featured Quota Plan Card - ONLY shown for Agency tier
          if (hasQuotaSystem) ...[
            _QuotaPlanCard(
              tenantId: widget.tenant.id,
              quotaPreset: widget.tenant.quotaPreset,
              canEdit: canEditPreset,
              onChangePlan: _showPresetDialog,
            ),
            const SizedBox(height: 24),
          ],

          // Usage Trends Chart (shows 3-month history) - ALWAYS visible for all tiers
          _UsageTrendsCard(tenantId: widget.tenant.id),
          const SizedBox(height: 24),

          // Invitation status card (super-admin only)
          if (authState.isSuperAdmin) ...[
            _InviteStatusCard(
              tenant: widget.tenant,
              inviteStatus: _inviteStatus,
              isLoading: _isLoadingStatus,
              isResending: _isResending,
              error: _resendError,
              success: _resendSuccess,
              onResend: _resendInvite,
              onRefresh: _loadInviteStatus,
            ),
            const SizedBox(height: 24),
          ],

          // Details card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Details',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  const SizedBox(height: 16),
                  _DetailRow(
                    label: 'Tenant ID',
                    value: widget.tenant.id,
                    isCode: true,
                  ),
                  _DetailRow(
                    label: 'Status',
                    value: widget.tenant.status,
                  ),
                  _DetailRow(
                    label: 'Enabled',
                    value: widget.tenant.enabled ? 'Yes' : 'No',
                  ),
                  if (widget.tenant.createdAtDateTime != null)
                    _DetailRow(
                      label: 'Created',
                      value: _formatDate(widget.tenant.createdAtDateTime!),
                    ),
                  if (widget.tenant.contactEmail != null)
                    _DetailRow(
                      label: 'Contact Email',
                      value: widget.tenant.contactEmail!,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')} '
        '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }
}

class _InviteStatusCard extends StatelessWidget {
  final Tenant tenant;
  final Map<String, dynamic>? inviteStatus;
  final bool isLoading;
  final bool isResending;
  final String? error;
  final String? success;
  final VoidCallback onResend;
  final VoidCallback onRefresh;

  const _InviteStatusCard({
    required this.tenant,
    required this.inviteStatus,
    required this.isLoading,
    required this.isResending,
    this.error,
    this.success,
    required this.onResend,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    final inviteSentAt = inviteStatus?['invite_sent_at'] as int?;
    final emailVerifiedAt = inviteStatus?['email_verified_at'] as int?;
    final passwordSet = inviteStatus?['password_set'] as bool? ?? tenant.hasPassword;
    final hasActiveToken = inviteStatus?['has_pending_invite'] as bool? ?? false;

    final isFullyOnboarded = emailVerifiedAt != null && passwordSet;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Invitation Status',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                if (isLoading)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  IconButton(
                    icon: const Icon(Icons.refresh, size: 18),
                    onPressed: onRefresh,
                    tooltip: 'Refresh status',
                  ),
              ],
            ),
            const SizedBox(height: 16),

            if (isLoading)
              const Center(child: Text('Loading invitation status...'))
            else ...[
              // Status rows
              _InviteStatusRow(
                label: 'Invitation Sent',
                value: inviteSentAt != null
                    ? _formatTimestamp(inviteSentAt)
                    : 'Not sent',
                icon: inviteSentAt != null
                    ? Icons.check_circle
                    : Icons.circle_outlined,
                color: inviteSentAt != null ? AppTheme.success : Colors.grey,
              ),
              _InviteStatusRow(
                label: 'Email Verified',
                value: emailVerifiedAt != null
                    ? _formatTimestamp(emailVerifiedAt)
                    : 'Pending',
                icon: emailVerifiedAt != null
                    ? Icons.check_circle
                    : Icons.circle_outlined,
                color: emailVerifiedAt != null ? AppTheme.success : Colors.grey,
              ),
              _InviteStatusRow(
                label: 'Password Set',
                value: passwordSet ? 'Yes' : 'Pending',
                icon: passwordSet ? Icons.check_circle : Icons.circle_outlined,
                color: passwordSet ? AppTheme.success : Colors.grey,
              ),
              if (hasActiveToken) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.info.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.timer, size: 16, color: AppTheme.info),
                      const SizedBox(width: 8),
                      Text(
                        'Active invitation link (valid for 72 hours)',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppTheme.info,
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Success/Error messages
              if (success != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.success.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.check_circle, color: AppTheme.success, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          success!,
                          style: TextStyle(color: AppTheme.success),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (error != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.error.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, color: AppTheme.error, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          error!,
                          style: TextStyle(color: AppTheme.error),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Resend button (only show if not fully onboarded)
              if (!isFullyOnboarded) ...[
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: isResending ? null : onResend,
                    icon: isResending
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send),
                    label: Text(
                      inviteSentAt != null ? 'Resend Invitation' : 'Send Invitation',
                    ),
                  ),
                ),
              ] else ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.success.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.check_circle, color: AppTheme.success),
                      const SizedBox(width: 12),
                      Text(
                        'Tenant onboarding complete',
                        style: TextStyle(
                          color: AppTheme.success,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: isResending ? null : onResend,
                    icon: isResending
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.lock_reset),
                    label: const Text('Reset Password'),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Sends a new invitation email allowing the tenant admin to set a new password.',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).brightness == Brightness.dark
                        ? Colors.grey[400]
                        : Colors.grey[600],
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  String _formatTimestamp(int timestamp) {
    final date = DateTime.fromMillisecondsSinceEpoch(timestamp * 1000);
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')} '
        '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }
}

class _InviteStatusRow extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  const _InviteStatusRow({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 12),
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: TextStyle(
                color: isDark
                    ? AppTheme.darkTextSecondary
                    : AppTheme.lightTextSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(value),
          ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  const _StatCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final card = SizedBox(
      width: 160,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: color.withAlpha(25),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(icon, color: color, size: 20),
                  ),
                  if (onTap != null)
                    Icon(Icons.edit, size: 16, color: Theme.of(context).hintColor),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                value,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                title,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );

    if (onTap != null) {
      return MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          child: card,
        ),
      );
    }
    return card;
  }
}

/// Featured card showing the tenant's current quota plan with limits
class _QuotaPlanCard extends ConsumerWidget {
  final String tenantId;
  final String quotaPreset;
  final bool canEdit;
  final VoidCallback onChangePlan;

  const _QuotaPlanCard({
    required this.tenantId,
    required this.quotaPreset,
    required this.canEdit,
    required this.onChangePlan,
  });

  Color _getLevelColor(String level) {
    switch (level) {
      case '1':
        return Colors.grey;
      case '2':
        return Colors.blue;
      case '3':
        return Colors.purple;
      case '4':
        return AppTheme.success;
      default:
        return AppTheme.warning;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final presetsState = ref.watch(quotaPresetsProvider);
    final authState = ref.watch(authProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final levelColor = _getLevelColor(quotaPreset);

    // Load presets if not already loaded (super-admin only - tenant admins can't access this endpoint)
    if (presetsState.presets.isEmpty && !presetsState.isLoading && authState.isSuperAdmin) {
      Future.microtask(() {
        ref.read(quotaPresetsProvider.notifier).loadPresets();
      });
    }

    final preset = presetsState.presets[quotaPreset];
    final planName = preset?.name ?? _getDefaultPresetName(quotaPreset);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header with gradient background
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  levelColor.withAlpha(40),
                  levelColor.withAlpha(15),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Row(
              children: [
                // Plan icon
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: levelColor.withAlpha(30),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: levelColor.withAlpha(60)),
                  ),
                  child: Icon(
                    Icons.workspace_premium,
                    color: levelColor,
                    size: 28,
                  ),
                ),
                const SizedBox(width: 16),
                // Plan name and label
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Current Plan',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark
                              ? AppTheme.darkTextSecondary
                              : AppTheme.lightTextSecondary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        planName,
                        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: levelColor,
                            ),
                      ),
                    ],
                  ),
                ),
                // Change Plan button
                if (canEdit)
                  FilledButton.icon(
                    onPressed: onChangePlan,
                    icon: const Icon(Icons.swap_horiz, size: 18),
                    label: const Text('Change Plan'),
                    style: FilledButton.styleFrom(
                      backgroundColor: levelColor,
                      foregroundColor: Colors.white,
                    ),
                  ),
              ],
            ),
          ),
          // Plan limits
          Padding(
            padding: const EdgeInsets.all(20),
            child: presetsState.isLoading && preset == null
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: CircularProgressIndicator(),
                    ),
                  )
                : Row(
                    children: [
                      Expanded(
                        child: _PlanLimitItem(
                          icon: Icons.dns,
                          label: 'Domains',
                          value: preset?.maxDomains == 0
                              ? 'Unlimited'
                              : '${preset?.maxDomains ?? '-'}',
                          isDark: isDark,
                        ),
                      ),
                      _buildDivider(isDark),
                      Expanded(
                        child: _PlanLimitItem(
                          icon: Icons.speed,
                          label: 'RPS Limit',
                          value: preset?.maxRps == 0
                              ? 'Unlimited'
                              : '${preset?.maxRps ?? '-'}',
                          isDark: isDark,
                        ),
                      ),
                      _buildDivider(isDark),
                      Expanded(
                        child: _PlanLimitItem(
                          icon: Icons.cloud_upload,
                          label: 'Bandwidth',
                          value: preset?.maxBandwidth == 0
                              ? 'Unlimited'
                              : '${preset?.maxBandwidthGb.toStringAsFixed(0)} GB',
                          isDark: isDark,
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildDivider(bool isDark) {
    return Container(
      width: 1,
      height: 40,
      margin: const EdgeInsets.symmetric(horizontal: 8),
      color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
    );
  }

  String _getDefaultPresetName(String level) {
    const presetNames = {
      '1': 'Starter',
      '2': 'Growth',
      '3': 'Business',
      '4': 'Unlimited',
      'custom': 'Custom',
    };
    return presetNames[level] ?? 'Level $level';
  }
}

/// Individual limit item in the plan card
class _PlanLimitItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final bool isDark;

  const _PlanLimitItem({
    required this.icon,
    required this.label,
    required this.value,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(
          icon,
          size: 20,
          color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
        ),
        const SizedBox(height: 8),
        Text(
          value,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
        ),
      ],
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;
  final bool isCode;

  const _DetailRow({
    required this.label,
    required this.value,
    this.isCode = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(
              label,
              style: TextStyle(
                color: isDark
                    ? AppTheme.darkTextSecondary
                    : AppTheme.lightTextSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: isCode
                  ? const TextStyle(fontFamily: 'monospace')
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}

// Routes Tab
class _RoutesTab extends StatelessWidget {
  final Tenant tenant;

  const _RoutesTab({required this.tenant});

  @override
  Widget build(BuildContext context) {
    if (tenant.routes.isEmpty) {
      return _buildEmptyState(
        context,
        icon: Icons.route,
        title: 'No routes configured',
        subtitle: 'Add routes to direct traffic to your upstreams',
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(24),
      itemCount: tenant.routes.length,
      itemBuilder: (context, index) {
        final route = tenant.routes[index];
        return _RouteCard(route: route);
      },
    );
  }
}

class _RouteCard extends StatelessWidget {
  final TenantRoute route;

  const _RouteCard({required this.route});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    Icons.route,
                    color: AppTheme.primary,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        route.displayPath,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                      Text(
                        'Priority: ${route.priority} • ${route.upstreams.length} upstream(s)',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: isDark
                                  ? AppTheme.darkTextSecondary
                                  : AppTheme.lightTextSecondary,
                            ),
                      ),
                    ],
                  ),
                ),
                StatusBadge(
                  status: route.enabled ? 'active' : 'disabled',
                  enabled: route.enabled,
                ),
              ],
            ),
            if (route.upstreams.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 8),
              Text(
                'Upstreams',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: isDark
                          ? AppTheme.darkTextSecondary
                          : AppTheme.lightTextSecondary,
                    ),
              ),
              const SizedBox(height: 8),
              ...route.upstreams.map((upstream) => Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      children: [
                        Icon(
                          Icons.arrow_forward,
                          size: 16,
                          color: isDark
                              ? AppTheme.darkTextSecondary
                              : AppTheme.lightTextSecondary,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          upstream.url,
                          style: const TextStyle(fontFamily: 'monospace'),
                        ),
                        const Spacer(),
                        Text(
                          'weight: ${upstream.weight}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  )),
            ],
          ],
        ),
      ),
    );
  }
}

// Domains Tab
class _DomainsTab extends StatelessWidget {
  final Tenant tenant;

  const _DomainsTab({required this.tenant});

  @override
  Widget build(BuildContext context) {
    if (tenant.domains.isEmpty) {
      return _buildEmptyState(
        context,
        icon: Icons.dns,
        title: 'No domains registered',
        subtitle: 'Register domains to route traffic to this tenant',
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(24),
      itemCount: tenant.domains.length,
      itemBuilder: (context, index) {
        final domain = tenant.domains[index];
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            leading: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.info.withAlpha(25),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(Icons.dns, color: AppTheme.info, size: 20),
            ),
            title: Text(
              domain,
              style: const TextStyle(fontFamily: 'monospace'),
            ),
            trailing: const Icon(Icons.chevron_right),
          ),
        );
      },
    );
  }
}

// Config Tab - Full config, quota, and API keys management
class _ConfigTab extends ConsumerStatefulWidget {
  final Tenant tenant;

  const _ConfigTab({required this.tenant});

  @override
  ConsumerState<_ConfigTab> createState() => _ConfigTabState();
}

class _ConfigTabState extends ConsumerState<_ConfigTab> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(configProvider(widget.tenant.id).notifier).loadConfig();
      // Only load quota for Agency tier licenses
      if (ref.read(licenseProvider).hasQuotaSystem) {
        ref.read(quotaProvider(widget.tenant.id).notifier).loadQuota();
      }
      ref.read(apiKeysProvider(widget.tenant.id).notifier).loadApiKeys();
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final licenseState = ref.watch(licenseProvider);
    final hasQuotaSystem = licenseState.hasQuotaSystem;
    final configState = ref.watch(configProvider(widget.tenant.id));
    final quotaState = ref.watch(quotaProvider(widget.tenant.id));
    final apiKeysState = ref.watch(apiKeysProvider(widget.tenant.id));

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Config section
          _ConfigSection(
            tenantId: widget.tenant.id,
            configState: configState,
            isDark: isDark,
          ),

          // Quota section - ONLY shown for Agency tier
          if (hasQuotaSystem) ...[
            const SizedBox(height: 16),
            _QuotaSection(
              tenantId: widget.tenant.id,
              quotaState: quotaState,
              isDark: isDark,
            ),
          ],
          const SizedBox(height: 16),

          // API Keys section
          _ApiKeysSection(
            tenantId: widget.tenant.id,
            apiKeysState: apiKeysState,
            isDark: isDark,
          ),
        ],
      ),
    );
  }
}

// Config Section Widget
class _ConfigSection extends ConsumerWidget {
  final String tenantId;
  final ConfigState configState;
  final bool isDark;

  const _ConfigSection({
    required this.tenantId,
    required this.configState,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(Icons.settings, color: AppTheme.primary, size: 20),
                ),
                const SizedBox(width: 12),
                Text(
                  'Load Balancer Config',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                if (configState.isDirty)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      'Unsaved changes',
                      style: TextStyle(
                        color: AppTheme.warning,
                        fontSize: 12,
                      ),
                    ),
                  ),
                if (configState.isDirty)
                  FilledButton(
                    onPressed: configState.isLoading
                        ? null
                        : () async {
                            final success = await ref
                                .read(configProvider(tenantId).notifier)
                                .saveConfig();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(success
                                      ? 'Config saved'
                                      : 'Failed to save config'),
                                  backgroundColor:
                                      success ? AppTheme.success : AppTheme.error,
                                ),
                              );
                            }
                          },
                    child: configState.isLoading
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Save'),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            if (configState.error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.error.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, color: AppTheme.error, size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text(configState.error!)),
                    ],
                  ),
                ),
              ),
            ...ConfigState.configFields.values.map((field) {
              final currentValue = configState.config[field.key] ?? '';
              return _ConfigFieldEditor(
                field: field,
                value: currentValue,
                isDark: isDark,
                onChanged: (value) {
                  ref.read(configProvider(tenantId).notifier).setValue(field.key, value);
                },
              );
            }),
          ],
        ),
      ),
    );
  }
}

class _ConfigFieldEditor extends StatelessWidget {
  final ConfigField field;
  final String value;
  final bool isDark;
  final ValueChanged<String> onChanged;

  const _ConfigFieldEditor({
    required this.field,
    required this.value,
    required this.isDark,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  field.label,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 2),
                Text(
                  field.description,
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark
                        ? AppTheme.darkTextSecondary
                        : AppTheme.lightTextSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: TextFormField(
              initialValue: value,
              decoration: InputDecoration(
                labelText: field.label,
                hintText: field.defaultValue,
                suffixText: field.unit,
              ),
              keyboardType: TextInputType.number,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

// Quota Section Widget
class _QuotaSection extends ConsumerWidget {
  final String tenantId;
  final QuotaState quotaState;
  final bool isDark;

  const _QuotaSection({
    required this.tenantId,
    required this.quotaState,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.warning.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(Icons.speed, color: AppTheme.warning, size: 20),
                ),
                const SizedBox(width: 12),
                Text(
                  'Quotas',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                if (quotaState.isDirty)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      'Unsaved changes',
                      style: TextStyle(
                        color: AppTheme.warning,
                        fontSize: 12,
                      ),
                    ),
                  ),
                if (quotaState.isDirty)
                  FilledButton(
                    onPressed: quotaState.isLoading
                        ? null
                        : () async {
                            final success = await ref
                                .read(quotaProvider(tenantId).notifier)
                                .saveQuota();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(success
                                      ? 'Quotas saved'
                                      : 'Failed to save quotas'),
                                  backgroundColor:
                                      success ? AppTheme.success : AppTheme.error,
                                ),
                              );
                            }
                          },
                    child: quotaState.isLoading
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Save'),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            if (quotaState.error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.error.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, color: AppTheme.error, size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text(quotaState.error!)),
                    ],
                  ),
                ),
              ),
            ...QuotaState.quotaFields.values.map((field) {
              final currentValue = quotaState.quota[field.key] ?? '';
              return _QuotaFieldEditor(
                field: field,
                value: currentValue,
                isDark: isDark,
                onChanged: (value) {
                  ref.read(quotaProvider(tenantId).notifier).setValue(field.key, value);
                },
              );
            }),
          ],
        ),
      ),
    );
  }
}

class _QuotaFieldEditor extends StatelessWidget {
  final QuotaField field;
  final String value;
  final bool isDark;
  final ValueChanged<String> onChanged;

  const _QuotaFieldEditor({
    required this.field,
    required this.value,
    required this.isDark,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  field.label,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 2),
                Text(
                  field.description,
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark
                        ? AppTheme.darkTextSecondary
                        : AppTheme.lightTextSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: TextFormField(
              initialValue: value,
              decoration: InputDecoration(
                labelText: field.label,
                hintText: field.defaultValue,
                suffixText: field.unit,
              ),
              keyboardType: TextInputType.number,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

// API Keys Section Widget
class _ApiKeysSection extends ConsumerWidget {
  final String tenantId;
  final ApiKeysState apiKeysState;
  final bool isDark;

  const _ApiKeysSection({
    required this.tenantId,
    required this.apiKeysState,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.info.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(Icons.key, color: AppTheme.info, size: 20),
                ),
                const SizedBox(width: 12),
                Text(
                  'API Keys',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: apiKeysState.isLoading
                      ? null
                      : () => _createApiKey(context, ref),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Create Key'),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Show newly created key if exists
            if (apiKeysState.newlyCreatedKey?.key != null)
              _NewKeyBanner(
                apiKey: apiKeysState.newlyCreatedKey!,
                onDismiss: () {
                  ref.read(apiKeysProvider(tenantId).notifier).clearNewlyCreatedKey();
                },
              ),

            if (apiKeysState.error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.error.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, color: AppTheme.error, size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text(apiKeysState.error!)),
                    ],
                  ),
                ),
              ),

            if (apiKeysState.isLoading && apiKeysState.keys.isEmpty)
              const Center(child: CircularProgressIndicator())
            else if (apiKeysState.keys.isEmpty)
              Text(
                'No API keys created',
                style: TextStyle(
                  color: isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                  fontStyle: FontStyle.italic,
                ),
              )
            else
              ...apiKeysState.keys.map((key) => _ApiKeyRow(
                    apiKey: key,
                    isDark: isDark,
                    onDelete: () => _deleteApiKey(context, ref, key),
                  )),
          ],
        ),
      ),
    );
  }

  Future<void> _createApiKey(BuildContext context, WidgetRef ref) async {
    final name = await showInputDialog(
      context: context,
      title: 'Create API Key',
      message: 'Enter a name for this API key (optional)',
      hintText: 'e.g., Production, Development',
      confirmText: 'Create',
    );

    if (name != null) {
      final result = await ref
          .read(apiKeysProvider(tenantId).notifier)
          .createApiKey(name: name.isNotEmpty ? name : null);
      if (result != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('API key created - copy it now, it won\'t be shown again!'),
            backgroundColor: AppTheme.success,
            duration: const Duration(seconds: 5),
          ),
        );
      }
    }
  }

  Future<void> _deleteApiKey(BuildContext context, WidgetRef ref, ApiKey key) async {
    final confirmed = await showConfirmationDialog(
      context: context,
      title: 'Revoke API Key',
      message: 'Are you sure you want to revoke "${key.name}"? This action cannot be undone.',
      confirmText: 'Revoke',
      isDestructive: true,
    );

    if (confirmed == true) {
      final success = await ref
          .read(apiKeysProvider(tenantId).notifier)
          .deleteApiKey(key.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(success ? 'API key revoked' : 'Failed to revoke API key'),
            backgroundColor: success ? AppTheme.success : AppTheme.error,
          ),
        );
      }
    }
  }
}

class _NewKeyBanner extends StatelessWidget {
  final ApiKey apiKey;
  final VoidCallback onDismiss;

  const _NewKeyBanner({
    required this.apiKey,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.success.withAlpha(25),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.success.withAlpha(50)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.check_circle, color: AppTheme.success, size: 20),
              const SizedBox(width: 8),
              Text(
                'API Key Created - Copy it now!',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: AppTheme.success,
                ),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.close, size: 18),
                onPressed: onDismiss,
                tooltip: 'Dismiss',
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.black.withAlpha(25),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Row(
              children: [
                Expanded(
                  child: SelectableText(
                    apiKey.key!,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.copy, size: 18),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: apiKey.key!));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Copied to clipboard')),
                    );
                  },
                  tooltip: 'Copy to clipboard',
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'This key will not be shown again. Store it securely.',
            style: TextStyle(
              fontSize: 12,
              color: AppTheme.warning,
            ),
          ),
        ],
      ),
    );
  }
}

class _ApiKeyRow extends StatelessWidget {
  final ApiKey apiKey;
  final bool isDark;
  final VoidCallback onDelete;

  const _ApiKeyRow({
    required this.apiKey,
    required this.isDark,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: isDark
                ? AppTheme.darkBorder.withAlpha(50)
                : AppTheme.lightBorder.withAlpha(50),
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  apiKey.name,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 2),
                Text(
                  'ID: ${apiKey.id}',
                  style: TextStyle(
                    fontSize: 12,
                    fontFamily: 'monospace',
                    color: isDark
                        ? AppTheme.darkTextSecondary
                        : AppTheme.lightTextSecondary,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Created',
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark
                        ? AppTheme.darkTextSecondary
                        : AppTheme.lightTextSecondary,
                  ),
                ),
                Text(
                  apiKey.createdAtDateTime != null
                      ? _formatDate(apiKey.createdAtDateTime!)
                      : 'Unknown',
                  style: const TextStyle(fontSize: 13),
                ),
              ],
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Last Used',
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark
                        ? AppTheme.darkTextSecondary
                        : AppTheme.lightTextSecondary,
                  ),
                ),
                Text(
                  apiKey.lastUsedAtDateTime != null
                      ? _formatDate(apiKey.lastUsedAtDateTime!)
                      : 'Never',
                  style: const TextStyle(fontSize: 13),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.delete_outline, color: AppTheme.error, size: 20),
            onPressed: onDelete,
            tooltip: 'Revoke',
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }
}

// Metadata Tab
class _MetadataTab extends ConsumerWidget {
  final Tenant tenant;
  final String tenantId;

  const _MetadataTab({
    required this.tenant,
    required this.tenantId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'Metadata',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () => _addMetadata(context, ref),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (tenant.metadata.isEmpty)
                Text(
                  'No metadata configured',
                  style: TextStyle(
                    color: isDark
                        ? AppTheme.darkTextSecondary
                        : AppTheme.lightTextSecondary,
                    fontStyle: FontStyle.italic,
                  ),
                )
              else
                ...tenant.metadata.entries.map((entry) => _MetadataRow(
                      metaKey: entry.key,
                      value: entry.value,
                      onDelete: () => _deleteMetadata(context, ref, entry.key),
                      onEdit: () => _editMetadata(context, ref, entry.key, entry.value),
                    )),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _addMetadata(BuildContext context, WidgetRef ref) async {
    final key = await showInputDialog(
      context: context,
      title: 'Add Metadata',
      hintText: 'Key name',
      confirmText: 'Next',
      validator: (v) => v.isEmpty ? 'Key cannot be empty' : null,
    );

    if (key != null && context.mounted) {
      final value = await showInputDialog(
        context: context,
        title: 'Add Metadata: $key',
        hintText: 'Value',
        confirmText: 'Add',
      );

      if (value != null) {
        final newMetadata = Map<String, String>.from(tenant.metadata);
        newMetadata[key] = value;
        await ref
            .read(tenantDetailProvider(tenantId).notifier)
            .updateMetadata(newMetadata);
      }
    }
  }

  Future<void> _editMetadata(
    BuildContext context,
    WidgetRef ref,
    String key,
    String currentValue,
  ) async {
    final value = await showInputDialog(
      context: context,
      title: 'Edit: $key',
      initialValue: currentValue,
      confirmText: 'Save',
    );

    if (value != null) {
      final newMetadata = Map<String, String>.from(tenant.metadata);
      newMetadata[key] = value;
      await ref
          .read(tenantDetailProvider(tenantId).notifier)
          .updateMetadata(newMetadata);
    }
  }

  Future<void> _deleteMetadata(
    BuildContext context,
    WidgetRef ref,
    String key,
  ) async {
    final confirmed = await showConfirmationDialog(
      context: context,
      title: 'Delete Metadata',
      message: 'Are you sure you want to delete "$key"?',
      confirmText: 'Delete',
      isDestructive: true,
    );

    if (confirmed == true) {
      final newMetadata = Map<String, String>.from(tenant.metadata);
      newMetadata.remove(key);
      await ref
          .read(tenantDetailProvider(tenantId).notifier)
          .updateMetadata(newMetadata);
    }
  }
}

class _MetadataRow extends StatelessWidget {
  final String metaKey;
  final String value;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _MetadataRow({
    required this.metaKey,
    required this.value,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: 160,
            child: Text(
              metaKey,
              style: TextStyle(
                color: isDark
                    ? AppTheme.darkTextSecondary
                    : AppTheme.lightTextSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(value),
          ),
          IconButton(
            icon: const Icon(Icons.edit, size: 18),
            onPressed: onEdit,
            tooltip: 'Edit',
          ),
          IconButton(
            icon: Icon(Icons.delete_outline, size: 18, color: AppTheme.error),
            onPressed: onDelete,
            tooltip: 'Delete',
          ),
        ],
      ),
    );
  }
}

/// Dialog for selecting a quota preset
class _PresetSelectionDialog extends ConsumerWidget {
  final String currentPreset;

  const _PresetSelectionDialog({
    required this.currentPreset,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final presetsState = ref.watch(quotaPresetsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return AlertDialog(
      title: const Text('Change Quota Preset'),
      content: SizedBox(
        width: 400,
        child: presetsState.isLoading
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                ),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Select a quota preset to apply to this tenant:',
                    style: TextStyle(
                      color: isDark
                          ? AppTheme.darkTextSecondary
                          : AppTheme.lightTextSecondary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  ...presetsState.sortedPresets.map((preset) {
                    final isSelected = preset.level == currentPreset;
                    return InkWell(
                      onTap: () => Navigator.pop(context, preset.level),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? AppTheme.primary.withAlpha(25)
                              : null,
                          border: Border.all(
                            color: isSelected
                                ? AppTheme.primary
                                : (isDark
                                    ? AppTheme.darkBorder
                                    : AppTheme.lightBorder),
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            Radio<String>(
                              value: preset.level,
                              groupValue: currentPreset,
                              onChanged: (value) =>
                                  Navigator.pop(context, value),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    preset.name,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      color: isSelected
                                          ? AppTheme.primary
                                          : null,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    _formatPresetLimits(preset),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: isDark
                                          ? AppTheme.darkTextSecondary
                                          : AppTheme.lightTextSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (isSelected)
                              Icon(Icons.check, color: AppTheme.primary),
                          ],
                        ),
                      ),
                    );
                  }),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }

  String _formatPresetLimits(QuotaPreset preset) {
    final parts = <String>[];
    if (preset.maxDomains == 0) {
      parts.add('Unlimited domains');
    } else {
      parts.add('${preset.maxDomains} domains');
    }
    if (preset.maxRps == 0) {
      parts.add('Unlimited RPS');
    } else {
      parts.add('${preset.maxRps} RPS');
    }
    if (preset.maxBandwidth == 0) {
      parts.add('Unlimited bandwidth');
    } else {
      final gbValue = preset.maxBandwidth / (1024 * 1024 * 1024);
      parts.add('${gbValue.toStringAsFixed(0)} GB bandwidth');
    }
    return parts.join(' • ');
  }
}

Widget _buildEmptyState(
  BuildContext context, {
  required IconData icon,
  required String title,
  required String subtitle,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;

  return Center(
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          icon,
          size: 48,
          color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
        ),
        const SizedBox(height: 16),
        Text(
          title,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: isDark
                    ? AppTheme.darkTextSecondary
                    : AppTheme.lightTextSecondary,
              ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: isDark
                    ? AppTheme.darkTextSecondary
                    : AppTheme.lightTextSecondary,
              ),
        ),
      ],
    ),
  );
}

// ============================================================
// USAGE TRENDS CARD
// ============================================================

/// Card showing 3-month usage trends for RPS and bandwidth
class _UsageTrendsCard extends ConsumerStatefulWidget {
  final String tenantId;

  const _UsageTrendsCard({required this.tenantId});

  @override
  ConsumerState<_UsageTrendsCard> createState() => _UsageTrendsCardState();
}

class _UsageTrendsCardState extends ConsumerState<_UsageTrendsCard> {
  bool _isLoading = true;
  String? _error;
  List<MonthlyUsageData> _months = [];
  int _rpsLimit = 0;
  int _bandwidthLimitGb = 0;

  @override
  void initState() {
    super.initState();
    _loadTrends();
  }

  Future<void> _loadTrends() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final apiClient = ref.read(apiClientProvider);
      final data = await apiClient.getUsageTrends(widget.tenantId, months: 3);

      if (mounted) {
        final monthsList = (data['months'] as List<dynamic>?) ?? [];
        setState(() {
          _months = monthsList
              .map((m) => MonthlyUsageData.fromJson(m as Map<String, dynamic>))
              .toList();
          _rpsLimit = data['rps_limit'] as int? ?? 0;
          _bandwidthLimitGb = data['bandwidth_limit_gb'] as int? ?? 0;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      // Don't show error card, just hide the widget if there's no data
      return const SizedBox.shrink();
    }

    return UsageTrendsChart(
      title: 'Usage History (Last 3 Months)',
      months: _months,
      rpsLimit: _rpsLimit,
      bandwidthLimitGb: _bandwidthLimitGb,
      isLoading: _isLoading,
    );
  }
}

