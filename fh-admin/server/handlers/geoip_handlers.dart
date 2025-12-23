import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';
import 'package:http/http.dart' as http;
import 'package:archive/archive.dart';

import '../auth_service.dart';
import '../redis_service.dart';
import '../middleware/auth_middleware.dart';
import '../mmdb_parser.dart';

/// Handlers for MaxMind GeoIP database management.
///
/// All endpoints are super-admin only. The GeoIP database is global
/// and cannot be overridden at the tenant level.
class GeoIpHandlers {
  final RedisService redisService;
  final AuthService authService;

  GeoIpHandlers({
    required this.redisService,
    required this.authService,
  });

  /// Initialize GeoIP state on server startup.
  /// Resets stale "loading" or "downloading" states from crashed sessions.
  Future<void> initialize() async {
    final status = await redisService.get(_statusKey);

    if (status == 'loading' || status == 'downloading') {
      // ignore: avoid_print
      print('[GeoIP] Resetting stale "$status" state from previous session');

      // Clean up any temp keys from interrupted load
      await redisService.del(_countryV4TempKey);
      await redisService.del(_countryV6TempKey);
      await redisService.del(_asnV4TempKey);
      await redisService.del(_asnV6TempKey);
      await redisService.del(_progressKey);

      // Check if we have existing data loaded
      final countryV4Count = await redisService.zcard(_countryV4Key);
      final asnV4Count = await redisService.zcard(_asnV4Key);

      if (countryV4Count > 0 && asnV4Count > 0) {
        // Data exists, set status to ready
        await redisService.set(_statusKey, 'ready');
        // ignore: avoid_print
        print('[GeoIP] Reset to "ready" (existing data found: $countryV4Count country, $asnV4Count ASN entries)');
      } else {
        // Check if credentials are configured
        final settings = await redisService.hgetall(_settingsKey);
        final hasCredentials = (settings['account_id'] ?? '').isNotEmpty &&
                               (settings['license_key'] ?? '').isNotEmpty;

        if (hasCredentials) {
          // Credentials set but no data - need to download/load
          await redisService.set(_statusKey, 'not_configured');
          await redisService.set(_errorKey, 'Previous load was interrupted. Please download and load again.');
          // ignore: avoid_print
          print('[GeoIP] Reset to "not_configured" (no data, credentials present)');
        } else {
          await redisService.set(_statusKey, 'not_configured');
          // ignore: avoid_print
          print('[GeoIP] Reset to "not_configured" (no credentials)');
        }
      }
    }
  }

  // Redis key constants
  static const _settingsKey = 'fh:geo:settings';
  static const _statusKey = 'fh:geo:status';
  static const _errorKey = 'fh:geo:error';
  static const _progressKey = 'fh:geo:progress';
  static const _countryV4Key = 'fh:geo:country:v4';
  static const _countryV6Key = 'fh:geo:country:v6';
  static const _asnV4Key = 'fh:geo:asn:v4';
  static const _asnV6Key = 'fh:geo:asn:v6';
  // Temporary keys for atomic reload (load here, then RENAME)
  static const _countryV4TempKey = 'fh:geo:country:v4:temp';
  static const _countryV6TempKey = 'fh:geo:country:v6:temp';
  static const _asnV4TempKey = 'fh:geo:asn:v4:temp';
  static const _asnV6TempKey = 'fh:geo:asn:v6:temp';

  // Expected entry counts for progress calculation (based on GeoLite2 typical sizes)
  // Country: ~3.1M entries, ASN: ~2.8M entries
  static const _expectedCountryEntries = 3100000;
  static const _expectedAsnEntries = 2850000;
  static const _expectedTotalEntries = _expectedCountryEntries + _expectedAsnEntries;

