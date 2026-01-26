import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'providers/auth_provider.dart';
import 'providers/setup_provider.dart';
import 'providers/tenant_branding_provider.dart';
import 'ui/screens/dashboard_screen.dart';
import 'ui/screens/login_screen.dart';
import 'ui/screens/setup_wizard_screen.dart';
import 'ui/screens/tenants/tenant_list_screen.dart';
import 'ui/screens/tenants/tenant_detail_screen.dart';
import 'ui/screens/tenants/tenant_create_screen.dart';
import 'ui/screens/domains/domain_list_screen.dart';
import 'ui/screens/routes/route_list_screen.dart';
import 'ui/screens/routes/route_editor_screen.dart';
import 'ui/screens/routes/route_detail_screen.dart';
import 'ui/screens/metrics/metrics_dashboard_screen.dart';
import 'ui/screens/metrics/wall_monitor_screen.dart';
import 'ui/screens/metrics/connections_screen.dart';
import 'ui/screens/metrics/block_rules_screen.dart';
import 'ui/screens/bot_protection/bot_protection_screen.dart';
import 'ui/screens/dos_protection/dos_protection_screen.dart';
import 'ui/screens/trust/trust_screen.dart';
import 'ui/screens/owasp/owasp_rules_screen.dart';
import 'ui/screens/ai_assistant/ai_assistant_screen.dart';
import 'ui/screens/ai_alerts/ai_alerts_screen.dart';
import 'ui/screens/settings/settings_screen.dart';
import 'ui/screens/settings/audit_log_screen.dart';
import 'ui/screens/billing/billing_screen.dart';
import 'ui/screens/notifications/notifications_screen.dart';
import 'ui/screens/auth/invite_screen.dart';
import 'ui/screens/auth/set_password_screen.dart';
import 'ui/theme/app_theme.dart';
import 'ui/widgets/sidebar.dart';
import 'ui/widgets/tls_warning_banner.dart';
import 'ui/widgets/license_banner.dart';
import 'ui/widgets/update_banner.dart';
import 'ui/widgets/ai_drawer/ai_drawer.dart';
import 'providers/ai_drawer_provider.dart';

// Theme mode provider
final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.dark);

// Sidebar collapsed state
final sidebarCollapsedProvider = StateProvider<bool>((ref) => false);

// Auth state listenable for router refresh
class AuthStateListenable extends ChangeNotifier {
  AuthStateListenable(Ref ref) {
    ref.listen(authProvider, (_, __) => notifyListeners());
  }
}

final authStateListenableProvider = Provider<AuthStateListenable>((ref) {
  return AuthStateListenable(ref);
});

