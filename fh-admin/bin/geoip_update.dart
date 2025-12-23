#!/usr/bin/env dart
/// GeoIP Database Update CLI
///
/// Standalone script for updating GeoIP databases via cron job.
/// This bypasses the web API and directly accesses Redis.
///
/// Usage:
///   dart run bin/geoip_update.dart [options]
///
/// Options:
///   -r, --redis         Redis connection string (default: redis://127.0.0.1:6379)
///   -d, --download      Download databases from MaxMind
///   -l, --load          Load databases into Redis
///   -a, --all           Download and load (default if no flags specified)
///   -s, --status        Show current GeoIP status and exit
///   -h, --help          Show help
///
/// Examples:
///   # Download and load (full update)
///   dart run bin/geoip_update.dart
///
///   # Just download (useful for testing credentials)
///   dart run bin/geoip_update.dart --download
///
///   # Just load (re-parse previously downloaded files)
///   dart run bin/geoip_update.dart --load
///
///   # Check status
///   dart run bin/geoip_update.dart --status

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:args/args.dart';
import 'package:http/http.dart' as http;
import 'package:archive/archive.dart';

import '../server/redis_service.dart';
import '../server/mmdb_parser.dart';

// Redis key constants (must match geoip_handlers.dart)
const _settingsKey = 'fh:geo:settings';
const _statusKey = 'fh:geo:status';
const _errorKey = 'fh:geo:error';
const _progressKey = 'fh:geo:progress';
const _countryV4Key = 'fh:geo:country:v4';
const _countryV6Key = 'fh:geo:country:v6';
const _asnV4Key = 'fh:geo:asn:v4';
const _asnV6Key = 'fh:geo:asn:v6';
const _countryV4TempKey = 'fh:geo:country:v4:temp';
const _countryV6TempKey = 'fh:geo:country:v6:temp';
const _asnV4TempKey = 'fh:geo:asn:v4:temp';
const _asnV6TempKey = 'fh:geo:asn:v6:temp';

late RedisService redis;

void main(List<String> arguments) async {
  final parser = ArgParser()
    ..addOption(
      'redis',
      abbr: 'r',
      defaultsTo: 'redis://127.0.0.1:6379',
      help: 'Redis connection string',
    )
    ..addFlag(
      'download',
      abbr: 'd',
      help: 'Download databases from MaxMind',
      defaultsTo: false,
    )
    ..addFlag(
      'load',
      abbr: 'l',
      help: 'Load databases into Redis',
      defaultsTo: false,
    )
    ..addFlag(
      'all',
      abbr: 'a',
      help: 'Download and load (default)',
      defaultsTo: false,
    )
    ..addFlag(
      'status',
      abbr: 's',
      help: 'Show current status and exit',
      defaultsTo: false,
    )
    ..addFlag(
      'quiet',
      abbr: 'q',
      help: 'Quiet mode (less output)',
      defaultsTo: false,
    )
    ..addFlag(
      'help',
      abbr: 'h',
      help: 'Show help',
      negatable: false,
    );

  final ArgResults args;
  try {
    args = parser.parse(arguments);
  } catch (e) {
    print('Error: $e');
    print('');
    _printUsage(parser);
    exit(1);
  }

  if (args['help'] as bool) {
    _printUsage(parser);
    exit(0);
  }

  final quiet = args['quiet'] as bool;
  MmdbParser.debug = !quiet;

  // Connect to Redis
  redis = RedisService(args['redis'] as String);
  try {
    await redis.connect();
    if (!quiet) print('[CLI] Connected to Redis');
  } catch (e) {
    print('[ERROR] Failed to connect to Redis: $e');
    exit(1);
  }

  try {
    // Status check
    if (args['status'] as bool) {
      await _showStatus();
      exit(0);
    }

    // Determine what to do
    final doDownload = args['download'] as bool;
    final doLoad = args['load'] as bool;
    final doAll = args['all'] as bool;

    // If no flags specified, do all
    final runDownload = doDownload || doAll || (!doDownload && !doLoad);
    final runLoad = doLoad || doAll || (!doDownload && !doLoad);

    if (runDownload) {
      if (!quiet) print('\n=== Downloading GeoIP Databases ===');
      final success = await _downloadDatabases(quiet);
      if (!success) {
        print('[ERROR] Download failed');
        exit(1);
      }
    }

    if (runLoad) {
      if (!quiet) print('\n=== Loading GeoIP Databases into Redis ===');
      final success = await _loadDatabases(quiet);
      if (!success) {
        print('[ERROR] Load failed');
        exit(1);
      }
    }

    if (!quiet) print('\n[CLI] GeoIP update completed successfully');
    exit(0);
  } catch (e, st) {
    print('[ERROR] $e');
    if (!quiet) print(st);
    exit(1);
  } finally {
    await redis.close();
  }
}

