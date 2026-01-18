#!/usr/bin/env dart
/// CRS Pre-seed CLI
///
/// Standalone script for pre-seeding OWASP CRS rules into Redis during Docker build.
/// Downloads CRS from GitHub, parses the rules, and stores them in Redis.
///
/// Usage:
///   dart run bin/seed_crs.dart [options]
///
/// Options:
///   -r, --redis         Redis connection string (default: redis://127.0.0.1:6379)
///   -v, --version       CRS version to download (default: v4.7.0)
///   -s, --status        Show current CRS status and exit
///   -q, --quiet         Quiet mode (less output)
///   -h, --help          Show help
///
/// Examples:
///   # Seed CRS rules (download + parse + load)
///   dart run bin/seed_crs.dart
///
///   # Seed specific version
///   dart run bin/seed_crs.dart --version=v4.6.0
///
///   # Check status
///   dart run bin/seed_crs.dart --status

import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:http/http.dart' as http;
import 'package:archive/archive.dart';

import '../server/redis_service.dart';
import '../server/crs_parser.dart';

// Redis key constants (must match crs_handlers.dart)
const _settingsKey = 'fh:crs:settings';
const _statusKey = 'fh:crs:status';
const _errorKey = 'fh:crs:error';
const _progressKey = 'fh:crs:progress';
const _categoriesKey = 'fh:crs:categories';
const _rulesPrefix = 'fh:crs:rules:';
const _categoryPrefix = 'fh:crs:category:';

// Temporary keys for atomic reload
const _rulesTempPrefix = 'fh:crs:rules:temp:';
const _categoryTempPrefix = 'fh:crs:category:temp:';

// GitHub CRS repo
const _githubApiBase = 'https://api.github.com/repos/coreruleset/coreruleset';

// Default CRS version to use
const _defaultVersion = 'v4.7.0';

late RedisService redis;