// Router configuration
final routerProvider = Provider<GoRouter>((ref) {
  final refreshListenable = ref.watch(authStateListenableProvider);

  return GoRouter(
    initialLocation: '/',
    refreshListenable: refreshListenable,
    redirect: (context, state) {
      // Read (not watch) the auth state in redirect
      final authState = ref.read(authProvider);
      final isLoggedIn = authState.isAuthenticated;
      final path = state.matchedLocation;

      // Routes that don't require authentication
      final isPublicRoute = path == '/login' ||
          path.startsWith('/invite/') ||
          path == '/set-password';

      // If not logged in and not on a public route, redirect to login
      if (!isLoggedIn && !isPublicRoute) {
        return '/login';
      }

      // If logged in and on login page, redirect to home
      if (isLoggedIn && path == '/login') {
        return '/';
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/login',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/invite/:token',
        builder: (context, state) {
          final token = state.pathParameters['token']!;
          return InviteScreen(token: token);
        },
      ),
      GoRoute(
        path: '/set-password',
        builder: (context, state) {
          final tenantId = state.uri.queryParameters['tenant'];
          return SetPasswordScreen(tenantId: tenantId);
        },
      ),
      ShellRoute(
        builder: (context, state, child) => MainShell(child: child),
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const DashboardScreen(),
          ),
          GoRoute(
            path: '/tenants',
            builder: (context, state) => const TenantListScreen(),
            routes: [
              GoRoute(
                path: 'create',
                builder: (context, state) => const TenantCreateScreen(),
              ),
              GoRoute(
                path: ':tenantId',
                builder: (context, state) {
                  final tenantId = state.pathParameters['tenantId']!;
                  return TenantDetailScreen(tenantId: tenantId);
                },
              ),
            ],
          ),
          GoRoute(
            path: '/domains',
            builder: (context, state) => const DomainListScreen(),
          ),
          GoRoute(
            path: '/routes',
            builder: (context, state) => const RouteListScreen(),
            routes: [
              GoRoute(
                path: 'edit',
                builder: (context, state) {
                  final tenantId = state.extra as String?;
                  return RouteEditorScreen(tenantId: tenantId);
                },
              ),
              GoRoute(
                path: ':tenantId/:routeId',
                builder: (context, state) {
                  final tenantId = state.pathParameters['tenantId']!;
                  final routeId = state.pathParameters['routeId']!;
                  return RouteDetailScreen(tenantId: tenantId, routeId: routeId);
                },
              ),
            ],
          ),
          GoRoute(
            path: '/metrics',
            builder: (context, state) => const MetricsDashboardScreen(),
          ),
          GoRoute(
            path: '/metrics/wall/:tenantId',
            builder: (context, state) {
              final tenantId = state.pathParameters['tenantId']!;
              return WallMonitorScreen(tenantId: tenantId);
            },
          ),
          GoRoute(
            path: '/connections',
            builder: (context, state) => const ConnectionsScreen(),
          ),
          GoRoute(
            path: '/blocks',
            builder: (context, state) => const BlockRulesScreen(),
          ),
          GoRoute(
            path: '/bot-protection',
            builder: (context, state) => const BotProtectionScreen(),
          ),
          GoRoute(
            path: '/dos-protection',
            builder: (context, state) => const DosProtectionScreen(),
          ),
          GoRoute(
            path: '/trust',
            builder: (context, state) => const TrustScreen(),
          ),
          GoRoute(
            path: '/owasp-rules',
            builder: (context, state) => const OwaspRulesScreen(),
          ),
          GoRoute(
            path: '/ai-assistant',
            builder: (context, state) => const AiAssistantScreen(),
          ),
          GoRoute(
            path: '/ai-alerts',
            builder: (context, state) => const AiAlertsScreen(),
          ),
          GoRoute(
            path: '/settings',
            builder: (context, state) => const SettingsScreen(),
          ),
          GoRoute(
            path: '/audit',
            builder: (context, state) => const AuditLogScreen(),
          ),
          GoRoute(
            path: '/billing',
            builder: (context, state) => const BillingScreen(),
          ),
          GoRoute(
            path: '/notifications',
            builder: (context, state) => const NotificationsScreen(),
          ),
        ],
      ),
    ],
  );
});

class FhAdminApp extends ConsumerWidget {
  const FhAdminApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    final themeMode = ref.watch(themeModeProvider);
    final setupStatus = ref.watch(setupProvider);
    final brandingColor = ref.watch(brandingColorProvider);

    // Show branded splash screen while checking setup status or restoring session
    // This prevents flashing the setup wizard on browser refresh
    if (setupStatus.isLoading) {
      return MaterialApp(
        key: ValueKey('splash_${brandingColor.toARGB32()}'),
        title: 'Yaimbo',
        debugShowCheckedModeBanner: false,
        themeMode: themeMode,
        theme: AppTheme.buildLightTheme(brandingColor),
        darkTheme: AppTheme.buildDarkTheme(brandingColor),
        home: const _SplashScreen(),
      );
    }

    // Show setup wizard only after we KNOW setup is needed (API call completed)
    if (setupStatus.needsSetup) {
      return MaterialApp(
        key: ValueKey('setup_${brandingColor.toARGB32()}'),
        title: 'Yaimbo',
        debugShowCheckedModeBanner: false,
        themeMode: themeMode,
        theme: AppTheme.buildLightTheme(brandingColor),
        darkTheme: AppTheme.buildDarkTheme(brandingColor),
        home: SetupWizardScreen(
          key: const ValueKey('setup_wizard'),
          onSetupComplete: () {
            // Refresh setup status after completion
            ref.read(setupProvider.notifier).checkStatus();
          },
        ),
      );
    }

    // Normal app with router
    // Key forces full rebuild when branding color changes
    return MaterialApp.router(
      key: ValueKey(brandingColor.toARGB32()),
      title: 'Yaimbo',
      debugShowCheckedModeBanner: false,
      themeMode: themeMode,
      theme: AppTheme.buildLightTheme(brandingColor),
      darkTheme: AppTheme.buildDarkTheme(brandingColor),
      routerConfig: router,
    );
  }
}

