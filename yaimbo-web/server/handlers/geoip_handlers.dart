import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../services/geoip_service.dart';
import '../services/database_service.dart';

/// GeoIP management handlers for developer portal.
/// Manages MaxMind GeoLite2-City database for attack origin geolocation.
class GeoIpHandlers {
  final GeoIpService geoip;
  final DatabaseService? db;

  GeoIpHandlers({
    required this.geoip,
    this.db,
  });

  /// GET /api/geoip/settings - Get MaxMind settings (license key masked).
  Future<Response> getSettings(Request request) async {
    try {
      if (!await _checkDeveloper(request)) {
        return _errorResponse(403, 'Developer access required');
      }

      // Return masked credentials
      return Response.ok(
        jsonEncode({
          'configured': geoip.accountId != null && geoip.licenseKey != null,
          'account_id': geoip.accountId,
          'license_key_set': geoip.licenseKey != null,
          'license_key_preview': geoip.licenseKey != null
              ? '${geoip.licenseKey!.substring(0, 4)}...${geoip.licenseKey!.substring(geoip.licenseKey!.length - 4)}'
              : null,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to get settings: $e');
    }
  }

  /// PUT /api/geoip/settings - Update MaxMind credentials.
  Future<Response> updateSettings(Request request) async {
    try {
      if (!await _checkDeveloper(request)) {
        return _errorResponse(403, 'Developer access required');
      }

      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;

      final accountId = data['account_id'] as String?;
      final licenseKey = data['license_key'] as String?;

      if (accountId == null || accountId.isEmpty) {
        return _errorResponse(400, 'account_id is required');
      }
      if (licenseKey == null || licenseKey.isEmpty) {
        return _errorResponse(400, 'license_key is required');
      }

      geoip.configure(accountId: accountId, licenseKey: licenseKey);

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'MaxMind credentials configured',
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to update settings: $e');
    }
  }

  /// GET /api/geoip/status - Get database status.
  Future<Response> getStatus(Request request) async {
    try {
      if (!await _checkDeveloper(request)) {
        return _errorResponse(403, 'Developer access required');
      }

      return Response.ok(
        jsonEncode({
          'status': geoip.status,
          'ready': geoip.isReady,
          'error': geoip.error,
          'last_updated': geoip.lastUpdated?.toIso8601String(),
          'cache': geoip.getCacheStats(),
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to get status: $e');
    }
  }

  /// POST /api/geoip/download - Download database from MaxMind.
  Future<Response> downloadDatabase(Request request) async {
    try {
      if (!await _checkDeveloper(request)) {
        return _errorResponse(403, 'Developer access required');
      }

      if (geoip.accountId == null || geoip.licenseKey == null) {
        return _errorResponse(400, 'MaxMind credentials not configured');
      }

      // Download in the background so we can return immediately
      // The status endpoint can be polled to check progress
      geoip.downloadAndLoad().catchError((e) {
        // ignore: avoid_print
        print('[GeoIP] Download/load error: $e');
      });

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'Download started. Poll /api/geoip/status for progress.',
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to start download: $e');
    }
  }

  /// GET /api/geoip/lookup/:ip - Test IP lookup.
  Future<Response> lookupIp(Request request, String ip) async {
    try {
      if (!await _checkDeveloper(request)) {
        return _errorResponse(403, 'Developer access required');
      }

      if (!geoip.isReady) {
        return _errorResponse(503, 'GeoIP database not loaded');
      }

      final result = geoip.lookupCity(ip);

      if (result == null) {
        return Response.ok(
          jsonEncode({
            'ip': ip,
            'found': false,
            'result': null,
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      return Response.ok(
        jsonEncode({
          'ip': ip,
          'found': true,
          'result': result.toJson(),
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Lookup failed: $e');
    }
  }

  Future<bool> _checkDeveloper(Request request) async {
    final customerId = request.context['customerId'] as String?;
    if (customerId == null) return false;

    // Synthetic developer account always has access
    if (customerId == '__developer__') return true;

    if (db == null) return false;
    final customer = await db!.getCustomerById(customerId);
    return customer?.isDeveloper ?? false;
  }

  Response _errorResponse(int status, String message) {
    return Response(status,
      body: jsonEncode({'error': message}),
      headers: {'content-type': 'application/json'},
    );
  }
}