void _printUsage(ArgParser parser) {
  print('GeoIP Database Update CLI');
  print('');
  print('Usage: dart run bin/geoip_update.dart [options]');
  print('');
  print(parser.usage);
  print('');
  print('Examples:');
  print('  # Full update (download + load)');
  print('  dart run bin/geoip_update.dart');
  print('');
  print('  # Check status');
  print('  dart run bin/geoip_update.dart --status');
  print('');
  print('  # Cron job (weekly, Wednesdays at 3am)');
  print('  0 3 * * 3 cd /path/to/fh-admin && dart run bin/geoip_update.dart -q');
}

Future<void> _showStatus() async {
  final status = await redis.get(_statusKey) ?? 'not_configured';
  final error = await redis.get(_errorKey);
  final settings = await redis.hgetall(_settingsKey);
  final countryV4Count = await redis.zcard(_countryV4Key);
  final countryV6Count = await redis.zcard(_countryV6Key);
  final asnV4Count = await redis.zcard(_asnV4Key);
  final asnV6Count = await redis.zcard(_asnV6Key);

  print('=== GeoIP Database Status ===');
  print('Status: $status');
  if (error != null) print('Error: $error');
  print('Account ID: ${settings['account_id'] ?? '(not set)'}');
  print('License Key: ${(settings['license_key'] ?? '').isNotEmpty ? '(set)' : '(not set)'}');
  print('Last Updated: ${settings['last_updated'] ?? '(never)'}');
  print('Country Version: ${settings['country_version'] ?? '(none)'}');
  print('ASN Version: ${settings['asn_version'] ?? '(none)'}');
  print('');
  print('Entry Counts:');
  print('  Country IPv4: $countryV4Count');
  print('  Country IPv6: $countryV6Count');
  print('  ASN IPv4: $asnV4Count');
  print('  ASN IPv6: $asnV6Count');
  print('  Total: ${countryV4Count + countryV6Count + asnV4Count + asnV6Count}');
}

Future<bool> _downloadDatabases(bool quiet) async {
  final settings = await redis.hgetall(_settingsKey);
  final accountId = settings['account_id'];
  final licenseKey = settings['license_key'];

  if (accountId == null || accountId.isEmpty) {
    print('[ERROR] MaxMind account_id not configured');
    print('        Configure via fh-admin UI: Settings > Global Settings > GeoIP Database');
    return false;
  }
  if (licenseKey == null || licenseKey.isEmpty) {
    print('[ERROR] MaxMind license_key not configured');
    print('        Configure via fh-admin UI: Settings > Global Settings > GeoIP Database');
    return false;
  }

  await redis.set(_statusKey, 'downloading');
  await redis.del(_errorKey);

  final tempDir = await Directory.systemTemp.createTemp('geoip_cli_');
  if (!quiet) print('[CLI] Temp directory: ${tempDir.path}');

  try {
    // Download Country database
    if (!quiet) print('[CLI] Downloading GeoLite2-Country...');
    final countryFile = await _downloadDatabase(accountId, licenseKey, 'GeoLite2-Country', tempDir, quiet);

    // Download ASN database
    if (!quiet) print('[CLI] Downloading GeoLite2-ASN...');
    final asnFile = await _downloadDatabase(accountId, licenseKey, 'GeoLite2-ASN', tempDir, quiet);

    // Store paths in settings
    await redis.hmset(_settingsKey, {
      'country_db_path': countryFile.path,
      'asn_db_path': asnFile.path,
      'download_time': DateTime.now().millisecondsSinceEpoch.toString(),
    });

    await redis.set(_statusKey, 'downloaded');
    if (!quiet) print('[CLI] Download complete');
    return true;
  } catch (e) {
    await redis.set(_statusKey, 'error');
    await redis.set(_errorKey, 'Download failed: $e');
    print('[ERROR] Download failed: $e');
    return false;
  }
}

Future<File> _downloadDatabase(
  String accountId,
  String licenseKey,
  String edition,
  Directory tempDir,
  bool quiet,
) async {
  final url = Uri.parse(
    'https://download.maxmind.com/geoip/databases/$edition/download?suffix=tar.gz',
  );

  final credentials = base64Encode(utf8.encode('$accountId:$licenseKey'));
  final response = await http.get(
    url,
    headers: {'Authorization': 'Basic $credentials'},
  );

  if (response.statusCode != 200) {
    throw Exception('Failed to download $edition: HTTP ${response.statusCode}');
  }

  if (!quiet) print('[CLI] Downloaded ${response.bodyBytes.length} bytes');

  // Extract .mmdb file
  final gzBytes = GZipDecoder().decodeBytes(response.bodyBytes);
  final tarArchive = TarDecoder().decodeBytes(gzBytes);

  for (final file in tarArchive) {
    if (file.name.endsWith('.mmdb')) {
      final mmdbFile = File('${tempDir.path}/$edition.mmdb');
      await mmdbFile.writeAsBytes(file.content as List<int>);
      if (!quiet) print('[CLI] Extracted: ${mmdbFile.path}');
      return mmdbFile;
    }
  }

  throw Exception('No .mmdb file found in $edition archive');
}

