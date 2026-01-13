import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import 'app.dart';

void main() {
  // Use path-based URLs (no hash) for clean URLs and proper deep linking
  // This enables routes like /invite/:token to work directly
  usePathUrlStrategy();

  runApp(
    const ProviderScope(
      child: FhAdminApp(),
    ),
  );
}
