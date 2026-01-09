import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../services/database_service.dart';

/// Cloud region coordinates for destination mapping
const regionCoords = {
  'us-east-1': {'name': 'US East (Virginia)', 'lat': 37.5, 'lon': -77.5},
  'us-east-2': {'name': 'US East (Ohio)', 'lat': 40.4, 'lon': -82.9},
  'us-west-1': {'name': 'US West (N. California)', 'lat': 37.3, 'lon': -121.9},
  'us-west-2': {'name': 'US West (Oregon)', 'lat': 45.8, 'lon': -119.5},
  'eu-west-1': {'name': 'EU West (Ireland)', 'lat': 53.3, 'lon': -6.3},
  'eu-west-2': {'name': 'EU West (London)', 'lat': 51.5, 'lon': -0.1},
  'eu-central-1': {'name': 'EU Central (Frankfurt)', 'lat': 50.1, 'lon': 8.7},
  'ap-southeast-1': {'name': 'Asia Pacific (Singapore)', 'lat': 1.3, 'lon': 103.8},
  'ap-southeast-2': {'name': 'Asia Pacific (Sydney)', 'lat': -33.9, 'lon': 151.2},
  'ap-northeast-1': {'name': 'Asia Pacific (Tokyo)', 'lat': 35.7, 'lon': 139.7},
  'ap-northeast-2': {'name': 'Asia Pacific (Seoul)', 'lat': 37.6, 'lon': 127.0},
  'ap-south-1': {'name': 'Asia Pacific (Mumbai)', 'lat': 19.1, 'lon': 72.9},
  'sa-east-1': {'name': 'South America (São Paulo)', 'lat': -23.5, 'lon': -46.6},
  'default': {'name': 'Global', 'lat': 0.0, 'lon': 0.0},
};

/// Attack dashboard API handlers
class AttackHandlers {
  final DatabaseService? db;

  AttackHandlers({this.db});

  // ============================================
  // Public Endpoints (no auth required)
  // ============================================

