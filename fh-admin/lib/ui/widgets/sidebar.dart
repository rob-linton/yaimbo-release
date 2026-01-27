import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../providers/auth_provider.dart';
import '../../providers/tenant_branding_provider.dart';
import '../../providers/notification_provider.dart';
import '../../providers/pending_actions_badge_provider.dart';
import '../../version.dart';
import '../theme/app_theme.dart';
import 'profile_dialog.dart';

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
  SidebarItem(title: 'AI Assistant', icon: Icons.auto_awesome, route: '/ai-assistant'),
  SidebarItem(title: 'AI Alerts', icon: Icons.notifications_active, route: '/ai-alerts'),
  SidebarItem(title: 'Yaimbo Trust', icon: Icons.verified_user, route: '/trust'),
  SidebarItem(title: 'Tenants', icon: Icons.business, route: '/tenants', superAdminOnly: true),
  SidebarItem(title: 'Domains', icon: Icons.dns, route: '/domains'),
  SidebarItem(title: 'Routes', icon: Icons.route, route: '/routes'),
  SidebarItem(title: 'Metrics', icon: Icons.analytics, route: '/metrics'),
  SidebarItem(title: 'Connections', icon: Icons.people, route: '/connections'),
  SidebarItem(title: 'Block Rules', icon: Icons.block, route: '/blocks'),
  SidebarItem(title: 'Bot Protection', icon: Icons.security, route: '/bot-protection'),
  SidebarItem(title: 'DoS Protection', icon: Icons.speed, route: '/dos-protection'),
  SidebarItem(title: 'OWASP Rules', icon: Icons.shield, route: '/owasp-rules'),
  SidebarItem(title: 'Audit Log', icon: Icons.history, route: '/audit'),
  SidebarItem(title: 'Billing', icon: Icons.receipt_long, route: '/billing', superAdminOnly: true),
  SidebarItem(title: 'Notifications', icon: Icons.notifications, route: '/notifications', superAdminOnly: true),
  SidebarItem(title: 'Settings', icon: Icons.settings, route: '/settings'),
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
  /// Get initials for the avatar
  String _getInitials(AuthState authState) {
    if (authState.isSuperAdmin) {
      return 'SA';
    }
    final name = authState.username ?? authState.tenantId ?? 'U';
    if (name.length >= 2) {
      return name.substring(0, 2).toUpperCase();
    }
    return name.toUpperCase();
  }

  /// Show the profile dialog
  Future<void> _showProfileDialog(
    BuildContext context,
    WidgetRef ref,
    AuthState authState,
  ) async {
    final apiClient = ref.read(apiClientProvider);
    final branding = ref.read(currentBrandingProvider);

    // Fetch current email
    String? currentEmail;
    try {
      if (authState.isSuperAdmin) {
        final result = await apiClient.getAdminProfile();
        currentEmail = result['email'] as String?;
      } else if (authState.tenantId != null) {
        final result = await apiClient.getTenantProfile(authState.tenantId!);
        currentEmail = result['email'] as String?;
      }
    } catch (_) {
      // Ignore errors fetching email
    }

    if (!context.mounted) return;

    final result = await showProfileDialog(
      context: context,
      apiClient: apiClient,
      isSuperAdmin: authState.isSuperAdmin,
      tenantId: authState.isSuperAdmin ? null : authState.tenantId,
      currentEmail: currentEmail,
      currentDisplayName: branding.displayName == defaultBrandingName
          ? null
          : branding.displayName,
      currentColorKey: branding.colorKey,
    );

    // Reload branding if changes were saved
    if (result == true && context.mounted) {
      ref.read(tenantBrandingProvider.notifier).reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final branding = ref.watch(currentBrandingProvider);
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
                // Show SVG logo for Yaimbo, letter avatar for custom branding
                if (branding.displayName == defaultBrandingName)
                  SvgPicture.asset(
                    'assets/yaimbo-logo.svg',
                    width: 28,
                    height: 28,
                  )
                else
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: branding.color,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      branding.avatarLetter,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                if (!widget.isCollapsed) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      branding.displayName,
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
                  _buildNavItemWithBadge(
                    context,
                    ref,
                    item: item,
                    isSelected: currentPath == item.route ||
                        (item.route != '/' && currentPath.startsWith(item.route)),
                    isCollapsed: widget.isCollapsed,
                    isDark: isDark,
                    accentColor: branding.color,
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
              mainAxisSize: MainAxisSize.min,
              children: [
                // User info (clickable to open profile)
                if (!widget.isCollapsed)
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => _showProfileDialog(context, ref, authState),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 16,
                              backgroundColor: branding.color.withAlpha(50),
                              child: Text(
                                _getInitials(authState),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: branding.color,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          authState.isSuperAdmin
                                              ? 'Super Admin'
                                              : authState.username ?? authState.tenantId ?? 'Unknown',
                                          style: Theme.of(context).textTheme.titleSmall,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      if (authState.isOperator) ...[
                                        const SizedBox(width: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: AppTheme.warning.withAlpha(30),
                                            borderRadius: BorderRadius.circular(4),
                                            border: Border.all(color: AppTheme.warning.withAlpha(100)),
                                          ),
                                          child: Text(
                                            'View Only',
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w600,
                                              color: AppTheme.warning,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  Text(
                                    authState.isSuperAdmin
                                        ? 'Full access'
                                        : authState.isOperator
                                            ? 'Operator'
                                            : 'Tenant admin',
                                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                          color: isDark
                                              ? AppTheme.darkTextSecondary
                                              : AppTheme.lightTextSecondary,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.chevron_right,
                              size: 16,
                              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                const SizedBox(height: 8),

                // Sign out and collapse in a row
                Row(
                  children: [
                    // Logout button
                    Expanded(
                      child: _buildNavItem(
                        context,
                        item: const SidebarItem(
                          title: 'Sign Out',
                          icon: Icons.logout,
                          route: '/logout',
                        ),
                        isSelected: false,
                        isCollapsed: widget.isCollapsed,
                        isDark: isDark,
                        accentColor: branding.color,
                        onTap: () async {
                          await ref.read(authProvider.notifier).logout();
                          if (context.mounted) {
                            context.go('/login');
                          }
                        },
                      ),
                    ),
                    // Collapse toggle
                    if (!widget.isCollapsed)
                      IconButton(
                        icon: Icon(
                          Icons.chevron_left,
                          color: isDark
                              ? AppTheme.darkTextSecondary
                              : AppTheme.lightTextSecondary,
                        ),
                        onPressed: widget.onToggle,
                        tooltip: 'Collapse',
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
                // When collapsed, show expand button centered
                if (widget.isCollapsed)
                  IconButton(
                    icon: const Icon(Icons.chevron_right),
                    onPressed: widget.onToggle,
                    tooltip: 'Expand',
                  ),

                // Version display
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    widget.isCollapsed ? 'v$appVersion' : 'Yaimbo v$appVersion',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: isDark
                              ? AppTheme.darkTextSecondary.withAlpha(150)
                              : AppTheme.lightTextSecondary.withAlpha(150),
                          fontSize: 11,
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

  Widget _buildNavItemWithBadge(
    BuildContext context,
    WidgetRef ref, {
    required SidebarItem item,
    required bool isSelected,
    required bool isCollapsed,
    required bool isDark,
    required Color accentColor,
    VoidCallback? onTap,
  }) {
    final navItem = _buildNavItem(
      context,
      item: item,
      isSelected: isSelected,
      isCollapsed: isCollapsed,
      isDark: isDark,
      accentColor: accentColor,
      onTap: onTap,
    );

    // Add badge for Notifications item
    if (item.route == '/notifications') {
      final unreadCountAsync = ref.watch(unreadCountProvider);
      return unreadCountAsync.when(
        data: (count) {
          if (count == 0) return navItem;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              navItem,
              Positioned(
                right: isCollapsed ? 4 : 16,
                top: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppTheme.error,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  constraints: const BoxConstraints(
                    minWidth: 18,
                    minHeight: 18,
                  ),
                  child: Center(
                    child: Text(
                      count > 99 ? '99+' : count.toString(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
        loading: () => navItem,
        error: (_, __) => navItem,
      );
    }

    // Add red dot badge for AI Assistant when there are pending actions from automated alerts
    if (item.route == '/ai-assistant') {
      final badgeState = ref.watch(pendingActionsBadgeProvider);
      if (badgeState.showBadge) {
        return Stack(
          clipBehavior: Clip.none,
          children: [
            navItem,
            Positioned(
              right: isCollapsed ? 8 : 20,
              top: 8,
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: AppTheme.error,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
                    width: 2,
                  ),
                ),
              ),
            ),
          ],
        );
      }
    }

    return navItem;
  }

  Widget _buildNavItem(
    BuildContext context, {
    required SidebarItem item,
    required bool isSelected,
    required bool isCollapsed,
    required bool isDark,
    required Color accentColor,
    VoidCallback? onTap,
  }) {
    // Generate semantic identifier from route
    final semanticId = _getSemanticId(item.route);

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: isCollapsed ? 8 : 12,
        vertical: 2,
      ),
      child: Semantics(
        identifier: semanticId,
        button: true,
        label: item.title,
        child: Material(
          color: isSelected ? accentColor.withAlpha(25) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            onTap: onTap ?? () => context.go(item.route),
            borderRadius: BorderRadius.circular(8),
            excludeFromSemantics: true, // We're handling semantics ourselves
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
                        ? accentColor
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
                              ? accentColor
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
      ),
    );
  }

  /// Generate semantic identifier from route
  String _getSemanticId(String route) {
    if (route == '/logout') return 'nav-logout';
    if (route == '/') return 'nav-dashboard';
    // Convert route like '/settings' to 'nav-settings'
    return 'nav-${route.substring(1).replaceAll('/', '-')}';
  }
}
