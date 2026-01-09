import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/auth_provider.dart';
import 'settings_dialog.dart';

/// Represents a navigation item in the customer sidebar
class CustomerNavItem {
  final String path;
  final String label;
  final IconData icon;

  const CustomerNavItem({
    required this.path,
    required this.label,
    required this.icon,
  });
}

/// Navigation items for the customer portal
const List<CustomerNavItem> customerNavItems = [
  CustomerNavItem(path: '/portal', label: 'License Dashboard', icon: Icons.dashboard),
  CustomerNavItem(path: '/portal/licenses', label: 'Licenses', icon: Icons.key),
  CustomerNavItem(path: '/portal/upgrade', label: 'Upgrade', icon: Icons.rocket_launch),
];

/// Shared layout widget for all customer portal screens
/// Provides consistent sidebar navigation and top bar
class CustomerLayout extends ConsumerWidget {
  final Widget child;
  final String title;
  final List<Widget>? actions;
  final String currentPath;

  const CustomerLayout({
    super.key,
    required this.child,
    required this.title,
    required this.currentPath,
    this.actions,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final authState = ref.watch(authStateProvider);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 800;

    return Scaffold(
      body: Row(
        children: [
          // Sidebar (only on wide screens)
          if (isWide) _buildSidebar(context, ref, theme),
          // Main content area
          Expanded(
            child: Column(
              children: [
                // Top bar
                _buildTopBar(context, ref, theme, authState, isWide),
                // Content
                Expanded(child: child),
              ],
            ),
          ),
        ],
      ),
      // Drawer for mobile
      drawer: isWide ? null : Drawer(child: _buildSidebarContent(context, ref, theme)),
    );
  }

  Widget _buildSidebar(BuildContext context, WidgetRef ref, ThemeData theme) {
    return Container(
      width: 250,
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          right: BorderSide(color: theme.colorScheme.outline.withAlpha(50)),
        ),
      ),
      child: _buildSidebarContent(context, ref, theme),
    );
  }

  Widget _buildSidebarContent(BuildContext context, WidgetRef ref, ThemeData theme) {
    return Column(
      children: [
        // Logo and brand
        Container(
          padding: const EdgeInsets.all(20),
          child: InkWell(
            onTap: () => context.go('/'),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [theme.colorScheme.primary, theme.colorScheme.secondary],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Center(
                    child: Text(
                      'Y',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  'Yaimbo',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        // Navigation items
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              for (final item in customerNavItems)
                _buildNavItem(
                  context,
                  theme,
                  icon: item.icon,
                  label: item.label,
                  path: item.path,
                  isSelected: _isPathSelected(item.path),
                ),
            ],
          ),
        ),
        const Divider(height: 1),
        // Bottom actions
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.logout),
                title: const Text('Sign Out'),
                dense: true,
                onTap: () {
                  ref.read(authStateProvider.notifier).logout();
                  context.go('/');
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  bool _isPathSelected(String path) {
    // Exact match for dashboard
    if (path == '/portal' && currentPath == '/portal') return true;
    // For other paths, check if current path starts with the nav path (but not /portal itself)
    if (path != '/portal' && currentPath.startsWith(path)) return true;
    return false;
  }

  Widget _buildNavItem(
    BuildContext context,
    ThemeData theme, {
    required IconData icon,
    required String label,
    required String path,
    required bool isSelected,
  }) {
    return ListTile(
      leading: Icon(
        icon,
        color: isSelected ? theme.colorScheme.primary : null,
      ),
      title: Text(
        label,
        style: TextStyle(
          color: isSelected ? theme.colorScheme.primary : null,
          fontWeight: isSelected ? FontWeight.bold : null,
        ),
      ),
      selected: isSelected,
      selectedTileColor: theme.colorScheme.primary.withAlpha(20),
      onTap: () {
        // Close drawer if open
        if (Scaffold.maybeOf(context)?.isDrawerOpen == true) {
          Navigator.of(context).pop();
        }
        context.go(path);
      },
    );
  }

  Widget _buildTopBar(
    BuildContext context,
    WidgetRef ref,
    ThemeData theme,
    AuthState authState,
    bool isWide,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          bottom: BorderSide(color: theme.colorScheme.outline.withAlpha(50)),
        ),
      ),
      child: Row(
        children: [
          // Menu button on mobile
          if (!isWide)
            IconButton(
              icon: const Icon(Icons.menu),
              onPressed: () => Scaffold.of(context).openDrawer(),
            ),
          // Title
          if (!isWide) const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          // Custom actions
          if (actions != null) ...actions!,
          const SizedBox(width: 8),
          // User menu
          PopupMenuButton<String>(
            offset: const Offset(0, 40),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: theme.colorScheme.primary,
                  child: Text(
                    (authState.email ?? 'U')[0].toUpperCase(),
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
                const SizedBox(width: 8),
                if (isWide) ...[
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        authState.email ?? 'User',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ],
                const Icon(Icons.arrow_drop_down),
              ],
            ),
            onSelected: (value) {
              switch (value) {
                case 'profile':
                  // TODO: Navigate to profile
                  break;
                case 'settings':
                  showDialog(
                    context: context,
                    builder: (context) => const SettingsDialog(),
                  );
                  break;
                case 'logout':
                  ref.read(authStateProvider.notifier).logout();
                  context.go('/');
                  break;
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'profile',
                child: ListTile(
                  leading: Icon(Icons.person),
                  title: Text('Profile'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              const PopupMenuItem(
                value: 'settings',
                child: ListTile(
                  leading: Icon(Icons.settings),
                  title: Text('Settings'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem(
                value: 'logout',
                child: ListTile(
                  leading: Icon(Icons.logout),
                  title: Text('Sign Out'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