/// Branded splash screen shown during initial loading
class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.darkBg,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Yaimbo logo (purple Y in rounded square)
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: AppTheme.primary,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Center(
                child: Text(
                  'Y',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 36,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppTheme.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class MainShell extends ConsumerStatefulWidget {
  final Widget child;

  const MainShell({super.key, required this.child});

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  // Breakpoints for responsive behavior
  static const double _narrowBreakpoint = 800.0;
  static const double _mediumBreakpoint = 1200.0;

  @override
  Widget build(BuildContext context) {
    final isCollapsed = ref.watch(sidebarCollapsedProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final drawerState = ref.watch(aiDrawerProvider);

    return LayoutBuilder(
      builder: (context, constraints) {
        final screenWidth = constraints.maxWidth;

        // Auto-close drawer on very narrow screens
        if (screenWidth < _narrowBreakpoint && drawerState.isOpen) {
          // Schedule for after build to avoid setState during build
          WidgetsBinding.instance.addPostFrameCallback((_) {
            ref.read(aiDrawerProvider.notifier).close();
          });
        }

        // Adjust drawer width based on screen size
        final targetWidth = _calculateDrawerWidth(screenWidth);
        if (drawerState.width != targetWidth) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            ref.read(aiDrawerProvider.notifier).setWidth(targetWidth);
          });
        }

        // Hide the AI toggle button on narrow screens
        final showAiButton = screenWidth >= _narrowBreakpoint;

        return Scaffold(
      body: Stack(
        children: [
          // Main layout row
          Row(
            children: [
              // Sidebar
              Sidebar(
                isCollapsed: isCollapsed,
                onToggle: () {
                  ref.read(sidebarCollapsedProvider.notifier).state = !isCollapsed;
                },
              ),

              // Main content (shrinks when drawer is open)
              Expanded(
                child: Column(
                  children: [
                    // Top bar
                    Container(
                      height: 64,
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      decoration: BoxDecoration(
                        color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
                        border: Border(
                          bottom: BorderSide(
                            color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          // Breadcrumb / Page title could go here
                          const Spacer(),

                          // AI Assistant toggle (when drawer is closed and screen is wide enough)
                          if (!drawerState.isOpen && showAiButton)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: Material(
                                color: Theme.of(context).colorScheme.primary,
                                borderRadius: BorderRadius.circular(8),
                                child: InkWell(
                                  onTap: () {
                                    ref.read(aiDrawerProvider.notifier).open();
                                  },
                                  borderRadius: BorderRadius.circular(8),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 8,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.auto_awesome,
                                          size: 18,
                                          color: Theme.of(context).colorScheme.onPrimary,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          'AI Assistant',
                                          style: TextStyle(
                                            color: Theme.of(context).colorScheme.onPrimary,
                                            fontWeight: FontWeight.w600,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),

                          // Theme toggle
                          IconButton(
                            icon: Icon(
                              isDark ? Icons.light_mode : Icons.dark_mode,
                            ),
                            onPressed: () {
                              ref.read(themeModeProvider.notifier).state =
                                  isDark ? ThemeMode.light : ThemeMode.dark;
                            },
                            tooltip: isDark ? 'Light mode' : 'Dark mode',
                          ),

                          const SizedBox(width: 8),

                          // Connection status
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.success.withAlpha(25),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: const BoxDecoration(
                                    color: AppTheme.success,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                const Text(
                                  'Connected',
                                  style: TextStyle(
                                    color: AppTheme.success,
                                    fontWeight: FontWeight.w500,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    // TLS warning banner (shown when no TLS configured)
                    const TlsWarningBanner(),

                    // License banner (shown for trial/expired licenses)
                    const LicenseBanner(),

                    // Update banner (shown when new version available)
                    const UpdateBanner(),

                    // Page content
                    Expanded(
                      child: widget.child,
                    ),
                  ],
                ),
              ),

              // AI Drawer (right side)
              const AiDrawer(),
            ],
          ),
        ],
      ),
    );
      },
    );
  }

  /// Calculate optimal drawer width based on screen width.
  double _calculateDrawerWidth(double screenWidth) {
    if (screenWidth < _narrowBreakpoint) {
      // On narrow screens, drawer takes full width (but will be auto-closed)
      return AiDrawerState.minWidth;
    } else if (screenWidth < _mediumBreakpoint) {
      // On medium screens, use minimum width
      return AiDrawerState.minWidth;
    } else {
      // On large screens, use default width
      return AiDrawerState.defaultWidth;
    }
  }
}
