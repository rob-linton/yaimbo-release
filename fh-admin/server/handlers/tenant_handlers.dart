import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../auth_service.dart';
import '../redis_service.dart';
import '../middleware/auth_middleware.dart';
import '../services/license_service.dart';
import '../services/email_service.dart';
import '../services/yaimbo_email_service.dart';

class TenantHandlers {
  final RedisService redisService;
  final AuthService authService;
  final LicenseService? licenseService;
  final EmailService? emailService;
  final YaimboEmailService? yaimboEmailService;

  TenantHandlers({
    required this.redisService,
    required this.authService,
    this.licenseService,
    this.emailService,
    this.yaimboEmailService,
  });

  /// GET /api/tenants - List all tenants (super-admin) or own tenant (tenant-admin)
  /// Note: Default tenant is hidden from non-super-admins (super-admin only)
  Future<Response> list(Request request) async {
    final session = getSession(request);
    if (session == null) {
      return Response(401, body: jsonEncode({'error': 'Not authenticated'}));
    }

    if (session.isSuperAdmin) {
      // Super admin sees all tenants (including default)
      final tenants = await redisService.smembers('fh:tenants');
      return Response.ok(
        jsonEncode({'tenants': tenants.toList()}),
        headers: {'content-type': 'application/json'},
      );
    } else {
      // Tenant admin sees only their tenant (never "default")
      // Default tenant is reserved for super-admin management only
      if (session.tenantId == 'default') {
        // Should never happen - tenant users can't belong to default
        return Response.ok(
          jsonEncode({'tenants': <String>[]}),
          headers: {'content-type': 'application/json'},
        );
      }
      return Response.ok(
        jsonEncode({'tenants': [session.tenantId]}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// POST /api/tenants - Create tenant (super-admin only)
  ///
  /// Password is optional - tenants set their own password via invitation email.
  /// If SMTP is configured and email is provided, an invitation is automatically sent.
  Future<Response> create(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final tenantId = json['id'] as String?;

      if (tenantId == null || tenantId.isEmpty) {
        return Response(400, body: jsonEncode({'error': 'id is required'}));
      }

      // Validate tenant ID format (DNS-compatible)
      final regex = RegExp(r'^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$');
      if (!regex.hasMatch(tenantId)) {
        return Response(400, body: jsonEncode({'error': 'Invalid tenant ID format'}));
      }

      // Check if tenant already exists
      final exists = await redisService.sismember('fh:tenants', tenantId);
      if (exists) {
        return Response(409, body: jsonEncode({'error': 'Tenant already exists'}));
      }

      // Check license global tenant quota
      // Note: "default" tenant doesn't count toward the quota
      if (licenseService != null) {
        final tenantQuotaCheck = await licenseService!.checkGlobalTenantQuota();
        if (tenantQuotaCheck != null) return tenantQuotaCheck;
      }

      // Create tenant with defaults
      // Tenant starts disabled - they'll be enabled after accepting invitation
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await redisService.sadd('fh:tenants', tenantId);
      await redisService.set('fh:tenant:$tenantId:enabled', 'false');
      await redisService.set('fh:tenant:$tenantId:status', json['status'] ?? 'pending');
      await redisService.set('fh:tenant:$tenantId:created_at', now.toString());
      await redisService.set('fh:tenant:$tenantId:updated_at', now.toString());

      // Set password if provided (for backward compatibility / manual setup)
      // If password is set, tenant is enabled immediately
      if (json['password'] != null && (json['password'] as String).isNotEmpty) {
        await authService.setTenantPassword(tenantId, json['password'] as String);
        await redisService.set('fh:tenant:$tenantId:password_set', 'true');
        await redisService.set('fh:tenant:$tenantId:enabled', 'true');
        await redisService.set('fh:tenant:$tenantId:status', 'active');
      }

      // Set metadata if provided
      if (json['metadata'] != null) {
        await redisService.hmset(
          'fh:tenant:$tenantId:metadata',
          (json['metadata'] as Map<String, dynamic>).map((k, v) => MapEntry(k, v.toString())),
        );
      }

      // Assign default plan and quotas
      // If quota was explicitly provided, use that; otherwise use plan quotas
      final defaultPlanId = json['plan'] as String? ?? 'free';

      // Set plan in metadata
      await redisService.hset('fh:tenant:$tenantId:metadata', 'plan', defaultPlanId);
      await redisService.hset(
          'fh:tenant:$tenantId:metadata', 'plan_changed_at', now.toString());

      if (json['quota'] != null) {
        // Use explicitly provided quotas
        await redisService.hmset(
          'fh:tenant:$tenantId:quota',
          (json['quota'] as Map<String, dynamic>)
              .map((k, v) => MapEntry(k, v.toString())),
        );
      } else {
        // Get quotas from the assigned plan
        final planData = await redisService.hgetall('fh:plan:$defaultPlanId');
        if (planData.isNotEmpty && planData['quotas'] != null) {
          final quotas =
              jsonDecode(planData['quotas']!) as Map<String, dynamic>;
          await redisService.hmset(
            'fh:tenant:$tenantId:quota',
            quotas.map((k, v) => MapEntry(k, v.toString())),
          );
        }
      }

      // Routes hash will be created when first route is added (no initialization needed)

      // Auto-send invitation if:
      // 1. No password was set (invitation flow)
      // 2. Email is provided in metadata
      // 3. Yaimbo relay or SMTP is configured
      String? invitationStatus;
      final metadata = json['metadata'] as Map<String, dynamic>?;
      final email = metadata?['email'] as String?;
      final hasPassword = json['password'] != null && (json['password'] as String).isNotEmpty;

      if (!hasPassword && email != null && email.isNotEmpty) {
        // Check which email service is available
        final yaimboAvailable = yaimboEmailService != null &&
            await yaimboEmailService!.isAvailable();
        final smtpConfig = emailService != null
            ? await emailService!.getSmtpConfig()
            : null;
        final smtpAvailable = smtpConfig != null && smtpConfig.isConfigured;

        if (yaimboAvailable || smtpAvailable) {
          // Generate invite token
          final token = await authService.generateInviteToken(tenantId);

          // Build invite URL from request
          final host = request.requestedUri.host;
          final port = request.requestedUri.port;
          final scheme = request.headers['x-forwarded-proto'] ?? request.requestedUri.scheme;
          final baseUrl = port == 80 || port == 443 || port == 8888
              ? '$scheme://$host'
              : '$scheme://$host:$port';
          final inviteUrl = '$baseUrl/_admin/invite/$token';

          // Get company name for personalized email
          final companyName = metadata?['company_name'] as String?;

          // Send invitation email - prefer yaimbo relay, fall back to SMTP
          bool sent = false;
          if (yaimboAvailable) {
            final result = await yaimboEmailService!.sendTenantInvitation(
              tenantId: tenantId,
              toEmail: email,
              inviteUrl: inviteUrl,
              companyName: companyName,
            );
            sent = result.success;
          } else if (smtpAvailable && emailService != null) {
            sent = await emailService!.sendTenantInvitation(
              tenantId: tenantId,
              email: email,
              inviteUrl: inviteUrl,
              companyName: companyName,
            );
          }

          invitationStatus = sent ? 'sent' : 'failed';
        } else {
          invitationStatus = 'email_not_configured';
        }
      }

      return Response.ok(
        jsonEncode({
          'id': tenantId,
          'created': true,
          if (invitationStatus != null) 'invitation': invitationStatus,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  /// GET `/api/tenants/{id}` - Get tenant details
  Future<Response> get(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    final exists = await redisService.sismember('fh:tenants', id);
    if (!exists) {
      return Response(404, body: jsonEncode({'error': 'Tenant not found'}));
    }

    final enabled = await redisService.get('fh:tenant:$id:enabled');
    final status = await redisService.get('fh:tenant:$id:status');
    final createdAt = await redisService.get('fh:tenant:$id:created_at');
    final metadata = await redisService.hgetall('fh:tenant:$id:metadata');
    final config = await redisService.hgetall('fh:tenant:$id:config');
    final quota = await redisService.hgetall('fh:tenant:$id:quota');
    // Routes are stored as a hash: field = route_id, value = JSON
    final routesHash = await redisService.hgetall('fh:tenant:$id:routes');
    final routes = routesHash.entries.map((e) {
      final routeData = jsonDecode(e.value) as Map<String, dynamic>;
      return {'id': e.key, ...routeData};
    }).toList();
    final domains = await _getTenantDomains(id);
    final hasPassword = await redisService.exists('fh:tenant:$id:password');

    return Response.ok(
      jsonEncode({
        'id': id,
        'enabled': enabled == 'true' || enabled == '1',
        'status': status ?? 'active',
        'created_at': createdAt != null ? int.tryParse(createdAt) : null,
        'metadata': metadata,
        'config': config,
        'quota': quota,
        'routes': routes,
        'domains': domains,
        'has_password': hasPassword,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  Future<List<String>> _getTenantDomains(String tenantId) async {
    // Domains are stored in tenant's domain set
    final domains = await redisService.smembers('fh:tenant:$tenantId:domains');
    return domains.toList();
  }

  /// PUT `/api/tenants/{id}` - Update tenant
  Future<Response> update(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    final exists = await redisService.sismember('fh:tenants', id);
    if (!exists) {
      return Response(404, body: jsonEncode({'error': 'Tenant not found'}));
    }

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      if (json.containsKey('enabled')) {
        await redisService.set(
          'fh:tenant:$id:enabled',
          json['enabled'] == true ? 'true' : 'false',
        );
      }

      if (json.containsKey('status')) {
        await redisService.set('fh:tenant:$id:status', json['status'] as String);
      }

      if (json.containsKey('metadata')) {
        await redisService.del('fh:tenant:$id:metadata');
        await redisService.hmset(
          'fh:tenant:$id:metadata',
          (json['metadata'] as Map<String, dynamic>).map((k, v) => MapEntry(k, v.toString())),
        );
      }

      // Update timestamp
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await redisService.set('fh:tenant:$id:updated_at', now.toString());

      return Response.ok(
        jsonEncode({'updated': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  /// DELETE `/api/tenants/{id}` - Delete tenant (cascade)
  Future<Response> delete(Request request, String id) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    final exists = await redisService.sismember('fh:tenants', id);
    if (!exists) {
      return Response(404, body: jsonEncode({'error': 'Tenant not found'}));
    }

    // Cascade delete: domains, routes, config, etc.
    final domains = await _getTenantDomains(id);
    for (final domain in domains) {
      await redisService.del('fh:domain:$domain');
      await redisService.del('fh:domain:$domain:verified_at');
    }

    // Delete all tenant keys
    final keys = await redisService.scan('fh:tenant:$id:*');
    if (keys.isNotEmpty) {
      await redisService.delMultiple(keys);
    }

    // Remove from tenants set
    await redisService.srem('fh:tenants', id);

    // Publish update
    await redisService.publish('fh:routes:updates', jsonEncode({'action': 'reload_all'}));

    return Response.ok(
      jsonEncode({'deleted': true}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT `/api/tenants/{id}/password` - Update password
  Future<Response> updatePassword(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final password = json['password'] as String?;

      if (password == null || password.isEmpty) {
        return Response(400, body: jsonEncode({'error': 'password is required'}));
      }

      await authService.setTenantPassword(id, password);

      // Update timestamp
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await redisService.set('fh:tenant:$id:updated_at', now.toString());

      return Response.ok(
        jsonEncode({'updated': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  /// GET `/api/tenants/{id}/profile` - Get tenant profile (email)
  Future<Response> getProfile(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    try {
      final metadata = await redisService.hgetall('fh:tenant:$id:metadata');
      final email = metadata['contact_email'];

      return Response.ok(
        jsonEncode({'email': email}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  /// PUT `/api/tenants/{id}/profile` - Update tenant profile (email)
  Future<Response> updateProfile(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final email = json['email'] as String?;

      if (email != null) {
        await redisService.hset('fh:tenant:$id:metadata', 'contact_email', email);
      }

      // Update timestamp
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await redisService.set('fh:tenant:$id:updated_at', now.toString());

      return Response.ok(
        jsonEncode({'updated': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  /// PUT `/api/tenants/{id}/password/change` - Update password with verification
  Future<Response> changePassword(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final currentPassword = json['current_password'] as String?;
      final newPassword = json['new_password'] as String?;

      if (currentPassword == null || currentPassword.isEmpty) {
        return Response(
          400,
          body: jsonEncode({'error': 'current_password is required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      if (newPassword == null || newPassword.isEmpty) {
        return Response(
          400,
          body: jsonEncode({'error': 'new_password is required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      if (newPassword.length < 12) {
        return Response(
          400,
          body: jsonEncode({'error': 'Password must be at least 12 characters'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final success =
          await authService.updateTenantPassword(id, currentPassword, newPassword);

      if (!success) {
        return Response(
          401,
          body: jsonEncode({'error': 'Current password is incorrect'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Update timestamp
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await redisService.set('fh:tenant:$id:updated_at', now.toString());

      return Response.ok(
        jsonEncode({'updated': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  /// PUT `/api/tenants/{id}/status` - Update status
  Future<Response> updateStatus(Request request, String id) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final status = json['status'] as String?;

      if (status == null) {
        return Response(400, body: jsonEncode({'error': 'status is required'}));
      }

      await redisService.set('fh:tenant:$id:status', status);

      // Update timestamp
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await redisService.set('fh:tenant:$id:updated_at', now.toString());

      return Response.ok(
        jsonEncode({'updated': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  /// PUT `/api/tenants/{id}/enabled` - Enable/disable tenant
  Future<Response> updateEnabled(Request request, String id) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final enabled = json['enabled'] as bool?;

      if (enabled == null) {
        return Response(400, body: jsonEncode({'error': 'enabled is required'}));
      }

      await redisService.set('fh:tenant:$id:enabled', enabled ? 'true' : 'false');

      // Update timestamp
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await redisService.set('fh:tenant:$id:updated_at', now.toString());

      return Response.ok(
        jsonEncode({'updated': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }
}