  /// GET /api/geoip/settings - Get MaxMind settings (license key masked)
  Future<Response> getSettings(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    final settings = await redisService.hgetall(_settingsKey);

    return Response.ok(
      jsonEncode({
        'account_id': settings['account_id'] ?? '',
        'has_license_key': (settings['license_key'] ?? '').isNotEmpty,
        'last_updated': settings['last_updated'],
        'country_version': settings['country_version'],
        'asn_version': settings['asn_version'],
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT /api/geoip/settings - Update MaxMind credentials
  Future<Response> updateSettings(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      final accountId = json['account_id'] as String?;
      final licenseKey = json['license_key'] as String?;

      if (accountId == null || accountId.isEmpty) {
        return Response(400,
            body: jsonEncode({'error': 'account_id is required'}),
            headers: {'content-type': 'application/json'});
      }

      // Only update license_key if provided (allows partial updates)
      final updates = <String, String>{
        'account_id': accountId,
      };
      if (licenseKey != null && licenseKey.isNotEmpty) {
        updates['license_key'] = licenseKey;
      }

      await redisService.hmset(_settingsKey, updates);

      return Response.ok(
        jsonEncode({'updated': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400,
          body: jsonEncode({'error': 'Invalid request: $e'}),
          headers: {'content-type': 'application/json'});
    }
  }

  /// GET /api/geoip/status - Get database status and entry counts
  Future<Response> getStatus(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    final status = await redisService.get(_statusKey) ?? 'not_configured';
    final error = await redisService.get(_errorKey);
    final settings = await redisService.hgetall(_settingsKey);
    final countryV4Count = await redisService.zcard(_countryV4Key);
    final countryV6Count = await redisService.zcard(_countryV6Key);
    final asnV4Count = await redisService.zcard(_asnV4Key);
    final asnV6Count = await redisService.zcard(_asnV6Key);

    return Response.ok(
      jsonEncode({
        'status': status,
        'error': error,
        'last_updated': settings['last_updated'],
        'country_version': settings['country_version'],
        'asn_version': settings['asn_version'],
        'country_entries': {
          'v4': countryV4Count,
          'v6': countryV6Count,
          'total': countryV4Count + countryV6Count,
        },
        'asn_entries': {
          'v4': asnV4Count,
          'v6': asnV6Count,
          'total': asnV4Count + asnV6Count,
        },
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/geoip/progress - Get loading progress for frontend polling
  Future<Response> getProgress(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    final progress = await redisService.getJson(_progressKey);
    final status = await redisService.get(_statusKey) ?? 'not_configured';

    return Response.ok(
      jsonEncode({
        'status': status,
        'progress': progress,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST /api/geoip/download - Download databases from MaxMind
  Future<Response> downloadDatabases(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      // Get credentials from Redis
      final settings = await redisService.hgetall(_settingsKey);
      final accountId = settings['account_id'];
      final licenseKey = settings['license_key'];

      if (accountId == null ||
          accountId.isEmpty ||
          licenseKey == null ||
          licenseKey.isEmpty) {
        return Response(400,
            body: jsonEncode({
              'error': 'MaxMind credentials not configured',
              'details':
                  'Please set account_id and license_key in GeoIP settings'
            }),
            headers: {'content-type': 'application/json'});
      }

      await redisService.set(_statusKey, 'downloading');
      await redisService.del(_errorKey);

      // Create temp directory for downloads
      final tempDir = await Directory.systemTemp.createTemp('geoip_');

      try {
        // Download Country database
        final countryFile =
            await _downloadDatabase(accountId, licenseKey, 'GeoLite2-Country', tempDir);

        // Download ASN database
        final asnFile =
            await _downloadDatabase(accountId, licenseKey, 'GeoLite2-ASN', tempDir);

        // Store paths in settings for load step
        await redisService.hmset(_settingsKey, {
          'country_db_path': countryFile.path,
          'asn_db_path': asnFile.path,
          'download_time': DateTime.now().millisecondsSinceEpoch.toString(),
        });

        await redisService.set(_statusKey, 'downloaded');

        return Response.ok(
          jsonEncode({
            'downloaded': true,
            'country_db': countryFile.path,
            'asn_db': asnFile.path,
          }),
          headers: {'content-type': 'application/json'},
        );
      } catch (e) {
        await redisService.set(_statusKey, 'error');
        await redisService.set(_errorKey, 'Download failed: $e');
        rethrow;
      }
    } catch (e) {
      return Response(500,
          body: jsonEncode({'error': 'Download failed: $e'}),
          headers: {'content-type': 'application/json'});
    }
  }

  /// Download a MaxMind database file
  Future<File> _downloadDatabase(
    String accountId,
    String licenseKey,
    String edition,
    Directory tempDir,
  ) async {
    final url = Uri.parse(
      'https://download.maxmind.com/geoip/databases/$edition/download'
      '?suffix=tar.gz',
    );

    // MaxMind requires Basic Authentication with account_id:license_key
    final credentials = base64Encode(utf8.encode('$accountId:$licenseKey'));
    final response = await http.get(
      url,
      headers: {'Authorization': 'Basic $credentials'},
    );
    if (response.statusCode != 200) {
      throw Exception(
          'Failed to download $edition: HTTP ${response.statusCode}');
    }

    // Save the tar.gz file
    final tarGzFile = File('${tempDir.path}/$edition.tar.gz');
    await tarGzFile.writeAsBytes(response.bodyBytes);

    // Extract the .mmdb file from tar.gz
    final gzBytes = GZipDecoder().decodeBytes(response.bodyBytes);
    final tarArchive = TarDecoder().decodeBytes(gzBytes);

    for (final file in tarArchive) {
      if (file.name.endsWith('.mmdb')) {
        final mmdbFile = File('${tempDir.path}/$edition.mmdb');
        await mmdbFile.writeAsBytes(file.content as List<int>);
        return mmdbFile;
      }
    }

    throw Exception('No .mmdb file found in $edition archive');
  }

  /// POST /api/geoip/load - Parse and load databases into Redis
  ///
  /// Uses atomic reload pattern: loads into temp keys, then RENAME to swap.
  /// This ensures fh-client traffic is never disrupted during the ~4.5 min load.
  Future<Response> loadDatabases(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      final settings = await redisService.hgetall(_settingsKey);
      final countryDbPath = settings['country_db_path'];
      final asnDbPath = settings['asn_db_path'];

      if (countryDbPath == null || asnDbPath == null) {
        return Response(400,
            body: jsonEncode({
              'error': 'Databases not downloaded',
              'details': 'Please download databases first'
            }),
            headers: {'content-type': 'application/json'});
      }

      // Verify files exist
      if (!File(countryDbPath).existsSync()) {
        return Response(400,
            body: jsonEncode({
              'error': 'Country database file not found',
              'path': countryDbPath
            }),
            headers: {'content-type': 'application/json'});
      }
      if (!File(asnDbPath).existsSync()) {
        return Response(400,
            body: jsonEncode({
              'error': 'ASN database file not found',
              'path': asnDbPath
            }),
            headers: {'content-type': 'application/json'});
      }

      await redisService.set(_statusKey, 'loading');
      await redisService.del(_errorKey);

      // Reset progress tracker for new load
      _lastWrittenProgress = 0;

      // Initialize progress tracking
      await redisService.setJson(_progressKey, {
        'phase': 'starting',
        'current_db': '',
        'entries_loaded': 0,
        'started_at': DateTime.now().millisecondsSinceEpoch,
      });

      // Clear any stale temp keys from previous failed loads
      await redisService.del(_countryV4TempKey);
      await redisService.del(_countryV6TempKey);
      await redisService.del(_asnV4TempKey);
      await redisService.del(_asnV6TempKey);

      // Parse and load country database into TEMP keys
      await _updateProgress('loading', 'country', 0);
      final countryStats = await _parseAndLoad(
        countryDbPath,
        'country',
        _countryV4TempKey,
        _countryV6TempKey,
      );

      // Parse and load ASN database into TEMP keys
      await _updateProgress('loading', 'asn', 0);
      final asnStats = await _parseAndLoad(
        asnDbPath,
        'asn',
        _asnV4TempKey,
        _asnV6TempKey,
      );

      // ATOMIC SWAP: Rename temp keys to production keys
      // This is instantaneous and ensures no disruption to fh-client
      await _updateProgress('swapping', '', 0);
      await redisService.rename(_countryV4TempKey, _countryV4Key);
      await redisService.rename(_countryV6TempKey, _countryV6Key);
      await redisService.rename(_asnV4TempKey, _asnV4Key);
      await redisService.rename(_asnV6TempKey, _asnV6Key);

      // Update metadata
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await redisService.hmset(_settingsKey, {
        'last_updated': now.toString(),
        'country_version': 'GeoLite2-Country (loaded $now)',
        'asn_version': 'GeoLite2-ASN (loaded $now)',
      });

      await redisService.set(_statusKey, 'ready');
      await _updateProgress('complete', '', countryStats['total']! + asnStats['total']!);

      return Response.ok(
        jsonEncode({
          'loaded': true,
          'country': countryStats,
          'asn': asnStats,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      await redisService.set(_statusKey, 'error');
      await redisService.set(_errorKey, 'Load failed: $e');
      // Clean up temp keys on failure
      await redisService.del(_countryV4TempKey);
      await redisService.del(_countryV6TempKey);
      await redisService.del(_asnV4TempKey);
      await redisService.del(_asnV6TempKey);
      return Response(500,
          body: jsonEncode({'error': 'Load failed: $e'}),
          headers: {'content-type': 'application/json'});
    }
  }

  // Track last written progress to prevent out-of-order updates
  int _lastWrittenProgress = 0;

  /// Update progress in Redis for frontend polling
  Future<void> _updateProgress(String phase, String currentDb, int dbEntriesLoaded) async {
    // Calculate cumulative entries based on which database we're loading
    int totalLoaded;
    int expectedTotal;

    if (currentDb == 'country') {
      totalLoaded = dbEntriesLoaded;
      expectedTotal = _expectedTotalEntries;
    } else if (currentDb == 'asn') {
      // ASN comes after country, so add country's expected count
      totalLoaded = _expectedCountryEntries + dbEntriesLoaded;
      expectedTotal = _expectedTotalEntries;
    } else {
      // swapping or complete phase
      totalLoaded = dbEntriesLoaded; // This is the actual total
      expectedTotal = _expectedTotalEntries;
    }

    // Only write if progress increased (prevents out-of-order async writes)
    if (totalLoaded < _lastWrittenProgress && phase == 'loading') {
      return; // Skip writing lower values during loading
    }
    _lastWrittenProgress = totalLoaded;

    await redisService.setJson(_progressKey, {
      'phase': phase,
      'current_db': currentDb,
      'entries_loaded': totalLoaded,
      'expected_total': expectedTotal,
      'db_entries_loaded': dbEntriesLoaded, // Current database's count
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  /// Parse MMDB file and load into Redis using pure Dart parser
  Future<Map<String, int>> _parseAndLoad(
    String dbPath,
    String dbType,
    String v4Key,
    String v6Key,
  ) async {
    // Read the MMDB file
    final bytes = await File(dbPath).readAsBytes();
    final parser = MmdbParser(Uint8List.fromList(bytes));

    int v4Count = 0;
    int v6Count = 0;
    int totalCount = 0;

    // Iterate over all entries in the database
    await for (final entry in parser.iterateEntries(dbType)) {
      // Store as sorted set: score=end, member="start:end:code"
      final member = '${entry.startIp}:${entry.endIp}:${entry.code}';
      final key = entry.version == 4 ? v4Key : v6Key;

      // Use the end IP as the score for efficient range lookups
      await redisService.zadd(key, entry.endIp.toDouble(), member);

      if (entry.version == 4) {
        v4Count++;
      } else {
        v6Count++;
      }

      // Update progress every 50,000 entries
      totalCount++;
      if (totalCount % 50000 == 0) {
        await _updateProgress('loading', dbType, totalCount);
      }
    }

    // Final progress update for this database
    await _updateProgress('loading', dbType, totalCount);

    return {'v4': v4Count, 'v6': v6Count, 'total': v4Count + v6Count};
  }

  /// GET /api/geoip/lookup/:ip - Test lookup for an IP address
  Future<Response> lookupIp(Request request, String ip) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      final country = await _lookupGeo(ip, 'country');
      final asn = await _lookupGeo(ip, 'asn');

      return Response.ok(
        jsonEncode({
          'ip': ip,
          'country_code': country,
          'asn': asn,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400,
          body: jsonEncode({'error': 'Lookup failed: $e'}),
          headers: {'content-type': 'application/json'});
    }
  }

  /// Look up geo info for an IP address
  Future<String?> _lookupGeo(String ipStr, String dbType) async {
    // Parse IP address
    final ip = InternetAddress.tryParse(ipStr);
    if (ip == null) return null;

    final isV4 = ip.type == InternetAddressType.IPv4;
    final key = dbType == 'country'
        ? (isV4 ? _countryV4Key : _countryV6Key)
        : (isV4 ? _asnV4Key : _asnV6Key);

    // Convert IP to integer
    final ipInt = _ipToInt(ip);
    if (ipInt == null) return null;

    // Find the first range where end >= ipInt
    final results = await redisService.zrangebyscore(
      key,
      ipInt.toString(),
      '+inf',
      offset: 0,
      count: 1,
    );

    if (results.isEmpty) return null;

    // Parse "start:end:code" format
    final parts = results.first.split(':');
    if (parts.length != 3) return null;

    final start = int.tryParse(parts[0]);
    if (start == null || ipInt < start) return null;

    return parts[2]; // Return the code
  }

  /// Convert IP address to integer
  int? _ipToInt(InternetAddress ip) {
    final bytes = ip.rawAddress;
    if (bytes.length == 4) {
      // IPv4
      return (bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3];
    } else if (bytes.length == 16) {
      // IPv6 - use upper 64 bits for simplicity
      int result = 0;
      for (var i = 0; i < 8; i++) {
        result = (result << 8) | bytes[i];
      }
      return result;
    }
    return null;
  }
}
