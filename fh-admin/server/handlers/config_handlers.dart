import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shelf/shelf.dart';
import 'package:uuid/uuid.dart';

import '../auth_service.dart';
import '../redis_service.dart';
import '../middleware/auth_middleware.dart';
import '../services/quota_service.dart';

class ConfigHandlers {
  final RedisService redisService;
  final AuthService authService;
  final QuotaService quotaService;
  final _uuid = const Uuid();

  ConfigHandlers({
    required this.redisService,
    required this.authService,
    required this.quotaService,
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
  Future<Response> getQuota(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    final quota = await redisService.hgetall('fh:tenant:$id:quota');

    return Response.ok(
      jsonEncode({'quota': quota}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT `/api/tenants/{id}/quota` - Update quotas
  /// Note: When super-admin manually updates quotas, we set _custom flag
  /// and update plan to 'custom' to indicate non-standard quotas
  Future<Response> updateQuota(Request request, String id) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      await redisService.del('fh:tenant:$id:quota');
      if (json.isNotEmpty) {
        // Add the _custom flag to indicate super-admin customization
        final quotaData = json.map((k, v) => MapEntry(k, v.toString()));
        quotaData['_custom'] = 'true';
        await redisService.hmset('fh:tenant:$id:quota', quotaData);
      }

      // Update plan metadata to 'custom' since quotas are manually set
      await redisService.hset('fh:tenant:$id:metadata', 'plan', 'custom');

      return Response.ok(
        jsonEncode({'updated': true}),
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

    // Check quota before creating
    final quotaCheck = await quotaService.checkApiKeyQuota(id);
    if (quotaCheck != null) return quotaCheck;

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
