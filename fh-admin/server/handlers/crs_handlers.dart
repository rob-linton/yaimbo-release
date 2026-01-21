import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:http/http.dart' as http;
import 'package:archive/archive.dart';

import '../auth_service.dart';
import '../redis_service.dart';
import '../middleware/auth_middleware.dart';
import '../crs_parser.dart';

/// Handlers for OWASP CRS (Core Rule Set) management.
///
/// Global endpoints (super-admin only):
/// - GET /api/crs/releases - List CRS versions from GitHub
/// - GET /api/crs/settings - Get CRS settings
/// - GET /api/crs/status - Get status and rule counts
/// - GET /api/crs/progress - Get loading progress
/// - POST /api/crs/download - Download from GitHub
/// - POST /api/crs/load - Parse and load into Redis
///
/// Per-tenant endpoints:
/// - GET /api/tenants/{id}/crs - Get tenant CRS config
/// - PUT /api/tenants/{id}/crs - Update mode, paranoia level
/// - PUT /api/tenants/{id}/crs/categories/{cat} - Toggle category
/// - POST /api/tenants/{id}/crs/exclusions - Add rule exclusion
/// - DELETE /api/tenants/{id}/crs/exclusions/{ruleId} - Remove exclusion
/// - POST /api/tenants/{id}/crs/inclusions - Add rule inclusion (overrides tier filtering)
/// - DELETE /api/tenants/{id}/crs/inclusions/{ruleId} - Remove inclusion
/// - POST /api/tenants/{id}/crs/whitelist - Add path whitelist
/// - DELETE /api/tenants/{id}/crs/whitelist/{path} - Remove whitelist
/// - GET /api/tenants/{id}/crs/recent-blocks - Get recent blocks
/// - GET /api/tenants/{id}/crs/auto-block - Get auto-block configuration
/// - PUT /api/tenants/{id}/crs/auto-block - Update auto-block configuration
/// - POST /api/tenants/{id}/crs/auto-block/reset - Reset CRS block counts
class CrsHandlers {
  final RedisService redisService;
  final AuthService authService;

  CrsHandlers({
    required this.redisService,
    required this.authService,
  });

  // Redis key constants
  static const _settingsKey = 'fh:crs:settings';
  static const _statusKey = 'fh:crs:status';
  static const _errorKey = 'fh:crs:error';
  static const _progressKey = 'fh:crs:progress';
  static const _categoriesKey = 'fh:crs:categories';
  static const _rulesPrefix = 'fh:crs:rules:';
  static const _categoryPrefix = 'fh:crs:category:';

  // Temporary keys for atomic reload
  static const _rulesTempPrefix = 'fh:crs:rules:temp:';
  static const _categoryTempPrefix = 'fh:crs:category:temp:';

  // GitHub CRS repo
  static const _githubApiBase = 'https://api.github.com/repos/coreruleset/coreruleset';

  /// Add an entry to the tenant's audit log for CRS changes
  Future<void> _auditLog(
    Request request,
    String tenantId,
    String action,
    Map<String, dynamic> details,
  ) async {
    // Get actor info from session
    final session = request.context['session'] as AuthSession?;
    String? actor;
    if (session != null) {
      if (session.isApiKeySession && session.apiKeyId != null) {
        actor = session.apiKeyId;
      } else {
        actor = session.isSuperAdmin ? 'super_admin' : session.tenantId;
      }
    }

    final entry = {
      'action': 'crs_$action',
      'timestamp': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      'actor': actor,
      ...details,
    };
    await redisService.lpush('fh:tenant:$tenantId:audit', jsonEncode(entry));
    await redisService.ltrim('fh:tenant:$tenantId:audit', 0, 99);
  }

  /// Initialize CRS state on server startup
  Future<void> initialize() async {
    final status = await redisService.get(_statusKey);

    if (status == 'loading' || status == 'downloading') {
      // ignore: avoid_print
      print('[CRS] Resetting stale "$status" state from previous session');

      // Clean up temp keys
      final tempKeys = await redisService.scan('fh:crs:*:temp:*');
      for (final key in tempKeys) {
        await redisService.del(key);
      }
      await redisService.del(_progressKey);

      // Check if we have existing rules loaded
      final ruleCount = await _getTotalRuleCount();
      if (ruleCount > 0) {
        await redisService.set(_statusKey, 'ready');
        // ignore: avoid_print
        print('[CRS] Reset to "ready" (existing data found: $ruleCount rules)');
      } else {
        await redisService.set(_statusKey, 'not_configured');
        // ignore: avoid_print
        print('[CRS] Reset to "not_configured" (no rules loaded)');
      }
    }
  }

  /// Get total rule count across all categories
  Future<int> _getTotalRuleCount() async {
    final categories = await redisService.smembers(_categoriesKey);
    var total = 0;
    for (final cat in categories) {
      final count = await redisService.hlen('$_rulesPrefix$cat');
      total += count;
    }
    return total;
  }

  /// Check if a rule ID is an internal CRS meta-rule (not attack detection)
  ///
  /// Meta-rules are internal CRS machinery for initialization, anomaly scoring,
  /// and correlation. They have confusing descriptions like "Inbound Anomaly
  /// Score Exceeded" and should not be shown to end users.
  ///
  /// Filtered prefixes:
  /// - 901: Initialization, config validation, defaults
  /// - 949: Inbound anomaly scoring & blocking evaluation
  /// - 959: Outbound anomaly scoring & blocking evaluation
  /// - 980: Correlation, reporting, logging
  static bool _isMetaRule(String ruleId) {
    return ruleId.startsWith('901') ||
        ruleId.startsWith('949') ||
        ruleId.startsWith('959') ||
        ruleId.startsWith('980');
  }

  // ==================== Global Endpoints (Super-Admin Only) ====================

  /// GET /api/crs/releases - List available CRS versions from GitHub
  Future<Response> getReleases(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      final response = await http.get(
        Uri.parse('$_githubApiBase/releases'),
        headers: {'Accept': 'application/vnd.github.v3+json'},
      );

      if (response.statusCode != 200) {
        return Response(500,
            body: jsonEncode({'error': 'Failed to fetch releases from GitHub'}),
            headers: {'content-type': 'application/json'});
      }

      final releases = jsonDecode(response.body) as List;
      final versions = releases.map((r) => {
            'tag': r['tag_name'],
            'name': r['name'],
            'published_at': r['published_at'],
            'prerelease': r['prerelease'],
          }).toList();

      return Response.ok(
        jsonEncode({'releases': versions}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({'error': 'Failed to fetch releases: $e'}),
          headers: {'content-type': 'application/json'});
    }
  }

