import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../auth_service.dart';
import '../redis_service.dart';
import '../middleware/auth_middleware.dart';

class DomainHandlers {
  final RedisService redisService;
  final AuthService authService;

  DomainHandlers({
    required this.redisService,
    required this.authService,
  });

  /// GET /api/domains - List all domains
  Future<Response> list(Request request) async {
    final session = getSession(request);
    if (session == null) {
      return Response(401, body: jsonEncode({'error': 'Not authenticated'}));
    }

    final allDomains = await redisService.hgetall('fh:domains');

    List<Map<String, dynamic>> domains;
    if (session.isSuperAdmin) {
      domains = allDomains.entries.map((e) => {
        'domain': e.key,
        'tenant_id': e.value,
      }).toList();
    } else {
      domains = allDomains.entries
          .where((e) => e.value == session.tenantId)
          .map((e) => {
            'domain': e.key,
            'tenant_id': e.value,
          })
          .toList();
    }

    return Response.ok(
      jsonEncode({'domains': domains}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST /api/domains - Register domain
  Future<Response> create(Request request) async {
    final session = getSession(request);
    if (session == null) {
      return Response(401, body: jsonEncode({'error': 'Not authenticated'}));
    }

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final domain = json['domain'] as String?;
      final tenantId = json['tenant_id'] as String? ?? session.tenantId;

      if (domain == null || domain.isEmpty) {
        return Response(400, body: jsonEncode({'error': 'domain is required'}));
      }

      // Check tenant access
      if (!session.isSuperAdmin && tenantId != session.tenantId) {
        return Response(403, body: jsonEncode({'error': 'Access denied'}));
      }

      // Check uniqueness
      final existing = await redisService.hget('fh:domains', domain);
      if (existing != null) {
        return Response(409, body: jsonEncode({'error': 'Domain already registered'}));
      }

      // Register domain
      await redisService.hset('fh:domains', domain, tenantId);
      await redisService.setJson('fh:domain:$domain', {
        'tenant_id': tenantId,
        'verified': false,
        'created_at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      });

      return Response.ok(
        jsonEncode({'domain': domain, 'tenant_id': tenantId, 'created': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  /// GET /api/domains/<domain> - Get domain details
  Future<Response> get(Request request, String domain) async {
    final info = await redisService.getJson('fh:domain:$domain');
    if (info == null) {
      return Response(404, body: jsonEncode({'error': 'Domain not found'}));
    }

    final tenantId = info['tenant_id'] as String;
    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    return Response.ok(
      jsonEncode({
        'domain': domain,
        ...info,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// DELETE /api/domains/<domain> - Release domain
  Future<Response> delete(Request request, String domain) async {
    final info = await redisService.getJson('fh:domain:$domain');
    if (info == null) {
      return Response(404, body: jsonEncode({'error': 'Domain not found'}));
    }

    final tenantId = info['tenant_id'] as String;
    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    await redisService.hdel('fh:domains', domain);
    await redisService.del('fh:domain:$domain');

    return Response.ok(
      jsonEncode({'deleted': true}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST /api/domains/<domain>/verify - Initiate DNS verification
  Future<Response> initiateVerify(Request request, String domain) async {
    final info = await redisService.getJson('fh:domain:$domain');
    if (info == null) {
      return Response(404, body: jsonEncode({'error': 'Domain not found'}));
    }

    final tenantId = info['tenant_id'] as String;
    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    // Generate verification token
    final token = 'fh-verify-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';

    // Store pending verification
    await redisService.setJson('fh:domain:$domain:verify', {
      'token': token,
      'created_at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
    }, expireSeconds: 86400); // 24 hour TTL

    return Response.ok(
      jsonEncode({
        'domain': domain,
        'token': token,
        'cname_record': '_fh-verify.$domain',
        'cname_target': '$token.fronthouse.example.com',
        'instructions': 'Add a CNAME record: _fh-verify.$domain -> $token.fronthouse.example.com',
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/domains/<domain>/verify/status - Check verification status
  Future<Response> checkVerifyStatus(Request request, String domain) async {
    final info = await redisService.getJson('fh:domain:$domain');
    if (info == null) {
      return Response(404, body: jsonEncode({'error': 'Domain not found'}));
    }

    final tenantId = info['tenant_id'] as String;
    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    // Check if already verified
    if (info['verified'] == true) {
      return Response.ok(
        jsonEncode({'verified': true, 'verified_at': info['verified_at']}),
        headers: {'content-type': 'application/json'},
      );
    }

    // Get pending verification
    final pendingVerify = await redisService.getJson('fh:domain:$domain:verify');
    if (pendingVerify == null) {
      return Response.ok(
        jsonEncode({'verified': false, 'pending': false}),
        headers: {'content-type': 'application/json'},
      );
    }

    // TODO: Actually perform DNS lookup here
    // For now, return pending status
    return Response.ok(
      jsonEncode({
        'verified': false,
        'pending': true,
        'token': pendingVerify['token'],
        'cname_record': '_fh-verify.$domain',
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST /api/domains/<domain>/transfer - Transfer domain to another tenant
  Future<Response> transfer(Request request, String domain) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    final info = await redisService.getJson('fh:domain:$domain');
    if (info == null) {
      return Response(404, body: jsonEncode({'error': 'Domain not found'}));
    }

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final newTenantId = json['tenant_id'] as String?;

      if (newTenantId == null) {
        return Response(400, body: jsonEncode({'error': 'tenant_id is required'}));
      }

      // Update domain ownership
      await redisService.hset('fh:domains', domain, newTenantId);
      info['tenant_id'] = newTenantId;
      info['verified'] = false; // Reset verification on transfer
      await redisService.setJson('fh:domain:$domain', info);

      return Response.ok(
        jsonEncode({'transferred': true, 'new_tenant_id': newTenantId}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }
}
