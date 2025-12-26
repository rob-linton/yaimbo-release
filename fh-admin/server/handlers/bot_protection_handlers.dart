import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../auth_service.dart';
import '../redis_service.dart';
import '../middleware/auth_middleware.dart';

/// Bot protection category definition
class BotCategory {
  final String id;
  final String name;
  final String description;
  final String performance; // low, medium, high
  final List<String> uaPatterns;
  final List<String> pathPatterns;
  final List<String> headerRules;

  BotCategory({
    required this.id,
    required this.name,
    required this.description,
    required this.performance,
    this.uaPatterns = const [],
    this.pathPatterns = const [],
    this.headerRules = const [],
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'performance': performance,
        'ua_patterns': uaPatterns,
        'path_patterns': pathPatterns,
        'header_rules': headerRules,
      };

  static BotCategory fromRedis(String id, Map<String, String> data) {
    return BotCategory(
      id: id,
      name: data['name'] ?? id,
      description: data['description'] ?? '',
      performance: data['performance'] ?? 'low',
      uaPatterns: _parseJsonList(data['ua_patterns']),
      pathPatterns: _parseJsonList(data['path_patterns']),
      headerRules: _parseJsonList(data['header_rules']),
    );
  }

  static List<String> _parseJsonList(String? json) {
    if (json == null || json.isEmpty) return [];
    try {
      return (jsonDecode(json) as List).cast<String>();
    } catch (_) {
      return [];
    }
  }
}

class BotProtectionHandlers {
  final RedisService redisService;
  final AuthService authService;

  BotProtectionHandlers({
    required this.redisService,
    required this.authService,
  });

