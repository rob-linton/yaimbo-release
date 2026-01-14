import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shelf/shelf.dart';
import 'package:uuid/uuid.dart';

import '../auth_service.dart';
import '../redis_service.dart';
import '../middleware/auth_middleware.dart';
import '../services/quota_service.dart';
import '../services/license_service.dart';

class ConfigHandlers {
  final RedisService redisService;
  final AuthService authService;
  final QuotaService quotaService;
  final LicenseService? licenseService;
  final _uuid = const Uuid();

  ConfigHandlers({
    required this.redisService,
    required this.authService,
    required this.quotaService,
    this.licenseService,
  });

  /// GET `/api/tenants/{id}/config` - Get config overrides
  Future<Response> getConfig(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    final config = await redisService.hgetall('fh:tenant:$id:config');

    return Response.ok(
      jsonEncode({'config': config}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT `/api/tenants/{id}/config` - Update config
  Future<Response> updateConfig(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      // Validate WebSocket sticky session config
      if (json.containsKey('ws_sticky_enabled')) {
        final enabled = json['ws_sticky_enabled'];
        if (enabled != 'true' && enabled != 'false' && enabled != true && enabled != false) {
          return Response(400, body: jsonEncode({
            'error': 'ws_sticky_enabled must be true or false'
          }));
        }
        // Normalize to string
        json['ws_sticky_enabled'] = enabled.toString();
      }

      if (json.containsKey('ws_sticky_ttl_seconds')) {
        final ttlValue = json['ws_sticky_ttl_seconds'];
        final ttl = ttlValue is int ? ttlValue : int.tryParse(ttlValue.toString());
        if (ttl == null || ttl < 30 || ttl > 3600) {
          return Response(400, body: jsonEncode({
            'error': 'ws_sticky_ttl_seconds must be between 30 and 3600'
          }));
        }
        json['ws_sticky_ttl_seconds'] = ttl.toString();
      }

      // Validate HTTP sticky session config
      if (json.containsKey('http_sticky_enabled')) {
        final enabled = json['http_sticky_enabled'];
        if (enabled != 'true' && enabled != 'false' && enabled != true && enabled != false) {
          return Response(400, body: jsonEncode({
            'error': 'http_sticky_enabled must be true or false'
          }));
        }
        // Normalize to string
        json['http_sticky_enabled'] = enabled.toString();
      }

      if (json.containsKey('http_sticky_ttl_seconds')) {
        final ttlValue = json['http_sticky_ttl_seconds'];
        final ttl = ttlValue is int ? ttlValue : int.tryParse(ttlValue.toString());
        if (ttl == null || ttl < 30 || ttl > 86400) {
          return Response(400, body: jsonEncode({
            'error': 'http_sticky_ttl_seconds must be between 30 and 86400'
          }));
        }
        json['http_sticky_ttl_seconds'] = ttl.toString();
      }

      // Update config hash
      await redisService.del('fh:tenant:$id:config');
      if (json.isNotEmpty) {
        await redisService.hmset(
          'fh:tenant:$id:config',
          json.map((k, v) => MapEntry(k, v.toString())),
        );
      }

      // Notify fh-client instances to reload tenant config
      await redisService.publish(
        'fh:routes:updates',
        jsonEncode({'action': 'tenant_updated', 'tenant_id': id}),
      );

      return Response.ok(
        jsonEncode({'updated': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  /// GET `/api/tenants/{id}/quota` - Get quotas
  /// Returns quota values, current preset (1-4 or "custom"), pricing, and any warnings
  /// AGENCY TIER ONLY - Non-Agency tiers use global license limits only
  Future<Response> getQuota(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    // Per-tenant quota system is ONLY available for Agency tier
    if (licenseService != null && !await licenseService!.isAgencyTier()) {
      return Response(
        403,
        body: jsonEncode({
          'error': 'quota_not_available',
          'message': 'Per-tenant quota management is only available for Agency tier licenses.',
        }),
        headers: {'content-type': 'application/json'},
      );
    }

    final quota = await redisService.hgetall('fh:tenant:$id:quota');
    final preset = await redisService.hget('fh:tenant:$id:metadata', 'quota_preset');

    // If preset is 1-4, also include the preset name and pricing
    String? presetName;
    int? priceMonthly;
    int? priceYearly;
    if (preset != null && ['1', '2', '3', '4'].contains(preset)) {
      final presetJson = await redisService.hget('fh:quota:presets', preset);
      if (presetJson != null) {
        final presetData = jsonDecode(presetJson) as Map<String, dynamic>;
        presetName = presetData['name'] as String?;
        priceMonthly = presetData['price_monthly'] as int?;
        priceYearly = presetData['price_yearly'] as int?;
      }
    }

    // Get quota warnings (80%+ usage)
    final warnings = await redisService.hgetall('fh:tenant:$id:quota_warning');
    final warningsList = <Map<String, dynamic>>[];

    // Check for RPS warning
    if (warnings['rps_warning_at'] != null) {
      warningsList.add({
        'type': 'rps',
        'warning_at': int.tryParse(warnings['rps_warning_at'] ?? '0') ?? 0,
        'current': int.tryParse(warnings['rps_current'] ?? '0') ?? 0,
        'max': int.tryParse(warnings['rps_max'] ?? '0') ?? 0,
      });
    }

    // Check for bandwidth warning
    if (warnings['bandwidth_warning_at'] != null) {
      warningsList.add({
        'type': 'bandwidth',
        'warning_at': int.tryParse(warnings['bandwidth_warning_at'] ?? '0') ?? 0,
        'current': int.tryParse(warnings['bandwidth_current'] ?? '0') ?? 0,
        'max': int.tryParse(warnings['bandwidth_max'] ?? '0') ?? 0,
      });
    }

    return Response.ok(
      jsonEncode({
        'quota': quota,
        'preset': preset ?? 'custom',
        'preset_name': presetName,
        'price_monthly': priceMonthly,
        'price_yearly': priceYearly,
        'warnings': warningsList,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT `/api/tenants/{id}/quota` - Update quotas
  /// Accepts either:
  /// - `preset`: "1"|"2"|"3"|"4" to apply a preset's values
  /// - Individual values: max_domains, max_rps, max_bandwidth (sets to "custom")
  /// AGENCY TIER ONLY - Non-Agency tiers use global license limits only
  Future<Response> updateQuota(Request request, String id) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    // Per-tenant quota system is ONLY available for Agency tier
    if (licenseService != null && !await licenseService!.isAgencyTier()) {
      return Response(
        403,
        body: jsonEncode({
          'error': 'quota_not_available',
          'message': 'Per-tenant quota management is only available for Agency tier licenses.',
        }),
        headers: {'content-type': 'application/json'},
      );
    }

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      // Check if preset is specified
      final preset = json['preset'] as String?;
      if (preset != null && ['1', '2', '3', '4'].contains(preset)) {
        // Load preset values from fh:quota:presets
        final presetJson = await redisService.hget('fh:quota:presets', preset);
        if (presetJson == null) {
          return Response(400, body: jsonEncode({
            'error': 'Preset $preset not found. Run setup to seed defaults.'
          }));
        }

        final presetData = jsonDecode(presetJson) as Map<String, dynamic>;

        // Apply preset values to tenant quota
        await redisService.del('fh:tenant:$id:quota');
        await redisService.hmset('fh:tenant:$id:quota', {
          'max_domains': presetData['max_domains'].toString(),
          'max_rps': presetData['max_rps'].toString(),
          'max_bandwidth': presetData['max_bandwidth'].toString(),
        });

        // Store preset level in metadata
        await redisService.hset('fh:tenant:$id:metadata', 'quota_preset', preset);

        return Response.ok(
          jsonEncode({
            'updated': true,
            'preset': preset,
            'preset_name': presetData['name'],
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      // Manual values - set to "custom"
      await redisService.del('fh:tenant:$id:quota');
      if (json.isNotEmpty) {
        // Remove 'preset' key if present since we're doing manual values
        json.remove('preset');
        final quotaData = json.map((k, v) => MapEntry(k, v.toString()));
        await redisService.hmset('fh:tenant:$id:quota', quotaData);
      }

      // Mark as custom preset in metadata
      await redisService.hset('fh:tenant:$id:metadata', 'quota_preset', 'custom');

      return Response.ok(
        jsonEncode({'updated': true, 'preset': 'custom'}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  /// PUT `/api/tenants/{id}/quota/self-service` - Self-service plan change
  /// Allows tenants to change their own plan with domain count validation.
  /// Downgrades blocked if current domain count exceeds new plan's max_domains.
  /// AGENCY TIER ONLY - Non-Agency tiers use global license limits only
  Future<Response> updateQuotaSelfService(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    // Per-tenant quota system is ONLY available for Agency tier
    if (licenseService != null && !await licenseService!.isAgencyTier()) {
      return Response(
        403,
        body: jsonEncode({
          'error': 'quota_not_available',
          'message': 'Self-service plan changes are only available for Agency tier licenses.',
        }),
        headers: {'content-type': 'application/json'},
      );
    }

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      final preset = json['preset'] as String?;
      if (preset == null || !['1', '2', '3', '4'].contains(preset)) {
        return Response(400, body: jsonEncode({
          'error': 'Invalid preset. Must be 1, 2, 3, or 4.'
        }));
      }

      // Load preset values
      final presetJson = await redisService.hget('fh:quota:presets', preset);
      if (presetJson == null) {
        return Response(400, body: jsonEncode({
          'error': 'Preset $preset not found. Run setup to seed defaults.'
        }));
      }

      final presetData = jsonDecode(presetJson) as Map<String, dynamic>;
      final maxDomains = presetData['max_domains'] as int? ?? 0;

      // Get current domain count
      final domains = await redisService.smembers('fh:tenant:$id:domains');
      final domainCount = domains.length;

      // Validate downgrade - check if domain count exceeds new plan's limit
      // (0 = unlimited, so no restriction)
      if (maxDomains > 0 && domainCount > maxDomains) {
        return Response(400, body: jsonEncode({
          'error': 'Cannot change to this plan: you have $domainCount domains but this plan allows only $maxDomains. Please remove ${domainCount - maxDomains} domain(s) first.',
          'domain_count': domainCount,
          'max_domains': maxDomains,
        }));
      }

      // Apply preset values to tenant quota
      await redisService.del('fh:tenant:$id:quota');
      await redisService.hmset('fh:tenant:$id:quota', {
        'max_domains': presetData['max_domains'].toString(),
        'max_rps': presetData['max_rps'].toString(),
        'max_bandwidth': presetData['max_bandwidth'].toString(),
      });

      // Store preset level in metadata
      await redisService.hset('fh:tenant:$id:metadata', 'quota_preset', preset);

      return Response.ok(
        jsonEncode({
          'updated': true,
          'preset': preset,
          'preset_name': presetData['name'],
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  /// GET `/api/tenants/{id}/metadata` - Get metadata
  Future<Response> getMetadata(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    final metadata = await redisService.hgetall('fh:tenant:$id:metadata');

    return Response.ok(
      jsonEncode({'metadata': metadata}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT `/api/tenants/{id}/metadata` - Update metadata
  Future<Response> updateMetadata(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      await redisService.del('fh:tenant:$id:metadata');
      if (json.isNotEmpty) {
        await redisService.hmset(
          'fh:tenant:$id:metadata',
          json.map((k, v) => MapEntry(k, v.toString())),
        );
      }

      return Response.ok(
        jsonEncode({'updated': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  /// GET `/api/tenants/{id}/apikeys` - List API keys
  Future<Response> listApiKeys(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    // API keys are stored as: fh:tenant:{id}:apikeys (set of key IDs)
    // and fh:tenant:{id}:apikey:{keyid} (hash with key details)
    final keyIds = await redisService.smembers('fh:tenant:$id:apikeys');
    final apiKeys = <Map<String, dynamic>>[];

    for (final keyId in keyIds) {
      final info = await redisService.hgetall('fh:tenant:$id:apikey:$keyId');
      if (info.isNotEmpty) {
        apiKeys.add({
          'id': keyId,
          'name': info['name'],
          'created_at': info['created_at'] != null ? int.tryParse(info['created_at']!) : null,
          // Never expose the actual key value after creation
        });
      }
    }

    return Response.ok(
      jsonEncode({'apikeys': apiKeys}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// Hash an API key using SHA-256
  String _hashApiKey(String key) {
    final bytes = utf8.encode(key);
    final digest = sha256.convert(bytes);
    return digest.toString();
  }

  /// POST `/api/tenants/{id}/apikeys` - Create API key
  Future<Response> createApiKey(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    // Check per-tenant quota - ONLY for Agency tier licenses
    // Non-Agency tiers have no per-tenant API key limits
    if (licenseService != null && await licenseService!.isAgencyTier()) {
      final quotaCheck = await quotaService.checkApiKeyQuota(id);
      if (quotaCheck != null) return quotaCheck;
    }

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final name = json['name'] as String? ?? 'API Key';

      // Generate key ID and secret
      final keyId = 'key_${_uuid.v4().substring(0, 8)}';
      final keySecret = _uuid.v4().replaceAll('-', '');
      final fullKey = 'fh_$keyId$keySecret';

      // Hash the key for secure storage (never store plaintext)
      final keyHash = _hashApiKey(fullKey);

      // Add to key ID set
      await redisService.sadd('fh:tenant:$id:apikeys', keyId);

      // Store key info as hash (include key_hash for lookup deletion)
      await redisService.hmset('fh:tenant:$id:apikey:$keyId', {
        'name': name,
        'created_at': (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString(),
        'key_hash': keyHash, // Store hash for deletion lookup
      });

      // Store hashed key lookup (for API authentication)
      await redisService.set('fh:apikey:$keyHash', id);

      return Response.ok(
        jsonEncode({
          'id': keyId,
          'key': fullKey, // Only returned once at creation (plaintext)
          'name': name,
          'created': true,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  /// DELETE `/api/tenants/{id}/apikeys/{kid}` - Delete API key
  Future<Response> deleteApiKey(Request request, String id, String kid) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    final exists = await redisService.sismember('fh:tenant:$id:apikeys', kid);
    if (!exists) {
      return Response(404, body: jsonEncode({'error': 'API key not found'}));
    }

    // Get the key hash before deleting (needed to remove lookup key)
    final keyInfo = await redisService.hgetall('fh:tenant:$id:apikey:$kid');
    final keyHash = keyInfo['key_hash'];

    // Remove from set and delete the key details hash
    await redisService.srem('fh:tenant:$id:apikeys', kid);
    await redisService.del('fh:tenant:$id:apikey:$kid');

    // Delete the lookup key using the stored hash
    if (keyHash != null) {
      await redisService.del('fh:apikey:$keyHash');
    }

    return Response.ok(
      jsonEncode({'deleted': true}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET `/api/tenants/{id}/audit` - Get audit log
  Future<Response> getAuditLog(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    final entries = await redisService.lrange('fh:tenant:$id:audit', 0, 99);
    final audit = entries.map((e) => jsonDecode(e)).toList();

    return Response.ok(
      jsonEncode({'audit': audit}),
      headers: {'content-type': 'application/json'},
    );
  }

  // ============================================================
  // GLOBAL DEFAULTS ENDPOINTS (Super-Admin Only)
  // ============================================================

  /// GET /api/config/defaults - Get global config defaults
  Future<Response> getGlobalConfigDefaults(Request request) async {
    // SECURITY: Super-admin only
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    final defaults = await redisService.hgetall('fh:config:defaults');

    return Response.ok(
      jsonEncode({'defaults': defaults}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT /api/config/defaults - Update global config defaults
  Future<Response> updateGlobalConfigDefaults(Request request) async {
    // SECURITY: Super-admin only
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      // Clear and set new defaults
      await redisService.del('fh:config:defaults');
      if (json.isNotEmpty) {
        await redisService.hmset(
          'fh:config:defaults',
          json.map((k, v) => MapEntry(k, v.toString())),
        );
      }

      return Response.ok(
        jsonEncode({'updated': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  // ============================================================
  // GLOBAL DOS DEFAULTS ENDPOINTS (Super-Admin Only)
  // ============================================================

  /// GET /api/config/dos-defaults - Get global DoS protection defaults
  Future<Response> getGlobalDosDefaults(Request request) async {
    // SECURITY: Super-admin only
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    final defaults = await redisService.hgetall('fh:config:dos:defaults');

    return Response.ok(
      jsonEncode({'defaults': defaults}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT /api/config/dos-defaults - Update global DoS protection defaults
  Future<Response> updateGlobalDosDefaults(Request request) async {
    // SECURITY: Super-admin only
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      // Clear and set new defaults
      await redisService.del('fh:config:dos:defaults');
      if (json.isNotEmpty) {
        await redisService.hmset(
          'fh:config:dos:defaults',
          json.map((k, v) => MapEntry(k, v.toString())),
        );
      }

      // Notify fh-client instances to reload DoS defaults
      await redisService.publish(
        'fh:routes:updates',
        jsonEncode({'action': 'dos_defaults_updated'}),
      );

      return Response.ok(
        jsonEncode({'updated': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  // ============================================================
  // QUOTA PRESETS ENDPOINTS (Super-Admin Only, Agency Tier Only)
  // ============================================================

  /// GET /api/config/quota-presets - Get all quota presets
  /// Returns presets 1-4 with name, max_domains, max_rps, max_bandwidth
  /// AGENCY TIER ONLY - Non-Agency tiers use global license limits only
  Future<Response> getQuotaPresets(Request request) async {
    // SECURITY: Super-admin only
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    // Per-tenant quota system is ONLY available for Agency tier
    if (licenseService != null && !await licenseService!.isAgencyTier()) {
      return Response(
        403,
        body: jsonEncode({
          'error': 'quota_not_available',
          'message': 'Quota presets are only available for Agency tier licenses.',
        }),
        headers: {'content-type': 'application/json'},
      );
    }

    final presetsRaw = await redisService.hgetall('fh:quota:presets');

    // Parse JSON values and return as structured data
    final presets = <String, Map<String, dynamic>>{};
    for (final entry in presetsRaw.entries) {
      try {
        presets[entry.key] = jsonDecode(entry.value) as Map<String, dynamic>;
      } catch (e) {
        // Skip malformed entries
      }
    }

    return Response.ok(
      jsonEncode({'presets': presets}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT /api/config/quota-presets - Update quota presets
  /// Expects: {"1": {"name": "Starter", "max_domains": 1, ...}, "2": {...}, ...}
  /// Only levels 1-4 are accepted; other keys are ignored
  /// AGENCY TIER ONLY - Non-Agency tiers use global license limits only
  Future<Response> updateQuotaPresets(Request request) async {
    // SECURITY: Super-admin only
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    // Per-tenant quota system is ONLY available for Agency tier
    if (licenseService != null && !await licenseService!.isAgencyTier()) {
      return Response(
        403,
        body: jsonEncode({
          'error': 'quota_not_available',
          'message': 'Quota presets are only available for Agency tier licenses.',
        }),
        headers: {'content-type': 'application/json'},
      );
    }

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      // Only allow levels 1-4 (hardcoded)
      const allowedLevels = ['1', '2', '3', '4'];

      for (final level in allowedLevels) {
        if (json.containsKey(level)) {
          final preset = json[level] as Map<String, dynamic>;

          // Validate required fields
          if (!preset.containsKey('name') ||
              !preset.containsKey('max_domains') ||
              !preset.containsKey('max_rps') ||
              !preset.containsKey('max_bandwidth') ||
              !preset.containsKey('price_monthly') ||
              !preset.containsKey('price_yearly')) {
            return Response(400, body: jsonEncode({
              'error': 'Preset $level missing required fields: name, max_domains, max_rps, max_bandwidth, price_monthly, price_yearly'
            }));
          }

          // Validate pricing fields are non-negative integers
          final priceMonthly = preset['price_monthly'];
          final priceYearly = preset['price_yearly'];
          if (priceMonthly is! int || priceMonthly < 0) {
            return Response(400, body: jsonEncode({
              'error': 'Preset $level price_monthly must be a non-negative integer (cents)'
            }));
          }
          if (priceYearly is! int || priceYearly < 0) {
            return Response(400, body: jsonEncode({
              'error': 'Preset $level price_yearly must be a non-negative integer (cents)'
            }));
          }

          // Store as JSON string
          await redisService.hset(
            'fh:quota:presets',
            level,
            jsonEncode(preset),
          );
        }
      }

      return Response.ok(
        jsonEncode({'updated': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  // ============================================================
  // SUPER-ADMIN API KEY ENDPOINTS (Super-Admin Only)
  // ============================================================

  /// GET /api/admin/apikeys - List super-admin API keys
  Future<Response> listAdminApiKeys(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    // Get all admin API key IDs
    final keyIds = await redisService.smembers('fh:admin:apikeys');
    final apiKeys = <Map<String, dynamic>>[];

    for (final keyId in keyIds) {
      final info = await redisService.hgetall('fh:admin:apikey:$keyId');
      if (info.isNotEmpty) {
        apiKeys.add({
          'id': keyId,
          'name': info['name'],
          'created_at': info['created_at'] != null
              ? int.tryParse(info['created_at']!)
              : null,
          'last_used_at': info['last_used_at'] != null
              ? int.tryParse(info['last_used_at']!)
              : null,
          // Never expose the actual key value after creation
        });
      }
    }

    return Response.ok(
      jsonEncode({'apikeys': apiKeys}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST /api/admin/apikeys - Create super-admin API key
  Future<Response> createAdminApiKey(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final name = json['name'] as String? ?? 'Admin API Key';

      // Generate key ID and secret
      final keyId = 'key_${_uuid.v4().substring(0, 8)}';
      final keySecret = _uuid.v4().replaceAll('-', '');
      final fullKey = 'fh_$keyId$keySecret';

      // Hash the key for secure storage
      final keyHash = _hashApiKey(fullKey);

      // Add to admin key ID set
      await redisService.sadd('fh:admin:apikeys', keyId);

      // Store key info as hash
      await redisService.hmset('fh:admin:apikey:$keyId', {
        'name': name,
        'created_at': (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString(),
        'key_hash': keyHash,
      });

      // Store hashed key lookup with special "__super__" sentinel
      await redisService.set('fh:apikey:$keyHash', '__super__');

      return Response.ok(
        jsonEncode({
          'id': keyId,
          'key': fullKey, // Only returned once at creation
          'name': name,
          'created': true,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  /// DELETE `/api/admin/apikeys/{kid}` - Delete super-admin API key
  Future<Response> deleteAdminApiKey(Request request, String kid) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    final exists = await redisService.sismember('fh:admin:apikeys', kid);
    if (!exists) {
      return Response(404, body: jsonEncode({'error': 'API key not found'}));
    }

    // Get the key hash before deleting
    final keyInfo = await redisService.hgetall('fh:admin:apikey:$kid');
    final keyHash = keyInfo['key_hash'];

    // Remove from set and delete the key details
    await redisService.srem('fh:admin:apikeys', kid);
    await redisService.del('fh:admin:apikey:$kid');

    // Delete the lookup key
    if (keyHash != null) {
      await redisService.del('fh:apikey:$keyHash');
    }

    return Response.ok(
      jsonEncode({'deleted': true}),
      headers: {'content-type': 'application/json'},
    );
  }
}
