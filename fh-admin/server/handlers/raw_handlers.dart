import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../auth_service.dart';
import '../redis_service.dart';
import '../middleware/auth_middleware.dart';

class RawHandlers {
  final RedisService redisService;
  final AuthService authService;

  RawHandlers({
    required this.redisService,
    required this.authService,
  });

  /// GET /api/raw/keys?pattern=* - Scan for keys
  Future<Response> scanKeys(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    final pattern = request.url.queryParameters['pattern'] ?? '*';
    final keys = await redisService.scan(pattern);

    return Response.ok(
      jsonEncode({'keys': keys, 'count': keys.length}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET `/api/raw/key/{key}` - Get key value
  Future<Response> getKey(Request request, String key) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    // URL decode the key (it may contain colons)
    final decodedKey = Uri.decodeComponent(key);

    final exists = await redisService.exists(decodedKey);
    if (!exists) {
      return Response(404, body: jsonEncode({'error': 'Key not found'}));
    }

    final type = await redisService.type(decodedKey);
    dynamic value;

    switch (type) {
      case 'string':
        value = await redisService.get(decodedKey);
        break;
      case 'hash':
        value = await redisService.hgetall(decodedKey);
        break;
      case 'set':
        final members = await redisService.smembers(decodedKey);
        value = members.toList();
        break;
      case 'list':
        value = await redisService.lrange(decodedKey, 0, -1);
        break;
      case 'zset':
        value = await redisService.zrangebyscore(decodedKey, '-inf', '+inf');
        break;
      default:
        value = null;
    }

    final ttl = await redisService.ttl(decodedKey);

    return Response.ok(
      jsonEncode({
        'key': decodedKey,
        'type': type,
        'value': value,
        'ttl': ttl,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT `/api/raw/key/{key}` - Set key value
  Future<Response> setKey(Request request, String key) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      final decodedKey = Uri.decodeComponent(key);
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      final type = json['type'] as String? ?? 'string';
      final value = json['value'];
      final ttl = json['ttl'] as int?;

      switch (type) {
        case 'string':
          await redisService.set(decodedKey, value.toString(), expireSeconds: ttl);
          break;
        case 'hash':
          await redisService.del(decodedKey);
          if (value is Map<String, dynamic>) {
            await redisService.hmset(
              decodedKey,
              value.map((k, v) => MapEntry(k, v.toString())),
            );
          }
          break;
        case 'set':
          await redisService.del(decodedKey);
          if (value is List) {
            for (final v in value) {
              await redisService.sadd(decodedKey, v.toString());
            }
          }
          break;
        case 'list':
          await redisService.del(decodedKey);
          if (value is List) {
            for (final v in value) {
              await redisService.rpush(decodedKey, v.toString());
            }
          }
          break;
        default:
          return Response(400, body: jsonEncode({'error': 'Unsupported type: $type'}));
      }

      if (ttl != null && type != 'string') {
        await redisService.expire(decodedKey, ttl);
      }

      return Response.ok(
        jsonEncode({'key': decodedKey, 'set': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  /// DELETE `/api/raw/key/{key}` - Delete key
  Future<Response> deleteKey(Request request, String key) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    final decodedKey = Uri.decodeComponent(key);
    await redisService.del(decodedKey);

    return Response.ok(
      jsonEncode({'key': decodedKey, 'deleted': true}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST /api/raw/command - Execute raw Redis command
  Future<Response> executeCommand(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final args = (json['command'] as List).cast<String>();

      if (args.isEmpty) {
        return Response(400, body: jsonEncode({'error': 'command is required'}));
      }

      // Block dangerous commands
      final dangerous = ['FLUSHDB', 'FLUSHALL', 'SHUTDOWN', 'DEBUG', 'CONFIG'];
      if (dangerous.contains(args[0].toUpperCase())) {
        return Response(403, body: jsonEncode({'error': 'Command not allowed: ${args[0]}'}));
      }

      final result = await redisService.rawCommand(args);

      return Response.ok(
        jsonEncode({'command': args.join(' '), 'result': result}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  /// POST /api/pubsub/publish - Publish to Redis channel
  Future<Response> publish(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      final channel = json['channel'] as String? ?? 'fh:routes:updates';
      final message = json['message'] ?? json;

      await redisService.publish(channel, jsonEncode(message));

      return Response.ok(
        jsonEncode({'published': true, 'channel': channel}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }
}
