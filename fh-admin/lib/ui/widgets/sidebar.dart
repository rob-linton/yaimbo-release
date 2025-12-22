import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/auth_provider.dart';
import '../theme/app_theme.dart';

class SidebarItem {
  final String title;
  final IconData icon;
  final String route;
  final bool superAdminOnly;
  final bool tenantAdminOnly;

  const SidebarItem({
    required this.title,
    required this.icon,
    required this.route,
    this.superAdminOnly = false,
    this.tenantAdminOnly = false,
  });
}

const sidebarItems = [
  SidebarItem(title: 'Dashboard', icon: Icons.dashboard, route: '/'),
  SidebarItem(title: 'Tenants', icon: Icons.business, route: '/tenants', superAdminOnly: true),
  SidebarItem(title: 'Domains', icon: Icons.dns, route: '/domains'),
  SidebarItem(title: 'Routes', icon: Icons.route, route: '/routes'),
  SidebarItem(title: 'Metrics', icon: Icons.analytics, route: '/metrics'),
  SidebarItem(title: 'Connections', icon: Icons.people, route: '/connections'),
  SidebarItem(title: 'Audit Log', icon: Icons.history, route: '/audit'),
  SidebarItem(title: 'Settings', icon: Icons.settings, route: '/settings', tenantAdminOnly: true),
  SidebarItem(title: 'Global Metrics', icon: Icons.insights, route: '/admin/global-metrics', superAdminOnly: true),
  SidebarItem(title: 'Raw Keys', icon: Icons.key, route: '/admin/raw', superAdminOnly: true),
];

class Sidebar extends ConsumerStatefulWidget {
  final bool isCollapsed;
  final VoidCallback onToggle;

  const Sidebar({
    super.key,
    this.isCollapsed = false,
    required this.onToggle,
  });

  @override
  ConsumerState<Sidebar> createState() => _SidebarState();
}

class _SidebarState extends ConsumerState<Sidebar> {
  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currentPath = GoRouterState.of(context).uri.path;

    final visibleItems = sidebarItems.where((item) {
      if (item.superAdminOnly && !authState.isSuperAdmin) {
        return false;
      }
      if (item.tenantAdminOnly && authState.isSuperAdmin) {
        return false;
      }
      return true;
    }).toList();

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: widget.isCollapsed ? 72 : 256,
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
        border: Border(
          right: BorderSide(
            color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
          ),
        ),
      ),
      child: Column(
        children: [
          // Header
          Container(
            height: 64,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
                ),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.dashboard_rounded,
                  color: AppTheme.primary,
                  size: 28,
                ),
                if (!widget.isCollapsed) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'FrontHouse',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Navigation items
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                for (final item in visibleItems)
                  _buildNavItem(
                    context,
                    item: item,
                    isSelected: currentPath == item.route ||
                        (item.route != '/' && currentPath.startsWith(item.route)),
                    isCollapsed: widget.isCollapsed,
                    isDark: isDark,
                  ),
              ],
            ),
          ),

          // Footer
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(
                  color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
                ),
              ),
            ),
            child: Column(
              children: [
                // User info
                if (!widget.isCollapsed)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 16,
                          backgroundColor: AppTheme.primary.withAlpha(50),
                          child: Icon(
                            authState.isSuperAdmin
                                ? Icons.admin_panel_settings
                                : Icons.person,
                            size: 18,
                            color: AppTheme.primary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                authState.isSuperAdmin
                                    ? 'Super Admin'
                                    : authState.tenantId ?? 'Unknown',
                                style: Theme.of(context).textTheme.titleSmall,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                authState.isSuperAdmin
                                    ? 'Full access'
                                    : 'Tenant admin',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                // Collapse toggle
                IconButton(
                  icon: Icon(
                    widget.isCollapsed
                        ? Icons.chevron_right
                        : Icons.chevron_left,
                  ),
                  onPressed: widget.onToggle,
                  tooltip: widget.isCollapsed ? 'Expand' : 'Collapse',
                ),

                // Logout button
                _buildNavItem(
                  context,
                  item: const SidebarItem(
                    title: 'Sign Out',
                    icon: Icons.logout,
                    route: '/logout',
                  ),
                  isSelected: false,
                  isCollapsed: widget.isCollapsed,
                  isDark: isDark,
                  onTap: () async {
                    await ref.read(authProvider.notifier).logout();
                    if (context.mounted) {
                      context.go('/login');
                    }
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNavItem(
    BuildContext context, {
    required SidebarItem item,
    required bool isSelected,
    required bool isCollapsed,
    required bool isDark,
    VoidCallback? onTap,
  }) {
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: isCollapsed ? 8 : 12,
        vertical: 2,
      ),
      child: Material(
        color: isSelected
            ? AppTheme.primary.withAlpha(25)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: onTap ?? () => context.go(item.route),
          borderRadius: BorderRadius.circular(8),
          child: Container(
            height: 44,
            padding: EdgeInsets.symmetric(
              horizontal: isCollapsed ? 0 : 12,
            ),
            child: Row(
              mainAxisAlignment: isCollapsed
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              children: [
                Icon(
                  item.icon,
                  size: 22,
                  color: isSelected
                      ? AppTheme.primary
                      : isDark
                          ? AppTheme.darkTextSecondary
                          : AppTheme.lightTextSecondary,
                ),
                if (!isCollapsed) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      item.title,
                      style: TextStyle(
                        fontWeight:
                            isSelected ? FontWeight.w600 : FontWeight.normal,
                        color: isSelected
                            ? AppTheme.primary
                            : isDark
                                ? AppTheme.darkText
                                : AppTheme.lightText,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
