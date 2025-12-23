import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/domain.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/domain_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/confirmation_dialog.dart';

class DomainListScreen extends ConsumerStatefulWidget {
  const DomainListScreen({super.key});

  @override
  ConsumerState<DomainListScreen> createState() => _DomainListScreenState();
}

class _DomainListScreenState extends ConsumerState<DomainListScreen> {
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(domainListProvider.notifier).loadDomains();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final domainState = ref.watch(domainListProvider);
    final authState = ref.watch(authProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Domains',
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Manage domain registrations and DNS verification',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: isDark
                                ? AppTheme.darkTextSecondary
                                : AppTheme.lightTextSecondary,
                          ),
                    ),
                  ],
                ),
              ),
              if (authState.hasWriteAccess)
                FilledButton.icon(
                  onPressed: () => _showAddDomainDialog(authState.isSuperAdmin),
                  icon: const Icon(Icons.add),
                  label: const Text('Add Domain'),
                ),
            ],
          ),
          const SizedBox(height: 24),

          // Search and filter bar
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  // Search
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _searchController,
                      decoration: InputDecoration(
                        hintText: 'Search domains...',
                        prefixIcon: const Icon(Icons.search),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        suffixIcon: _searchController.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear),
                                onPressed: () {
                                  _searchController.clear();
                                  ref.read(domainListProvider.notifier).setSearchQuery('');
                                },
                              )
                            : null,
                      ),
                      onChanged: (value) {
                        ref.read(domainListProvider.notifier).setSearchQuery(value);
                      },
                    ),
                  ),
                  const SizedBox(width: 16),

                  // Filter
                  Expanded(
                    child: DropdownButtonFormField<DomainFilter>(
                      initialValue: domainState.filter,
                      decoration: InputDecoration(
                        labelText: 'Status',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                      ),
                      items: DomainFilter.values.map((filter) {
                        return DropdownMenuItem(
                          value: filter,
                          child: Text(filter.displayName),
                        );
                      }).toList(),
                      onChanged: (value) {
                        if (value != null) {
                          ref.read(domainListProvider.notifier).setFilter(value);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 16),

                  // Refresh
                  IconButton(
                    onPressed: domainState.isLoading
                        ? null
                        : () => ref.read(domainListProvider.notifier).loadDomains(),
                    icon: domainState.isLoading
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh),
                    tooltip: 'Refresh',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Error message
          if (domainState.error != null)
            Card(
              color: AppTheme.error.withAlpha(25),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Icon(Icons.error_outline, color: AppTheme.error),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        domainState.error!,
                        style: TextStyle(color: AppTheme.error),
                      ),
                    ),
                    TextButton(
                      onPressed: () => ref.read(domainListProvider.notifier).loadDomains(),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),

          // Domain list
          Expanded(
            child: domainState.isLoading && domainState.domains.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : domainState.filteredDomains.isEmpty
                    ? _buildEmptyState(context, isDark, authState.hasWriteAccess)
                    : _buildDomainList(context, domainState, authState.isSuperAdmin, isDark, authState.hasWriteAccess),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context, bool isDark, bool hasWriteAccess) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.dns_outlined,
            size: 64,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
          const SizedBox(height: 16),
          Text(
            'No domains found',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            hasWriteAccess
                ? 'Register a domain to get started'
                : 'No domains have been registered',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                ),
          ),
          if (hasWriteAccess) ...[
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () => _showAddDomainDialog(true),
              icon: const Icon(Icons.add),
              label: const Text('Add Domain'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDomainList(
    BuildContext context,
    DomainListState state,
    bool isSuperAdmin,
    bool isDark,
    bool hasWriteAccess,
  ) {
    return Card(
      child: Column(
        children: [
          // Table header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
                ),
              ),
            ),
            child: Row(
              children: [
                const Expanded(
                  flex: 3,
                  child: Text(
                    'Domain',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                if (isSuperAdmin)
                  const Expanded(
                    flex: 2,
                    child: Text(
                      'Owner',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                const Expanded(
                  child: Text(
                    'Status',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(
                  width: 120,
                  child: Text(
                    'Actions',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),

          // Domain rows
          Expanded(
            child: ListView.builder(
              itemCount: state.filteredDomains.length,
              itemBuilder: (context, index) {
                final domain = state.filteredDomains[index];
                return _DomainRow(
                  domain: domain,
                  isSuperAdmin: isSuperAdmin,
                  isDark: isDark,
                  readOnly: !hasWriteAccess,
                  onVerify: () => _showVerificationDialog(domain),
                  onDelete: () => _confirmDelete(domain),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showAddDomainDialog(bool isSuperAdmin) async {
    final domainController = TextEditingController();
    final tenantController = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add Domain'),
        content: Form(
          key: formKey,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: domainController,
                  decoration: InputDecoration(
                    labelText: 'Domain Name',
                    hintText: 'example.com',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    prefixIcon: const Icon(Icons.dns),
                  ),
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return 'Domain is required';
                    }
                    final domainRegex = RegExp(
                      r'^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(\.[a-zA-Z]{2,})+$',
                    );
                    if (!domainRegex.hasMatch(value)) {
                      return 'Invalid domain format';
                    }
                    return null;
                  },
                ),
                if (isSuperAdmin) ...[
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: tenantController,
                    decoration: InputDecoration(
                      labelText: 'Tenant ID (optional)',
                      hintText: 'Leave empty for current tenant',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      prefixIcon: const Icon(Icons.business),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                Navigator.pop(context, true);
              }
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );

    if (result == true) {
      final domain = await ref.read(domainListProvider.notifier).createDomain(
            domainController.text.toLowerCase().trim(),
            tenantId: tenantController.text.isNotEmpty
                ? tenantController.text.trim()
                : null,
          );

      if (domain != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Domain "${domain.name}" added successfully'),
            backgroundColor: AppTheme.success,
          ),
        );
        // Show verification dialog
        _showVerificationDialog(domain);
      }
    }
  }

  Future<void> _showVerificationDialog(Domain domain) async {
    // Initiate verification to get token
    await ref.read(domainVerificationProvider.notifier).initiateVerification(domain.name);

    if (!mounted) return;

    await showDialog(
      context: context,
      builder: (context) => _VerificationDialog(domain: domain),
    );

    // Reload domains after dialog closes
    ref.read(domainListProvider.notifier).loadDomains();
  }

  Future<void> _confirmDelete(Domain domain) async {
    final confirmed = await showConfirmationDialog(
      context: context,
      title: 'Delete Domain',
      message:
          'Are you sure you want to delete "${domain.name}"? This will remove the domain registration.',
      confirmText: 'Delete',
      isDestructive: true,
    );

    if (confirmed == true) {
      final success = await ref.read(domainListProvider.notifier).deleteDomain(domain.name);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              success
                  ? 'Domain "${domain.name}" deleted'
                  : 'Failed to delete domain',
            ),
            backgroundColor: success ? AppTheme.success : AppTheme.error,
          ),
        );
      }
    }
  }
}

class _DomainRow extends StatelessWidget {
  final Domain domain;
  final bool isSuperAdmin;
  final bool isDark;
  final bool readOnly;
  final VoidCallback onVerify;
  final VoidCallback onDelete;

  const _DomainRow({
    required this.domain,
    required this.isSuperAdmin,
    required this.isDark,
    this.readOnly = false,
    required this.onVerify,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
          // Domain name
          Expanded(
            flex: 3,
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.info.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    Icons.dns,
                    color: AppTheme.info,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    domain.name,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Owner (super admin only)
          if (isSuperAdmin)
            Expanded(
              flex: 2,
              child: Text(
                domain.tenantId.isNotEmpty ? domain.tenantId : '—',
                style: TextStyle(
                  color: isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                ),
              ),
            ),

          // Status
          Expanded(
            child: _DomainStatusBadge(domain: domain),
          ),

          // Actions
          SizedBox(
            width: 120,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (!domain.isVerified)
                  IconButton(
                    icon: Icon(
                      Icons.verified_outlined,
                      size: 20,
                      color: readOnly
                          ? (isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary).withAlpha(100)
                          : AppTheme.warning,
                    ),
                    onPressed: readOnly ? null : onVerify,
                    tooltip: readOnly ? 'View only' : 'Verify Domain',
                  ),
                IconButton(
                  icon: Icon(
                    Icons.delete_outline,
                    size: 20,
                    color: readOnly
                        ? (isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary).withAlpha(100)
                        : AppTheme.error,
                  ),
                  onPressed: readOnly ? null : onDelete,
                  tooltip: readOnly ? 'View only' : 'Delete',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DomainStatusBadge extends StatelessWidget {
  final Domain domain;

  const _DomainStatusBadge({required this.domain});

  @override
  Widget build(BuildContext context) {
    final (color, label, icon) = _getStatusInfo();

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
          const SizedBox(width: 4),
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
    if (domain.isVerified) {
      return (AppTheme.success, 'Verified', Icons.check_circle);
    }
    if (domain.isPendingVerification) {
      return (AppTheme.warning, 'Pending', Icons.schedule);
    }
    return (AppTheme.darkTextSecondary, 'Unverified', Icons.help_outline);
  }
}

class _VerificationDialog extends ConsumerWidget {
  final Domain domain;

  const _VerificationDialog({required this.domain});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final verificationState = ref.watch(domainVerificationProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.verified_outlined, color: AppTheme.primary),
          const SizedBox(width: 12),
          const Text('Verify Domain'),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'To verify ownership of ${domain.name}, add the following CNAME record to your DNS:',
              style: TextStyle(
                color: isDark
                    ? AppTheme.darkTextSecondary
                    : AppTheme.lightTextSecondary,
              ),
            ),
            const SizedBox(height: 16),

            // DNS Record
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isDark
                    ? AppTheme.darkSurface
                    : AppTheme.lightSurface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _DnsRecordRow(
                    label: 'Type',
                    value: 'CNAME',
                    isDark: isDark,
                  ),
                  const SizedBox(height: 8),
                  _DnsRecordRow(
                    label: 'Name',
                    value: verificationState.cnameRecord,
                    isDark: isDark,
                    copyable: true,
                  ),
                  const SizedBox(height: 8),
                  _DnsRecordRow(
                    label: 'Target',
                    value: verificationState.cnameTarget,
                    isDark: isDark,
                    copyable: true,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Status
            if (verificationState.isVerified)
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
                    const Text(
                      'Domain verified successfully!',
                      style: TextStyle(color: AppTheme.success),
                    ),
                  ],
                ),
              )
            else if (verificationState.error != null)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.warning.withAlpha(25),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, color: AppTheme.warning),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        verificationState.error!,
                        style: TextStyle(color: AppTheme.warning),
                      ),
                    ),
                  ],
                ),
              )
            else
              Card(
                color: AppTheme.info.withAlpha(25),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Icon(Icons.info_outline, color: AppTheme.info, size: 20),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'DNS changes can take up to 48 hours to propagate.',
                          style: TextStyle(
                            color: AppTheme.info,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            ref.read(domainVerificationProvider.notifier).reset();
            Navigator.pop(context);
          },
          child: Text(verificationState.isVerified ? 'Done' : 'Close'),
        ),
        if (!verificationState.isVerified)
          FilledButton.icon(
            onPressed: verificationState.isLoading
                ? null
                : () => ref.read(domainVerificationProvider.notifier).checkVerification(),
            icon: verificationState.isLoading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.refresh, size: 18),
            label: const Text('Check DNS'),
          ),
      ],
    );
  }
}

class _DnsRecordRow extends StatelessWidget {
  final String label;
  final String value;
  final bool isDark;
  final bool copyable;

  const _DnsRecordRow({
    required this.label,
    required this.value,
    required this.isDark,
    this.copyable = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 60,
          child: Text(
            label,
            style: TextStyle(
              color: isDark
                  ? AppTheme.darkTextSecondary
                  : AppTheme.lightTextSecondary,
              fontSize: 13,
            ),
          ),
        ),
        Expanded(
          child: SelectableText(
            value,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        if (copyable)
          IconButton(
            icon: const Icon(Icons.copy, size: 16),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: value));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Copied to clipboard'),
                  duration: Duration(seconds: 1),
                ),
              );
            },
            tooltip: 'Copy',
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            padding: EdgeInsets.zero,
          ),
      ],
    );
  }
}
