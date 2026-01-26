import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'ui/public/home_screen.dart';
import 'ui/public/features_screen.dart';
import 'ui/public/pricing_screen.dart';
import 'ui/public/docs_screen.dart';
import 'ui/public/install_screen.dart';
import 'ui/public/about_screen.dart';
import 'ui/public/privacy_screen.dart';
import 'ui/public/terms_screen.dart';
import 'ui/public/contact_screen.dart';
import 'ui/public/agencies_screen.dart';
// TODO: Re-enable when attack map is ready for production
// import 'ui/public/attack_map_screen.dart';
import 'ui/public/docs/waf_docs_screen.dart';
import 'ui/public/docs/dos_docs_screen.dart';
import 'ui/public/docs/bot_docs_screen.dart';
import 'ui/public/docs/multitenancy_docs_screen.dart';
import 'ui/public/docs/routes_docs_screen.dart';
import 'ui/public/docs/domains_docs_screen.dart';
import 'ui/public/docs/metrics_docs_screen.dart';
import 'ui/public/docs/connections_docs_screen.dart';
import 'ui/public/docs/blocklists_docs_screen.dart';
import 'ui/public/docs/audit_docs_screen.dart';
import 'ui/public/docs/ai_assistant_docs_screen.dart';
import 'ui/auth/login_screen.dart';
import 'ui/auth/register_screen.dart';
import 'ui/auth/verification_pending_screen.dart';
import 'ui/auth/verify_email_screen.dart';
import 'ui/customer/dashboard_screen.dart';
import 'ui/customer/licenses_screen.dart';
import 'ui/customer/license_detail_screen.dart';
import 'ui/customer/upgrade_screen.dart';
import 'ui/customer/checkout_success_screen.dart';
import 'ui/customer/checkout_cancel_screen.dart';
import 'ui/dev/dev_overview_screen.dart';
import 'ui/dev/dev_licenses_screen.dart';
import 'ui/dev/dev_customers_screen.dart';
import 'ui/dev/dev_analytics_screen.dart';
import 'ui/dev/dev_generate_screen.dart';
import 'ui/dev/dev_attack_map_screen.dart';
import 'providers/auth_provider.dart';

/// Notifier that triggers GoRouter refresh when auth state changes.
/// This avoids recreating the router on every state change which would
/// reset navigation to initialLocation.
class GoRouterRefreshNotifier extends ChangeNotifier {
  GoRouterRefreshNotifier(Ref ref) {
    ref.listen<AuthState>(authStateProvider, (previous, current) {
      // Notify router to re-evaluate redirects when auth state changes
      notifyListeners();
    });
  }
}

/// Provider for the refresh notifier
final _routerRefreshProvider = Provider<GoRouterRefreshNotifier>((ref) {
  return GoRouterRefreshNotifier(ref);
});

/// Provider for accessing auth state in redirect callback
final _authStateForRouterProvider = Provider<AuthState>((ref) {
  return ref.watch(authStateProvider);
});

