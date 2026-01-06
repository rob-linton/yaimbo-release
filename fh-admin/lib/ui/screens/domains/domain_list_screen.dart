import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/domain.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/domain_provider.dart';
import '../../../providers/tenant_provider.dart';
import '../../../providers/tls_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/confirmation_dialog.dart';
import '../../widgets/tls_status_badge.dart';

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
                    'DNS Status',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                const Expanded(
                  child: Text(
                    'TLS',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(
                  width: 120,
                  child: Text(
                    'Actions',
                    textAlign: TextAlign.right,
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
                  onTlsManage: () => _showTlsDialog(domain),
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
    String? selectedTenantId;
    final formKey = GlobalKey<FormState>();

    // Load tenants for dropdown if super admin
    if (isSuperAdmin) {
      await ref.read(tenantListProvider.notifier).loadTenants();
    }

    if (!mounted) return;

    final tenantIds = ref.read(tenantListProvider).tenantIds;

    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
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
                      DropdownButtonFormField<String>(
                        decoration: InputDecoration(
                          labelText: 'Tenant',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          prefixIcon: const Icon(Icons.business),
                        ),
                        hint: const Text('Select tenant'),
                        items: tenantIds.map((id) => DropdownMenuItem(
                          value: id,
                          child: Text(id),
                        )).toList(),
                        onChanged: (value) {
                          setDialogState(() {
                            selectedTenantId = value;
                          });
                        },
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return 'Please select a tenant';
                          }
                          return null;
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  if (formKey.currentState?.validate() ?? false) {
                    Navigator.pop(dialogContext, true);
                  }
                },
                child: const Text('Add'),
              ),
            ],
          );
        },
      ),
    );

    if (result == true) {
      final domain = await ref.read(domainListProvider.notifier).createDomain(
            domainController.text.toLowerCase().trim(),
            tenantId: selectedTenantId,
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

  Future<void> _showTlsDialog(Domain domain) async {
    await showDialog(
      context: context,
      builder: (context) => _TlsManagementDialog(domain: domain),
    );

    // Reload domains after dialog closes to refresh TLS status
    ref.read(domainListProvider.notifier).loadDomains();
  }
}

class _DomainRow extends StatelessWidget {
  final Domain domain;
  final bool isSuperAdmin;
  final bool isDark;
  final bool readOnly;
  final VoidCallback onVerify;
  final VoidCallback onDelete;
  final VoidCallback onTlsManage;

  const _DomainRow({
    required this.domain,
    required this.isSuperAdmin,
    required this.isDark,
    this.readOnly = false,
    required this.onVerify,
    required this.onDelete,
    required this.onTlsManage,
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

          // Status - clickable to verify
          Expanded(
            child: MouseRegion(
              cursor: !domain.isVerified && !readOnly
                  ? SystemMouseCursors.click
                  : SystemMouseCursors.basic,
              child: GestureDetector(
                onTap: !domain.isVerified && !readOnly ? onVerify : null,
                child: _DomainStatusBadge(domain: domain),
              ),
            ),
          ),

          // TLS Status - clickable to manage
          Expanded(
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: onTlsManage,
                child: TlsStatusBadge(tlsConfig: domain.tlsConfig),
              ),
            ),
          ),

          // Actions - fixed width icons for alignment
          SizedBox(
            width: 120,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                SizedBox(
                  width: 40,
                  child: IconButton(
                    icon: Icon(
                      Icons.lock_outlined,
                      size: 20,
                      color: domain.tlsConfig == null || domain.tlsConfig?.mode == TlsMode.off
                          ? AppTheme.darkTextSecondary
                          : AppTheme.primary,
                    ),
                    onPressed: onTlsManage,
                    tooltip: 'Manage TLS',
                  ),
                ),
                SizedBox(
                  width: 40,
                  child: domain.isVerified
                      ? const SizedBox.shrink()
                      : IconButton(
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
                ),
                SizedBox(
                  width: 40,
                  child: IconButton(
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
      return (AppTheme.success, 'Verified', Icons.verified);
    }
    if (domain.isPendingVerification) {
      return (AppTheme.warning, 'Pending', Icons.schedule);
    }
    return (AppTheme.darkTextSecondary, 'Unverified', Icons.verified_outlined);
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
          const Text('Domain Authorisation'),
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

class _TlsManagementDialog extends ConsumerStatefulWidget {
  final Domain domain;

  const _TlsManagementDialog({required this.domain});

  @override
  ConsumerState<_TlsManagementDialog> createState() => _TlsManagementDialogState();
}

class _TlsManagementDialogState extends ConsumerState<_TlsManagementDialog> {
  TlsMode _selectedMode = TlsMode.off;
  final _emailController = TextEditingController();
  final _certController = TextEditingController();
  final _keyController = TextEditingController();
  final _chainController = TextEditingController();
  bool _staging = true;
  bool _initializedFromConfig = false;

  // DNS verification state for ACME
  String? _serverIp;
  bool _dnsVerified = false;
  bool _checkingDns = false;
  String? _dnsError;

  // Certificate polling state
  bool _pollingCertStatus = false;
  bool _certificateIssued = false;
  String? _certPollingMessage;

  @override
  void initState() {
    super.initState();
    // Add listeners to update button state when text changes
    _emailController.addListener(_onTextChanged);
    _certController.addListener(_onTextChanged);
    _keyController.addListener(_onTextChanged);
    // Load current TLS config and server IP
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(domainTlsProvider(widget.domain.name).notifier).loadConfig();
      _loadServerIp();
    });
  }

  void _onTextChanged() {
    setState(() {});
  }

  @override
  void dispose() {
    _emailController.removeListener(_onTextChanged);
    _certController.removeListener(_onTextChanged);
    _keyController.removeListener(_onTextChanged);
    _emailController.dispose();
    _certController.dispose();
    _keyController.dispose();
    _chainController.dispose();
    super.dispose();
  }

  Future<void> _loadServerIp() async {
    try {
      final api = ref.read(apiClientProvider);
      final response = await api.getServerIp();
      if (mounted) {
        setState(() {
          _serverIp = response['server_ip'] as String?;
        });
      }
    } catch (e) {
      // Silently fail - we'll show a message in the UI if needed
    }
  }

  Future<void> _checkDns() async {
    setState(() {
      _checkingDns = true;
      _dnsError = null;
    });

    try {
      final api = ref.read(apiClientProvider);
      final response = await api.checkDns(widget.domain.name);

      if (mounted) {
        final isConfigured = response['dns_configured'] as bool? ?? false;
        final resolvedIps = (response['resolved_ips'] as List<dynamic>?)?.cast<String>() ?? [];

        setState(() {
          _checkingDns = false;
          _dnsVerified = isConfigured;
          if (!isConfigured) {
            if (resolvedIps.isEmpty) {
              _dnsError = 'No A record found for ${widget.domain.name}';
            } else {
              _dnsError = 'DNS resolves to ${resolvedIps.join(", ")} but should point to $_serverIp';
            }
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _checkingDns = false;
          _dnsError = 'DNS check failed: $e';
        });
      }
    }
  }

  Future<void> _requestCertificateWithPolling() async {
    if (_emailController.text.isEmpty || !_dnsVerified) return;

    final domain = widget.domain.name;
    setState(() {
      _pollingCertStatus = true;
      _certificateIssued = false;
      _certPollingMessage = 'Checking certificate status...';
    });

    try {
      // First check if certificate is already active (from previous request or background renewal)
      await ref.read(domainTlsProvider(domain).notifier).loadConfig();
      final existingConfig = ref.read(domainTlsProvider(domain)).config;
      if (existingConfig != null && existingConfig.status == TlsStatus.active) {
        debugPrint('[TLS Domain] Certificate already active for $domain');
        setState(() {
          _pollingCertStatus = false;
          _certificateIssued = true;
          _certPollingMessage = 'Certificate is active!';
        });
        return;
      }

      setState(() {
        _certPollingMessage = 'Requesting certificate...';
      });

      // Request the certificate
      debugPrint('[TLS Domain] Requesting certificate for $domain (staging: $_staging)');
      final success = await ref
          .read(domainTlsProvider(domain).notifier)
          .requestAcmeCertificate(
            email: _emailController.text,
            staging: _staging,
          );

      if (!success) {
        debugPrint('[TLS Domain] Certificate request returned false for $domain');
        if (mounted) {
          final config = ref.read(domainTlsProvider(domain)).config;
          setState(() {
            _pollingCertStatus = false;
            _certPollingMessage = config?.error != null
                ? 'Certificate request failed: ${config!.error}'
                : 'Certificate request failed. Check logs for details.';
          });
        }
        return;
      }

      if (!mounted) return;
      setState(() {
        _certPollingMessage = 'Certificate requested. Checking status...';
      });

      // Poll for certificate status (ACME can take up to 90 seconds typically)
      // We poll for up to 2 minutes (24 iterations * 5 seconds)
      const maxPollingSeconds = 120;
      const pollIntervalSeconds = 5;
      const maxIterations = maxPollingSeconds ~/ pollIntervalSeconds;
      String? lastError;

      for (int i = 0; i < maxIterations; i++) {
        await Future.delayed(const Duration(seconds: pollIntervalSeconds));
        if (!mounted) return;

        final elapsedSeconds = (i + 1) * pollIntervalSeconds;

        try {
          // Reload the TLS config to get updated status
          await ref.read(domainTlsProvider(domain).notifier).loadConfig();

          final config = ref.read(domainTlsProvider(domain)).config;
          if (config != null) {
            lastError = config.error;
            debugPrint('[TLS Domain] Poll ${i + 1}/$maxIterations: status=${config.status}, error=$lastError');

            if (config.status == TlsStatus.active) {
              debugPrint('[TLS Domain] Certificate issued successfully for $domain');
              setState(() {
                _pollingCertStatus = false;
                _certificateIssued = true;
                _certPollingMessage = 'Certificate issued successfully!';
              });
              return;
            } else if (config.status == TlsStatus.error) {
              debugPrint('[TLS Domain] Certificate request failed: $lastError');
              setState(() {
                _pollingCertStatus = false;
                _certPollingMessage = 'Certificate request failed: ${lastError ?? "Unknown error"}';
              });
              return;
            }
          }
        } catch (e) {
          debugPrint('[TLS Domain] Status check error at ${elapsedSeconds}s: $e');
          // Continue polling on transient errors
        }

        // Update progress message with elapsed time
        if (mounted) {
          setState(() {
            _certPollingMessage = 'Requesting certificate... ($elapsedSeconds seconds elapsed)';
          });
        }
      }

      // Timeout - try one more status check to get any error details
      debugPrint('[TLS Domain] Polling timed out after $maxPollingSeconds seconds');
      try {
        await ref.read(domainTlsProvider(domain).notifier).loadConfig();
        final config = ref.read(domainTlsProvider(domain)).config;
        lastError = config?.error;
        debugPrint('[TLS Domain] Final status check: ${config?.status}, error: $lastError');
      } catch (e) {
        debugPrint('[TLS Domain] Final status check failed: $e');
      }

      if (mounted) {
        setState(() {
          _pollingCertStatus = false;
          if (lastError != null) {
            _certPollingMessage = 'Certificate request failed: $lastError';
          } else {
            _certPollingMessage = 'Certificate request timed out after $maxPollingSeconds seconds. '
                'Click "Request Certificate" to check status again.';
          }
        });
      }
    } catch (e) {
      debugPrint('[TLS Domain] Certificate request exception: $e');
      if (mounted) {
        setState(() {
          _pollingCertStatus = false;
          _certPollingMessage = 'Certificate request failed: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tlsState = ref.watch(domainTlsProvider(widget.domain.name));
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Initialize from config once when it loads
    if (tlsState.config != null && !_initializedFromConfig) {
      _initializedFromConfig = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _selectedMode = tlsState.config!.mode;
          if (tlsState.config!.acmeEmail != null) {
            _emailController.text = tlsState.config!.acmeEmail!;
          }
          _staging = tlsState.config!.acmeStaging ?? true;
        });
      });
    }

    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.lock_outlined, color: AppTheme.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('TLS Configuration'),
                Text(
                  widget.domain.name,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.normal,
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 500,
        child: tlsState.isLoading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Current status
                    if (tlsState.config != null && tlsState.config!.status != TlsStatus.notConfigured)
                      _buildCurrentCertInfo(tlsState.config!, isDark),

                    // Error message
                    if (tlsState.error != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: 16),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppTheme.error.withAlpha(25),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.error_outline, color: AppTheme.error, size: 20),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                tlsState.error!,
                                style: TextStyle(color: AppTheme.error, fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                      ),

                    // Success message
                    if (tlsState.successMessage != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: 16),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppTheme.success.withAlpha(25),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.check_circle, color: AppTheme.success, size: 20),
                            const SizedBox(width: 12),
                            Text(
                              tlsState.successMessage!,
                              style: TextStyle(color: AppTheme.success, fontSize: 13),
                            ),
                          ],
                        ),
                      ),

                    // Mode selection
                    Text(
                      'TLS Mode',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: isDark ? AppTheme.darkText : AppTheme.lightText,
                      ),
                    ),
                    const SizedBox(height: 8),
                    _buildModeSelector(isDark),
                    const SizedBox(height: 16),

                    // Mode-specific options
                    if (_selectedMode == TlsMode.acme) _buildAcmeOptions(isDark),
                    if (_selectedMode == TlsMode.custom) _buildCustomCertOptions(isDark),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          // Disable cancel while certificate request is in progress
          onPressed: _pollingCertStatus ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        if (_selectedMode == TlsMode.off && tlsState.config?.mode != TlsMode.off)
          FilledButton(
            onPressed: tlsState.isSaving
                ? null
                : () async {
                    final success =
                        await ref.read(domainTlsProvider(widget.domain.name).notifier).disableTls();
                    if (success && mounted) {
                      Navigator.pop(context);
                    }
                  },
            style: FilledButton.styleFrom(backgroundColor: AppTheme.error),
            child: tlsState.isSaving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Text('Disable TLS'),
          ),
        if (_selectedMode == TlsMode.acme)
          FilledButton(
            onPressed: tlsState.isSaving || _pollingCertStatus || _emailController.text.isEmpty || !_dnsVerified
                ? null
                : _requestCertificateWithPolling,
            child: (tlsState.isSaving || _pollingCertStatus)
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Text('Request Certificate'),
          ),
        if (_selectedMode == TlsMode.custom)
          FilledButton(
            onPressed: tlsState.isSaving ||
                    _certController.text.isEmpty ||
                    _keyController.text.isEmpty
                ? null
                : () async {
                    final success = await ref
                        .read(domainTlsProvider(widget.domain.name).notifier)
                        .uploadCertificate(
                          certPem: _certController.text,
                          keyPem: _keyController.text,
                          chainPem: _chainController.text.isNotEmpty ? _chainController.text : null,
                        );
                    if (success && mounted) {
                      Navigator.pop(context);
                    }
                  },
            child: tlsState.isSaving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Text('Upload Certificate'),
          ),
      ],
    );
  }

  Widget _buildCurrentCertInfo(DomainTlsConfig config, bool isDark) {
    final isValid = config.status == TlsStatus.active;
    final validityColor = isValid ? AppTheme.success : AppTheme.warning;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isValid
              ? AppTheme.success.withAlpha(100)
              : (isDark ? AppTheme.darkBorder : AppTheme.lightBorder),
          width: isValid ? 2 : 1,
        ),
        boxShadow: isValid ? [
          BoxShadow(
            color: AppTheme.success.withAlpha(20),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ] : null,
      ),
      child: Column(
        children: [
          // Header with seal
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isValid
                  ? AppTheme.success.withAlpha(15)
                  : (isDark ? AppTheme.darkBorder.withAlpha(50) : AppTheme.lightBorder.withAlpha(50)),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(11),
                topRight: Radius.circular(11),
              ),
            ),
            child: Row(
              children: [
                // Certificate icon
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: validityColor.withAlpha(30),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    Icons.workspace_premium,
                    color: validityColor,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'SSL/TLS Certificate',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                          color: isDark ? AppTheme.darkText : AppTheme.lightText,
                        ),
                      ),
                      Text(
                        config.mode.displayName,
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                // Validity seal
                if (isValid) _buildValiditySeal(config, isDark),
              ],
            ),
          ),
          // Certificate details
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildCertField('Subject', config.subject ?? widget.domain.name, isDark),
                _buildCertField('Issuer', config.issuer ?? 'Unknown', isDark),
                _buildCertField('Valid From', _formatDate(config.issuedAtDateTime), isDark),
                _buildCertField('Valid Until', _formatDate(config.expiresAtDateTime), isDark),
                if (config.serialNumber != null)
                  _buildCertField('Serial Number', _truncateSerial(config.serialNumber!), isDark),
                if (config.signatureAlgorithm != null)
                  _buildCertField('Signature', config.signatureAlgorithm!, isDark),
                if (config.subjectAltNames != null && config.subjectAltNames!.isNotEmpty)
                  _buildCertField('Alt Names', config.subjectAltNames!.take(3).join(', ') +
                      (config.subjectAltNames!.length > 3 ? ' +${config.subjectAltNames!.length - 3} more' : ''), isDark),
                if (config.error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppTheme.error.withAlpha(20),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.error_outline, color: AppTheme.error, size: 16),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              config.error!,
                              style: TextStyle(color: AppTheme.error, fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildValiditySeal(DomainTlsConfig config, bool isDark) {
    final days = config.daysUntilExpiry;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            AppTheme.success,
            AppTheme.success.withAlpha(200),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(8),
        boxShadow: [
          BoxShadow(
            color: AppTheme.success.withAlpha(60),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          const Icon(Icons.verified, color: Colors.white, size: 20),
          const SizedBox(height: 2),
          Text(
            'VALID',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.bold,
              letterSpacing: 1,
            ),
          ),
          if (days != null)
            Text(
              '$days days',
              style: TextStyle(
                color: Colors.white.withAlpha(200),
                fontSize: 9,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCertField(String label, String value, bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: isDark ? AppTheme.darkText : AppTheme.lightText,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime? date) {
    if (date == null) return 'Unknown';
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  String _truncateSerial(String serial) {
    if (serial.length <= 20) return serial;
    return '${serial.substring(0, 8)}...${serial.substring(serial.length - 8)}';
  }

  Widget _buildModeSelector(bool isDark) {
    return Column(
      children: [
        _buildModeOption(
          TlsMode.off,
          'Self-Signed',
          'Auto-generated self-signed certificate',
          Icons.lock_outlined,
          isDark,
        ),
        const SizedBox(height: 8),
        _buildModeOption(
          TlsMode.acme,
          "Let's Encrypt",
          'Free automated certificates via ACME',
          Icons.auto_awesome,
          isDark,
        ),
        const SizedBox(height: 8),
        _buildModeOption(
          TlsMode.custom,
          'Custom Certificate',
          'Upload your own PEM certificate',
          Icons.upload_file,
          isDark,
        ),
      ],
    );
  }

  Widget _buildModeOption(TlsMode mode, String title, String subtitle, IconData icon, bool isDark) {
    final isSelected = _selectedMode == mode;
    return InkWell(
      onTap: () => setState(() => _selectedMode = mode),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? AppTheme.primary : (isDark ? AppTheme.darkBorder : AppTheme.lightBorder),
            width: isSelected ? 2 : 1,
          ),
          color: isSelected ? AppTheme.primary.withAlpha(15) : null,
        ),
        child: Row(
          children: [
            Icon(
              icon,
              color: isSelected ? AppTheme.primary : (isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontWeight: FontWeight.w500,
                      color: isSelected ? AppTheme.primary : null,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Radio<TlsMode>(
              value: mode,
              groupValue: _selectedMode,
              onChanged: (value) => setState(() => _selectedMode = value!),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAcmeOptions(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          "Let's Encrypt Configuration",
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: isDark ? AppTheme.darkText : AppTheme.lightText,
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _emailController,
          decoration: InputDecoration(
            labelText: 'Email Address',
            hintText: 'admin@example.com',
            helperText: 'Used for expiry notifications and account recovery',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            prefixIcon: const Icon(Icons.email_outlined),
          ),
          keyboardType: TextInputType.emailAddress,
        ),
        const SizedBox(height: 12),
        CheckboxListTile(
          value: _staging,
          onChanged: (value) => setState(() => _staging = value ?? true),
          title: const Text('Use staging server'),
          subtitle: Text(
            'For testing - generates untrusted certificates',
            style: TextStyle(
              fontSize: 12,
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
          ),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
        ),
        const SizedBox(height: 16),

        // DNS Instructions
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isDark ? Colors.grey.shade900 : Colors.grey.shade100,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: _dnsVerified
                  ? AppTheme.success.withAlpha(150)
                  : (isDark ? Colors.grey.shade700 : Colors.grey.shade300),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    _dnsVerified ? Icons.check_circle : Icons.dns_outlined,
                    size: 20,
                    color: _dnsVerified ? AppTheme.success : (isDark ? AppTheme.darkText : AppTheme.lightText),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'DNS Configuration',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: isDark ? AppTheme.darkText : AppTheme.lightText,
                    ),
                  ),
                  if (_dnsVerified) ...[
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppTheme.success.withAlpha(25),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        'Verified',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: AppTheme.success,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Add an A record in your DNS provider pointing to this server:',
                style: TextStyle(
                  fontSize: 13,
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
              ),
              const SizedBox(height: 12),

              // DNS Record details
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark ? Colors.black26 : Colors.white,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: isDark ? Colors.grey.shade800 : Colors.grey.shade300,
                  ),
                ),
                child: Column(
                  children: [
                    _buildDnsRecordRow('Type', 'A', isDark),
                    const Divider(height: 16),
                    _buildDnsRecordRow('Name', widget.domain.name, isDark, copyable: true),
                    const Divider(height: 16),
                    _buildDnsRecordRow(
                      'Value',
                      _serverIp ?? 'Loading...',
                      isDark,
                      copyable: _serverIp != null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Note: If running behind NAT or a proxy, this IP may not be accurate. '
                'Verify it matches your server\'s public IP address.',
                style: TextStyle(
                  fontSize: 11,
                  fontStyle: FontStyle.italic,
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
              ),

              // Error message
              if (_dnsError != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.error.withAlpha(20),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, size: 16, color: AppTheme.error),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _dnsError!,
                          style: TextStyle(fontSize: 12, color: AppTheme.error),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Check DNS button
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _checkingDns ? null : _checkDns,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                  ),
                  icon: _checkingDns
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Icon(
                          _dnsVerified ? Icons.refresh : Icons.search,
                          size: 18,
                        ),
                  label: Text(_checkingDns
                      ? 'Checking...'
                      : (_dnsVerified ? 'Re-check DNS' : 'Check DNS')),
                ),
              ),
            ],
          ),
        ),

        // Certificate Status Section
        if (_certPollingMessage != null || _pollingCertStatus) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _certificateIssued
                  ? AppTheme.success.withAlpha(15)
                  : (isDark ? Colors.grey.shade900 : Colors.grey.shade100),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: _certificateIssued
                    ? AppTheme.success.withAlpha(150)
                    : (isDark ? Colors.grey.shade700 : Colors.grey.shade300),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (_pollingCertStatus)
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppTheme.primary,
                        ),
                      )
                    else
                      Icon(
                        _certificateIssued ? Icons.check_circle : Icons.error_outline,
                        size: 20,
                        color: _certificateIssued ? AppTheme.success : AppTheme.warning,
                      ),
                    const SizedBox(width: 8),
                    Text(
                      'Certificate Status',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: isDark ? AppTheme.darkText : AppTheme.lightText,
                      ),
                    ),
                    if (_certificateIssued) ...[
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppTheme.success.withAlpha(25),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          'Issued',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: AppTheme.success,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  _certPollingMessage ?? '',
                  style: TextStyle(
                    fontSize: 13,
                    color: _certificateIssued
                        ? AppTheme.success
                        : (isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildDnsRecordRow(String label, String value, bool isDark, {bool copyable = false}) {
    return Row(
      children: [
        SizedBox(
          width: 60,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
          ),
        ),
        Expanded(
          child: SelectableText(
            value,
            style: TextStyle(
              fontSize: 13,
              fontFamily: 'monospace',
              color: isDark ? AppTheme.darkText : AppTheme.lightText,
            ),
          ),
        ),
        if (copyable)
          IconButton(
            icon: const Icon(Icons.copy, size: 16),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            tooltip: 'Copy to clipboard',
            onPressed: () {
              Clipboard.setData(ClipboardData(text: value));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Copied: $value'),
                  duration: const Duration(seconds: 2),
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _buildCustomCertOptions(bool isDark) {
    final tlsState = ref.watch(domainTlsProvider(widget.domain.name));
    final hasExistingCert = tlsState.config?.mode == TlsMode.custom &&
        tlsState.config?.status == TlsStatus.active;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Custom Certificate',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: isDark ? AppTheme.darkText : AppTheme.lightText,
          ),
        ),
        const SizedBox(height: 12),
        if (hasExistingCert) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.success.withAlpha(20),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.success.withAlpha(80)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Seal badge
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [AppTheme.success, AppTheme.success.withAlpha(180)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    children: [
                      const Icon(Icons.verified, color: Colors.white, size: 18),
                      const SizedBox(height: 2),
                      const Text(
                        'VALID',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 8,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Certificate Active',
                        style: TextStyle(
                          color: AppTheme.success,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Subject: ${tlsState.config?.subject ?? widget.domain.name}',
                        style: TextStyle(
                          color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                          fontSize: 11,
                        ),
                      ),
                      Text(
                        'Issuer: ${tlsState.config?.issuer ?? 'Unknown'}',
                        style: TextStyle(
                          color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                          fontSize: 11,
                        ),
                      ),
                      Text(
                        'Valid until: ${tlsState.config?.expiresAtDateTime != null ? _formatDate(tlsState.config!.expiresAtDateTime) : 'Unknown'} (${tlsState.config?.expiryDisplay ?? 'N/A'})',
                        style: TextStyle(
                          color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Upload new certificate to replace:',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: isDark ? AppTheme.darkText : AppTheme.lightText,
            ),
          ),
          const SizedBox(height: 8),
        ],
        TextField(
          controller: _certController,
          decoration: InputDecoration(
            labelText: 'Certificate (PEM)',
            hintText: '-----BEGIN CERTIFICATE-----\n...',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          ),
          maxLines: 4,
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _keyController,
          decoration: InputDecoration(
            labelText: 'Private Key (PEM)',
            hintText: '-----BEGIN PRIVATE KEY-----\n...',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          ),
          maxLines: 4,
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _chainController,
          decoration: InputDecoration(
            labelText: 'Certificate Chain (Optional)',
            hintText: '-----BEGIN CERTIFICATE-----\n...',
            helperText: 'Intermediate certificates if needed',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          ),
          maxLines: 3,
        ),
      ],
    );
  }
}
