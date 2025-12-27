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
/// - POST /api/tenants/{id}/crs/whitelist - Add path whitelist
/// - DELETE /api/tenants/{id}/crs/whitelist/{path} - Remove whitelist
/// - GET /api/tenants/{id}/crs/recent-blocks - Get recent blocks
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
      final rulesByCategory = <String, List<ParsedRule>>{};
      for (final rule in rules) {
        rulesByCategory.putIfAbsent(rule.category, () => []);
        rulesByCategory[rule.category]!.add(rule);
      }

      // Store rules in temp keys
      final tempCategoriesKey = 'fh:crs:categories:temp';
      await redisService.del(tempCategoriesKey);

      for (final entry in rulesByCategory.entries) {
        final category = entry.key;
        final categoryRules = entry.value;

        // Add to temp categories set
        await redisService.sadd(tempCategoriesKey, category);

        // Store category metadata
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

    // Get enabled categories (default: all)
    var enabledCategories = await redisService.smembers('fh:tenant:$id:crs:categories');
    if (enabledCategories.isEmpty) {
      // Default to all categories
      enabledCategories = await redisService.smembers(_categoriesKey);
    }

    // Get exclusions
    final exclusions = await redisService.smembers('fh:tenant:$id:crs:exclusions');

    // Get path whitelist
    final whitelist = await redisService.smembers('fh:tenant:$id:crs:whitelist');

    // Get stats
    final totalBlocked = await redisService.get('fh:tenant:$id:metrics:crs:total_blocked');
    final totalWarned = await redisService.get('fh:tenant:$id:metrics:crs:total_warned');

    // Get available categories with rule counts
    final allCategories = await redisService.smembers(_categoriesKey);
    final categoryInfo = <String, Map<String, dynamic>>{};
    for (final cat in allCategories) {
      final info = await redisService.hgetall('$_categoryPrefix$cat');
      categoryInfo[cat] = {
        'name': info['name'] ?? cat,
        'description': info['description'] ?? '',
        'rule_count': int.tryParse(info['rule_count'] ?? '0') ?? 0,
        'enabled': enabledCategories.contains(cat),
      };
    }

    // Get global CRS version for display to tenant users
    final settings = await redisService.hgetall(_settingsKey);
    final crsVersion = settings['version'];
    final crsLoadedAt = settings['loaded_at'];

    return Response.ok(
      jsonEncode({
        'enabled': enabled,
        'mode': mode,
        'paranoia_level': paranoiaLevel,
        'enabled_categories': enabledCategories.toList(),
        'exclusions': exclusions.toList(),
        'whitelist': whitelist.toList(),
        'total_blocked': int.tryParse(totalBlocked ?? '0') ?? 0,
        'total_warned': int.tryParse(totalWarned ?? '0') ?? 0,
        'categories': categoryInfo,
        'crs_version': crsVersion,
        'crs_loaded_at': crsLoadedAt,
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

      // Notify fh-client
      await redisService.publish('fh:routes:updates', jsonEncode({
        'action': 'crs_config_updated',
        'tenant_id': id,
      }));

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

    return Response.ok(
      jsonEncode({'removed': true, 'rule_id': ruleId}),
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

    // Get tenant's exclusions
    final exclusions = await redisService.smembers('fh:tenant:$id:crs:exclusions');

    // Build response with exclusion status and full rule details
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

    // Get top rules
    final topRules = await redisService.zrevrangeWithScores(
      'fh:tenant:$id:metrics:crs:top_rules',
      0,
      9,
    );

    // Get top IPs
    final topIps = await redisService.zrevrangeWithScores(
      'fh:tenant:$id:metrics:crs:top_ips',
      0,
      9,
    );

    // Get top paths
    final topPaths = await redisService.zrevrangeWithScores(
      'fh:tenant:$id:metrics:crs:top_paths',
      0,
      9,
    );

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
}
