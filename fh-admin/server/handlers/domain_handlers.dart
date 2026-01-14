import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shelf/shelf.dart';

import '../auth_service.dart';
import '../redis_service.dart';
import '../middleware/auth_middleware.dart';
import '../services/quota_service.dart';
import '../services/license_service.dart';

class DomainHandlers {
  final RedisService redisService;
  final AuthService authService;
  final QuotaService quotaService;
  final LicenseService? licenseService;

  DomainHandlers({
    required this.redisService,
    required this.authService,
    required this.quotaService,
    this.licenseService,
  });

  /// GET /api/domains - List all domains
  Future<Response> list(Request request) async {
    final session = getSession(request);
    if (session == null) {
      return Response(401, body: jsonEncode({'error': 'Not authenticated'}));
    }

    List<Map<String, dynamic>> domains = [];

    if (session.isSuperAdmin) {
      // Super admin: scan all domain keys
      final domainKeys = await redisService.scan('fh:domain:*');
      for (final key in domainKeys) {
        // Skip sub-keys like fh:domain:example.com:verified_at, :verify:*, :tls:*
        if (key.contains(':verified_at') || key.contains(':verify') || key.contains(':tls:')) continue;
        final domain = key.replaceFirst('fh:domain:', '');
        final tenantId = await redisService.get(key);
        if (tenantId != null) {
          final verifiedAt = await redisService.get('$key:verified_at');
          final tlsConfig = await _getTlsConfig(domain);
          domains.add({
            'domain': domain,
            'tenant_id': tenantId,
            'verified': verifiedAt != null,
            'verified_at': verifiedAt != null ? int.tryParse(verifiedAt) : null,
            'tls': tlsConfig,
          });
        }
      }
    } else {
      // Tenant: get from tenant's domain set
      final tenantDomains = await redisService.smembers('fh:tenant:${session.tenantId}:domains');
      for (final domain in tenantDomains) {
        final verifiedAt = await redisService.get('fh:domain:$domain:verified_at');
        final tlsConfig = await _getTlsConfig(domain);
        domains.add({
          'domain': domain,
          'tenant_id': session.tenantId,
          'verified': verifiedAt != null,
          'verified_at': verifiedAt != null ? int.tryParse(verifiedAt) : null,
          'tls': tlsConfig,
        });
      }
    }

    return Response.ok(
      jsonEncode({'domains': domains}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// Helper to get TLS config for a domain
  Future<Map<String, dynamic>?> _getTlsConfig(String domain) async {
    final mode = await redisService.get('fh:domain:$domain:tls:mode');
    if (mode == null || mode == 'off') return null;

    final status = await redisService.get('fh:domain:$domain:tls:status');
    final expiresAt = await redisService.get('fh:domain:$domain:tls:expires_at');
    final issuedAt = await redisService.get('fh:domain:$domain:tls:issued_at');
    final issuer = await redisService.get('fh:domain:$domain:tls:issuer');
    final subject = await redisService.get('fh:domain:$domain:tls:subject');
    final serialNumber = await redisService.get('fh:domain:$domain:tls:serial_number');
    final signatureAlgorithm = await redisService.get('fh:domain:$domain:tls:signature_algorithm');
    final subjectAltNamesJson = await redisService.get('fh:domain:$domain:tls:subject_alt_names');
    final error = await redisService.get('fh:domain:$domain:tls:error');

    List<String>? subjectAltNames;
    if (subjectAltNamesJson != null) {
      try {
        subjectAltNames = (jsonDecode(subjectAltNamesJson) as List<dynamic>).cast<String>();
      } catch (_) {}
    }

    return {
      'mode': mode,
      'status': status ?? 'pending',
      'expires_at': expiresAt != null ? int.tryParse(expiresAt) : null,
      'issued_at': issuedAt != null ? int.tryParse(issuedAt) : null,
      'issuer': issuer,
      'subject': subject,
      'serial_number': serialNumber,
      'signature_algorithm': signatureAlgorithm,
      'subject_alt_names': subjectAltNames,
      'error': error,
    };
  }

  /// POST /api/domains - Register domain
  Future<Response> create(Request request) async {
    final session = getSession(request);
    if (session == null) {
      return Response(401, body: jsonEncode({'error': 'Not authenticated'}));
    }
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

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

      // Block domains on default tenant
      // Default tenant only handles unmatched/fallback requests and cannot have custom domains
      if (tenantId == 'default') {
        return Response(
          403,
          body: jsonEncode({
            'error': 'Default tenant cannot have custom domains',
            'detail': 'The default tenant only handles unmatched requests and cannot be assigned domains.',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      // Validate tenant exists
      final tenantExists = await redisService.sismember('fh:tenants', tenantId);
      if (!tenantExists) {
        return Response(400, body: jsonEncode({'error': 'Tenant does not exist: $tenantId'}));
      }

      // Check license global domain quota first (all tiers)
      if (licenseService != null) {
        final licenseCheck = await licenseService!.checkGlobalDomainQuota();
        if (licenseCheck != null) return licenseCheck;
      }

      // Check per-tenant quota - ONLY for Agency tier licenses
      // Non-Agency tiers use global license limits only
      if (licenseService != null && await licenseService!.isAgencyTier()) {
        final quotaCheck = await quotaService.checkDomainQuota(tenantId);
        if (quotaCheck != null) return quotaCheck;
      }

      // Check uniqueness - domain key contains tenant_id
      final existing = await redisService.get('fh:domain:$domain');
      if (existing != null) {
        return Response(409, body: jsonEncode({'error': 'Domain already registered'}));
      }

      // Register domain
      await redisService.set('fh:domain:$domain', tenantId);
      await redisService.sadd('fh:tenant:$tenantId:domains', domain);

      // Increment global domain counter
      await redisService.incr('fh:metrics:total:domains');

      return Response.ok(
        jsonEncode({'domain': domain, 'tenant_id': tenantId, 'created': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  /// GET `/api/domains/{domain}` - Get domain details
  Future<Response> get(Request request, String domain) async {
    final tenantId = await redisService.get('fh:domain:$domain');
    if (tenantId == null) {
      return Response(404, body: jsonEncode({'error': 'Domain not found'}));
    }

    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    final verifiedAt = await redisService.get('fh:domain:$domain:verified_at');
    final tlsConfig = await _getTlsConfig(domain);

    return Response.ok(
      jsonEncode({
        'domain': domain,
        'tenant_id': tenantId,
        'verified': verifiedAt != null,
        'verified_at': verifiedAt != null ? int.tryParse(verifiedAt) : null,
        'tls': tlsConfig,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// DELETE `/api/domains/{domain}` - Release domain
  Future<Response> delete(Request request, String domain) async {
    final tenantId = await redisService.get('fh:domain:$domain');
    if (tenantId == null) {
      return Response(404, body: jsonEncode({'error': 'Domain not found'}));
    }

    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    // Remove from tenant's domain set
    await redisService.srem('fh:tenant:$tenantId:domains', domain);
    await redisService.srem('fh:tenant:$tenantId:domains:verified', domain);
    // Delete domain keys
    await redisService.del('fh:domain:$domain');
    await redisService.del('fh:domain:$domain:verified_at');

    // Decrement global domain counter
    await redisService.incrby('fh:metrics:total:domains', -1);

    return Response.ok(
      jsonEncode({'deleted': true}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST `/api/domains/{domain}/verify` - Initiate DNS verification
  Future<Response> initiateVerify(Request request, String domain) async {
    final tenantId = await redisService.get('fh:domain:$domain');
    if (tenantId == null) {
      return Response(404, body: jsonEncode({'error': 'Domain not found'}));
    }

    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    // Generate verification token
    final token = 'yaimbo-verify-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';

    // Store pending verification
    await redisService.set('fh:domain:$domain:verify:token', token, expireSeconds: 86400);

    return Response.ok(
      jsonEncode({
        'domain': domain,
        'verification_token': token,
        'cname_record': '_yaimbo-verify.$domain',
        'cname_target': '$token.yaimbo.example.com',
        'instructions': 'Add a CNAME record: _yaimbo-verify.$domain -> $token.yaimbo.example.com',
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/domains/{domain}/verify/status - Check verification status
  Future<Response> checkVerifyStatus(Request request, String domain) async {
    final tenantId = await redisService.get('fh:domain:$domain');
    if (tenantId == null) {
      return Response(404, body: jsonEncode({'error': 'Domain not found'}));
    }

    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    // Check if already verified
    final verifiedAt = await redisService.get('fh:domain:$domain:verified_at');
    if (verifiedAt != null) {
      return Response.ok(
        jsonEncode({'verified': true, 'verified_at': int.tryParse(verifiedAt)}),
        headers: {'content-type': 'application/json'},
      );
    }

    // Get pending verification token
    final pendingToken = await redisService.get('fh:domain:$domain:verify:token');
    if (pendingToken == null) {
      return Response.ok(
        jsonEncode({
          'verified': false,
          'pending': false,
          'error': 'No pending verification. Please initiate verification first.',
        }),
        headers: {'content-type': 'application/json'},
      );
    }

    // Query Google DNS-over-HTTPS for CNAME record
    final cnameRecord = '_yaimbo-verify.$domain';
    final expectedTarget = '$pendingToken.yaimbo.example.com';

    try {
      final dnsResponse = await http.get(
        Uri.parse('https://dns.google/resolve?name=$cnameRecord&type=CNAME'),
      );

      if (dnsResponse.statusCode != 200) {
        return Response.ok(
          jsonEncode({
            'verified': false,
            'pending': true,
            'cname_record': cnameRecord,
            'cname_target': expectedTarget,
            'error': 'DNS lookup failed. Please try again.',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      final dnsData = jsonDecode(dnsResponse.body) as Map<String, dynamic>;

      // Status 3 = NXDOMAIN (record doesn't exist)
      if (dnsData['Status'] == 3 || dnsData['Answer'] == null) {
        return Response.ok(
          jsonEncode({
            'verified': false,
            'pending': true,
            'cname_record': cnameRecord,
            'cname_target': expectedTarget,
            'message': 'CNAME record not found. DNS may still be propagating.',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      // Find CNAME answer (type 5)
      final answers = dnsData['Answer'] as List<dynamic>;
      final cnameAnswer = answers.cast<Map<String, dynamic>>().firstWhere(
        (a) => a['type'] == 5,
        orElse: () => <String, dynamic>{},
      );

      if (cnameAnswer.isEmpty || cnameAnswer['data'] == null) {
        return Response.ok(
          jsonEncode({
            'verified': false,
            'pending': true,
            'cname_record': cnameRecord,
            'cname_target': expectedTarget,
            'message': 'CNAME record not found.',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      // Normalize: remove trailing dot, lowercase
      final actualTarget = (cnameAnswer['data']! as String)
          .toLowerCase()
          .replaceAll(RegExp(r'\.$'), '');
      final expected = expectedTarget.toLowerCase();

      if (actualTarget != expected) {
        return Response.ok(
          jsonEncode({
            'verified': false,
            'pending': true,
            'cname_record': cnameRecord,
            'cname_target': expectedTarget,
            'actual_target': actualTarget,
            'error': 'CNAME target does not match. Expected: $expectedTarget, found: $actualTarget',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      // SUCCESS - Mark domain as verified
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await redisService.set('fh:domain:$domain:verified_at', now.toString());

      // Add to tenant's verified domains set
      await redisService.sadd('fh:tenant:$tenantId:domains:verified', domain);

      // Clean up verification token
      await redisService.del('fh:domain:$domain:verify:token');

      return Response.ok(
        jsonEncode({
          'verified': true,
          'verified_at': now,
          'message': 'Domain ownership verified successfully!',
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.ok(
        jsonEncode({
          'verified': false,
          'pending': true,
          'cname_record': cnameRecord,
          'cname_target': expectedTarget,
          'error': 'DNS lookup failed: ${e.toString()}',
        }),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// POST /api/domains/{domain}/transfer - Transfer domain to another tenant
  Future<Response> transfer(Request request, String domain) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    final oldTenantId = await redisService.get('fh:domain:$domain');
    if (oldTenantId == null) {
      return Response(404, body: jsonEncode({'error': 'Domain not found'}));
    }

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final newTenantId = json['tenant_id'] as String?;

      if (newTenantId == null) {
        return Response(400, body: jsonEncode({'error': 'tenant_id is required'}));
      }

      // Validate new tenant exists
      final tenantExists = await redisService.sismember('fh:tenants', newTenantId);
      if (!tenantExists) {
        return Response(400, body: jsonEncode({'error': 'Tenant does not exist: $newTenantId'}));
      }

      // Remove from old tenant's domain sets
      await redisService.srem('fh:tenant:$oldTenantId:domains', domain);
      await redisService.srem('fh:tenant:$oldTenantId:domains:verified', domain);

      // Add to new tenant's domain set
      await redisService.sadd('fh:tenant:$newTenantId:domains', domain);

      // Update domain ownership
      await redisService.set('fh:domain:$domain', newTenantId);

      // Reset verification on transfer
      await redisService.del('fh:domain:$domain:verified_at');

      return Response.ok(
        jsonEncode({'transferred': true, 'new_tenant_id': newTenantId}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }
}
