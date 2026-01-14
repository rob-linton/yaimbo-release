import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:uuid/uuid.dart';

import '../auth_service.dart';
import '../redis_service.dart';
import '../middleware/auth_middleware.dart';
import '../services/quota_service.dart';
import '../services/license_service.dart';

class RouteHandlers {
  final RedisService redisService;
  final AuthService authService;
  final QuotaService quotaService;
  final LicenseService? licenseService;
  final _uuid = const Uuid();

  RouteHandlers({
    required this.redisService,
    required this.authService,
    required this.quotaService,
    this.licenseService,
  });

  /// GET `/api/tenants/{id}/routes` - List routes
  Future<Response> list(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    // Routes are stored as hash: field = route_id, value = JSON
    final routesHash = await redisService.hgetall('fh:tenant:$id:routes');

    final routes = routesHash.entries.map((e) {
      final routeData = jsonDecode(e.value) as Map<String, dynamic>;
      return {'id': e.key, ...routeData};
    }).toList();

    // Sort by priority
    routes.sort((a, b) => ((b['priority'] ?? 0) as int).compareTo((a['priority'] ?? 0) as int));

    return Response.ok(
      jsonEncode({'routes': routes}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST `/api/tenants/{id}/routes` - Create route
  Future<Response> create(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    // Check license allows writes
    if (licenseService != null) {
      final licenseCheck = await licenseService!.checkLicenseForWrites();
      if (licenseCheck != null) return licenseCheck;
    }

    // Check per-tenant quota - ONLY for Agency tier licenses
    // Non-Agency tiers have no per-tenant route limits
    if (licenseService != null && await licenseService!.isAgencyTier()) {
      final quotaCheck = await quotaService.checkRouteQuota(id);
      if (quotaCheck != null) return quotaCheck;
    }

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      // Validate path_prefix - reject reserved /_admin/ prefix
      final pathPrefix = json['path_prefix'] as String? ?? '/';
      if (pathPrefix.startsWith('/_admin')) {
        return Response(400,
          body: jsonEncode({'error': 'Reserved path prefix: /_admin is reserved for the admin console'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Generate route ID
      final routeId = json['id'] as String? ?? _uuid.v4().substring(0, 8);

      // Build route object (without id - it's the hash field name)
      // Store upstreams as array, but also set 'upstream' for fh-client compatibility
      final upstreams = json['upstreams'] as List<dynamic>? ?? [];
      final primaryUpstream = json['upstream'] ?? (upstreams.isNotEmpty ? upstreams[0]['url'] : null);

      final routeData = {
        'host': json['host'] ?? '*',
        'path_prefix': pathPrefix,
        'upstream': primaryUpstream,
        'upstreams': upstreams,
        if (json['health_check_path'] != null) 'health_check_path': json['health_check_path'],
        if (json['health_check_interval'] != null) 'health_check_interval': json['health_check_interval'],
        'priority': json['priority'] ?? 0,
        'enabled': json['enabled'] ?? true,
      };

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

  /// GET `/api/tenants/{id}/routes/{rid}` - Get route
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

  /// PUT `/api/tenants/{id}/routes/{rid}` - Update route
  Future<Response> update(Request request, String id, String rid) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      final existingJson = await redisService.hget('fh:tenant:$id:routes', rid);
      if (existingJson == null) {
        return Response(404, body: jsonEncode({'error': 'Route not found'}));
      }

      final routeData = jsonDecode(existingJson) as Map<String, dynamic>;

      // Validate path_prefix - reject reserved /_admin/ prefix
      if (json.containsKey('path_prefix')) {
        final pathPrefix = json['path_prefix'] as String? ?? '/';
        if (pathPrefix.startsWith('/_admin')) {
          return Response(400,
            body: jsonEncode({'error': 'Reserved path prefix: /_admin is reserved for the admin console'}),
            headers: {'content-type': 'application/json'},
          );
        }
      }

      // Update route fields
      if (json.containsKey('host')) routeData['host'] = json['host'];
      if (json.containsKey('path_prefix')) routeData['path_prefix'] = json['path_prefix'];
      if (json.containsKey('upstream')) routeData['upstream'] = json['upstream'];
      if (json.containsKey('upstreams')) {
        final upstreams = json['upstreams'] as List<dynamic>;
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

  /// DELETE `/api/tenants/{id}/routes/{rid}` - Delete route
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

  /// POST `/api/tenants/{id}/routes/reorder` - Reorder routes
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

  /// GET `/api/tenants/{id}/routes/{rid}/health` - Get health status for a route
  Future<Response> getRouteHealth(Request request, String id, String rid) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    // Check route exists
    final exists = await redisService.hexists('fh:tenant:$id:routes', rid);
    if (!exists) {
      return Response(404, body: jsonEncode({'error': 'Route not found'}));
    }

    // Get health data from Redis (written by fh-client every 10s)
    final healthKey = 'fh:tenant:$id:routes:$rid:health';
    final healthJson = await redisService.get(healthKey);

    if (healthJson == null) {
      // No health data yet - proxy hasn't synced or route never had traffic
      return Response.ok(
        jsonEncode({
          'route_id': rid,
          'overall_status': 'unknown',
          'upstreams': <dynamic>[],
          'message': 'No health data available. Health status is synced by fh-client every 10 seconds.',
        }),
        headers: {'content-type': 'application/json'},
      );
    }

    try {
      final healthData = jsonDecode(healthJson) as Map<String, dynamic>;
      return Response.ok(
        jsonEncode(healthData),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500, body: jsonEncode({'error': 'Failed to parse health data: $e'}));
    }
  }

  /// GET `/api/tenants/{id}/routes/health` - Get health status for all routes
  Future<Response> getAllRoutesHealth(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    // Get all routes
    final routesHash = await redisService.hgetall('fh:tenant:$id:routes');

    final healthResults = <Map<String, dynamic>>[];

    for (final entry in routesHash.entries) {
      final rid = entry.key;
      final healthKey = 'fh:tenant:$id:routes:$rid:health';
      final healthJson = await redisService.get(healthKey);

      if (healthJson != null) {
        try {
          final healthData = jsonDecode(healthJson) as Map<String, dynamic>;
          healthResults.add(healthData);
        } catch (e) {
          // Skip malformed health data
          healthResults.add({
            'route_id': rid,
            'overall_status': 'unknown',
            'upstreams': <dynamic>[],
            'error': 'Failed to parse health data',
          });
        }
      } else {
        // No health data for this route
        healthResults.add({
          'route_id': rid,
          'overall_status': 'unknown',
          'upstreams': <dynamic>[],
        });
      }
    }

    return Response.ok(
      jsonEncode({'health': healthResults}),
      headers: {'content-type': 'application/json'},
    );
  }
}
