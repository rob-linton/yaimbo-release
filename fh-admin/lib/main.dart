import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import 'app.dart';

void main() {
  // Ensure bindings are initialized
  WidgetsFlutterBinding.ensureInitialized();

  // Use path-based URLs (no hash) for clean URLs and proper deep linking
  // This enables routes like /invite/:token to work directly
  usePathUrlStrategy();

  // Enable semantics for E2E testing on Flutter Web
  // This creates DOM elements with flt-semantics-identifier attributes
  if (kIsWeb) {
    WidgetsBinding.instance.ensureSemantics();
  }

  runApp(
    const ProviderScope(
      child: FhAdminApp(),
    ),
  );
}
