import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';

/// Health check handlers
class HealthHandlers {
  /// Cached version from VERSION file
  static String? _cachedVersion;

  /// Get version from VERSION file or fallback
  static String get version {
    if (_cachedVersion != null) return _cachedVersion!;

    try {
      // Try multiple locations for VERSION file
      for (final path in ['VERSION', 'server/VERSION', '../VERSION']) {
        final file = File(path);
        if (file.existsSync()) {
          _cachedVersion = file.readAsStringSync().trim();
          return _cachedVersion!;
        }
      }
    } catch (_) {}

    return _cachedVersion ?? '1.0.0';
  }

  /// GET /health - Simple health check
  Response health(Request request) {
    return Response.ok('ok');
  }

  /// GET /api/status - Detailed status
  Response status(Request request) {
    return Response.ok(
      jsonEncode({
        'status': 'ok',
        'service': 'yaimbo-portal',
        'version': version,
        'timestamp': DateTime.now().toIso8601String(),
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/version - Public version endpoint for update checking
  /// No authentication required - returns latest version info
  /// Used by fh-admin instances to check if updates are available
  Response getLatestVersion(Request request) {
    return Response.ok(
      jsonEncode({
        'version': version,
        'release_notes_url': 'https://github.com/rob-linton/yaimbo-release/releases',
        'docker_image': 'yaimbo/all-in-one',
      }),
      headers: {
        'content-type': 'application/json',
        'cache-control': 'public, max-age=300', // 5 minute cache
      },
    );
  }
}
