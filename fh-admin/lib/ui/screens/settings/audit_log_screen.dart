import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/audit_provider.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/tenant_provider.dart';
import '../../theme/app_theme.dart';

class AuditLogScreen extends ConsumerStatefulWidget {
  const AuditLogScreen({super.key});

  @override
  ConsumerState<AuditLogScreen> createState() => _AuditLogScreenState();
}

class _AuditLogScreenState extends ConsumerState<AuditLogScreen> {
  String? _selectedTenantId;
  String? _filterAction;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final authState = ref.read(authProvider);
      if (authState.isSuperAdmin) {
        ref.read(tenantListProvider.notifier).loadTenants();
      } else if (authState.tenantId != null) {
        setState(() => _selectedTenantId = authState.tenantId);
        _loadAuditLog();
      }
    });
  }

  void _loadAuditLog() {
    if (_selectedTenantId != null) {
      ref.read(auditProvider(_selectedTenantId!).notifier).loadAuditLog();
    }
  }

  @override
  Widget build(BuildContext context) {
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
                      'Audit Log',
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Recent activity and events for this tenant',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: isDark
                                ? AppTheme.darkTextSecondary
                                : AppTheme.lightTextSecondary,
                          ),
                    ),
                  ],
                ),
              ),
              if (_selectedTenantId != null)
                IconButton(
                  icon: const Icon(Icons.refresh),
                  onPressed: _loadAuditLog,
                  tooltip: 'Refresh',
                ),
            ],
          ),
          const SizedBox(height: 24),

          // Tenant selector for super admin
          if (authState.isSuperAdmin) ...[
            _buildTenantSelector(isDark),
            const SizedBox(height: 24),
          ],

          // Audit log content
          Expanded(
            child: _selectedTenantId == null
                ? _buildSelectTenantPrompt(isDark)
                : _buildAuditLog(_selectedTenantId!, isDark),
          ),
        ],
      ),
    );
  }

  Widget _buildTenantSelector(bool isDark) {
    final tenantListState = ref.watch(tenantListProvider);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(
              Icons.business,
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
            const SizedBox(width: 12),
            Text(
              'Tenant:',
              style: TextStyle(
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: tenantListState.isLoading
                  ? const LinearProgressIndicator()
                  : DropdownButtonFormField<String>(
                      initialValue: _selectedTenantId,
                      decoration: InputDecoration(
                        hintText: 'Select a tenant',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                      ),
                      items: tenantListState.tenantIds.map((id) {
                        return DropdownMenuItem(
                          value: id,
                          child: Text(id),
                        );
                      }).toList(),
                      onChanged: (value) {
                        if (value != null) {
                          setState(() => _selectedTenantId = value);
                          _loadAuditLog();
                        }
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectTenantPrompt(bool isDark) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.history,
            size: 64,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
          const SizedBox(height: 16),
          Text(
            'Select a tenant',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            'Choose a tenant from the dropdown above to view audit log',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                ),
          ),
        ],
      ),
    );
  }

  Widget _buildAuditLog(String tenantId, bool isDark) {
    final auditState = ref.watch(auditProvider(tenantId));
    final entries = auditState.entries;

    // Get unique actions for filter dropdown
    final uniqueActions = entries.map((e) => e.action).toSet().toList()..sort();

    // Apply filter
    final filteredEntries = _filterAction == null
        ? entries
        : entries.where((e) => e.action == _filterAction).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Filter bar
        if (entries.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Row(
              children: [
                Text(
                  'Filter by action:',
                  style: TextStyle(
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  ),
                ),
                const SizedBox(width: 12),
                DropdownButton<String?>(
                  value: _filterAction,
                  hint: const Text('All actions'),
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text('All actions'),
                    ),
                    ...uniqueActions.map((action) => DropdownMenuItem(
                          value: action,
                          child: Text(action),
                        )),
                  ],
                  onChanged: (value) => setState(() => _filterAction = value),
                ),
                const Spacer(),
                Text(
                  '${filteredEntries.length} ${filteredEntries.length == 1 ? 'entry' : 'entries'}',
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  ),
                ),
              ],
            ),
          ),

        // Error message
        if (auditState.error != null)
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppTheme.error.withAlpha(25),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppTheme.error.withAlpha(50)),
            ),
            child: Row(
              children: [
                Icon(Icons.error_outline, color: AppTheme.error),
                const SizedBox(width: 12),
                Expanded(child: Text(auditState.error!)),
                TextButton(
                  onPressed: _loadAuditLog,
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),

        // Audit entries
        Expanded(
          child: auditState.isLoading
              ? const Center(child: CircularProgressIndicator())
              : filteredEntries.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.history,
                            size: 48,
                            color: isDark
                                ? AppTheme.darkTextSecondary
                                : AppTheme.lightTextSecondary,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'No audit entries found',
                            style: TextStyle(
                              color: isDark
                                  ? AppTheme.darkTextSecondary
                                  : AppTheme.lightTextSecondary,
                            ),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      itemCount: filteredEntries.length,
                      itemBuilder: (context, index) {
                        final entry = filteredEntries[index];
                        return _buildAuditEntry(entry, isDark);
                      },
                    ),
        ),
      ],
    );
  }

  Widget _buildAuditEntry(AuditEntry entry, bool isDark) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Action icon
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: _getActionColor(entry.action).withAlpha(25),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                _getActionIcon(entry.action),
                color: _getActionColor(entry.action),
                size: 20,
              ),
            ),
            const SizedBox(width: 16),
            // Entry details
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: _getActionColor(entry.action).withAlpha(25),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          entry.action,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: _getActionColor(entry.action),
                          ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        _formatDateTime(entry.timestamp),
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark
                              ? AppTheme.darkTextSecondary
                              : AppTheme.lightTextSecondary,
                        ),
                      ),
                    ],
                  ),
                  if (entry.user != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      'User: ${entry.user}',
                      style: TextStyle(
                        fontSize: 13,
                        color: isDark
                            ? AppTheme.darkTextSecondary
                            : AppTheme.lightTextSecondary,
                      ),
                    ),
                  ],
                  if (entry.details != null && entry.details!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: isDark
                            ? Colors.black.withAlpha(25)
                            : Colors.grey.withAlpha(25),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        entry.details!.entries
                            .map((e) => '${e.key}: ${e.value}')
                            .join('\n'),
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Color _getActionColor(String action) {
    if (action.contains('create') || action.contains('add')) {
      return AppTheme.success;
    } else if (action.contains('delete') || action.contains('remove')) {
      return AppTheme.error;
    } else if (action.contains('update') || action.contains('modify')) {
      return AppTheme.warning;
    } else if (action.contains('login') || action.contains('auth')) {
      return AppTheme.info;
    }
    return AppTheme.primary;
  }

  IconData _getActionIcon(String action) {
    if (action.contains('create') || action.contains('add')) {
      return Icons.add_circle_outline;
    } else if (action.contains('delete') || action.contains('remove')) {
      return Icons.delete_outline;
    } else if (action.contains('update') || action.contains('modify')) {
      return Icons.edit_outlined;
    } else if (action.contains('login')) {
      return Icons.login;
    } else if (action.contains('logout')) {
      return Icons.logout;
    } else if (action.contains('auth')) {
      return Icons.security;
    }
    return Icons.info_outline;
  }

  String _formatDateTime(DateTime time) {
    return '${time.year}-${time.month.toString().padLeft(2, '0')}-'
        '${time.day.toString().padLeft(2, '0')} '
        '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}:'
        '${time.second.toString().padLeft(2, '0')}';
  }
}
