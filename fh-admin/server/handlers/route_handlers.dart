import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:uuid/uuid.dart';

import '../auth_service.dart';
import '../redis_service.dart';
import '../middleware/auth_middleware.dart';

class RouteHandlers {
  final RedisService redisService;
  final AuthService authService;
  final _uuid = const Uuid();

  RouteHandlers({
    required this.redisService,
    required this.authService,
  });

  /// GET /api/tenants/<id>/routes - List routes
  Future<Response> list(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    // Routes are stored as hash: field = route_id, value = JSON
    final routesHash = await redisService.hgetall('fh:tenant:$id:routes');
    print('[DEBUG] LIST routes - raw from Redis: $routesHash');

    final routes = routesHash.entries.map((e) {
      final routeData = jsonDecode(e.value) as Map<String, dynamic>;
      print('[DEBUG] LIST routes - parsed route ${e.key}: $routeData');
      return {'id': e.key, ...routeData};
    }).toList();

    // Sort by priority
    routes.sort((a, b) => ((b['priority'] ?? 0) as int).compareTo((a['priority'] ?? 0) as int));

    print('[DEBUG] LIST routes - returning ${routes.length} routes');

    return Response.ok(
      jsonEncode({'routes': routes}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST /api/tenants/<id>/routes - Create route
  Future<Response> create(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      print('[DEBUG] CREATE route - received JSON: $json');

      // Generate route ID
      final routeId = json['id'] as String? ?? _uuid.v4().substring(0, 8);

      // Build route object (without id - it's the hash field name)
      // Store upstreams as array, but also set 'upstream' for fh-client compatibility
      final upstreams = json['upstreams'] as List<dynamic>? ?? [];
      final primaryUpstream = json['upstream'] ?? (upstreams.isNotEmpty ? upstreams[0]['url'] : null);

      print('[DEBUG] CREATE route - upstreams from JSON: $upstreams');
      print('[DEBUG] CREATE route - primaryUpstream: $primaryUpstream');

      final routeData = {
        'host': json['host'] ?? '*',
        'path_prefix': json['path_prefix'] ?? '/',
        'upstream': primaryUpstream,
        'upstreams': upstreams,
        if (json['health_check_path'] != null) 'health_check_path': json['health_check_path'],
        if (json['health_check_interval'] != null) 'health_check_interval': json['health_check_interval'],
        'priority': json['priority'] ?? 0,
        'enabled': json['enabled'] ?? true,
      };

      print('[DEBUG] CREATE route - routeData to save: $routeData');

      // Store as hash field
      await redisService.hset('fh:tenant:$id:routes', routeId, jsonEncode(routeData));

      // Publish update
      await redisService.publish('fh:routes:updates', jsonEncode({
        'action': 'route_created',
        'tenant_id': id,
        'route_id': routeId,
      }));

      return Response.ok(
        jsonEncode({'route': {'id': routeId, ...routeData}, 'created': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  /// GET /api/tenants/<id>/routes/<rid> - Get route
  Future<Response> get(Request request, String id, String rid) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    final routeJson = await redisService.hget('fh:tenant:$id:routes', rid);
    if (routeJson == null) {
      return Response(404, body: jsonEncode({'error': 'Route not found'}));
    }

    final routeData = jsonDecode(routeJson) as Map<String, dynamic>;
    return Response.ok(
      jsonEncode({'route': {'id': rid, ...routeData}}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT /api/tenants/<id>/routes/<rid> - Update route
  Future<Response> update(Request request, String id, String rid) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      print('[DEBUG] UPDATE route $rid - received JSON: $json');

      final existingJson = await redisService.hget('fh:tenant:$id:routes', rid);
      if (existingJson == null) {
        return Response(404, body: jsonEncode({'error': 'Route not found'}));
      }

      final routeData = jsonDecode(existingJson) as Map<String, dynamic>;
      print('[DEBUG] UPDATE route $rid - existing data: $routeData');

      // Update route fields
      if (json.containsKey('host')) routeData['host'] = json['host'];
      if (json.containsKey('path_prefix')) routeData['path_prefix'] = json['path_prefix'];
      if (json.containsKey('upstream')) routeData['upstream'] = json['upstream'];
      if (json.containsKey('upstreams')) {
        final upstreams = json['upstreams'] as List<dynamic>;
        print('[DEBUG] UPDATE route $rid - upstreams from JSON: $upstreams');
        routeData['upstreams'] = upstreams;
        // Also update 'upstream' for fh-client compatibility
        if (upstreams.isNotEmpty) {
          routeData['upstream'] = upstreams[0]['url'];
        }
      }
      if (json.containsKey('health_check_path')) routeData['health_check_path'] = json['health_check_path'];
      if (json.containsKey('health_check_interval')) routeData['health_check_interval'] = json['health_check_interval'];
      if (json.containsKey('priority')) routeData['priority'] = json['priority'];
      if (json.containsKey('enabled')) routeData['enabled'] = json['enabled'];

      print('[DEBUG] UPDATE route $rid - data to save: $routeData');

      // Save updated route
      await redisService.hset('fh:tenant:$id:routes', rid, jsonEncode(routeData));

      // Publish update
      await redisService.publish('fh:routes:updates', jsonEncode({
        'action': 'route_updated',
        'tenant_id': id,
        'route_id': rid,
      }));

      return Response.ok(
        jsonEncode({'route': {'id': rid, ...routeData}, 'updated': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  /// DELETE /api/tenants/<id>/routes/<rid> - Delete route
  Future<Response> delete(Request request, String id, String rid) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    final exists = await redisService.hexists('fh:tenant:$id:routes', rid);
    if (!exists) {
      return Response(404, body: jsonEncode({'error': 'Route not found'}));
    }

    await redisService.hdel('fh:tenant:$id:routes', rid);

    // Publish update
    await redisService.publish('fh:routes:updates', jsonEncode({
      'action': 'route_deleted',
      'tenant_id': id,
      'route_id': rid,
    }));

    return Response.ok(
      jsonEncode({'deleted': true}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST /api/tenants/<id>/routes/reorder - Reorder routes
  Future<Response> reorder(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final order = (json['order'] as List).cast<String>();

      // Get all routes from hash
      final routesHash = await redisService.hgetall('fh:tenant:$id:routes');

      // Update priorities based on order
      final reordered = <Map<String, dynamic>>[];
      for (var i = 0; i < order.length; i++) {
        final rid = order[i];
        final routeJson = routesHash[rid];
        if (routeJson != null) {
          final routeData = jsonDecode(routeJson) as Map<String, dynamic>;
          routeData['priority'] = order.length - i;
          // Save updated priority
          await redisService.hset('fh:tenant:$id:routes', rid, jsonEncode(routeData));
          reordered.add({'id': rid, ...routeData});
        }
      }

      // Add any routes not in the order list with priority 0
      for (final entry in routesHash.entries) {
        if (!order.contains(entry.key)) {
          final routeData = jsonDecode(entry.value) as Map<String, dynamic>;
          routeData['priority'] = 0;
          await redisService.hset('fh:tenant:$id:routes', entry.key, jsonEncode(routeData));
          reordered.add({'id': entry.key, ...routeData});
        }
      }

      // Publish update
      await redisService.publish('fh:routes:updates', jsonEncode({
        'action': 'routes_reordered',
        'tenant_id': id,
      }));

      return Response.ok(
        jsonEncode({'reordered': true, 'routes': reordered}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }
}
