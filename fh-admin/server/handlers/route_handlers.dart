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

    final routes = await redisService.getJsonList('fh:tenant:$id:routes') ?? [];

    return Response.ok(
      jsonEncode({'routes': routes}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST /api/tenants/<id>/routes - Create route
  Future<Response> create(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      // Generate route ID
      final routeId = json['id'] as String? ?? _uuid.v4().substring(0, 8);

      // Build route object
      final route = {
        'id': routeId,
        'host': json['host'] ?? '*',
        'path_prefix': json['path_prefix'] ?? '/',
        'upstreams': json['upstreams'] ?? [],
        'health_check_path': json['health_check_path'],
        'health_check_interval': json['health_check_interval'],
        'priority': json['priority'] ?? 0,
        'enabled': json['enabled'] ?? true,
      };

      // Get existing routes and add new one
      final routes = await redisService.getJsonList('fh:tenant:$id:routes') ?? [];
      routes.add(route);

      // Sort by priority
      routes.sort((a, b) => (b['priority'] as int).compareTo(a['priority'] as int));

      await redisService.setJsonList('fh:tenant:$id:routes', routes);

      // Publish update
      await redisService.publish('fh:routes:updates', jsonEncode({
        'action': 'route_created',
        'tenant_id': id,
        'route_id': routeId,
      }));

      return Response.ok(
        jsonEncode({'route': route, 'created': true}),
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

    final routes = await redisService.getJsonList('fh:tenant:$id:routes') ?? [];
    final route = routes.where((r) => r['id'] == rid).firstOrNull;

    if (route == null) {
      return Response(404, body: jsonEncode({'error': 'Route not found'}));
    }

    return Response.ok(
      jsonEncode({'route': route}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT /api/tenants/<id>/routes/<rid> - Update route
  Future<Response> update(Request request, String id, String rid) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      final routes = await redisService.getJsonList('fh:tenant:$id:routes') ?? [];
      final index = routes.indexWhere((r) => r['id'] == rid);

      if (index == -1) {
        return Response(404, body: jsonEncode({'error': 'Route not found'}));
      }

      // Update route fields
      final route = routes[index];
      if (json.containsKey('host')) route['host'] = json['host'];
      if (json.containsKey('path_prefix')) route['path_prefix'] = json['path_prefix'];
      if (json.containsKey('upstreams')) route['upstreams'] = json['upstreams'];
      if (json.containsKey('health_check_path')) route['health_check_path'] = json['health_check_path'];
      if (json.containsKey('health_check_interval')) route['health_check_interval'] = json['health_check_interval'];
      if (json.containsKey('priority')) route['priority'] = json['priority'];
      if (json.containsKey('enabled')) route['enabled'] = json['enabled'];

      routes[index] = route;

      // Sort by priority
      routes.sort((a, b) => (b['priority'] as int).compareTo(a['priority'] as int));

      await redisService.setJsonList('fh:tenant:$id:routes', routes);

      // Publish update
      await redisService.publish('fh:routes:updates', jsonEncode({
        'action': 'route_updated',
        'tenant_id': id,
        'route_id': rid,
      }));

      return Response.ok(
        jsonEncode({'route': route, 'updated': true}),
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

    final routes = await redisService.getJsonList('fh:tenant:$id:routes') ?? [];
    final initialLength = routes.length;
    routes.removeWhere((r) => r['id'] == rid);

    if (routes.length == initialLength) {
      return Response(404, body: jsonEncode({'error': 'Route not found'}));
    }

    await redisService.setJsonList('fh:tenant:$id:routes', routes);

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

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final order = (json['order'] as List).cast<String>();

      final routes = await redisService.getJsonList('fh:tenant:$id:routes') ?? [];

      // Reorder based on provided order
      final reordered = <Map<String, dynamic>>[];
      for (final rid in order) {
        final route = routes.where((r) => r['id'] == rid).firstOrNull;
        if (route != null) {
          reordered.add(route);
        }
      }

      // Add any routes not in the order list
      for (final route in routes) {
        if (!order.contains(route['id'])) {
          reordered.add(route);
        }
      }

      // Update priorities based on order
      for (var i = 0; i < reordered.length; i++) {
        reordered[i]['priority'] = reordered.length - i;
      }

      await redisService.setJsonList('fh:tenant:$id:routes', reordered);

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