Future<bool> _loadDatabases(bool quiet) async {
  final settings = await redis.hgetall(_settingsKey);
  final countryDbPath = settings['country_db_path'];
  final asnDbPath = settings['asn_db_path'];

  if (countryDbPath == null || asnDbPath == null) {
    print('[ERROR] Databases not downloaded. Run with --download first.');
    return false;
  }

  if (!File(countryDbPath).existsSync()) {
    print('[ERROR] Country database file not found: $countryDbPath');
    return false;
  }
  if (!File(asnDbPath).existsSync()) {
    print('[ERROR] ASN database file not found: $asnDbPath');
    return false;
  }

  await redis.set(_statusKey, 'loading');
  await redis.del(_errorKey);
  await redis.setJson(_progressKey, {
    'phase': 'starting',
    'current_db': '',
    'entries_loaded': 0,
    'started_at': DateTime.now().millisecondsSinceEpoch,
  });

  // Clear stale temp keys
  await redis.del(_countryV4TempKey);
  await redis.del(_countryV6TempKey);
  await redis.del(_asnV4TempKey);
  await redis.del(_asnV6TempKey);

  try {
    final startTime = DateTime.now();

    // Load Country database into temp keys
    if (!quiet) print('[CLI] Loading Country database...');
    await _updateProgress('loading', 'country', 0);
    final countryStats = await _parseAndLoad(countryDbPath, 'country', _countryV4TempKey, _countryV6TempKey, quiet);

    // Load ASN database into temp keys
    if (!quiet) print('[CLI] Loading ASN database...');
    await _updateProgress('loading', 'asn', 0);
    final asnStats = await _parseAndLoad(asnDbPath, 'asn', _asnV4TempKey, _asnV6TempKey, quiet);

    // Atomic swap
    if (!quiet) print('[CLI] Performing atomic swap...');
    await _updateProgress('swapping', '', 0);
    await redis.rename(_countryV4TempKey, _countryV4Key);
    await redis.rename(_countryV6TempKey, _countryV6Key);
    await redis.rename(_asnV4TempKey, _asnV4Key);
    await redis.rename(_asnV6TempKey, _asnV6Key);

    // Update metadata
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await redis.hmset(_settingsKey, {
      'last_updated': now.toString(),
      'country_version': 'GeoLite2-Country (loaded $now)',
      'asn_version': 'GeoLite2-ASN (loaded $now)',
    });

    await redis.set(_statusKey, 'ready');
    await _updateProgress('complete', '', countryStats['total']! + asnStats['total']!);

    final elapsed = DateTime.now().difference(startTime);
    if (!quiet) {
      print('[CLI] Load complete in ${elapsed.inMinutes}m ${elapsed.inSeconds % 60}s');
      print('[CLI] Country: ${countryStats['v4']} IPv4, ${countryStats['v6']} IPv6');
      print('[CLI] ASN: ${asnStats['v4']} IPv4, ${asnStats['v6']} IPv6');
      print('[CLI] Total: ${countryStats['total']! + asnStats['total']!} entries');
    }

    return true;
  } catch (e) {
    await redis.set(_statusKey, 'error');
    await redis.set(_errorKey, 'Load failed: $e');
    await redis.del(_countryV4TempKey);
    await redis.del(_countryV6TempKey);
    await redis.del(_asnV4TempKey);
    await redis.del(_asnV6TempKey);
    print('[ERROR] Load failed: $e');
    return false;
  }
}

Future<void> _updateProgress(String phase, String currentDb, int entriesLoaded) async {
  await redis.setJson(_progressKey, {
    'phase': phase,
    'current_db': currentDb,
    'entries_loaded': entriesLoaded,
    'updated_at': DateTime.now().millisecondsSinceEpoch,
  });
}

Future<Map<String, int>> _parseAndLoad(
  String dbPath,
  String dbType,
  String v4Key,
  String v6Key,
  bool quiet,
) async {
  final bytes = await File(dbPath).readAsBytes();
  final parser = MmdbParser(Uint8List.fromList(bytes));

  int v4Count = 0;
  int v6Count = 0;
  int totalCount = 0;

  await for (final entry in parser.iterateEntries(dbType)) {
    final member = '${entry.startIp}:${entry.endIp}:${entry.code}';
    final key = entry.version == 4 ? v4Key : v6Key;

    await redis.zadd(key, entry.endIp.toDouble(), member);

    if (entry.version == 4) {
      v4Count++;
    } else {
      v6Count++;
    }

    totalCount++;
    if (totalCount % 50000 == 0) {
      await _updateProgress('loading', dbType, totalCount);
      if (!quiet && totalCount % 500000 == 0) {
        print('[CLI] Progress: $totalCount entries loaded');
      }
    }
  }

  await _updateProgress('loading', dbType, totalCount);
  return {'v4': v4Count, 'v6': v6Count, 'total': v4Count + v6Count};
}