  /// GET /api/crs/settings - Get CRS settings
  Future<Response> getSettings(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    final settings = await redisService.hgetall(_settingsKey);

    return Response.ok(
      jsonEncode({
        'version': settings['version'] ?? '',
        'loaded_at': settings['loaded_at'],
        'rule_count': int.tryParse(settings['rule_count'] ?? '0') ?? 0,
        'download_path': settings['download_path'],
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/crs/status - Get database status and rule counts
  Future<Response> getStatus(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    final status = await redisService.get(_statusKey) ?? 'not_configured';
    final error = await redisService.get(_errorKey);
    final settings = await redisService.hgetall(_settingsKey);

    // Get per-category rule counts
    final categories = await redisService.smembers(_categoriesKey);
    final categoryCounts = <String, int>{};
    var totalRules = 0;

    for (final cat in categories) {
      final count = await redisService.hlen('$_rulesPrefix$cat');
      categoryCounts[cat] = count;
      totalRules += count;
    }

    return Response.ok(
      jsonEncode({
        'status': status,
        'error': error,
        'version': settings['version'],
        'loaded_at': settings['loaded_at'],
        'total_rules': totalRules,
        'categories': categoryCounts,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/crs/progress - Get loading progress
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

  /// POST /api/crs/download - Download CRS from GitHub
  Future<Response> downloadCrs(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final version = json['version'] as String? ?? 'v4.0.0';

      await redisService.set(_statusKey, 'downloading');
      await redisService.del(_errorKey);

      await redisService.setJson(_progressKey, {
        'phase': 'downloading',
        'version': version,
        'started_at': DateTime.now().millisecondsSinceEpoch,
      });

      // Create temp directory
      final tempDir = await Directory.systemTemp.createTemp('crs_');

      try {
        // Download the release tarball
        final tarballUrl = '$_githubApiBase/tarball/$version';
        final response = await http.get(
          Uri.parse(tarballUrl),
          headers: {'Accept': 'application/vnd.github.v3+json'},
        );

        if (response.statusCode != 200) {
          throw Exception('Failed to download CRS: HTTP ${response.statusCode}');
        }

        // Save and extract
        final tarGzFile = File('${tempDir.path}/crs.tar.gz');
        await tarGzFile.writeAsBytes(response.bodyBytes);

        final gzBytes = GZipDecoder().decodeBytes(response.bodyBytes);
        final tarArchive = TarDecoder().decodeBytes(gzBytes);

        // Extract .conf files from rules/ directory
        final rulesDir = Directory('${tempDir.path}/rules');
        await rulesDir.create(recursive: true);

        String? rootDir;
        for (final file in tarArchive) {
          if (file.isFile && file.name.contains('/rules/') && file.name.endsWith('.conf')) {
            // Find the root directory name (first path component)
            rootDir ??= file.name.split('/').first;

            final filename = file.name.split('/').last;
            final outFile = File('${rulesDir.path}/$filename');
            await outFile.writeAsBytes(file.content as List<int>);
          }
        }

        // Store paths in settings
        await redisService.hmset(_settingsKey, {
          'download_path': rulesDir.path,
          'version': version,
          'download_time': DateTime.now().millisecondsSinceEpoch.toString(),
        });

        await redisService.set(_statusKey, 'downloaded');
        await redisService.setJson(_progressKey, {
          'phase': 'downloaded',
          'version': version,
          'path': rulesDir.path,
        });

        // List downloaded files
        final files = await rulesDir.list().where((f) => f.path.endsWith('.conf')).toList();

        return Response.ok(
          jsonEncode({
            'downloaded': true,
            'version': version,
            'path': rulesDir.path,
            'files': files.length,
          }),
          headers: {'content-type': 'application/json'},
        );
      } catch (e) {
        await redisService.set(_statusKey, 'error');
        await redisService.set(_errorKey, 'Download failed: $e');
        // Clean up temp dir on failure
        try {
          await tempDir.delete(recursive: true);
        } catch (_) {}
        rethrow;
      }
    } catch (e) {
      return Response(500,
          body: jsonEncode({'error': 'Download failed: $e'}),
          headers: {'content-type': 'application/json'});
    }
  }

  /// POST /api/crs/load - Parse and load CRS rules into Redis
  Future<Response> loadCrs(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      final settings = await redisService.hgetall(_settingsKey);
      final downloadPath = settings['download_path'];
      final version = settings['version'] ?? 'unknown';

      if (downloadPath == null) {
        return Response(400,
            body: jsonEncode({
              'error': 'CRS not downloaded',
              'details': 'Please download CRS first'
            }),
            headers: {'content-type': 'application/json'});
      }

      final rulesDir = Directory(downloadPath);
      if (!rulesDir.existsSync()) {
        return Response(400,
            body: jsonEncode({
              'error': 'Download directory not found',
              'path': downloadPath
            }),
            headers: {'content-type': 'application/json'});
      }

      await redisService.set(_statusKey, 'loading');
      await redisService.del(_errorKey);

      await redisService.setJson(_progressKey, {
        'phase': 'parsing',
        'files_processed': 0,
        'rules_loaded': 0,
        'started_at': DateTime.now().millisecondsSinceEpoch,
      });

      // Parse all .conf files
      final parser = CrsParser();
      final files = await rulesDir
          .list()
          .where((f) => f.path.endsWith('.conf'))
          .toList();

      final fileContents = <String, String>{};
      for (final file in files) {
        final content = await File(file.path).readAsString();
        fileContents[file.path.split('/').last] = content;
      }

      // Parse all files
      final rules = parser.parseFiles(fileContents);
      final stats = parser.getStats();

      await redisService.setJson(_progressKey, {
        'phase': 'loading',
        'files_processed': files.length,
        'rules_parsed': stats['parsed'],
        'rules_skipped': stats['skipped'],
      });

      // Clear old temp keys
      final tempKeys = await redisService.scan('$_rulesTempPrefix*');
      for (final key in tempKeys) {
        await redisService.del(key);
      }
      final tempCatKeys = await redisService.scan('$_categoryTempPrefix*');
      for (final key in tempCatKeys) {
        await redisService.del(key);
      }

      // Group rules by category and store in temp keys
      // Filter out CRS meta-rules (initialization, scoring, correlation)
      final rulesByCategory = <String, List<ParsedRule>>{};
      var metaRulesSkipped = 0;
      for (final rule in rules) {
        // Skip internal meta-rules - they confuse users and aren't attack detection
        if (_isMetaRule(rule.id)) {
          metaRulesSkipped++;
          continue;
        }
        rulesByCategory.putIfAbsent(rule.category, () => []);
        rulesByCategory[rule.category]!.add(rule);
      }

      // Log how many meta-rules were filtered
      if (metaRulesSkipped > 0) {
        // ignore: avoid_print
        print('[CRS Loader] Filtered $metaRulesSkipped meta-rules (901/949/959/980 prefixes)');
      }

      // Store rules in temp keys
      final tempCategoriesKey = 'fh:crs:categories:temp';
      await redisService.del(tempCategoriesKey);

      // Global phase counts
      var globalPhase1Count = 0;
      var globalPhase2Count = 0;
      var globalPhase3Count = 0;
      var globalPhase4Count = 0;

      for (final entry in rulesByCategory.entries) {
        final category = entry.key;
        final categoryRules = entry.value;

        // Add to temp categories set
        await redisService.sadd(tempCategoriesKey, category);

        // Calculate tier, paranoia level, and phase counts for this category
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

        // Store category metadata with tier and paranoia counts
        final catInfo = crsCategories[category] ?? CrsCategory(
          id: category,
          name: category,
          description: 'Rules in category $category',
          ruleCount: categoryRules.length,
        );
        await redisService.hmset('$_categoryTempPrefix$category', {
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
          await redisService.hset(
            '$_rulesTempPrefix$category',
            rule.id,
            jsonEncode(rule.toJson()),
          );
        }

        await redisService.setJson(_progressKey, {
          'phase': 'loading',
          'current_category': category,
          'rules_loaded': rules.indexOf(categoryRules.last) + 1,
          'total_rules': rules.length,
        });
      }

      // ATOMIC SWAP: Rename temp keys to production
      await redisService.setJson(_progressKey, {'phase': 'swapping'});

      // Delete old production keys
      final oldCats = await redisService.smembers(_categoriesKey);
      for (final cat in oldCats) {
        await redisService.del('$_rulesPrefix$cat');
        await redisService.del('$_categoryPrefix$cat');
      }
      await redisService.del(_categoriesKey);

      // Rename temp keys to production
      await redisService.rename(tempCategoriesKey, _categoriesKey);
      for (final cat in rulesByCategory.keys) {
        await redisService.rename('$_rulesTempPrefix$cat', '$_rulesPrefix$cat');
        await redisService.rename('$_categoryTempPrefix$cat', '$_categoryPrefix$cat');
      }

      // Update metadata
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await redisService.hmset(_settingsKey, {
        'loaded_at': now.toString(),
        'rule_count': rules.length.toString(),
        'version': version,
      });

      // Store global phase counts for tenant config display
      await redisService.set('fh:crs:stats:phase1_count', globalPhase1Count.toString());
      await redisService.set('fh:crs:stats:phase2_count', globalPhase2Count.toString());
      await redisService.set('fh:crs:stats:phase3_count', globalPhase3Count.toString());
      await redisService.set('fh:crs:stats:phase4_count', globalPhase4Count.toString());

      await redisService.set(_statusKey, 'ready');
      await redisService.setJson(_progressKey, {
        'phase': 'complete',
        'rules_loaded': rules.length,
        'categories': rulesByCategory.keys.toList(),
      });

      // Notify fh-client to reload CRS rules
      await redisService.publish('fh:routes:updates', jsonEncode({
        'action': 'crs_rules_reloaded',
      }));

      return Response.ok(
        jsonEncode({
          'loaded': true,
          'version': version,
          'rules': rules.length,
          'categories': rulesByCategory.map((k, v) => MapEntry(k, v.length)),
          'stats': stats,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      await redisService.set(_statusKey, 'error');
      await redisService.set(_errorKey, 'Load failed: $e');
      return Response(500,
          body: jsonEncode({'error': 'Load failed: $e'}),
          headers: {'content-type': 'application/json'});
    }
  }

  // ==================== Per-Tenant Endpoints ====================

  /// GET /api/tenants/{id}/crs - Get tenant CRS config
  Future<Response> getTenantConfig(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    // Get tenant CRS settings
    final enabled = await redisService.get('fh:tenant:$id:crs:enabled') == 'true';
    final mode = await redisService.get('fh:tenant:$id:crs:mode') ?? 'warn';
    final paranoiaLevel = int.tryParse(
        await redisService.get('fh:tenant:$id:crs:paranoia_level') ?? '1') ?? 1;
    final performanceTier = await redisService.get('fh:tenant:$id:crs:performance_tier') ?? 'balanced';
    final anomalyThreshold = int.tryParse(
        await redisService.get('fh:tenant:$id:crs:anomaly_threshold') ?? '5') ?? 5;
    final appliedPreset = await redisService.get('fh:tenant:$id:crs:preset');

    // Get enabled phases (default: 1 and 2; phases 3 and 4 are opt-in for response inspection)
    var enabledPhasesStrings = await redisService.smembers('fh:tenant:$id:crs:enabled_phases');
    final List<int> enabledPhases;
    if (enabledPhasesStrings.isEmpty) {
      // Default to phases 1 and 2 (request inspection only)
      enabledPhases = [1, 2];
    } else {
      enabledPhases = enabledPhasesStrings.map((s) => int.tryParse(s) ?? 0).where((i) => i > 0).toList();
      enabledPhases.sort();
    }

    // Get enabled categories (default: tier-appropriate selection)
    var enabledCategories = await redisService.smembers('fh:tenant:$id:crs:categories');
    if (enabledCategories.isEmpty) {
      // Default categories based on performance tier
      // 'general' category is only enabled for comprehensive tier (causes many false positives)
      enabledCategories = await redisService.smembers(_categoriesKey);
      if (performanceTier != 'comprehensive') {
        enabledCategories = enabledCategories.where((cat) => cat != 'general').toSet();
      }
    }

    // Get exclusions (rules turned OFF manually)
    final exclusions = await redisService.smembers('fh:tenant:$id:crs:exclusions');

    // Get inclusions (rules turned ON, overrides tier filtering)
    final inclusions = await redisService.smembers('fh:tenant:$id:crs:inclusions');

    // Get path whitelist
    final whitelist = await redisService.smembers('fh:tenant:$id:crs:whitelist');

    // Get stats
    final totalBlocked = await redisService.get('fh:tenant:$id:metrics:crs:total_blocked');
    final totalWarned = await redisService.get('fh:tenant:$id:metrics:crs:total_warned');

    // Get available categories with rule counts and tier/paranoia breakdowns
    final allCategories = await redisService.smembers(_categoriesKey);
    final categoryInfo = <String, Map<String, dynamic>>{};

    // Aggregate tier counts
    var totalEssential = 0;
    var totalBalanced = 0;
    var totalComprehensive = 0;
    var totalPl1 = 0;
    var totalPl2 = 0;
    var totalPl3 = 0;
    var totalPl4 = 0;

    for (final cat in allCategories) {
      final info = await redisService.hgetall('$_categoryPrefix$cat');
      final essentialCount = int.tryParse(info['essential_count'] ?? '0') ?? 0;
      final balancedCount = int.tryParse(info['balanced_count'] ?? '0') ?? 0;
      final comprehensiveCount = int.tryParse(info['comprehensive_count'] ?? '0') ?? 0;
      final pl1Count = int.tryParse(info['pl1_count'] ?? '0') ?? 0;
      final pl2Count = int.tryParse(info['pl2_count'] ?? '0') ?? 0;
      final pl3Count = int.tryParse(info['pl3_count'] ?? '0') ?? 0;
      final pl4Count = int.tryParse(info['pl4_count'] ?? '0') ?? 0;

      // Accumulate totals
      totalEssential += essentialCount;
      totalBalanced += balancedCount;
      totalComprehensive += comprehensiveCount;
      totalPl1 += pl1Count;
      totalPl2 += pl2Count;
      totalPl3 += pl3Count;
      totalPl4 += pl4Count;

      // Get rule IDs for this category to count per-category exclusions/inclusions
      final rulesHash = await redisService.hgetall('$_rulesPrefix$cat');
      final ruleIds = rulesHash.keys;
      final categoryExclusions = ruleIds.where((r) => exclusions.contains(r)).length;
      final categoryInclusions = ruleIds.where((r) => inclusions.contains(r)).length;

      // Phase counts
      final catPhase1Count = int.tryParse(info['phase1_count'] ?? '0') ?? 0;
      final catPhase2Count = int.tryParse(info['phase2_count'] ?? '0') ?? 0;
      final catPhase3Count = int.tryParse(info['phase3_count'] ?? '0') ?? 0;
      final catPhase4Count = int.tryParse(info['phase4_count'] ?? '0') ?? 0;

      categoryInfo[cat] = {
        'name': info['name'] ?? cat,
        'description': info['description'] ?? '',
        'rule_count': int.tryParse(info['rule_count'] ?? '0') ?? 0,
        'enabled': enabledCategories.contains(cat),
        // Tier counts
        'essential_count': essentialCount,
        'balanced_count': balancedCount,
        'comprehensive_count': comprehensiveCount,
        // Paranoia level counts
        'pl1_count': pl1Count,
        'pl2_count': pl2Count,
        'pl3_count': pl3Count,
        'pl4_count': pl4Count,
        // Phase counts
        'phase1_count': catPhase1Count,
        'phase2_count': catPhase2Count,
        'phase3_count': catPhase3Count,
        'phase4_count': catPhase4Count,
        // Per-category exclusion/inclusion counts for state detection
        'exclusions_count': categoryExclusions,
        'inclusions_count': categoryInclusions,
      };
    }

    // Get global CRS version for display to tenant users
    final settings = await redisService.hgetall(_settingsKey);
    final crsVersion = settings['version'];
    final crsLoadedAt = settings['loaded_at'];
    final crsSeeded = settings['seeded'] == 'true'; // Pre-seeded during Docker build

    // Get phase rule counts from global stats
    final phase1Count = int.tryParse(await redisService.get('fh:crs:stats:phase1_count') ?? '0') ?? 0;
    final phase2Count = int.tryParse(await redisService.get('fh:crs:stats:phase2_count') ?? '0') ?? 0;
    final phase3Count = int.tryParse(await redisService.get('fh:crs:stats:phase3_count') ?? '0') ?? 0;
    final phase4Count = int.tryParse(await redisService.get('fh:crs:stats:phase4_count') ?? '0') ?? 0;

    return Response.ok(
      jsonEncode({
        'enabled': enabled,
        'mode': mode,
        'paranoia_level': paranoiaLevel,
        'anomaly_threshold': anomalyThreshold,
        'performance_tier': performanceTier,
        'applied_preset': appliedPreset,
        'enabled_categories': enabledCategories.toList(),
        'enabled_phases': enabledPhases,
        'exclusions': exclusions.toList(),
        'inclusions': inclusions.toList(),
        'whitelist': whitelist.toList(),
        'total_blocked': int.tryParse(totalBlocked ?? '0') ?? 0,
        'total_warned': int.tryParse(totalWarned ?? '0') ?? 0,
        'categories': categoryInfo,
        'crs_version': crsVersion,
        'crs_loaded_at': crsLoadedAt,
        'crs_seeded': crsSeeded,
        // Aggregate tier counts (for visualization)
        'tier_rule_counts': {
          'essential': totalEssential,
          'balanced': totalBalanced,
          'comprehensive': totalComprehensive,
        },
        // Aggregate paranoia level counts (for visualization)
        'paranoia_rule_counts': {
          'pl1': totalPl1,
          'pl2': totalPl2,
          'pl3': totalPl3,
          'pl4': totalPl4,
        },
        // Phase rule counts
        'phase_rule_counts': {
          'phase1': phase1Count,
          'phase2': phase2Count,
          'phase3': phase3Count,
          'phase4': phase4Count,
        },
        // Phase warnings for UI
        'phase_warnings': {
          'phase3': 'Inspects response headers. Minimal performance impact.',
          'phase4': 'Buffers and inspects response bodies. Significant latency and memory impact. Not recommended for high-traffic applications.',
        },
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT /api/tenants/{id}/crs - Update tenant CRS config
  Future<Response> updateTenantConfig(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      if (json.containsKey('enabled')) {
        await redisService.set(
          'fh:tenant:$id:crs:enabled',
          json['enabled'] == true ? 'true' : 'false',
        );
      }

      if (json.containsKey('mode')) {
        final mode = json['mode'] as String;
        if (!['off', 'warn', 'block'].contains(mode)) {
          return Response(400,
              body: jsonEncode({'error': 'mode must be off, warn, or block'}),
              headers: {'content-type': 'application/json'});
        }
        await redisService.set('fh:tenant:$id:crs:mode', mode);
      }

      if (json.containsKey('paranoia_level')) {
        final pl = json['paranoia_level'] as int;
        if (pl < 1 || pl > 4) {
          return Response(400,
              body: jsonEncode({'error': 'paranoia_level must be 1-4'}),
              headers: {'content-type': 'application/json'});
        }
        await redisService.set('fh:tenant:$id:crs:paranoia_level', pl.toString());
      }

      if (json.containsKey('performance_tier')) {
        final tier = json['performance_tier'] as String;
        if (!['essential', 'balanced', 'comprehensive'].contains(tier)) {
          return Response(400,
              body: jsonEncode({'error': 'performance_tier must be essential, balanced, or comprehensive'}),
              headers: {'content-type': 'application/json'});
        }
        await redisService.set('fh:tenant:$id:crs:performance_tier', tier);
        // Clear preset when manually changing tier
        await redisService.del('fh:tenant:$id:crs:preset');
      }

      if (json.containsKey('anomaly_threshold')) {
        final threshold = json['anomaly_threshold'] as int;
        if (threshold < 1 || threshold > 100) {
          return Response(400,
              body: jsonEncode({'error': 'anomaly_threshold must be 1-100'}),
              headers: {'content-type': 'application/json'});
        }
        await redisService.set('fh:tenant:$id:crs:anomaly_threshold', threshold.toString());
      }

      if (json.containsKey('enabled_phases')) {
        final phases = (json['enabled_phases'] as List).cast<int>();
        // Validate phases
        if (phases.any((p) => p < 1 || p > 4)) {
          return Response(400,
              body: jsonEncode({'error': 'enabled_phases must contain values 1-4'}),
              headers: {'content-type': 'application/json'});
        }
        // Phase 1 is required if any phases are enabled
        if (phases.isNotEmpty && !phases.contains(1)) {
          return Response(400,
              body: jsonEncode({'error': 'Phase 1 is required when enabling WAF phases'}),
              headers: {'content-type': 'application/json'});
        }
        // Phase 2 is required for Phase 3/4
        if ((phases.contains(3) || phases.contains(4)) && !phases.contains(2)) {
          return Response(400,
              body: jsonEncode({'error': 'Phase 2 is required for response inspection (Phase 3/4)'}),
              headers: {'content-type': 'application/json'});
        }
        // Clear and set new phases
        await redisService.del('fh:tenant:$id:crs:enabled_phases');
        for (final phase in phases) {
          await redisService.sadd('fh:tenant:$id:crs:enabled_phases', phase.toString());
        }
      }

      // Notify fh-client
      await redisService.publish('fh:routes:updates', jsonEncode({
        'action': 'crs_config_updated',
        'tenant_id': id,
      }));

      // Audit log the changes
      final changes = <String, dynamic>{};
      if (json.containsKey('enabled')) changes['enabled'] = json['enabled'];
      if (json.containsKey('mode')) changes['mode'] = json['mode'];
      if (json.containsKey('paranoia_level')) changes['paranoia_level'] = json['paranoia_level'];
      if (json.containsKey('performance_tier')) changes['performance_tier'] = json['performance_tier'];
      if (json.containsKey('anomaly_threshold')) changes['anomaly_threshold'] = json['anomaly_threshold'];
      if (json.containsKey('enabled_phases')) changes['enabled_phases'] = json['enabled_phases'];
      if (changes.isNotEmpty) {
        await _auditLog(request, id, 'config_updated', changes);
      }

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

  /// PUT /api/tenants/{id}/crs/categories/{cat} - Toggle category
  Future<Response> updateCategory(Request request, String id, String cat) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final enabled = json['enabled'] as bool? ?? false;

      // Verify category exists
      final catExists = await redisService.sismember(_categoriesKey, cat);
      if (!catExists) {
        return Response(404,
            body: jsonEncode({'error': 'Category not found: $cat'}),
            headers: {'content-type': 'application/json'});
      }

      if (enabled) {
        await redisService.sadd('fh:tenant:$id:crs:categories', cat);
      } else {
        await redisService.srem('fh:tenant:$id:crs:categories', cat);
      }

      // Notify fh-client
      await redisService.publish('fh:routes:updates', jsonEncode({
        'action': 'crs_config_updated',
        'tenant_id': id,
      }));

      // Audit log
      await _auditLog(request, id, 'category_toggled', {'category': cat, 'enabled': enabled});

      return Response.ok(
        jsonEncode({'updated': true, 'category': cat, 'enabled': enabled}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400,
          body: jsonEncode({'error': 'Invalid request: $e'}),
          headers: {'content-type': 'application/json'});
    }
  }

  /// POST /api/tenants/{id}/crs/exclusions - Add rule exclusion
  Future<Response> addExclusion(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final ruleId = json['rule_id'] as String?;

      if (ruleId == null || ruleId.isEmpty) {
        return Response(400,
            body: jsonEncode({'error': 'rule_id is required'}),
            headers: {'content-type': 'application/json'});
      }

      await redisService.sadd('fh:tenant:$id:crs:exclusions', ruleId);

      // Notify fh-client
      await redisService.publish('fh:routes:updates', jsonEncode({
        'action': 'crs_config_updated',
        'tenant_id': id,
      }));

      // Audit log
      await _auditLog(request, id, 'rule_excluded', {'rule_id': ruleId});

      return Response.ok(
        jsonEncode({'added': true, 'rule_id': ruleId}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400,
          body: jsonEncode({'error': 'Invalid request: $e'}),
          headers: {'content-type': 'application/json'});
    }
  }

  /// DELETE /api/tenants/{id}/crs/exclusions/{ruleId} - Remove exclusion
  Future<Response> removeExclusion(Request request, String id, String ruleId) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    await redisService.srem('fh:tenant:$id:crs:exclusions', ruleId);

    // Notify fh-client
    await redisService.publish('fh:routes:updates', jsonEncode({
      'action': 'crs_config_updated',
      'tenant_id': id,
    }));

    // Audit log
    await _auditLog(request, id, 'rule_exclusion_removed', {'rule_id': ruleId});

    return Response.ok(
      jsonEncode({'removed': true, 'rule_id': ruleId}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST /api/tenants/{id}/crs/inclusions - Add rule inclusion
  ///
  /// Inclusions override tier filtering - a rule in the inclusions set
  /// will be evaluated even if it's outside the current performance tier.
  Future<Response> addInclusion(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final ruleId = json['rule_id'] as String?;

      if (ruleId == null || ruleId.isEmpty) {
        return Response(400,
            body: jsonEncode({'error': 'rule_id is required'}),
            headers: {'content-type': 'application/json'});
      }

      await redisService.sadd('fh:tenant:$id:crs:inclusions', ruleId);
      // Also remove from exclusions if present (can't be both)
      await redisService.srem('fh:tenant:$id:crs:exclusions', ruleId);

      // Notify fh-client
      await redisService.publish('fh:routes:updates', jsonEncode({
        'action': 'crs_config_updated',
        'tenant_id': id,
      }));

      // Audit log
      await _auditLog(request, id, 'rule_included', {'rule_id': ruleId});

      return Response.ok(
        jsonEncode({'added': true, 'rule_id': ruleId}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400,
          body: jsonEncode({'error': 'Invalid request: $e'}),
          headers: {'content-type': 'application/json'});
    }
  }

  /// DELETE /api/tenants/{id}/crs/inclusions/{ruleId} - Remove inclusion
  Future<Response> removeInclusion(Request request, String id, String ruleId) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    await redisService.srem('fh:tenant:$id:crs:inclusions', ruleId);

    // Notify fh-client
    await redisService.publish('fh:routes:updates', jsonEncode({
      'action': 'crs_config_updated',
      'tenant_id': id,
    }));

    // Audit log
    await _auditLog(request, id, 'rule_inclusion_removed', {'rule_id': ruleId});

    return Response.ok(
      jsonEncode({'removed': true, 'rule_id': ruleId}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT /api/tenants/{id}/crs/categories/{cat}/rules - Bulk update rules in category
  ///
  /// When a category is set to fully ON or fully OFF, this updates all rules
  /// in that category at once. This overrides individual rule settings.
  Future<Response> bulkUpdateCategoryRules(Request request, String id, String cat) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final allEnabled = json['all_enabled'] as bool?;

      if (allEnabled == null) {
        return Response(400,
            body: jsonEncode({'error': 'all_enabled is required (true = all ON, false = all OFF)'}),
            headers: {'content-type': 'application/json'});
      }

      // Verify category exists
      final catExists = await redisService.sismember(_categoriesKey, cat);
      if (!catExists) {
        return Response(404,
            body: jsonEncode({'error': 'Category not found: $cat'}),
            headers: {'content-type': 'application/json'});
      }

      // Get all rule IDs in this category
      final rulesHash = await redisService.hgetall('$_rulesPrefix$cat');
      final ruleIds = rulesHash.keys.toList();

      if (allEnabled) {
        // Turn all rules ON:
        // 1. Enable the category
        await redisService.sadd('fh:tenant:$id:crs:categories', cat);
        // 2. Add all rules to inclusions (so even tier-filtered ones are ON)
        for (final ruleId in ruleIds) {
          await redisService.sadd('fh:tenant:$id:crs:inclusions', ruleId);
        }
        // 3. Remove all rules from exclusions
        for (final ruleId in ruleIds) {
          await redisService.srem('fh:tenant:$id:crs:exclusions', ruleId);
        }
      } else {
        // Turn all rules OFF:
        // 1. Disable the category
        await redisService.srem('fh:tenant:$id:crs:categories', cat);
        // 2. Remove all rules from inclusions
        for (final ruleId in ruleIds) {
          await redisService.srem('fh:tenant:$id:crs:inclusions', ruleId);
        }
        // 3. Add all rules to exclusions (explicitly OFF)
        for (final ruleId in ruleIds) {
          await redisService.sadd('fh:tenant:$id:crs:exclusions', ruleId);
        }
      }

      // Notify fh-client
      await redisService.publish('fh:routes:updates', jsonEncode({
        'action': 'crs_config_updated',
        'tenant_id': id,
      }));

      // Get updated exclusions/inclusions for client-side state update
      final newExclusions = await redisService.smembers('fh:tenant:$id:crs:exclusions');
      final newInclusions = await redisService.smembers('fh:tenant:$id:crs:inclusions');

      return Response.ok(
        jsonEncode({
          'updated': true,
          'category': cat,
          'all_enabled': allEnabled,
          'rules_affected': ruleIds.length,
          'exclusions': newExclusions.toList(),
          'inclusions': newInclusions.toList(),
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400,
          body: jsonEncode({'error': 'Invalid request: $e'}),
          headers: {'content-type': 'application/json'});
    }
  }

  /// POST /api/tenants/{id}/crs/categories/{cat}/reset - Reset category to tier defaults
  ///
  /// Resets a category to AUTO state by removing all rules in this category
  /// from both exclusions AND inclusions sets. This makes the category follow
  /// tier defaults without any manual overrides.
  Future<Response> resetCategoryToDefaults(Request request, String id, String cat) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    // Verify category exists
    final catExists = await redisService.sismember(_categoriesKey, cat);
    if (!catExists) {
      return Response(404,
          body: jsonEncode({'error': 'Category not found: $cat'}),
          headers: {'content-type': 'application/json'});
    }

    // Get all rule IDs in this category
    final rulesHash = await redisService.hgetall('$_rulesPrefix$cat');
    final ruleIds = rulesHash.keys.toSet();

    // Count how many rules from this category are in exclusions/inclusions
    final exclusions = await redisService.smembers('fh:tenant:$id:crs:exclusions');
    final inclusions = await redisService.smembers('fh:tenant:$id:crs:inclusions');
    final exclusionsInCategory = exclusions.where((r) => ruleIds.contains(r)).length;
    final inclusionsInCategory = inclusions.where((r) => ruleIds.contains(r)).length;

    // Remove all rules from exclusions (manual OFF overrides)
    for (final ruleId in ruleIds) {
      await redisService.srem('fh:tenant:$id:crs:exclusions', ruleId);
    }

    // Remove all rules from inclusions (manual ON overrides)
    for (final ruleId in ruleIds) {
      await redisService.srem('fh:tenant:$id:crs:inclusions', ruleId);
    }

    // Ensure category is enabled (tier defaults apply to enabled categories)
    await redisService.sadd('fh:tenant:$id:crs:categories', cat);

    // Notify fh-client
    await redisService.publish('fh:routes:updates', jsonEncode({
      'action': 'crs_config_updated',
      'tenant_id': id,
    }));

    // Get updated exclusions/inclusions for client-side state update
    final newExclusions = await redisService.smembers('fh:tenant:$id:crs:exclusions');
    final newInclusions = await redisService.smembers('fh:tenant:$id:crs:inclusions');

    return Response.ok(
      jsonEncode({
        'reset': true,
        'category': cat,
        'rules_in_category': ruleIds.length,
        'exclusions_removed': exclusionsInCategory,
        'inclusions_removed': inclusionsInCategory,
        'exclusions': newExclusions.toList(),
        'inclusions': newInclusions.toList(),
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST /api/tenants/{id}/crs/whitelist - Add path whitelist
  Future<Response> addWhitelist(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final path = json['path'] as String?;

      if (path == null || path.isEmpty) {
        return Response(400,
            body: jsonEncode({'error': 'path is required'}),
            headers: {'content-type': 'application/json'});
      }

      await redisService.sadd('fh:tenant:$id:crs:whitelist', path);

      // Notify fh-client
      await redisService.publish('fh:routes:updates', jsonEncode({
        'action': 'crs_config_updated',
        'tenant_id': id,
      }));

      // Audit log
      await _auditLog(request, id, 'whitelist_added', {'path': path});

      return Response.ok(
        jsonEncode({'added': true, 'path': path}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400,
          body: jsonEncode({'error': 'Invalid request: $e'}),
          headers: {'content-type': 'application/json'});
    }
  }

  /// DELETE /api/tenants/{id}/crs/whitelist/{path} - Remove whitelist
  Future<Response> removeWhitelist(Request request, String id, String path) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    // URL decode the path
    final decodedPath = Uri.decodeComponent(path);
    await redisService.srem('fh:tenant:$id:crs:whitelist', decodedPath);

    // Notify fh-client
    await redisService.publish('fh:routes:updates', jsonEncode({
      'action': 'crs_config_updated',
      'tenant_id': id,
    }));

    // Audit log
    await _auditLog(request, id, 'whitelist_removed', {'path': decodedPath});

    return Response.ok(
      jsonEncode({'removed': true, 'path': decodedPath}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/tenants/{id}/crs/recent-blocks - Get recent CRS blocks
  Future<Response> getRecentBlocks(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    final blocks = await redisService.lrange('fh:tenant:$id:crs:recent_blocks', 0, 99);
    final parsed = blocks.map((b) {
      try {
        return jsonDecode(b);
      } catch (_) {
        return {'raw': b};
      }
    }).toList();

    return Response.ok(
      jsonEncode({'blocks': parsed}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/tenants/{id}/crs/categories/{category}/rules - List all rules in a category
  ///
  /// Returns all rules in the specified category with their exclusion status
  /// for the given tenant.
  Future<Response> getCategoryRules(Request request, String id, String category) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    // Verify category exists
    final catExists = await redisService.sismember(_categoriesKey, category);
    if (!catExists) {
      return Response(404,
          body: jsonEncode({'error': 'Category not found: $category'}),
          headers: {'content-type': 'application/json'});
    }

    // Get all rules in this category
    final rulesHash = await redisService.hgetall('$_rulesPrefix$category');

    // Get tenant's exclusions (rules turned OFF)
    final exclusions = await redisService.smembers('fh:tenant:$id:crs:exclusions');

    // Get tenant's inclusions (rules turned ON, overrides tier filtering)
    final inclusions = await redisService.smembers('fh:tenant:$id:crs:inclusions');

    // Build response with exclusion/inclusion status and full rule details
    final rules = <Map<String, dynamic>>[];
    for (final entry in rulesHash.entries) {
      final ruleId = entry.key;
      try {
        final ruleJson = jsonDecode(entry.value) as Map<String, dynamic>;
        rules.add({
          'id': ruleId,
          'msg': ruleJson['msg'] ?? '',
          'severity': ruleJson['severity'] ?? 'unknown',
          'paranoia_level': ruleJson['paranoia_level'] ?? 1,
          'phase': ruleJson['phase'] ?? 1,
          'excluded': exclusions.contains(ruleId),
          'included': inclusions.contains(ruleId), // Force-enabled (overrides tier)
          // Performance tier (computed during CRS load)
          'performance_tier': ruleJson['performance_tier'] ?? 'balanced',
          // Include full rule details for display
          'variables': ruleJson['variables'] ?? [],
          'operator_type': ruleJson['operator_type'] ?? '',
          'operator_value': ruleJson['operator_value'] ?? '',
          'operator_negated': ruleJson['operator_negated'] ?? false,
          'transformations': ruleJson['transformations'] ?? [],
        });
      } catch (e) {
        // Skip malformed rules
        continue;
      }
    }

    // Sort by rule ID
    rules.sort((a, b) => (a['id'] as String).compareTo(b['id'] as String));

    return Response.ok(
      jsonEncode({'rules': rules}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/tenants/{id}/metrics/crs-summary - Get CRS metrics summary
  Future<Response> getCrsMetricsSummary(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    final totalBlocked = await redisService.get('fh:tenant:$id:metrics:crs:total_blocked');
    final totalWarned = await redisService.get('fh:tenant:$id:metrics:crs:total_warned');

    // Get top rules and convert to JSON-serializable format
    final topRulesRaw = await redisService.zrevrangeWithScores(
      'fh:tenant:$id:metrics:crs:top_rules',
      0,
      9,
    );
    final topRules = <Map<String, dynamic>>[];
    for (final (ruleId, score) in topRulesRaw) {
      topRules.add({'rule_id': ruleId, 'count': score.toInt()});
    }

    // Get top IPs and convert to JSON-serializable format
    final topIpsRaw = await redisService.zrevrangeWithScores(
      'fh:tenant:$id:metrics:crs:top_ips',
      0,
      9,
    );
    final topIps = <Map<String, dynamic>>[];
    for (final (ip, score) in topIpsRaw) {
      topIps.add({'ip': ip, 'count': score.toInt()});
    }

    // Get top paths and convert to JSON-serializable format
    final topPathsRaw = await redisService.zrevrangeWithScores(
      'fh:tenant:$id:metrics:crs:top_paths',
      0,
      9,
    );
    final topPaths = <Map<String, dynamic>>[];
    for (final (path, score) in topPathsRaw) {
      topPaths.add({'path': path, 'count': score.toInt()});
    }

    // Get per-category counts
    final categories = await redisService.smembers(_categoriesKey);
    final categoryStats = <String, int>{};
    for (final cat in categories) {
      final count = await redisService.get('fh:tenant:$id:metrics:crs:category:$cat');
      if (count != null) {
        categoryStats[cat] = int.tryParse(count) ?? 0;
      }
    }

    return Response.ok(
      jsonEncode({
        'total_blocked': int.tryParse(totalBlocked ?? '0') ?? 0,
        'total_warned': int.tryParse(totalWarned ?? '0') ?? 0,
        'top_rules': topRules,
        'top_ips': topIps,
        'top_paths': topPaths,
        'by_category': categoryStats,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  // ==================== Performance Tier & Preset Endpoints ====================

  /// GET /api/crs/presets - List all application presets
  Future<Response> getPresets(Request request) async {
    // Available to all authenticated users
    return Response.ok(
      jsonEncode({'presets': applicationPresets.values.map((p) => p.toJson()).toList()}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/crs/performance-stats - Get rule counts by performance tier
  Future<Response> getPerformanceStats(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    // Count rules by tier - this is computed dynamically
    // In a real implementation, you'd analyze rule characteristics
    // For now, return approximate counts based on tier definitions
    return Response.ok(
      jsonEncode({
        'tiers': {
          'essential': {
            'name': 'Essential',
            'description': 'High performance, basic protection',
            'expected_rules': '~100',
            'expected_rps': '50,000+',
          },
          'balanced': {
            'name': 'Balanced',
            'description': 'Medium performance, standard protection',
            'expected_rules': '~300',
            'expected_rps': '25,000+',
          },
          'comprehensive': {
            'name': 'Comprehensive',
            'description': 'Low performance, maximum protection',
            'expected_rules': '~500',
            'expected_rps': '10,000+',
          },
        },
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST /api/tenants/{id}/crs/preset - Apply an application preset
  Future<Response> applyPreset(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final presetId = json['preset_id'] as String?;

      if (presetId == null || presetId.isEmpty) {
        return Response(400,
            body: jsonEncode({'error': 'preset_id is required'}),
            headers: {'content-type': 'application/json'});
      }

      final preset = applicationPresets[presetId];
      if (preset == null) {
        return Response(404,
            body: jsonEncode({'error': 'Preset not found: $presetId'}),
            headers: {'content-type': 'application/json'});
      }

      // Apply preset settings
      await redisService.set('fh:tenant:$id:crs:performance_tier', preset.recommendedTier);
      await redisService.set('fh:tenant:$id:crs:preset', presetId);

      // Clear and set categories
      await redisService.del('fh:tenant:$id:crs:categories');
      for (final cat in preset.enabledCategories) {
        await redisService.sadd('fh:tenant:$id:crs:categories', cat);
      }

      // Add preset exclusions (don't remove existing ones)
      for (final ruleId in preset.ruleExclusions) {
        await redisService.sadd('fh:tenant:$id:crs:exclusions', ruleId);
      }

      // Add path whitelist entries
      for (final path in preset.pathWhitelist) {
        await redisService.sadd('fh:tenant:$id:crs:whitelist', 'path:$path');
      }

      // Store preset application timestamp
      await redisService.set(
        'fh:tenant:$id:crs:preset_applied_at',
        DateTime.now().millisecondsSinceEpoch.toString(),
      );

      // Notify fh-client
      await redisService.publish('fh:routes:updates', jsonEncode({
        'action': 'crs_config_updated',
        'tenant_id': id,
      }));

      // Audit log
      await _auditLog(request, id, 'preset_applied', {
        'preset_id': presetId,
        'preset_name': preset.name,
        'performance_tier': preset.recommendedTier,
      });

      return Response.ok(
        jsonEncode({
          'applied': true,
          'preset_id': presetId,
          'preset_name': preset.name,
          'performance_tier': preset.recommendedTier,
          'enabled_categories': preset.enabledCategories,
          'exclusions_added': preset.ruleExclusions.length,
          'paths_whitelisted': preset.pathWhitelist.length,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400,
          body: jsonEncode({'error': 'Invalid request: $e'}),
          headers: {'content-type': 'application/json'});
    }
  }

  /// DELETE /api/tenants/{id}/crs/preset - Clear applied preset
  Future<Response> clearPreset(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    // Get current preset for audit before clearing
    final previousPreset = await redisService.get('fh:tenant:$id:crs:preset');

    await redisService.del('fh:tenant:$id:crs:preset');
    await redisService.del('fh:tenant:$id:crs:preset_applied_at');

    // Audit log
    await _auditLog(request, id, 'preset_cleared', {'previous_preset': previousPreset});

    // Notify fh-client
    await redisService.publish('fh:routes:updates', jsonEncode({
      'action': 'crs_config_updated',
      'tenant_id': id,
    }));

    return Response.ok(
      jsonEncode({'cleared': true}),
      headers: {'content-type': 'application/json'},
    );
  }

  // ==================== Rule Testing Endpoint (Per-Tenant) ====================

  /// POST /api/tenants/{id}/crs/test - Test WAF rules against a sample request
  ///
  /// Request body:
  /// {
  ///   "method": "GET",
  ///   "path": "/api/users?id=1' OR '1'='1",
  ///   "headers": {"User-Agent": "..."},
  ///   "body": "optional request body"
  /// }
  ///
  /// Returns WAF evaluation results without actually proxying
  Future<Response> testRules(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    try {
      final body = await request.readAsString();
      final params = jsonDecode(body) as Map<String, dynamic>;

      final method = params['method'] as String? ?? 'GET';
      final testPath = params['path'] as String? ?? '/';
      final headers = params['headers'] as Map<String, dynamic>? ?? {};
      final testBody = params['body'] as String?;

      // Get tenant's configured domains to use as Host header
      final domains = await redisService.smembers('fh:tenant:$id:domains');
      if (domains.isEmpty) {
        return Response(400,
            body: jsonEncode({
              'error': 'Tenant has no domains configured',
              'hint': 'Add a domain to the tenant before testing WAF rules'
            }),
            headers: {'content-type': 'application/json'});
      }
      final testHost = domains.first;

      // Get fh-client URL from environment or use default
      final fhClientUrl = Platform.environment['FH_CLIENT_URL'] ?? 'http://localhost:8080';

      // Build the test request to fh-client
      final uri = Uri.parse('$fhClientUrl$testPath');

      // Build headers including the test mode header
      final requestHeaders = <String, String>{
        'Host': testHost,
        'X-FH-WAF-Test': 'true',
        ...headers.map((k, v) => MapEntry(k, v.toString())),
      };

      // Make request to fh-client
      final testRequest = http.Request(method, uri);
      testRequest.headers.addAll(requestHeaders);
      if (testBody != null && testBody.isNotEmpty) {
        testRequest.body = testBody;
      }

      final client = http.Client();
      try {
        final streamedResponse = await client.send(testRequest).timeout(
          const Duration(seconds: 10),
        );

        final responseBody = await streamedResponse.stream.bytesToString();

        // Check if we got a valid WAF test result
        if (streamedResponse.headers['x-waf-test-result'] == 'true') {
          // Parse and return the WAF test result
          final result = jsonDecode(responseBody);
          return Response.ok(
            jsonEncode(result),
            headers: {'content-type': 'application/json'},
          );
        } else {
          // Unexpected response - might mean WAF is not enabled or fh-client issue
          return Response(502,
              body: jsonEncode({
                'error': 'Unexpected response from fh-client',
                'status': streamedResponse.statusCode,
                'hint': 'Ensure fh-client is running and WAF is enabled for this tenant'
              }),
              headers: {'content-type': 'application/json'});
        }
      } on TimeoutException {
        return Response(504,
            body: jsonEncode({'error': 'Test request timed out after 10 seconds'}),
            headers: {'content-type': 'application/json'});
      } on SocketException catch (e) {
        return Response(503,
            body: jsonEncode({
              'error': 'Cannot connect to fh-client',
              'details': e.message,
              'hint': 'Ensure fh-client is running on the configured URL'
            }),
            headers: {'content-type': 'application/json'});
      } finally {
        client.close();
      }
    } catch (e) {
      return Response(500,
          body: jsonEncode({'error': 'Test failed: $e'}),
          headers: {'content-type': 'application/json'});
    }
  }

  // ==================== Backup/Restore Endpoints (Super-Admin Only) ====================

  /// GET /api/crs/backup - Export CRS rules as JSON backup
  Future<Response> exportBackup(Request request) async {
    final superCheck = checkSuperAdmin(request);
    if (superCheck != null) return superCheck;

    try {
      // Get CRS status and settings
      final status = await redisService.get(_statusKey);
      if (status != 'ready') {
        return Response(400,
            body: jsonEncode({'error': 'CRS rules not loaded (status: $status)'}),
            headers: {'content-type': 'application/json'});
      }

      final settings = await redisService.hgetall(_settingsKey);
      final categories = await redisService.smembers(_categoriesKey);

      // Export all rules by category
      final rulesData = <String, Map<String, dynamic>>{};
      final categoryData = <String, Map<String, String>>{};

      for (final cat in categories) {
        // Get category metadata
        final catMeta = await redisService.hgetall('$_categoryPrefix$cat');
        if (catMeta.isNotEmpty) {
          categoryData[cat] = catMeta;
        }

        // Get all rules in category
        final rules = await redisService.hgetall('$_rulesPrefix$cat');
        if (rules.isNotEmpty) {
          rulesData[cat] = {};
          for (final entry in rules.entries) {
            try {
              rulesData[cat]![entry.key] = jsonDecode(entry.value);
            } catch (e) {
              rulesData[cat]![entry.key] = {'raw': entry.value};
            }
          }
        }
      }

      // Get tier/cost data for rules
      final tierData = <String, String>{};
      final costData = <String, String>{};
      final tierKeys = await redisService.scan('fh:crs:rule:*:tier');
      for (final key in tierKeys) {
        final ruleId = key.replaceAll('fh:crs:rule:', '').replaceAll(':tier', '');
        final tier = await redisService.get(key);
        if (tier != null) tierData[ruleId] = tier;
      }
      final costKeys = await redisService.scan('fh:crs:rule:*:cost');
      for (final key in costKeys) {
        final ruleId = key.replaceAll('fh:crs:rule:', '').replaceAll(':cost', '');
        final cost = await redisService.get(key);
        if (cost != null) costData[ruleId] = cost;
      }

      final backup = {
        'version': '1.0',
        'created_at': DateTime.now().toIso8601String(),
        'settings': settings,
        'categories': categories.toList(),
        'category_metadata': categoryData,
        'rules': rulesData,
        'rule_tiers': tierData,
        'rule_costs': costData,
        'stats': {
          'total_categories': categories.length,
          'total_rules': rulesData.values.fold<int>(0, (sum, cat) => sum + cat.length),
        },
      };

      return Response.ok(
        jsonEncode(backup),
        headers: {
          'content-type': 'application/json',
          'content-disposition': 'attachment; filename="crs-backup-${DateTime.now().toIso8601String().split('T')[0]}.json"',
        },
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({'error': 'Backup failed: $e'}),
          headers: {'content-type': 'application/json'});
    }
  }

  /// POST /api/crs/restore - Restore CRS rules from JSON backup
  Future<Response> restoreBackup(Request request) async {
    final superCheck = checkSuperAdmin(request);
    if (superCheck != null) return superCheck;

    try {
      final body = await request.readAsString();
      final backup = jsonDecode(body) as Map<String, dynamic>;

      // Validate backup format
      if (!backup.containsKey('version') || !backup.containsKey('rules')) {
        return Response(400,
            body: jsonEncode({'error': 'Invalid backup format: missing version or rules'}),
            headers: {'content-type': 'application/json'});
      }

      final version = backup['version'] as String;
      if (!version.startsWith('1.')) {
        return Response(400,
            body: jsonEncode({'error': 'Unsupported backup version: $version'}),
            headers: {'content-type': 'application/json'});
      }

      // Set status to loading
      await redisService.set(_statusKey, 'loading');
      await redisService.setJson(_progressKey, {'phase': 'restoring', 'progress': 0});

      // Restore settings
      final settings = backup['settings'] as Map<String, dynamic>?;
      if (settings != null) {
        for (final entry in settings.entries) {
          await redisService.hset(_settingsKey, entry.key, entry.value.toString());
        }
      }

      // Restore categories
      final categories = (backup['categories'] as List?)?.cast<String>() ?? [];
      await redisService.del(_categoriesKey);
      for (final cat in categories) {
        await redisService.sadd(_categoriesKey, cat);
      }

      // Restore category metadata
      final categoryMeta = backup['category_metadata'] as Map<String, dynamic>? ?? {};
      for (final entry in categoryMeta.entries) {
        final cat = entry.key;
        final meta = entry.value as Map<String, dynamic>;
        for (final field in meta.entries) {
          await redisService.hset('$_categoryPrefix$cat', field.key, field.value.toString());
        }
      }

      // Restore rules
      final rulesData = backup['rules'] as Map<String, dynamic>? ?? {};
      var restoredCount = 0;

      for (final entry in rulesData.entries) {
        final cat = entry.key;
        final rules = entry.value as Map<String, dynamic>;

        // Clear existing rules for this category
        await redisService.del('$_rulesPrefix$cat');

        // Restore each rule
        for (final ruleEntry in rules.entries) {
          final ruleId = ruleEntry.key;
          final ruleData = ruleEntry.value;
          await redisService.hset('$_rulesPrefix$cat', ruleId, jsonEncode(ruleData));
          restoredCount++;
        }
      }

      // Restore tier data
      final tierData = backup['rule_tiers'] as Map<String, dynamic>? ?? {};
      for (final entry in tierData.entries) {
        await redisService.set('fh:crs:rule:${entry.key}:tier', entry.value.toString());
      }

      // Restore cost data
      final costData = backup['rule_costs'] as Map<String, dynamic>? ?? {};
      for (final entry in costData.entries) {
        await redisService.set('fh:crs:rule:${entry.key}:cost', entry.value.toString());
      }

      // Update status
      await redisService.set(_statusKey, 'ready');
      await redisService.del(_progressKey);

      // Notify fh-client
      await redisService.publish('fh:routes:updates', jsonEncode({
        'action': 'crs_rules_reloaded',
      }));

      return Response.ok(
        jsonEncode({
          'restored': true,
          'categories': categories.length,
          'rules': restoredCount,
          'backup_created_at': backup['created_at'],
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      await redisService.set(_statusKey, 'error');
      await redisService.set(_errorKey, 'Restore failed: $e');
      return Response(500,
          body: jsonEncode({'error': 'Restore failed: $e'}),
          headers: {'content-type': 'application/json'});
    }
  }

  // ============================================================
  // Auto-Block Configuration Endpoints
  // ============================================================

  /// GET `/api/tenants/{id}/crs/auto-block` - Get auto-block configuration
  Future<Response> getAutoBlockConfig(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    final config =
        await redisService.hgetall('fh:tenant:$id:crs:auto_block_config');

    // Return defaults if not configured
    // Default threshold is 5 (lower than bot protection's 25) since WAF violations are more serious
    final mode = config['mode'] ?? 'off';
    final threshold = int.tryParse(config['threshold'] ?? '5') ?? 5;
    final durationHours = int.tryParse(config['duration_hours'] ?? '24') ?? 24;
    final resetMode = config['reset_mode'] ?? 'daily';
    final lastReset = int.tryParse(config['last_reset'] ?? '0') ?? 0;

    return Response.ok(
      jsonEncode({
        'mode': mode,
        'threshold': threshold,
        'duration_hours': durationHours,
        'reset_mode': resetMode,
        'last_reset': lastReset,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT `/api/tenants/{id}/crs/auto-block` - Update auto-block configuration
  Future<Response> updateAutoBlockConfig(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      final mode = json['mode'] as String? ?? 'off';
      final threshold = json['threshold'] as int? ?? 5;
      final durationHours = json['duration_hours'] as int? ?? 24;
      final resetMode = json['reset_mode'] as String? ?? 'daily';

      // Validate mode
      if (!['off', 'warn', 'block'].contains(mode)) {
        return Response(400,
            body: jsonEncode({'error': 'Mode must be off, warn, or block'}));
      }

      // Validate threshold
      if (threshold < 0 || threshold > 1000) {
        return Response(400,
            body: jsonEncode({'error': 'Threshold must be between 0 and 1000'}));
      }

      // Validate duration
      if (durationHours < 1 || durationHours > 720) { // Max 30 days
        return Response(400,
            body: jsonEncode({'error': 'Duration must be between 1 and 720 hours'}));
      }

      // Validate reset mode
      if (!['daily', 'rolling'].contains(resetMode)) {
        return Response(400,
            body: jsonEncode({'error': 'Reset mode must be daily or rolling'}));
      }

      // Save configuration
      final configKey = 'fh:tenant:$id:crs:auto_block_config';
      await redisService.hset(configKey, 'mode', mode);
      await redisService.hset(configKey, 'threshold', threshold.toString());
      await redisService.hset(configKey, 'duration_hours', durationHours.toString());
      await redisService.hset(configKey, 'reset_mode', resetMode);

      // Audit log
      await _auditLog(request, id, 'auto_block_config_updated', {
        'mode': mode,
        'threshold': threshold,
        'duration_hours': durationHours,
        'reset_mode': resetMode,
      });

      // Publish update notification for fh-client
      await redisService.publish('fh:routes:updates', jsonEncode({
        'action': 'crs_auto_block_config_updated',
        'tenant_id': id,
      }));

      return Response.ok(
        jsonEncode({
          'updated': true,
          'mode': mode,
          'threshold': threshold,
          'duration_hours': durationHours,
          'reset_mode': resetMode,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  /// POST `/api/tenants/{id}/crs/auto-block/reset` - Reset CRS block counts
  Future<Response> resetAutoBlockCounts(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    // Delete the top_ips ZSET to reset all CRS block counts
    await redisService.del('fh:tenant:$id:metrics:crs:top_ips');

    // Update last_reset timestamp
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await redisService.hset(
      'fh:tenant:$id:crs:auto_block_config',
      'last_reset',
      now.toString(),
    );

    // Audit log
    await _auditLog(request, id, 'auto_block_counts_reset', {
      'timestamp': now,
    });

    // Publish update
    await redisService.publish('fh:routes:updates', jsonEncode({
      'action': 'crs_config_updated',
      'tenant_id': id,
    }));

    return Response.ok(
      jsonEncode({'reset': true, 'timestamp': now}),
      headers: {'content-type': 'application/json'},
    );
  }
}

/// Application preset for common platforms
class ApplicationPreset {
  final String id;
  final String name;
  final String description;
  final String icon;
  final String color;
  final String recommendedTier;
  final List<String> enabledCategories;
  final List<String> disabledCategories;
  final List<String> ruleExclusions;
  final List<String> pathWhitelist;
  final int recommendedAnomalyThreshold;
  final String warningMessage;
  final List<String> importantNotes;

  const ApplicationPreset({
    required this.id,
    required this.name,
    required this.description,
    required this.icon,
    required this.color,
    required this.recommendedTier,
    required this.enabledCategories,
    required this.disabledCategories,
    required this.ruleExclusions,
    required this.pathWhitelist,
    required this.recommendedAnomalyThreshold,
    required this.warningMessage,
    required this.importantNotes,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'icon': icon,
    'color': color,
    'recommended_tier': recommendedTier,
    'enabled_categories': enabledCategories,
    'disabled_categories': disabledCategories,
    'rule_exclusions': ruleExclusions,
    'path_whitelist': pathWhitelist,
    'recommended_anomaly_threshold': recommendedAnomalyThreshold,
    'warning_message': warningMessage,
    'important_notes': importantNotes,
  };
}

/// All available application presets
const Map<String, ApplicationPreset> applicationPresets = {
  'wordpress': ApplicationPreset(
    id: 'wordpress',
    name: 'WordPress',
    description: 'Optimized for WordPress, WooCommerce, and common plugins',
    icon: 'article',
    color: 'blue',
    recommendedTier: 'balanced',
    enabledCategories: ['sqli', 'xss', 'rce', 'lfi', 'php', 'protocol'],
    disabledCategories: [],
    ruleExclusions: [
      '920420', // Request content type not allowed
      '942100', // SQL Injection via libinjection (Gutenberg)
      '942200', // MySQL/MariaDB comment injection (post content)
      '941160', // NoScript XSS InjectionChecker (post content)
      '941310', // XSS Filter - IE encoding (editor content)
      '941350', // XSS Filter - IE encoding (editor content)
      '942430', // Character anomaly (checkout forms)
      '942440', // SQL comment sequence (product descriptions)
      '941100', // XSS libinjection (script tags in post content)
      '941130', // XSS attribute vector (JSON editor blocks)
      '942300', // SQLi (Gutenberg block JSON)
      '942370', // SQLi SELECT (search queries)
    ],
    pathWhitelist: [
      '/wp-admin/admin-ajax.php',
      '/wp-admin/post.php',
      '/wp-json/wp/v2/',
      '/wp-cron.php',
      '/wp-admin/options.php',
      '/wp-admin/customize.php',
      '/wp-admin/async-upload.php',
      '/wp-admin/edit.php',
      '/wp-admin/nav-menus.php',
    ],
    recommendedAnomalyThreshold: 10,
    warningMessage: 'This preset is optimized for vanilla WordPress. Custom plugins may require additional rule exclusions.',
    importantNotes: [
      'Gutenberg editor exclusions included',
      'WooCommerce checkout paths covered',
      'Rich text editor content handled',
    ],
  ),

  'nodejs': ApplicationPreset(
    id: 'nodejs',
    name: 'Node.js / Express',
    description: 'Optimized for Node.js APIs and Express applications',
    icon: 'code',
    color: 'green',
    recommendedTier: 'balanced',
    enabledCategories: ['sqli', 'xss', 'rce', 'lfi', 'protocol'],
    disabledCategories: ['php', 'java'],
    ruleExclusions: [
      '920300', // Missing Accept header (API clients)
      '920420', // Request content type (JSON)
      '941130', // XSS Filter (JSON field names)
      '942100', // SQLi via libinjection (query builders)
      '932100', // RCE (require/import patterns)
      '932105', // RCE (npm scripts)
      '942430', // Character anomaly (JSON payloads)
      '942431', // Character anomaly sibling (JSON payloads)
    ],
    pathWhitelist: ['/health', '/ready', '/metrics', '/graphql', '/api/graphql', '/.well-known/', '/swagger-ui/'],
    recommendedAnomalyThreshold: 8,
    warningMessage: 'Ensure JSON body parsing is enabled. GraphQL endpoints are whitelisted.',
    importantNotes: [
      'JSON payloads are inspected - check field names',
      'GraphQL paths whitelisted',
      'MongoDB query operators may trigger NoSQL rules',
    ],
  ),

  'django': ApplicationPreset(
    id: 'django',
    name: 'Django / Python',
    description: 'Optimized for Django web applications and Django REST Framework',
    icon: 'web',
    color: 'teal',
    recommendedTier: 'balanced',
    enabledCategories: ['sqli', 'xss', 'rce', 'lfi', 'protocol'],
    disabledCategories: ['php', 'java'],
    ruleExclusions: [
      '941100', // XSS Filter (template content)
      '942100', // SQLi (ORM query patterns)
      '920300', // Missing Accept header (DRF API clients)
      '920420', // Content type (DRF various JSON types)
      '941160', // NoScript XSS (template content)
      '942200', // MySQL comment injection (ORM queryset logging)
    ],
    pathWhitelist: ['/admin/', '/static/', '/__debug__/', '/api/', '/dj-rest-auth/', '/accounts/'],
    recommendedAnomalyThreshold: 8,
    warningMessage: 'Django provides built-in CSRF and XSS protection. These rules complement Django\'s defenses.',
    importantNotes: [
      'Django admin paths are whitelisted',
      'Django REST Framework clients handled',
      'ORM prevents most SQL injection by design',
    ],
  ),

  'rails': ApplicationPreset(
    id: 'rails',
    name: 'Ruby on Rails',
    description: 'Optimized for Rails applications with known false positive fixes',
    icon: 'train',
    color: 'red',
    recommendedTier: 'balanced',
    enabledCategories: ['sqli', 'xss', 'rce', 'lfi', 'protocol'],
    disabledCategories: ['php', 'java'],
    ruleExclusions: [
      '942110', // SQL Injection - utf8=✓ triggers this (CRITICAL)
      '942100', // SQLi via libinjection
      '941100', // XSS (form authenticity token)
      '941160', // XSS (Rich text editors)
      '920420', // Content type (file uploads)
      '920300', // Missing Accept header (API-only Rails apps)
      '942200', // MySQL comment injection (ActiveRecord logging)
      '942430', // Character anomaly (form authenticity tokens)
    ],
    pathWhitelist: ['/rails/active_storage/', '/assets/', '/rails/action_cable/', '/cable', '/turbo_streams/'],
    recommendedAnomalyThreshold: 8,
    warningMessage: 'This preset includes the critical fix for Rails\' utf8=✓ hidden form field which triggers SQL injection rules.',
    importantNotes: [
      'Rule 942110 excluded to fix utf8=✓ false positive',
      'ActionCable and Turbo paths whitelisted',
      'ActionText/Trix editor may need additional tuning',
    ],
  ),

  'laravel': ApplicationPreset(
    id: 'laravel',
    name: 'Laravel / PHP',
    description: 'Optimized for Laravel PHP applications',
    icon: 'php',
    color: 'purple',
    recommendedTier: 'balanced',
    enabledCategories: ['sqli', 'xss', 'rce', 'lfi', 'php', 'protocol'],
    disabledCategories: ['java'],
    ruleExclusions: [
      '941100', // XSS (Blade templates)
      '942100', // SQLi (Eloquent queries)
      '920420', // Content type
      '941160', // XSS (component data)
      '942200', // MySQL comment injection (Eloquent query patterns)
    ],
    pathWhitelist: ['/livewire/', '/telescope/', '/horizon/', '/nova/', '/nova-api/', '/sanctum/', '/broadcasting/'],
    recommendedAnomalyThreshold: 10,
    warningMessage: 'Laravel has no official CRS exclusion package. Monitor logs closely and add exclusions as needed.',
    importantNotes: [
      'Livewire/Inertia may trigger XSS rules',
      'Laravel Nova admin paths are whitelisted',
      'Queued job payloads are not inspected',
    ],
  ),

  'nextjs': ApplicationPreset(
    id: 'nextjs',
    name: 'Next.js / React',
    description: 'Optimized for Next.js with App Router and API routes',
    icon: 'javascript',
    color: 'cyan',
    recommendedTier: 'balanced',
    enabledCategories: ['sqli', 'xss', 'rce', 'lfi', 'protocol'],
    disabledCategories: ['php', 'java'],
    ruleExclusions: [
      '920420', // Content type (JSON)
      '941130', // XSS (React component props)
      '941160', // XSS (SSR hydration data)
      '942100', // SQLi (Prisma/Drizzle queries)
      '920300', // Missing Accept header
      '942430', // Character anomaly (complex component props)
    ],
    pathWhitelist: ['/_next/', '/api/health', '/api/auth/', '/api/trpc/', '/api/revalidate'],
    recommendedAnomalyThreshold: 8,
    warningMessage: 'CRITICAL: Ensure you are running the latest Next.js version for security patches.',
    importantNotes: [
      'NextAuth.js and tRPC paths whitelisted',
      'ISR/SSG pages are static - low risk',
      'Server Actions may trigger request inspection',
    ],
  ),

  'api': ApplicationPreset(
    id: 'api',
    name: 'REST / GraphQL API',
    description: 'Optimized for JSON-based API backends',
    icon: 'api',
    color: 'indigo',
    recommendedTier: 'balanced',
    enabledCategories: ['sqli', 'xss', 'rce', 'lfi', 'protocol'],
    disabledCategories: ['php', 'java'],
    ruleExclusions: [
      '920300', // Missing Accept header
      '920420', // Content type validation
      '941130', // XSS in JSON field names
      '942100', // SQLi via libinjection
      '942200', // SQL comment (JSON values)
      '942430', // Character anomaly
      '942431', // Character anomaly
      '942370', // SQLi SELECT (GraphQL field names like "select")
    ],
    pathWhitelist: ['/health', '/ready', '/metrics', '/openapi.json', '/swagger', '/graphql', '/api/graphql'],
    recommendedAnomalyThreshold: 10,
    warningMessage: 'API mode uses a higher anomaly threshold to reduce false positives on complex payloads.',
    importantNotes: [
      'JSON payloads are parsed and inspected',
      'GraphQL paths whitelisted',
      'Rule 942370 excluded for GraphQL SELECT syntax',
      'Consider path-based exclusions for sensitive endpoints',
    ],
  ),

  'ecommerce': ApplicationPreset(
    id: 'ecommerce',
    name: 'E-commerce',
    description: 'Maximum protection for payment and customer data',
    icon: 'shopping_cart',
    color: 'orange',
    recommendedTier: 'comprehensive',
    enabledCategories: ['sqli', 'xss', 'rce', 'lfi', 'rfi', 'php', 'java', 'protocol'],
    disabledCategories: [],
    ruleExclusions: [
      '942430', // Character anomaly (checkout forms)
      '942431', // Character anomaly sibling rule (checkout forms)
      '920420', // Content type (payment form submissions)
      '941100', // XSS libinjection (form field names)
    ],
    pathWhitelist: ['/payment/webhook/', '/stripe/webhook/', '/paypal/ipn/', '/checkout/', '/cart/', '/wc-api/', '/square/webhook/', '/braintree/webhook/', '/adyen/webhook/'],
    recommendedAnomalyThreshold: 8,
    warningMessage: 'Comprehensive protection is recommended for e-commerce. Monitor checkout flow closely for false positives.',
    importantNotes: [
      'PCI DSS recommends WAF protection',
      'Checkout and cart paths whitelisted',
      'Major payment provider webhooks whitelisted',
      'Consider IP whitelisting for admin access',
    ],
  ),

  'static': ApplicationPreset(
    id: 'static',
    name: 'Static Site / CDN',
    description: 'Minimal rules for static content delivery',
    icon: 'web_asset',
    color: 'grey',
    recommendedTier: 'essential',
    enabledCategories: ['protocol', 'lfi'],
    disabledCategories: ['sqli', 'xss', 'rce', 'rfi', 'php', 'java'],
    ruleExclusions: [],
    pathWhitelist: ['/.well-known/'],
    recommendedAnomalyThreshold: 10,
    warningMessage: 'Static sites have minimal attack surface. Most attack categories are disabled for maximum performance.',
    importantNotes: [
      'HTTP protocol and path traversal protection enabled',
      'ACME challenges (.well-known) whitelisted',
      'If you have forms, use API preset for the backend',
      'Consider Balanced if you serve user-uploaded content',
    ],
  ),

  'dbadmin': ApplicationPreset(
    id: 'dbadmin',
    name: 'Database Admin',
    description: 'For phpMyAdmin, Adminer, and similar tools',
    icon: 'storage',
    color: 'brown',
    recommendedTier: 'essential',
    enabledCategories: ['xss', 'rce', 'lfi', 'protocol'],
    disabledCategories: ['sqli'],
    ruleExclusions: [
      '942100', // All SQLi rules - SQL execution is the feature
      '942110',
      '942120',
      '942130',
      '942140',
      '942150',
      '942160',
      '942170',
      '942180',
      '942190',
      '942200',
      '941100',
      '941160',
    ],
    pathWhitelist: [],
    recommendedAnomalyThreshold: 20,
    warningMessage: 'SECURITY WARNING: Database admin tools bypass SQL injection protection by design. Restrict access by IP whitelist and use strong authentication.',
    importantNotes: [
      'SQL injection rules are DISABLED',
      'Restrict access by IP whitelist',
      'Use non-default URL paths',
      'Enable two-factor authentication',
      'Consider using a VPN for admin access',
      'Never expose to public internet if possible',
    ],
  ),
};
