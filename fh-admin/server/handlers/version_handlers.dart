import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';

import '../middleware/auth_middleware.dart';
import '../redis_service.dart';
import '../server.dart' show appVersion;

/// Handler for version update checking
class VersionHandlers {
  final RedisService redisService;

  /// HTTP client for portal requests
  late final HttpClient _httpClient;

  /// Cache duration (1 hour)
  static const Duration cacheDuration = Duration(hours: 1);

  /// Request timeout
  static const Duration requestTimeout = Duration(seconds: 10);

  /// Default portal version endpoint
  static const String defaultPortalUrl =
      'https://portal.yaimbo.example.com/api/version';

  VersionHandlers({required this.redisService}) {
    _httpClient = HttpClient();
    _httpClient.connectionTimeout = requestTimeout;
  }

  /// Get portal URL (allow override via environment variable for dev)
  String get _portalUrl =>
      Platform.environment['VERSION_CHECK_URL'] ?? defaultPortalUrl;

  /// GET /api/admin/version-check
  /// Returns current version, latest version, and whether update is available
  Future<Response> checkVersion(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      // Check cache first
      final cachedLatest = await redisService.get('fh:version:latest');
      final cachedAt = await redisService.get('fh:version:checked_at');

      String? latestVersion;
      String? releaseNotesUrl;
      String? dockerImage;

      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final cacheExpiry = cacheDuration.inSeconds;

      if (cachedLatest != null && cachedAt != null) {
        final checkedAt = int.tryParse(cachedAt) ?? 0;
        if (now - checkedAt < cacheExpiry) {
          // Use cached values
          latestVersion = cachedLatest;
          releaseNotesUrl =
              await redisService.get('fh:version:release_notes_url');
          dockerImage = await redisService.get('fh:version:docker_image');
        }
      }

      // Fetch fresh if no valid cache
      if (latestVersion == null) {
        final result = await _fetchLatestVersion();
        if (result != null) {
          latestVersion = result['version'] as String?;
          releaseNotesUrl = result['release_notes_url'] as String?;
          dockerImage = result['docker_image'] as String?;

          // Cache the result
          if (latestVersion != null) {
            await redisService.set('fh:version:latest', latestVersion);
            await redisService.set(
                'fh:version:checked_at', now.toString());
            if (releaseNotesUrl != null) {
              await redisService.set(
                  'fh:version:release_notes_url', releaseNotesUrl);
            }
            if (dockerImage != null) {
              await redisService.set('fh:version:docker_image', dockerImage);
            }
          }
        }
      }

      final updateAvailable =
          latestVersion != null && _isNewerVersion(latestVersion, appVersion);

      return Response.ok(
        jsonEncode({
          'current_version': appVersion,
          'latest_version': latestVersion,
          'update_available': updateAvailable,
          'release_notes_url': releaseNotesUrl,
          'docker_image': dockerImage,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.ok(
        jsonEncode({
          'current_version': appVersion,
          'latest_version': null,
          'update_available': false,
          'error': 'Failed to check for updates',
        }),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// POST /api/admin/version-check/dismiss
  /// Dismiss the update banner for the current version
  Future<Response> dismissUpdate(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;
      final dismissedVersion = data['version'] as String?;

      if (dismissedVersion != null) {
        await redisService.set('fh:version:dismissed', dismissedVersion);
      }

      return Response.ok(
        jsonEncode({'success': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(
        400,
        body: jsonEncode({'error': 'Invalid request'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// GET /api/admin/version-check/dismissed
  /// Get the dismissed version (if any)
  Future<Response> getDismissedVersion(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    final dismissed = await redisService.get('fh:version:dismissed');
    return Response.ok(
      jsonEncode({'dismissed_version': dismissed}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// Fetch latest version from portal
  Future<Map<String, dynamic>?> _fetchLatestVersion() async {
    try {
      final uri = Uri.parse(_portalUrl);
      final request = await _httpClient.getUrl(uri);
      final response = await request.close().timeout(requestTimeout);

      if (response.statusCode == 200) {
        final body = await response.transform(utf8.decoder).join();
        return jsonDecode(body) as Map<String, dynamic>;
      }
    } catch (_) {
      // Network error - silently fail
    }
    return null;
  }

  /// Compare semver versions, returns true if latest > current
  bool _isNewerVersion(String latest, String current) {
    if (current == 'dev') return true; // Always show updates in dev

    final latestParts = latest.split('.').map(int.tryParse).toList();
    final currentParts = current.split('.').map(int.tryParse).toList();

    for (var i = 0; i < 3; i++) {
      final latestPart = i < latestParts.length ? (latestParts[i] ?? 0) : 0;
      final currentPart = i < currentParts.length ? (currentParts[i] ?? 0) : 0;

      if (latestPart > currentPart) return true;
      if (latestPart < currentPart) return false;
    }

    return false;
  }

  void dispose() {
    _httpClient.close();
  }
}