void main(List<String> arguments) async {
  final parser = ArgParser()
    ..addOption(
      'redis',
      abbr: 'r',
      defaultsTo: 'redis://127.0.0.1:6379',
      help: 'Redis connection string',
    )
    ..addOption(
      'version',
      abbr: 'v',
      defaultsTo: _defaultVersion,
      help: 'CRS version to download (e.g., v4.7.0)',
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
      'force',
      abbr: 'f',
      help: 'Force re-seed even if CRS is already loaded',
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
  final version = args['version'] as String;

  // Connect to Redis
  redis = RedisService(args['redis'] as String);
  try {
    await redis.connect();
    if (!quiet) print('[CRS Seed] Connected to Redis');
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

    // Check if CRS is already loaded
    final force = args['force'] as bool;
    final existingStatus = await redis.get(_statusKey);
    if (existingStatus == 'ready' && !force) {
      final settings = await redis.hgetall(_settingsKey);
      final existingVersion = settings['version'] ?? '';
      if (!quiet) {
        print('[CRS Seed] CRS already loaded (version: $existingVersion)');
        print('[CRS Seed] Skipping seeding (use --force to override)');
      }
      exit(0);
    }

    // Seed CRS rules
    if (!quiet) print('[CRS Seed] Starting CRS pre-seed (version: $version)');

    // Download
    if (!quiet) print('\n=== Downloading CRS from GitHub ===');
    final rulesPath = await _downloadCrs(version, quiet);
    if (rulesPath == null) {
      print('[ERROR] Download failed');
      exit(1);
    }

    // Load
    if (!quiet) print('\n=== Loading CRS rules into Redis ===');
    final success = await _loadCrs(rulesPath, version, quiet);
    if (!success) {
      print('[ERROR] Load failed');
      exit(1);
    }

    if (!quiet) print('\n[CRS Seed] CRS pre-seed completed successfully');
    exit(0);
  } catch (e, st) {
    print('[ERROR] $e');
    if (!quiet) print(st);
    await redis.set(_statusKey, 'error');
    await redis.set(_errorKey, 'Seed failed: $e');
    exit(1);
  } finally {
    await redis.close();
  }
}

void _printUsage(ArgParser parser) {
  print('CRS Pre-seed CLI');
  print('');
  print('Pre-seeds OWASP CRS rules into Redis during Docker build.');
  print('');
  print('Usage: dart run bin/seed_crs.dart [options]');
  print('');
  print(parser.usage);
  print('');
  print('Examples:');
  print('  # Seed CRS rules with default version ($_defaultVersion)');
  print('  dart run bin/seed_crs.dart');
  print('');
  print('  # Seed specific version');
  print('  dart run bin/seed_crs.dart --version=v4.6.0');
  print('');
  print('  # Check status');
  print('  dart run bin/seed_crs.dart --status');
}

Future<void> _showStatus() async {
  final status = await redis.get(_statusKey) ?? 'not_configured';
  final error = await redis.get(_errorKey);
  final settings = await redis.hgetall(_settingsKey);

  // Get per-category rule counts
  final categories = await redis.smembers(_categoriesKey);
  var totalRules = 0;
  final categoryCounts = <String, int>{};

  for (final cat in categories) {
    final count = await redis.hlen('$_rulesPrefix$cat');
    categoryCounts[cat] = count;
    totalRules += count;
  }

  print('=== CRS Status ===');
  print('Status: $status');
  if (error != null) print('Error: $error');
  print('Version: ${settings['version'] ?? '(not loaded)'}');
  print('Loaded At: ${settings['loaded_at'] ?? '(never)'}');
  print('Total Rules: $totalRules');
  print('');
  if (categoryCounts.isNotEmpty) {
    print('Rules by Category:');
    for (final entry in categoryCounts.entries) {
      print('  ${entry.key}: ${entry.value}');
    }
  }
}

/// Check if a rule ID is an internal CRS meta-rule
bool _isMetaRule(String ruleId) {
  return ruleId.startsWith('901') ||
      ruleId.startsWith('949') ||
      ruleId.startsWith('959') ||
      ruleId.startsWith('980');
}

Future<String?> _downloadCrs(String version, bool quiet) async {
  await redis.set(_statusKey, 'downloading');
  await redis.del(_errorKey);

  await redis.setJson(_progressKey, {
    'phase': 'downloading',
    'version': version,
    'started_at': DateTime.now().millisecondsSinceEpoch,
  });

  // Create temp directory
  final tempDir = await Directory.systemTemp.createTemp('crs_seed_');
  if (!quiet) print('[CRS Seed] Temp directory: ${tempDir.path}');

  try {
    // Download the release tarball
    final tarballUrl = '$_githubApiBase/tarball/$version';
    if (!quiet) print('[CRS Seed] Downloading from: $tarballUrl');

    final response = await http.get(
      Uri.parse(tarballUrl),
      headers: {'Accept': 'application/vnd.github.v3+json'},
    );

    if (response.statusCode != 200) {
      throw Exception('Failed to download CRS: HTTP ${response.statusCode}');
    }

    if (!quiet) print('[CRS Seed] Downloaded ${response.bodyBytes.length} bytes');

    // Decompress and extract
    final gzBytes = GZipDecoder().decodeBytes(response.bodyBytes);
    final tarArchive = TarDecoder().decodeBytes(gzBytes);

    // Extract .conf files from rules/ directory
    final rulesDir = Directory('${tempDir.path}/rules');
    await rulesDir.create(recursive: true);

    var confCount = 0;
    var dataCount = 0;
    for (final file in tarArchive) {
      if (file.isFile && file.name.contains('/rules/')) {
        final filename = file.name.split('/').last;
        if (file.name.endsWith('.conf')) {
          final outFile = File('${rulesDir.path}/$filename');
          await outFile.writeAsBytes(file.content as List<int>);
          confCount++;
        } else if (file.name.endsWith('.data')) {
          // Also extract .data files for @pmFromFile expansion
          final outFile = File('${rulesDir.path}/$filename');
          await outFile.writeAsBytes(file.content as List<int>);
          dataCount++;
        }
      }
    }

    if (!quiet) print('[CRS Seed] Extracted $confCount .conf files and $dataCount .data files');

    // Store paths in settings
    await redis.hmset(_settingsKey, {
      'download_path': rulesDir.path,
      'version': version,
      'download_time': DateTime.now().millisecondsSinceEpoch.toString(),
    });

    await redis.set(_statusKey, 'downloaded');
    return rulesDir.path;
  } catch (e) {
    await redis.set(_statusKey, 'error');
    await redis.set(_errorKey, 'Download failed: $e');
    // Clean up temp dir on failure
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
    print('[ERROR] Download failed: $e');
    return null;
  }
}

Future<bool> _loadCrs(String rulesPath, String version, bool quiet) async {
  final rulesDir = Directory(rulesPath);
  if (!rulesDir.existsSync()) {
    print('[ERROR] Rules directory not found: $rulesPath');
    return false;
  }

  await redis.set(_statusKey, 'loading');
  await redis.del(_errorKey);

  await redis.setJson(_progressKey, {
    'phase': 'parsing',
    'files_processed': 0,
    'rules_loaded': 0,
    'started_at': DateTime.now().millisecondsSinceEpoch,
  });

  try {
    final startTime = DateTime.now();

    // Parse all .conf files
    final parser = CrsParser();
    // Set data files directory for @pmFromFile expansion
    parser.dataFilesDir = rulesPath;

    final files = await rulesDir
        .list()
        .where((f) => f.path.endsWith('.conf'))
        .toList();

    if (!quiet) print('[CRS Seed] Parsing ${files.length} files...');

    final fileContents = <String, String>{};
    for (final file in files) {
      final content = await File(file.path).readAsString();
      fileContents[file.path.split('/').last] = content;
    }

    // Parse all files
    final rules = parser.parseFiles(fileContents);
    final stats = parser.getStats();

    if (!quiet) {
      print('[CRS Seed] Parsed ${stats['parsed']} rules (skipped ${stats['skipped']})');
      // Show any warnings (e.g., missing .data files)
      final warnings = stats['warnings'] as List<dynamic>?;
      if (warnings != null && warnings.isNotEmpty) {
        print('[CRS Seed] Warnings:');
        for (final warning in warnings.take(10)) {
          print('  - $warning');
        }
        if (warnings.length > 10) {
          print('  ... and ${warnings.length - 10} more warnings');
        }
      }
      // Show data file cache stats
      if (parser.dataFilesExpandedCount > 0) {
        print('[CRS Seed] Expanded ${parser.dataFilesExpandedCount} @pmFromFile references');
      }
    }

    await redis.setJson(_progressKey, {
      'phase': 'loading',
      'files_processed': files.length,
      'rules_parsed': stats['parsed'],
      'rules_skipped': stats['skipped'],
    });

    // Clear old temp keys
    final tempKeys = await redis.scan('$_rulesTempPrefix*');
    for (final key in tempKeys) {
      await redis.del(key);
    }
    final tempCatKeys = await redis.scan('$_categoryTempPrefix*');
    for (final key in tempCatKeys) {
      await redis.del(key);
    }

    // Group rules by category and store in temp keys
    // Filter out CRS meta-rules (initialization, scoring, correlation)
    final rulesByCategory = <String, List<ParsedRule>>{};
    var metaRulesSkipped = 0;
    for (final rule in rules) {
      // Skip internal meta-rules
      if (_isMetaRule(rule.id)) {
        metaRulesSkipped++;
        continue;
      }
      rulesByCategory.putIfAbsent(rule.category, () => []);
      rulesByCategory[rule.category]!.add(rule);
    }

    if (!quiet && metaRulesSkipped > 0) {
      print('[CRS Seed] Filtered $metaRulesSkipped meta-rules (901/949/959/980 prefixes)');
    }

    // Store rules in temp keys
    const tempCategoriesKey = 'fh:crs:categories:temp';
    await redis.del(tempCategoriesKey);

    // Global phase counts
    var globalPhase1Count = 0;
    var globalPhase2Count = 0;
    var globalPhase3Count = 0;
    var globalPhase4Count = 0;

    for (final entry in rulesByCategory.entries) {
      final category = entry.key;
      final categoryRules = entry.value;

      // Add to temp categories set
      await redis.sadd(tempCategoriesKey, category);

      // Calculate tier, paranoia level, and phase counts
      var essentialCount = 0;
      var balancedCount = 0;
      var comprehensiveCount = 0;
      var pl1Count = 0;
      var pl2Count = 0;
      var pl3Count = 0;
      var pl4Count = 0;
      var phase1Count = 0;
      var phase2Count = 0;
      var phase3Count = 0;
      var phase4Count = 0;

      for (final rule in categoryRules) {
        // Count by tier
        switch (rule.performanceTier) {
          case 'essential':
            essentialCount++;
            break;
          case 'balanced':
            balancedCount++;
            break;
          case 'comprehensive':
            comprehensiveCount++;
            break;
        }
        // Count by paranoia level
        switch (rule.paranoiaLevel) {
          case 1:
            pl1Count++;
            break;
          case 2:
            pl2Count++;
            break;
          case 3:
            pl3Count++;
            break;
          case 4:
            pl4Count++;
            break;
        }
        // Count by phase
        switch (rule.phase) {
          case 1:
            phase1Count++;
            break;
          case 2:
            phase2Count++;
            break;
          case 3:
            phase3Count++;
            break;
          case 4:
            phase4Count++;
            break;
        }
      }

      // Accumulate to global phase counts
      globalPhase1Count += phase1Count;
      globalPhase2Count += phase2Count;
      globalPhase3Count += phase3Count;
      globalPhase4Count += phase4Count;

      // Store category metadata
      final catInfo = crsCategories[category] ?? CrsCategory(
        id: category,
        name: category,
        description: 'Rules in category $category',
        ruleCount: categoryRules.length,
      );
      await redis.hmset('$_categoryTempPrefix$category', {
        'name': catInfo.name,
        'description': catInfo.description,
        'rule_count': categoryRules.length.toString(),
        // Tier counts
        'essential_count': essentialCount.toString(),
        'balanced_count': balancedCount.toString(),
        'comprehensive_count': comprehensiveCount.toString(),
        // Paranoia level counts
        'pl1_count': pl1Count.toString(),
        'pl2_count': pl2Count.toString(),
        'pl3_count': pl3Count.toString(),
        'pl4_count': pl4Count.toString(),
        // Phase counts
        'phase1_count': phase1Count.toString(),
        'phase2_count': phase2Count.toString(),
        'phase3_count': phase3Count.toString(),
        'phase4_count': phase4Count.toString(),
      });

      // Store rules as JSON in hash
      for (final rule in categoryRules) {
        await redis.hset(
          '$_rulesTempPrefix$category',
          rule.id,
          jsonEncode(rule.toJson()),
        );
      }

      if (!quiet) {
        print('[CRS Seed] Loaded category: $category (${categoryRules.length} rules)');
      }
    }

    // ATOMIC SWAP: Rename temp keys to production
    await redis.setJson(_progressKey, {'phase': 'swapping'});

    // Delete old production keys
    final oldCats = await redis.smembers(_categoriesKey);
    for (final cat in oldCats) {
      await redis.del('$_rulesPrefix$cat');
      await redis.del('$_categoryPrefix$cat');
    }
    await redis.del(_categoriesKey);

    // Rename temp keys to production
    await redis.rename(tempCategoriesKey, _categoriesKey);
    for (final cat in rulesByCategory.keys) {
      await redis.rename('$_rulesTempPrefix$cat', '$_rulesPrefix$cat');
      await redis.rename('$_categoryTempPrefix$cat', '$_categoryPrefix$cat');
    }

    // Update metadata
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await redis.hmset(_settingsKey, {
      'loaded_at': now.toString(),
      'rule_count': rules.length.toString(),
      'version': version,
      'seeded': 'true', // Mark as pre-seeded
    });

    // Store global phase counts
    await redis.set('fh:crs:stats:phase1_count', globalPhase1Count.toString());
    await redis.set('fh:crs:stats:phase2_count', globalPhase2Count.toString());
    await redis.set('fh:crs:stats:phase3_count', globalPhase3Count.toString());
    await redis.set('fh:crs:stats:phase4_count', globalPhase4Count.toString());

    await redis.set(_statusKey, 'ready');
    await redis.setJson(_progressKey, {
      'phase': 'complete',
      'rules_loaded': rules.length - metaRulesSkipped,
      'categories': rulesByCategory.keys.toList(),
    });

    final elapsed = DateTime.now().difference(startTime);
    final totalRules = rules.length - metaRulesSkipped;

    if (!quiet) {
      print('[CRS Seed] Complete in ${elapsed.inSeconds}s');
      print('[CRS Seed] Total rules: $totalRules across ${rulesByCategory.length} categories');
    }

    return true;
  } catch (e) {
    await redis.set(_statusKey, 'error');
    await redis.set(_errorKey, 'Load failed: $e');
    print('[ERROR] Load failed: $e');
    return false;
  }
}
