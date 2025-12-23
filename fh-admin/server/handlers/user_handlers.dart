import 'dart:convert';

import 'package:dbcrypt/dbcrypt.dart';
import 'package:shelf/shelf.dart';
import 'package:uuid/uuid.dart';

import '../auth_service.dart';
import '../redis_service.dart';
import '../middleware/auth_middleware.dart';

class UserHandlers {
  final RedisService redisService;
  final AuthService authService;
  final _uuid = const Uuid();

  UserHandlers({
    required this.redisService,
    required this.authService,
  });

  /// GET `/api/tenants/{id}/users` - List users for tenant
  Future<Response> listUsers(Request request, String tenantId) async {
    final accessCheck = checkTenantAdmin(request, tenantId);
    if (accessCheck != null) return accessCheck;

    final userIds =
        await redisService.smembers('fh:tenant:$tenantId:users');
    final users = <Map<String, dynamic>>[];

    for (final userId in userIds) {
      final userInfo =
          await redisService.hgetall('fh:tenant:$tenantId:user:$userId');
      if (userInfo.isNotEmpty) {
        users.add({
          'id': userId,
          'username': userInfo['username'],
          'role': userInfo['role'] ?? 'operator',
          'enabled': userInfo['enabled'] == 'true',
          'created_at': userInfo['created_at'] != null
              ? int.tryParse(userInfo['created_at']!)
              : null,
          'last_login': userInfo['last_login'] != null
              ? int.tryParse(userInfo['last_login']!)
              : null,
        });
      }
    }

    // Sort by created_at descending
    users.sort((a, b) {
      final aTime = a['created_at'] as int? ?? 0;
      final bTime = b['created_at'] as int? ?? 0;
      return bTime.compareTo(aTime);
    });

    return Response.ok(
      jsonEncode({'users': users}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST `/api/tenants/{id}/users` - Create user
  Future<Response> createUser(Request request, String tenantId) async {
    final accessCheck = checkTenantAdmin(request, tenantId);
    if (accessCheck != null) return accessCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      final username = json['username'] as String?;
      final password = json['password'] as String?;
      final role = json['role'] as String? ?? 'operator';

      if (username == null || username.isEmpty) {
        return Response(
          400,
          body: jsonEncode({'error': 'username is required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      if (password == null || password.length < 8) {
        return Response(
          400,
          body: jsonEncode({'error': 'password must be at least 8 characters'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Validate role
      if (role != 'admin' && role != 'operator') {
        return Response(
          400,
          body: jsonEncode({'error': 'role must be admin or operator'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Check for duplicate username
      final existingUserIds =
          await redisService.smembers('fh:tenant:$tenantId:users');
      for (final userId in existingUserIds) {
        final userInfo =
            await redisService.hgetall('fh:tenant:$tenantId:user:$userId');
        if (userInfo['username'] == username) {
          return Response(
            409,
            body: jsonEncode({'error': 'Username already exists'}),
            headers: {'content-type': 'application/json'},
          );
        }
      }

      // Generate user ID
      final userId = 'user_${_uuid.v4().substring(0, 8)}';
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;

      // Hash password
      final passwordHash = DBCrypt().hashpw(password, DBCrypt().gensalt());

      // Get session for created_by
      final session = getSession(request);
      final createdBy = session?.isSuperAdmin == true
          ? '__super__'
          : session?.tenantId ?? 'unknown';

      // Store user
      await redisService.sadd('fh:tenant:$tenantId:users', userId);
      await redisService.hmset('fh:tenant:$tenantId:user:$userId', {
        'username': username,
        'password': passwordHash,
        'role': role,
        'created_at': now.toString(),
        'created_by': createdBy,
        'updated_at': now.toString(),
        'enabled': 'true',
      });

      return Response.ok(
        jsonEncode({
          'id': userId,
          'username': username,
          'role': role,
          'created_at': now,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(
        400,
        body: jsonEncode({'error': 'Invalid request: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// GET `/api/tenants/{id}/users/{uid}` - Get user details
  Future<Response> getUser(
      Request request, String tenantId, String userId) async {
    final accessCheck = checkTenantAdmin(request, tenantId);
    if (accessCheck != null) return accessCheck;

    final userInfo =
        await redisService.hgetall('fh:tenant:$tenantId:user:$userId');

    if (userInfo.isEmpty) {
      return Response(
        404,
        body: jsonEncode({'error': 'User not found'}),
        headers: {'content-type': 'application/json'},
      );
    }

    return Response.ok(
      jsonEncode({
        'id': userId,
        'username': userInfo['username'],
        'role': userInfo['role'] ?? 'operator',
        'enabled': userInfo['enabled'] == 'true',
        'created_at': userInfo['created_at'] != null
            ? int.tryParse(userInfo['created_at']!)
            : null,
        'created_by': userInfo['created_by'],
        'updated_at': userInfo['updated_at'] != null
            ? int.tryParse(userInfo['updated_at']!)
            : null,
        'last_login': userInfo['last_login'] != null
            ? int.tryParse(userInfo['last_login']!)
            : null,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT `/api/tenants/{id}/users/{uid}` - Update user
  Future<Response> updateUser(
      Request request, String tenantId, String userId) async {
    final accessCheck = checkTenantAdmin(request, tenantId);
    if (accessCheck != null) return accessCheck;

    // Check if user exists
    final exists =
        await redisService.sismember('fh:tenant:$tenantId:users', userId);
    if (!exists) {
      return Response(
        404,
        body: jsonEncode({'error': 'User not found'}),
        headers: {'content-type': 'application/json'},
      );
    }

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final updates = <String, String>{'updated_at': now.toString()};

      // Update role if provided
      if (json.containsKey('role')) {
        final role = json['role'] as String;
        if (role != 'admin' && role != 'operator') {
          return Response(
            400,
            body: jsonEncode({'error': 'role must be admin or operator'}),
            headers: {'content-type': 'application/json'},
          );
        }
        updates['role'] = role;
      }

      // Update enabled if provided
      if (json.containsKey('enabled')) {
        updates['enabled'] = json['enabled'] == true ? 'true' : 'false';
      }

      // Apply updates
      for (final entry in updates.entries) {
        await redisService.hset(
          'fh:tenant:$tenantId:user:$userId',
          entry.key,
          entry.value,
        );
      }

      return Response.ok(
        jsonEncode({'updated': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(
        400,
        body: jsonEncode({'error': 'Invalid request: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// DELETE `/api/tenants/{id}/users/{uid}` - Delete user
  Future<Response> deleteUser(
      Request request, String tenantId, String userId) async {
    final accessCheck = checkTenantAdmin(request, tenantId);
    if (accessCheck != null) return accessCheck;

    // Check if user exists
    final exists =
        await redisService.sismember('fh:tenant:$tenantId:users', userId);
    if (!exists) {
      return Response(
        404,
        body: jsonEncode({'error': 'User not found'}),
        headers: {'content-type': 'application/json'},
      );
    }

    // Remove from set and delete hash
    await redisService.srem('fh:tenant:$tenantId:users', userId);
    await redisService.del('fh:tenant:$tenantId:user:$userId');

    return Response.ok(
      jsonEncode({'deleted': true}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT `/api/tenants/{id}/users/{uid}/password` - Update user password
  Future<Response> updateUserPassword(
      Request request, String tenantId, String userId) async {
    final accessCheck = checkTenantAdmin(request, tenantId);
    if (accessCheck != null) return accessCheck;

    // Check if user exists
    final exists =
        await redisService.sismember('fh:tenant:$tenantId:users', userId);
    if (!exists) {
      return Response(
        404,
        body: jsonEncode({'error': 'User not found'}),
        headers: {'content-type': 'application/json'},
      );
    }

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final password = json['password'] as String?;

      if (password == null || password.length < 8) {
        return Response(
          400,
          body: jsonEncode({'error': 'password must be at least 8 characters'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Hash and store new password
      final passwordHash = DBCrypt().hashpw(password, DBCrypt().gensalt());
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;

      await redisService.hset(
        'fh:tenant:$tenantId:user:$userId',
        'password',
        passwordHash,
      );
      await redisService.hset(
        'fh:tenant:$tenantId:user:$userId',
        'updated_at',
        now.toString(),
      );

      return Response.ok(
        jsonEncode({'updated': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(
        400,
        body: jsonEncode({'error': 'Invalid request: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// PUT `/api/tenants/{id}/users/{uid}/enabled` - Enable/disable user
  Future<Response> updateUserEnabled(
      Request request, String tenantId, String userId) async {
    final accessCheck = checkTenantAdmin(request, tenantId);
    if (accessCheck != null) return accessCheck;

    // Check if user exists
    final exists =
        await redisService.sismember('fh:tenant:$tenantId:users', userId);
    if (!exists) {
      return Response(
        404,
        body: jsonEncode({'error': 'User not found'}),
        headers: {'content-type': 'application/json'},
      );
    }

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final enabled = json['enabled'] as bool?;

      if (enabled == null) {
        return Response(
          400,
          body: jsonEncode({'error': 'enabled is required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;

      await redisService.hset(
        'fh:tenant:$tenantId:user:$userId',
        'enabled',
        enabled ? 'true' : 'false',
      );
      await redisService.hset(
        'fh:tenant:$tenantId:user:$userId',
        'updated_at',
        now.toString(),
      );

      return Response.ok(
        jsonEncode({'updated': true, 'enabled': enabled}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(
        400,
        body: jsonEncode({'error': 'Invalid request: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }
}
