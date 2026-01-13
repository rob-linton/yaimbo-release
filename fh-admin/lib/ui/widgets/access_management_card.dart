import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../providers/access_provider.dart';
import '../theme/app_theme.dart';
import 'confirmation_dialog.dart';

/// Card for managing instance access list (super-admin only)
class AccessManagementCard extends ConsumerStatefulWidget {
  final bool isDark;

  const AccessManagementCard({
    super.key,
    required this.isDark,
  });

  @override
  ConsumerState<AccessManagementCard> createState() => _AccessManagementCardState();
}

class _AccessManagementCardState extends ConsumerState<AccessManagementCard> {
  final _emailController = TextEditingController();
  bool _isAddingUser = false;

  @override
  void initState() {
    super.initState();
    // Load the access list on init
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(accessListProvider.notifier).load();
    });
  }

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(accessListProvider);
    final isDark = widget.isDark;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.admin_panel_settings, color: AppTheme.primary, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Instance Access List',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                      Text(
                        'Manage which portal users can access this instance as super-admin',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                _buildUserCountChip(state.users.length),
              ],
            ),
            const Divider(height: 32),

            // Error message
            if (state.error != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: AppTheme.error.withAlpha(25),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppTheme.error.withAlpha(50)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.error_outline, color: AppTheme.error, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        state.error!,
                        style: TextStyle(color: AppTheme.error, fontSize: 13),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => ref.read(accessListProvider.notifier).clearError(),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                  ],
                ),
              ),
            ],

            // Add user section
            _buildAddUserSection(state, isDark),
            const SizedBox(height: 16),

            // User list
            if (state.isLoading)
              const Center(child: CircularProgressIndicator())
            else if (state.users.isEmpty)
              _buildEmptyState(isDark)
            else
              _buildUserList(state, isDark),
          ],
        ),
      ),
    );
  }

  Widget _buildUserCountChip(int count) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AppTheme.primary.withAlpha(25),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        '$count user${count == 1 ? '' : 's'}',
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: AppTheme.primary,
        ),
      ),
    );
  }

  Widget _buildAddUserSection(AccessListState state, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Add User',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _emailController,
                decoration: InputDecoration(
                  labelText: 'Email Address',
                  hintText: 'Enter portal user email',
                  prefixIcon: const Icon(Icons.email_outlined),
                  suffixIcon: state.isLookingUp
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : null,
                ),
                onSubmitted: (_) => _handleLookup(),
              ),
            ),
            const SizedBox(width: 12),
            ElevatedButton.icon(
              onPressed: state.isLookingUp ? null : _handleLookup,
              icon: const Icon(Icons.search, size: 18),
              label: const Text('Lookup'),
            ),
          ],
        ),

        // Lookup result
        if (state.lookupResult != null) ...[
          const SizedBox(height: 12),
          _buildLookupResult(state.lookupResult!, isDark),
        ],
      ],
    );
  }

  Widget _buildLookupResult(LookupResult result, bool isDark) {
    if (!result.found) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppTheme.warning.withAlpha(25),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppTheme.warning.withAlpha(50)),
        ),
        child: Row(
          children: [
            Icon(Icons.warning_amber, color: AppTheme.warning, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'No portal account found for "${result.email}". The user must register on the portal first.',
                style: TextStyle(fontSize: 13, color: isDark ? Colors.white : Colors.black87),
              ),
            ),
            TextButton(
              onPressed: () => ref.read(accessListProvider.notifier).clearLookupResult(),
              child: const Text('Dismiss'),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.success.withAlpha(25),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.success.withAlpha(50)),
      ),
      child: Row(
        children: [
          Icon(Icons.check_circle, color: AppTheme.success, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'User found: ${result.email}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: isDark ? Colors.white : Colors.black87,
                  ),
                ),
                Text(
                  'Customer ID: ${result.customerId}',
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => ref.read(accessListProvider.notifier).clearLookupResult(),
            child: const Text('Cancel'),
          ),
          const SizedBox(width: 8),
          ElevatedButton.icon(
            onPressed: _isAddingUser
                ? null
                : () => _handleAddUser(result.customerId!, result.email),
            icon: _isAddingUser
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.person_add, size: 18),
            label: const Text('Add'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: isDark ? Colors.white.withAlpha(5) : Colors.black.withAlpha(5),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark ? Colors.white.withAlpha(10) : Colors.black.withAlpha(10),
        ),
      ),
      child: Column(
        children: [
          Icon(
            Icons.people_outline,
            size: 48,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
          const SizedBox(height: 12),
          Text(
            'No users configured',
            style: TextStyle(
              fontWeight: FontWeight.w500,
              color: isDark ? Colors.white : Colors.black87,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Add portal users to grant them super-admin access',
            style: TextStyle(
              fontSize: 13,
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUserList(AccessListState state, bool isDark) {
    final dateFormat = DateFormat('MMM d, yyyy');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Authorized Users',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
        ),
        const SizedBox(height: 12),
        ...state.users.map((user) {
          final isOnlyUser = state.hasOnlyOneUser;

          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isDark ? Colors.white.withAlpha(5) : Colors.black.withAlpha(5),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isDark ? Colors.white.withAlpha(10) : Colors.black.withAlpha(10),
              ),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: AppTheme.primary.withAlpha(25),
                  child: Text(
                    user.email.isNotEmpty ? user.email[0].toUpperCase() : '?',
                    style: const TextStyle(
                      color: AppTheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            user.email,
                            style: TextStyle(
                              fontWeight: FontWeight.w500,
                              color: isDark ? Colors.white : Colors.black87,
                            ),
                          ),
                          if (user.isSetupUser) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppTheme.primary.withAlpha(25),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const Text(
                                'Owner',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w500,
                                  color: AppTheme.primary,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        user.addedAt != null
                            ? 'Added ${dateFormat.format(user.addedAt!)}${user.addedBy != null && !user.isSetupUser && !user.isMigratedUser ? ' by ${user.addedBy}' : ''}'
                            : 'Added by ${user.addedBy ?? 'unknown'}',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!isOnlyUser)
                  IconButton(
                    icon: const Icon(Icons.remove_circle_outline, color: AppTheme.error),
                    onPressed: () => _handleRemoveUser(user),
                    tooltip: 'Remove access',
                  )
                else
                  Tooltip(
                    message: 'Cannot remove the last user',
                    child: Icon(
                      Icons.lock_outline,
                      size: 20,
                      color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                    ),
                  ),
              ],
            ),
          );
        }),

        // Warning about lockout
        if (state.hasOnlyOneUser) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.warning.withAlpha(15),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppTheme.warning.withAlpha(30)),
            ),
            child: Row(
              children: [
                Icon(Icons.info_outline, color: AppTheme.warning, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Only one user has access. Add another user before removing this one to prevent lockout.',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? Colors.white : Colors.black87,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _handleLookup() async {
    final email = _emailController.text.trim();
    if (email.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter an email address'),
          backgroundColor: AppTheme.warning,
        ),
      );
      return;
    }

    await ref.read(accessListProvider.notifier).lookupUser(email);
  }

  Future<void> _handleAddUser(String customerId, String email) async {
    setState(() => _isAddingUser = true);

    final success = await ref.read(accessListProvider.notifier).addUser(
          customerId: customerId,
          email: email,
        );

    setState(() => _isAddingUser = false);

    if (success && mounted) {
      _emailController.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$email added to access list'),
          backgroundColor: AppTheme.success,
        ),
      );
    }
  }

  Future<void> _handleRemoveUser(AccessUser user) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => ConfirmationDialog(
        title: 'Remove Access',
        message: 'Are you sure you want to remove "${user.email}" from the access list?\n\n'
            'They will no longer be able to log in as super-admin.',
        confirmText: 'Remove',
        isDestructive: true,
      ),
    );

    if (confirmed == true) {
      final success = await ref.read(accessListProvider.notifier).removeUser(user.customerId);

      if (success && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${user.email} removed from access list'),
            backgroundColor: AppTheme.success,
          ),
        );
      }
    }
  }
}