  /// GET `/api/bot-signatures` - Get all available bot protection categories
  /// Returns global signature definitions for UI display
  Future<Response> getSignatures(Request request) async {
    final categories = <Map<String, dynamic>>[];

    // Get all signature keys
    final keys = await redisService.scan('fh:bot_signatures:*');
    for (final key in keys) {
      final id = key.replaceFirst('fh:bot_signatures:', '');
      final data = await redisService.hgetall(key);
      if (data.isNotEmpty) {
        categories.add(BotCategory.fromRedis(id, data).toJson());
      }
    }

    return Response.ok(
      jsonEncode({'categories': categories}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET `/api/tenants/{id}/bot-protection` - Get tenant's bot protection config
  Future<Response> getConfig(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    // Get enabled categories
    final enabledCategories =
        await redisService.smembers('fh:tenant:$id:bot_protection:categories');

    // Get whitelist
    final whitelist =
        await redisService.smembers('fh:tenant:$id:bot_protection:whitelist');

    // Get stats
    final stats =
        await redisService.hgetall('fh:tenant:$id:bot_protection:stats');

    // Get per-category block counts
    final categoryStats = <String, int>{};
    for (final cat in enabledCategories) {
      final count = await redisService
          .get('fh:tenant:$id:metrics:bot:category:$cat');
      if (count != null) {
        categoryStats[cat] = int.tryParse(count) ?? 0;
      }
    }

    // Get total blocks
    final totalBlocks =
        await redisService.get('fh:tenant:$id:metrics:bot:total_blocked');

    return Response.ok(
      jsonEncode({
        'enabled_categories': enabledCategories.toList(),
        'whitelist': whitelist.toList(),
        'stats': stats,
        'category_stats': categoryStats,
        'total_blocks': int.tryParse(totalBlocks ?? '0') ?? 0,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT `/api/tenants/{id}/bot-protection/categories/{categoryId}` - Enable/disable category
  Future<Response> updateCategory(
      Request request, String id, String categoryId) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final enabled = json['enabled'] as bool? ?? false;

      // Verify category exists
      final sigData = await redisService.hgetall('fh:bot_signatures:$categoryId');
      if (sigData.isEmpty) {
        return Response(404,
            body: jsonEncode({'error': 'Category not found: $categoryId'}));
      }

      if (enabled) {
        await redisService.sadd(
            'fh:tenant:$id:bot_protection:categories', categoryId);
      } else {
        await redisService.srem(
            'fh:tenant:$id:bot_protection:categories', categoryId);
      }

      // Publish update notification for fh-client
      await redisService.publish('fh:routes:updates', jsonEncode({
        'action': 'bot_category_toggled',
        'tenant_id': id,
        'category': categoryId,
        'enabled': enabled,
      }));

      return Response.ok(
        jsonEncode({'updated': true, 'category': categoryId, 'enabled': enabled}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  /// POST `/api/tenants/{id}/bot-protection/whitelist` - Add whitelist entry
  Future<Response> addWhitelist(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final type = json['type'] as String?; // ip, path, ua
      final pattern = json['pattern'] as String?;

      if (type == null || pattern == null) {
        return Response(400,
            body: jsonEncode({'error': 'type and pattern are required'}));
      }

      if (!['ip', 'path', 'ua'].contains(type)) {
        return Response(400,
            body: jsonEncode({'error': 'type must be ip, path, or ua'}));
      }

      final entry = '$type:$pattern';
      await redisService.sadd('fh:tenant:$id:bot_protection:whitelist', entry);

      // Publish update
      await redisService.publish('fh:routes:updates', jsonEncode({
        'action': 'bot_protection_updated',
        'tenant_id': id,
      }));

      return Response.ok(
        jsonEncode({'added': entry}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  /// DELETE `/api/tenants/{id}/bot-protection/whitelist/{entry}` - Remove whitelist entry
  Future<Response> removeWhitelist(
      Request request, String id, String entry) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    // URL decode the entry
    final decodedEntry = Uri.decodeComponent(entry);
    await redisService.srem('fh:tenant:$id:bot_protection:whitelist', decodedEntry);

    // Publish update
    await redisService.publish('fh:routes:updates', jsonEncode({
      'action': 'bot_protection_updated',
      'tenant_id': id,
    }));

    return Response.ok(
      jsonEncode({'removed': decodedEntry}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET `/api/tenants/{id}/bot-protection/recent-blocks` - Get recent blocked requests
  Future<Response> getRecentBlocks(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    // Get recent blocks (last 100)
    final rawBlocks = await redisService.lrange(
        'fh:tenant:$id:bot_protection:recent_blocks', 0, 99);

    final blocks = <Map<String, dynamic>>[];
    for (final raw in rawBlocks) {
      try {
        blocks.add(jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {
        // Skip invalid entries
      }
    }

    return Response.ok(
      jsonEncode({'blocks': blocks}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET `/api/tenants/{id}/metrics/bot-summary` - Get bot metrics summary
  Future<Response> getBotMetricsSummary(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    // Total blocks
    final totalBlocks =
        await redisService.get('fh:tenant:$id:metrics:bot:total_blocked');

    // Get enabled categories and their counts
    final enabledCategories =
        await redisService.smembers('fh:tenant:$id:bot_protection:categories');
    final byCategory = <String, int>{};
    for (final cat in enabledCategories) {
      final count =
          await redisService.get('fh:tenant:$id:metrics:bot:category:$cat');
      byCategory[cat] = int.tryParse(count ?? '0') ?? 0;
    }

    // Top IPs (top 10)
    final topIpsRaw = await redisService.zrevrangeWithScores(
        'fh:tenant:$id:metrics:bot:top_ips', 0, 9);
    final topIps = <Map<String, dynamic>>[];
    for (final (ip, score) in topIpsRaw) {
      topIps.add({
        'ip': ip,
        'count': score.toInt(),
      });
    }

    // Top paths (top 10)
    final topPathsRaw = await redisService.zrevrangeWithScores(
        'fh:tenant:$id:metrics:bot:top_paths', 0, 9);
    final topPaths = <Map<String, dynamic>>[];
    for (final (path, score) in topPathsRaw) {
      topPaths.add({
        'path': path,
        'count': score.toInt(),
      });
    }

    return Response.ok(
      jsonEncode({
        'total_blocks': int.tryParse(totalBlocks ?? '0') ?? 0,
        'by_category': byCategory,
        'top_ips': topIps,
        'top_paths': topPaths,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT `/api/tenants/{id}/bot-protection/categories` - Bulk enable/disable categories
  Future<Response> updateCategories(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final categories = (json['categories'] as List?)?.cast<String>() ?? [];

      // Clear existing categories
      await redisService.del('fh:tenant:$id:bot_protection:categories');

      // Add new categories
      for (final cat in categories) {
        await redisService.sadd('fh:tenant:$id:bot_protection:categories', cat);
      }

      // Publish update
      await redisService.publish('fh:routes:updates', jsonEncode({
        'action': 'bot_protection_updated',
        'tenant_id': id,
      }));

      return Response.ok(
        jsonEncode({'updated': true, 'categories': categories}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  /// GET `/api/tenants/{id}/bot-protection/auto-block` - Get auto-block configuration
  Future<Response> getAutoBlockConfig(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    final config =
        await redisService.hgetall('fh:tenant:$id:bot_protection:auto_block_config');

    // Return defaults if not configured
    // Support legacy 'enabled' field by converting to mode
    String mode = config['mode'] ?? 'off';
    if (!config.containsKey('mode') && config['enabled'] == 'true') {
      mode = 'block';  // Legacy: enabled=true means block mode
    }
    final threshold = int.tryParse(config['threshold'] ?? '25') ?? 25;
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

  /// PUT `/api/tenants/{id}/bot-protection/auto-block` - Update auto-block configuration
  Future<Response> updateAutoBlockConfig(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      final mode = json['mode'] as String? ?? 'off';
      final threshold = json['threshold'] as int? ?? 25;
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
      final configKey = 'fh:tenant:$id:bot_protection:auto_block_config';
      await redisService.hset(configKey, 'mode', mode);
      await redisService.hset(configKey, 'threshold', threshold.toString());
      await redisService.hset(configKey, 'duration_hours', durationHours.toString());
      await redisService.hset(configKey, 'reset_mode', resetMode);

      // Publish update notification for fh-client
      await redisService.publish('fh:routes:updates', jsonEncode({
        'action': 'auto_block_config_updated',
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

  /// POST `/api/tenants/{id}/bot-protection/auto-block/reset-counts` - Reset bot block counts
  Future<Response> resetAutoBlockCounts(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    // Delete the top_ips ZSET to reset all counts
    await redisService.del('fh:tenant:$id:metrics:bot:top_ips');

    // Update last_reset timestamp
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await redisService.hset(
      'fh:tenant:$id:bot_protection:auto_block_config',
      'last_reset',
      now.toString(),
    );

    // Publish update
    await redisService.publish('fh:routes:updates', jsonEncode({
      'action': 'bot_protection_updated',
      'tenant_id': id,
    }));

    return Response.ok(
      jsonEncode({'reset': true, 'timestamp': now}),
      headers: {'content-type': 'application/json'},
    );
  }
}
