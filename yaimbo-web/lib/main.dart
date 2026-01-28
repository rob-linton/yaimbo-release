import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:web/web.dart' as web;

import 'providers/auth_provider.dart';
import 'router.dart';
import 'ui/public/coming_soon_screen.dart';

void main() {
  // Ensure bindings are initialized
  WidgetsFlutterBinding.ensureInitialized();

  // Use path-based URLs (e.g., /verify-email) instead of hash-based (/#/verify-email)
  // This ensures deep links work correctly when navigating directly to URLs
  usePathUrlStrategy();

  // Enable semantics for E2E testing on Flutter Web
  // This creates DOM elements with flt-semantics-identifier attributes
  if (kIsWeb) {
    WidgetsBinding.instance.ensureSemantics();
  }

  runApp(const ProviderScope(child: YaimboWebApp()));
}

class YaimboWebApp extends ConsumerStatefulWidget {
  const YaimboWebApp({super.key});

  @override
  ConsumerState<YaimboWebApp> createState() => _YaimboWebAppState();
}

class _YaimboWebAppState extends ConsumerState<YaimboWebApp> {
  bool _showComingSoon = true;

  @override
  void initState() {
    super.initState();
    // Check for bypass token in localStorage
    _checkBypassToken();

    // Defer initialization to after the first frame to avoid setState during build
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(authStateProvider.notifier).initialize();
    });
  }

  void _checkBypassToken() {
    // Check for bypass token in localStorage
    final token = web.window.localStorage.getItem('early_access_token');
    if (token != null && token.isNotEmpty) {
      setState(() {
        _showComingSoon = false;
      });
      return;
    }

    // Check for e2e_bypass flag in localStorage (for E2E testing)
    final e2eBypass = web.window.localStorage.getItem('e2e_bypass');
    if (e2eBypass == 'true') {
      setState(() {
        _showComingSoon = false;
      });
      return;
    }

    // Check for bypass URL parameter (for E2E testing)
    final uri = Uri.parse(web.window.location.href);
    if (uri.queryParameters['bypass'] == '1' ||
        uri.queryParameters['e2e'] == '1') {
      // Store bypass flag in localStorage for subsequent navigations
      web.window.localStorage.setItem('e2e_bypass', 'true');
      setState(() {
        _showComingSoon = false;
      });
    }
  }

  void _onBypassGranted() {
    setState(() {
      _showComingSoon = false;
    });
  }

  // Brand colors for splash screen
  static const _primaryColor = Color(0xFF8B5CF6);
  static const _darkBg = Color(0xFF1A1A2E);

  Widget _buildSplashScreen() {
    return Scaffold(
      backgroundColor: _darkBg,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Yaimbo logo (purple Y in rounded square)
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: _primaryColor,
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
                color: _primaryColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    final authState = ref.watch(authStateProvider);

    // Show coming soon screen if no bypass token
    if (_showComingSoon) {
      return MaterialApp(
        title: 'Yaimbo - Coming Soon',
        debugShowCheckedModeBanner: false,
        theme: _buildLightTheme(),
        darkTheme: _buildDarkTheme(),
        themeMode: ThemeMode.dark,
        home: ComingSoonScreen(
          onBypassGranted: _onBypassGranted,
        ),
      );
    }

    // Always use MaterialApp.router to preserve URL during initialization
    // Show splash overlay while auth is initializing
    return MaterialApp.router(
      title: 'Yaimbo - Intelligent Web Application Firewall',
      debugShowCheckedModeBanner: false,
      theme: _buildLightTheme(),
      darkTheme: _buildDarkTheme(),
      themeMode: ThemeMode.dark,
      routerConfig: router,
      builder: (context, child) {
        // Show splash screen overlay while initializing
        if (!authState.isInitialized) {
          return _buildSplashScreen();
        }
        return child ?? const SizedBox();
      },
    );
  }

  ThemeData _buildLightTheme() {
    // Yaimbo brand colors - matching fh-admin theme
    const primaryColor = Color(0xFF8B5CF6); // Yaimbo purple
    const primaryLight = Color(0xFFA78BFA);
    const lightBg = Color(0xFFF8FAFC);
    const lightSurface = Color(0xFFFFFFFF);
    const lightBorder = Color(0xFFE2E8F0);
    const lightText = Color(0xFF0F172A);

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: ColorScheme.light(
        primary: primaryColor,
        secondary: primaryLight,
        surface: lightSurface,
        error: const Color(0xFFEF4444),
      ),
      scaffoldBackgroundColor: lightBg,
      fontFamily: 'Inter',
      appBarTheme: AppBarTheme(
        elevation: 0,
        centerTitle: false,
        backgroundColor: lightSurface,
        foregroundColor: lightText,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: lightSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: lightBorder, width: 1),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          backgroundColor: primaryColor,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: lightText,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          side: const BorderSide(color: lightBorder),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primaryColor,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: lightSurface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: lightBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: lightBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: primaryColor, width: 2),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
    );
  }

  ThemeData _buildDarkTheme() {
    // Yaimbo brand colors - matching fh-admin theme
    const primaryColor = Color(0xFF8B5CF6); // Yaimbo purple
    const primaryLight = Color(0xFFA78BFA);
    const darkBg = Color(0xFF1A1A2E);
    const darkSurface = Color(0xFF1E293B);
    const darkCard = Color(0xFF334155);
    const darkBorder = Color(0xFF475569);
    const darkText = Color(0xFFF8FAFC);

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: ColorScheme.dark(
        primary: primaryColor,
        secondary: primaryLight,
        surface: darkSurface,
        error: const Color(0xFFEF4444),
      ),
      scaffoldBackgroundColor: darkBg,
      cardColor: darkCard,
      dividerColor: darkBorder,
      fontFamily: 'Inter',
      appBarTheme: AppBarTheme(
        elevation: 0,
        centerTitle: false,
        backgroundColor: darkSurface,
        foregroundColor: darkText,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: darkCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: darkBorder, width: 1),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          backgroundColor: primaryColor,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: darkText,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          side: const BorderSide(color: darkBorder),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primaryColor,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: darkSurface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: darkBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: darkBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: primaryColor, width: 2),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
    );
  }
}