/// Router provider for the application
final routerProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = ref.watch(_routerRefreshProvider);

  return GoRouter(
    initialLocation: '/',
    debugLogDiagnostics: true,
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      // Read auth state fresh each time redirect is called
      final container = ProviderScope.containerOf(context);
      final authState = container.read(_authStateForRouterProvider);

      final isLoggedIn = authState.isAuthenticated;
      final isDeveloper = authState.isDeveloper;
      final verificationRequired = authState.verificationRequired;
      final isAuthRoute =
          state.matchedLocation == '/login' ||
          state.matchedLocation == '/register';
      final isVerificationRoute =
          state.matchedLocation == '/verification-pending' ||
          state.matchedLocation.startsWith('/verify-email');
      final isProtectedRoute = state.matchedLocation.startsWith('/portal');
      final isDevRoute = state.matchedLocation.startsWith('/dev');

      // If verification is required, redirect to verification pending screen
      // (unless already on a verification route)
      if (verificationRequired && !isVerificationRoute && !isAuthRoute) {
        return '/verification-pending';
      }

      // Redirect to login if trying to access protected route while not logged in
      if ((isProtectedRoute || isDevRoute) && !isLoggedIn) {
        return '/login?redirect=${state.matchedLocation}';
      }

      // Redirect to portal if trying to access dev routes without developer access
      if (isDevRoute && isLoggedIn && !isDeveloper) {
        return '/portal';
      }

      // Redirect to portal if logged in and trying to access auth routes
      if (isAuthRoute && isLoggedIn) {
        return '/portal';
      }

      return null;
    },
    routes: [
      // Public routes
      GoRoute(
        path: '/',
        name: 'home',
        builder: (context, state) => const HomeScreen(),
      ),
      GoRoute(
        path: '/features',
        name: 'features',
        builder: (context, state) => const FeaturesScreen(),
      ),
      GoRoute(
        path: '/pricing',
        name: 'pricing',
        builder: (context, state) => const PricingScreen(),
      ),
      GoRoute(
        path: '/agencies',
        name: 'agencies',
        builder: (context, state) => const AgenciesScreen(),
      ),
      GoRoute(
        path: '/install',
        name: 'install',
        builder: (context, state) => const InstallScreen(),
      ),
      GoRoute(
        path: '/about',
        name: 'about',
        builder: (context, state) => const AboutScreen(),
      ),
      GoRoute(
        path: '/privacy',
        name: 'privacy',
        builder: (context, state) => const PrivacyScreen(),
      ),
      GoRoute(
        path: '/terms',
        name: 'terms',
        builder: (context, state) => const TermsScreen(),
      ),
      GoRoute(
        path: '/contact',
        name: 'contact',
        builder: (context, state) => const ContactScreen(),
      ),
      // TODO: Re-enable when attack map is ready for production
      // GoRoute(
      //   path: '/attacks',
      //   name: 'attacks',
      //   builder: (context, state) => const AttackMapScreen(),
      // ),
      GoRoute(
        path: '/docs',
        name: 'docs',
        builder: (context, state) => const DocsScreen(),
        routes: [
          GoRoute(
            path: 'waf',
            name: 'docs-waf',
            builder: (context, state) => const WafDocsScreen(),
          ),
          GoRoute(
            path: 'dos',
            name: 'docs-dos',
            builder: (context, state) => const DosDocsScreen(),
          ),
          GoRoute(
            path: 'bot',
            name: 'docs-bot',
            builder: (context, state) => const BotDocsScreen(),
          ),
          GoRoute(
            path: 'multi-tenancy',
            name: 'docs-multitenancy',
            builder: (context, state) => const MultitenancyDocsScreen(),
          ),
          GoRoute(
            path: 'routes',
            name: 'docs-routes',
            builder: (context, state) => const RoutesDocsScreen(),
          ),
          GoRoute(
            path: 'domains',
            name: 'docs-domains',
            builder: (context, state) => const DomainsDocsScreen(),
          ),
          GoRoute(
            path: 'metrics',
            name: 'docs-metrics',
            builder: (context, state) => const MetricsDocsScreen(),
          ),
          GoRoute(
            path: 'connections',
            name: 'docs-connections',
            builder: (context, state) => const ConnectionsDocsScreen(),
          ),
          GoRoute(
            path: 'blocklists',
            name: 'docs-blocklists',
            builder: (context, state) => const BlocklistsDocsScreen(),
          ),
          GoRoute(
            path: 'audit',
            name: 'docs-audit',
            builder: (context, state) => const AuditDocsScreen(),
          ),
          GoRoute(
            path: 'ai-assistant',
            name: 'docs-ai-assistant',
            builder: (context, state) => const AiAssistantDocsScreen(),
          ),
        ],
      ),

      // Auth routes
      GoRoute(
        path: '/login',
        name: 'login',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/register',
        name: 'register',
        builder: (context, state) => const RegisterScreen(),
      ),
      GoRoute(
        path: '/verification-pending',
        name: 'verification-pending',
        builder: (context, state) => const VerificationPendingScreen(),
      ),
      GoRoute(
        path: '/verify-email',
        name: 'verify-email',
        builder: (context, state) {
          final token = state.uri.queryParameters['token'];
          return VerifyEmailScreen(token: token);
        },
      ),

      // Customer portal routes (protected)
      GoRoute(
        path: '/portal',
        name: 'portal',
        builder: (context, state) => const CustomerDashboardScreen(),
        routes: [
          GoRoute(
            path: 'licenses',
            name: 'licenses',
            builder: (context, state) => const LicensesScreen(),
          ),
          GoRoute(
            path: 'licenses/:id',
            name: 'license-details',
            builder: (context, state) {
              final id = state.pathParameters['id']!;
              return LicenseDetailScreen(licenseId: id);
            },
          ),
          GoRoute(
            path: 'upgrade',
            name: 'upgrade',
            builder: (context, state) => const UpgradeScreen(),
          ),
          GoRoute(
            path: 'checkout/success',
            name: 'checkout-success',
            builder: (context, state) {
              final sessionId = state.uri.queryParameters['session_id'];
              return CheckoutSuccessScreen(sessionId: sessionId);
            },
          ),
          GoRoute(
            path: 'checkout/cancel',
            name: 'checkout-cancel',
            builder: (context, state) => const CheckoutCancelScreen(),
          ),
        ],
      ),

      // Developer dashboard routes (protected, developer only)
      GoRoute(
        path: '/dev',
        name: 'dev',
        builder: (context, state) => const DevOverviewScreen(),
        routes: [
          GoRoute(
            path: 'licenses',
            name: 'dev-licenses',
            builder: (context, state) {
              final licenseId = state.uri.queryParameters['license_id'];
              return DevLicensesScreen(selectedLicenseId: licenseId);
            },
          ),
          GoRoute(
            path: 'customers',
            name: 'dev-customers',
            builder: (context, state) => const DevCustomersScreen(),
          ),
          GoRoute(
            path: 'analytics',
            name: 'dev-analytics',
            builder: (context, state) => const DevAnalyticsScreen(),
          ),
          GoRoute(
            path: 'attacks',
            name: 'dev-attacks',
            builder: (context, state) => const DevAttackMapScreen(),
          ),
          GoRoute(
            path: 'generate',
            name: 'dev-generate',
            builder: (context, state) {
              final email = state.uri.queryParameters['email'];
              return DevGenerateScreen(prefilledEmail: email);
            },
          ),
        ],
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, size: 64, color: Colors.red),
            const SizedBox(height: 16),
            Text(
              'Page not found',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 8),
            Text('The page "${state.matchedLocation}" does not exist.'),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: () => context.go('/'),
              child: const Text('Go Home'),
            ),
          ],
        ),
      ),
    ),
  );
});