  /// GET /api/public/attacks/map - Aggregated attack flows for public map
  Future<Response> publicMap(Request request) async {
    try {
      if (db == null) {
        return _errorResponse(503, 'Database not available');
      }

      // Parse time range (default: last 24 hours)
      final hours = int.tryParse(request.url.queryParameters['hours'] ?? '24') ?? 24;
      final since = DateTime.now().subtract(Duration(hours: hours));

      // Get aggregated attack origins
      final origins = await db!.getAggregatedAttackOrigins(since: since, limit: 100);

      // Get attack stats
      final stats = await db!.getAttackStats(since: since);

      // Build response with anonymized data (no customer info)
      return Response.ok(
        jsonEncode({
          'origins': origins,
          'totals': {
            'attacks': (stats['bot_blocked'] as int) +
                       (stats['waf_blocked'] as int) +
                       (stats['dos_blocked'] as int),
            'bot': stats['bot_blocked'],
            'waf': stats['waf_blocked'],
            'dos': stats['dos_blocked'],
          },
          'period': {
            'hours': hours,
            'start': since.toIso8601String(),
            'end': DateTime.now().toIso8601String(),
          },
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to get attack map: $e');
    }
  }

  /// GET /api/public/attacks/stats - High-level stats for marketing
  Future<Response> publicStats(Request request) async {
    try {
      if (db == null) {
        return _errorResponse(503, 'Database not available');
      }

      // Get all-time stats
      final allTime = await db!.getAttackStats();

      // Get last 24h stats
      final last24h = await db!.getAttackStats(
        since: DateTime.now().subtract(const Duration(hours: 24)),
      );

      // Get last 7d stats
      final last7d = await db!.getAttackStats(
        since: DateTime.now().subtract(const Duration(days: 7)),
      );

      return Response.ok(
        jsonEncode({
          'all_time': {
            'total_blocked': (allTime['bot_blocked'] as int) +
                             (allTime['waf_blocked'] as int) +
                             (allTime['dos_blocked'] as int),
            'bot_blocked': allTime['bot_blocked'],
            'waf_blocked': allTime['waf_blocked'],
            'dos_blocked': allTime['dos_blocked'],
          },
          'last_24h': {
            'total_blocked': (last24h['bot_blocked'] as int) +
                             (last24h['waf_blocked'] as int) +
                             (last24h['dos_blocked'] as int),
            'bot_blocked': last24h['bot_blocked'],
            'waf_blocked': last24h['waf_blocked'],
            'dos_blocked': last24h['dos_blocked'],
          },
          'last_7d': {
            'total_blocked': (last7d['bot_blocked'] as int) +
                             (last7d['waf_blocked'] as int) +
                             (last7d['dos_blocked'] as int),
            'bot_blocked': last7d['bot_blocked'],
            'waf_blocked': last7d['waf_blocked'],
            'dos_blocked': last7d['dos_blocked'],
          },
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to get attack stats: $e');
    }
  }

  // ============================================
  // Developer Portal Endpoints (authenticated)
  // ============================================

  /// GET /api/dev/attacks/summary - Global attack totals
  Future<Response> devSummary(Request request) async {
    try {
      if (!await _checkDeveloper(request)) {
        return _errorResponse(403, 'Developer access required');
      }

      if (db == null) {
        return _errorResponse(503, 'Database not available');
      }

      // Parse time range
      final hours = int.tryParse(request.url.queryParameters['hours'] ?? '24') ?? 24;
      final since = DateTime.now().subtract(Duration(hours: hours));

      final stats = await db!.getAttackStats(since: since);
      final reports = await db!.getAttackReports(since: since, limit: 1000);

      // Aggregate by license
      final byLicense = <String, Map<String, int>>{};
      for (final report in reports) {
        final licenseId = report.licenseId ?? 'unknown';
        byLicense.putIfAbsent(licenseId, () => {'bot': 0, 'waf': 0, 'dos': 0});
        byLicense[licenseId]!['bot'] =
            (byLicense[licenseId]!['bot'] ?? 0) + report.botBlocked;
        byLicense[licenseId]!['waf'] =
            (byLicense[licenseId]!['waf'] ?? 0) + report.wafBlocked;
        byLicense[licenseId]!['dos'] =
            (byLicense[licenseId]!['dos'] ?? 0) + report.dosBlocked;
      }

      return Response.ok(
        jsonEncode({
          'totals': stats,
          'by_license': byLicense,
          'report_count': reports.length,
          'period': {
            'hours': hours,
            'start': since.toIso8601String(),
            'end': DateTime.now().toIso8601String(),
          },
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to get attack summary: $e');
    }
  }

  /// GET /api/dev/attacks/map - Detailed attack flows with customer attribution
  Future<Response> devMap(Request request) async {
    try {
      if (!await _checkDeveloper(request)) {
        return _errorResponse(403, 'Developer access required');
      }

      if (db == null) {
        return _errorResponse(503, 'Database not available');
      }

      // Parse time range
      final hours = int.tryParse(request.url.queryParameters['hours'] ?? '24') ?? 24;
      final since = DateTime.now().subtract(Duration(hours: hours));

      // Get aggregated origins
      final origins = await db!.getAggregatedAttackOrigins(since: since, limit: 200);

      // Get stats
      final stats = await db!.getAttackStats(since: since);

      // Get recent reports for category breakdown
      final reports = await db!.getAttackReports(since: since, limit: 100);

      // Aggregate categories
      final botCategories = <String, int>{};
      final wafCategories = <String, int>{};
      for (final report in reports) {
        report.botByCategory?.forEach((k, v) {
          botCategories[k] = (botCategories[k] ?? 0) + v;
        });
        report.wafByCategory?.forEach((k, v) {
          wafCategories[k] = (wafCategories[k] ?? 0) + v;
        });
      }

      return Response.ok(
        jsonEncode({
          'origins': origins,
          'categories': {
            'bot': botCategories,
            'waf': wafCategories,
          },
          'totals': stats,
          'period': {
            'hours': hours,
            'start': since.toIso8601String(),
            'end': DateTime.now().toIso8601String(),
          },
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to get attack map: $e');
    }
  }

  /// GET /api/dev/attacks/timeline - Hourly attack counts for charts
  Future<Response> devTimeline(Request request) async {
    try {
      if (!await _checkDeveloper(request)) {
        return _errorResponse(403, 'Developer access required');
      }

      if (db == null) {
        return _errorResponse(503, 'Database not available');
      }

      // Parse time range (default: last 24 hours)
      final hours = int.tryParse(request.url.queryParameters['hours'] ?? '24') ?? 24;
      final since = DateTime.now().subtract(Duration(hours: hours));

      // Get reports and aggregate by hour
      final reports = await db!.getAttackReports(since: since, limit: 1000);

      // Group by hour
      final hourlyData = <String, Map<String, int>>{};
      for (final report in reports) {
        final hour = report.reportedAt.toIso8601String().substring(0, 13); // YYYY-MM-DDTHH
        hourlyData.putIfAbsent(hour, () => {'bot': 0, 'waf': 0, 'dos': 0, 'total': 0});
        hourlyData[hour]!['bot'] = (hourlyData[hour]!['bot'] ?? 0) + report.botBlocked;
        hourlyData[hour]!['waf'] = (hourlyData[hour]!['waf'] ?? 0) + report.wafBlocked;
        hourlyData[hour]!['dos'] = (hourlyData[hour]!['dos'] ?? 0) + report.dosBlocked;
        hourlyData[hour]!['total'] = (hourlyData[hour]!['total'] ?? 0) +
            report.botBlocked + report.wafBlocked + report.dosBlocked;
      }

      // Convert to sorted list
      final timeline = hourlyData.entries.map((e) => {
        'hour': e.key,
        'bot': e.value['bot'],
        'waf': e.value['waf'],
        'dos': e.value['dos'],
        'total': e.value['total'],
      }).toList();

      timeline.sort((a, b) => (a['hour'] as String).compareTo(b['hour'] as String));

      return Response.ok(
        jsonEncode({
          'timeline': timeline,
          'period': {
            'hours': hours,
            'start': since.toIso8601String(),
            'end': DateTime.now().toIso8601String(),
          },
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to get attack timeline: $e');
    }
  }

  /// GET /api/dev/attacks/flows - Origin→Destination flows for arrow visualization
  Future<Response> devFlows(Request request) async {
    try {
      if (!await _checkDeveloper(request)) {
        return _errorResponse(403, 'Developer access required');
      }

      if (db == null) {
        return _errorResponse(503, 'Database not available');
      }

      // Parse time range
      final hours = int.tryParse(request.url.queryParameters['hours'] ?? '24') ?? 24;
      final since = DateTime.now().subtract(Duration(hours: hours));

      // Get aggregated origins
      final origins = await db!.getAggregatedAttackOrigins(since: since, limit: 50);

      // Default destination (could be enhanced to track per-instance regions)
      final defaultDest = regionCoords['default']!;

      // Build flows from each origin to default destination
      final flows = origins.map((origin) {
        final total = (origin['bot'] as int) + (origin['waf'] as int) + (origin['dos'] as int);
        return {
          'origin': {
            'city': origin['city'],
            'country': origin['country'],
            'lat': origin['lat'],
            'lon': origin['lon'],
          },
          'destination': {
            'region': 'default',
            'name': defaultDest['name'],
            'lat': defaultDest['lat'],
            'lon': defaultDest['lon'],
          },
          'volume': total,
          'bot': origin['bot'],
          'waf': origin['waf'],
          'dos': origin['dos'],
        };
      }).toList();

      // Get stats
      final stats = await db!.getAttackStats(since: since);

      return Response.ok(
        jsonEncode({
          'flows': flows,
          'destinations': [
            {
              'region': 'default',
              'name': defaultDest['name'],
              'lat': defaultDest['lat'],
              'lon': defaultDest['lon'],
              'total': (stats['bot_blocked'] as int) +
                       (stats['waf_blocked'] as int) +
                       (stats['dos_blocked'] as int),
            },
          ],
          'origins': origins,
          'totals': stats,
          'period': {
            'hours': hours,
            'start': since.toIso8601String(),
            'end': DateTime.now().toIso8601String(),
          },
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to get attack flows: $e');
    }
  }

  /// GET /api/dev/attacks/license/<id> - Per-license drill-down
  Future<Response> devLicenseAttacks(Request request, String licenseId) async {
    try {
      if (!await _checkDeveloper(request)) {
        return _errorResponse(403, 'Developer access required');
      }

      if (db == null) {
        return _errorResponse(503, 'Database not available');
      }

      // Parse time range
      final hours = int.tryParse(request.url.queryParameters['hours'] ?? '24') ?? 24;
      final since = DateTime.now().subtract(Duration(hours: hours));

      // Get reports for this license
      final reports = await db!.getAttackReports(
        licenseId: licenseId,
        since: since,
        limit: 500,
      );

      // Aggregate totals
      var totalBot = 0;
      var totalWaf = 0;
      var totalDos = 0;
      final botCategories = <String, int>{};
      final wafCategories = <String, int>{};
      final originAggregates = <String, Map<String, dynamic>>{};

      for (final report in reports) {
        totalBot += report.botBlocked;
        totalWaf += report.wafBlocked;
        totalDos += report.dosBlocked;

        report.botByCategory?.forEach((k, v) {
          botCategories[k] = (botCategories[k] ?? 0) + v;
        });
        report.wafByCategory?.forEach((k, v) {
          wafCategories[k] = (wafCategories[k] ?? 0) + v;
        });

        // Aggregate origins
        for (final origin in report.attackOrigins ?? []) {
          final key = '${origin.country}:${origin.city}';
          originAggregates.putIfAbsent(key, () => {
            'city': origin.city,
            'country': origin.country,
            'lat': origin.lat,
            'lon': origin.lon,
            'bot': 0,
            'waf': 0,
            'dos': 0,
          });
          originAggregates[key]!['bot'] =
              (originAggregates[key]!['bot'] as int) + origin.botCount;
          originAggregates[key]!['waf'] =
              (originAggregates[key]!['waf'] as int) + origin.wafCount;
          originAggregates[key]!['dos'] =
              (originAggregates[key]!['dos'] as int) + origin.dosCount;
        }
      }

      // Sort origins by total
      final origins = originAggregates.values.toList()
        ..sort((a, b) {
          final aTotal = (a['bot'] as int) + (a['waf'] as int) + (a['dos'] as int);
          final bTotal = (b['bot'] as int) + (b['waf'] as int) + (b['dos'] as int);
          return bTotal.compareTo(aTotal);
        });

      return Response.ok(
        jsonEncode({
          'license_id': licenseId,
          'totals': {
            'bot': totalBot,
            'waf': totalWaf,
            'dos': totalDos,
            'total': totalBot + totalWaf + totalDos,
          },
          'categories': {
            'bot': botCategories,
            'waf': wafCategories,
          },
          'origins': origins.take(50).toList(),
          'report_count': reports.length,
          'period': {
            'hours': hours,
            'start': since.toIso8601String(),
            'end': DateTime.now().toIso8601String(),
          },
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to get license attacks: $e');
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
