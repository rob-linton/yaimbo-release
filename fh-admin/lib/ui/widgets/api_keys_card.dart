import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../providers/config_provider.dart';
import '../theme/app_theme.dart';
import 'confirmation_dialog.dart';

/// Shared API Keys card widget for use in Settings and Tenant Detail screens
class ApiKeysCard extends ConsumerWidget {
  final String tenantId;
  final bool readOnly;

  const ApiKeysCard({
    super.key,
    required this.tenantId,
    this.readOnly = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final apiKeysState = ref.watch(apiKeysProvider(tenantId));
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Auto-load keys if not loaded yet
    if (!apiKeysState.isLoading && !apiKeysState.hasLoaded && apiKeysState.error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref.read(apiKeysProvider(tenantId).notifier).loadApiKeys();
      });
    }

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
                if (!readOnly)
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

            if (apiKeysState.isLoading && !apiKeysState.hasLoaded)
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
                    readOnly: readOnly,
                    onDelete: readOnly ? null : () => _deleteApiKey(context, ref, key),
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
  final bool readOnly;
  final VoidCallback? onDelete;

  const _ApiKeyRow({
    required this.apiKey,
    required this.isDark,
    this.readOnly = false,
    this.onDelete,
  });

  String _formatDate(DateTime date) {
    return DateFormat('MMM d, yyyy').format(date);
  }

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
          if (!readOnly && onDelete != null)
            IconButton(
              icon: Icon(Icons.delete_outline, color: AppTheme.error, size: 20),
              onPressed: onDelete,
              tooltip: 'Revoke',
            ),
        ],
      ),
    );
  }
}

/// Admin API Keys card widget for Global Settings (Super-Admin only)
class AdminApiKeysCard extends ConsumerWidget {
  const AdminApiKeysCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final apiKeysState = ref.watch(adminApiKeysProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Auto-load keys if not loaded yet
    if (!apiKeysState.isLoading && !apiKeysState.hasLoaded && apiKeysState.error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref.read(adminApiKeysProvider.notifier).loadApiKeys();
      });
    }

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
                  child: Icon(Icons.admin_panel_settings, color: AppTheme.warning, size: 20),
                ),
                const SizedBox(width: 12),
                Text(
                  'Super-Admin API Keys',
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
            const SizedBox(height: 8),
            Text(
              'These keys have full super-admin access to all tenants and settings.',
              style: TextStyle(
                fontSize: 13,
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
            ),
            const SizedBox(height: 16),

            // Show newly created key if exists
            if (apiKeysState.newlyCreatedKey?.key != null)
              _NewKeyBanner(
                apiKey: apiKeysState.newlyCreatedKey!,
                onDismiss: () {
                  ref.read(adminApiKeysProvider.notifier).clearNewlyCreatedKey();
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

            if (apiKeysState.isLoading && !apiKeysState.hasLoaded)
              const Center(child: CircularProgressIndicator())
            else if (apiKeysState.keys.isEmpty)
              Text(
                'No admin API keys created',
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
                    readOnly: false,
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
      title: 'Create Admin API Key',
      message: 'Enter a name for this API key (optional)',
      hintText: 'e.g., Automation, CI/CD Pipeline',
      confirmText: 'Create',
    );

    if (name != null) {
      final result = await ref
          .read(adminApiKeysProvider.notifier)
          .createApiKey(name: name.isNotEmpty ? name : null);
      if (result != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Admin API key created - copy it now, it won\'t be shown again!'),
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
      title: 'Revoke Admin API Key',
      message: 'Are you sure you want to revoke "${key.name}"? This action cannot be undone.',
      confirmText: 'Revoke',
      isDestructive: true,
    );

    if (confirmed == true) {
      final success = await ref
          .read(adminApiKeysProvider.notifier)
          .deleteApiKey(key.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(success ? 'Admin API key revoked' : 'Failed to revoke admin API key'),
            backgroundColor: success ? AppTheme.success : AppTheme.error,
          ),
        );
      }
    }
  }
}
