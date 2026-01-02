import 'dart:convert';

import 'package:basic_utils/basic_utils.dart';
import 'package:shelf/shelf.dart';

import '../auth_service.dart';
import '../redis_service.dart';
import '../middleware/auth_middleware.dart';

/// TLS configuration handlers for domain certificate management
class TlsHandlers {
  final RedisService redisService;
  final AuthService authService;

  TlsHandlers({
    required this.redisService,
    required this.authService,
  });

  /// GET /api/domains/{domain}/tls - Get TLS configuration for a domain
  Future<Response> getConfig(Request request, String domain) async {
    final tenantId = await redisService.get('fh:domain:$domain');
    if (tenantId == null) {
      return Response(404, body: jsonEncode({'error': 'Domain not found'}));
    }

    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    // Get TLS configuration
    final mode = await redisService.get('fh:domain:$domain:tls:mode') ?? 'off';
    final status = await redisService.get('fh:domain:$domain:tls:status') ?? 'unconfigured';
    final expiresAt = await redisService.get('fh:domain:$domain:tls:expires_at');
    final issuedAt = await redisService.get('fh:domain:$domain:tls:issued_at');
    final issuer = await redisService.get('fh:domain:$domain:tls:issuer');
    final subject = await redisService.get('fh:domain:$domain:tls:subject');
    final serialNumber = await redisService.get('fh:domain:$domain:tls:serial_number');
    final signatureAlgorithm = await redisService.get('fh:domain:$domain:tls:signature_algorithm');
    final subjectAltNamesJson = await redisService.get('fh:domain:$domain:tls:subject_alt_names');
    final error = await redisService.get('fh:domain:$domain:tls:error');
    final acmeEmail = await redisService.get('fh:domain:$domain:tls:acme:email');
    final acmeStaging = await redisService.get('fh:domain:$domain:tls:acme:staging');

    List<String>? subjectAltNames;
    if (subjectAltNamesJson != null) {
      try {
        subjectAltNames = (jsonDecode(subjectAltNamesJson) as List<dynamic>).cast<String>();
      } catch (_) {}
    }

    return Response.ok(
      jsonEncode({
        'domain': domain,
        'mode': mode,
        'status': status,
        'expires_at': expiresAt != null ? int.tryParse(expiresAt) : null,
        'issued_at': issuedAt != null ? int.tryParse(issuedAt) : null,
        'issuer': issuer,
        'subject': subject,
        'serial_number': serialNumber,
        'signature_algorithm': signatureAlgorithm,
        'subject_alt_names': subjectAltNames,
        'error': error,
        'acme': mode == 'acme' ? {
          'email': acmeEmail,
          'staging': acmeStaging == 'true',
        } : null,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT /api/domains/{domain}/tls - Update TLS configuration
  Future<Response> updateConfig(Request request, String domain) async {
    final tenantId = await redisService.get('fh:domain:$domain');
    if (tenantId == null) {
      return Response(404, body: jsonEncode({'error': 'Domain not found'}));
    }

    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final mode = json['mode'] as String?;

      if (mode == null || !['off', 'acme', 'custom'].contains(mode)) {
        return Response(400, body: jsonEncode({'error': 'Invalid mode. Must be: off, acme, or custom'}));
      }

      // Update mode
      await redisService.set('fh:domain:$domain:tls:mode', mode);

      // If mode is 'off', clear status
      if (mode == 'off') {
        await redisService.set('fh:domain:$domain:tls:status', 'unconfigured');
      }

      // If mode is 'acme', store email
      if (mode == 'acme') {
        final email = json['email'] as String?;
        final staging = json['staging'] as bool? ?? true;

        if (email == null || email.isEmpty) {
          return Response(400, body: jsonEncode({'error': 'Email is required for ACME mode'}));
        }

        await redisService.set('fh:domain:$domain:tls:acme:email', email);
        await redisService.set('fh:domain:$domain:tls:acme:staging', staging ? 'true' : 'false');
      }

      // Publish update notification for fh-client
      await redisService.publish('fh:routes:updates', jsonEncode({
        'action': 'tls_updated',
        'domain': domain,
        'mode': mode,
      }));

      return Response.ok(
        jsonEncode({'updated': true, 'mode': mode}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  /// DELETE /api/domains/{domain}/tls - Remove TLS configuration
  Future<Response> removeConfig(Request request, String domain) async {
    final tenantId = await redisService.get('fh:domain:$domain');
    if (tenantId == null) {
      return Response(404, body: jsonEncode({'error': 'Domain not found'}));
    }

    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    // Delete all TLS keys for this domain
    final keys = await redisService.scan('fh:domain:$domain:tls:*');
    for (final key in keys) {
      await redisService.del(key);
    }

    // Publish update notification
    await redisService.publish('fh:routes:updates', jsonEncode({
      'action': 'tls_removed',
      'domain': domain,
    }));

    return Response.ok(
      jsonEncode({'deleted': true}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST /api/domains/{domain}/tls/upload - Upload custom PEM certificate
  Future<Response> uploadCertificate(Request request, String domain) async {
    final tenantId = await redisService.get('fh:domain:$domain');
    if (tenantId == null) {
      return Response(404, body: jsonEncode({'error': 'Domain not found'}));
    }

    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final certPem = json['cert'] as String?;
      final keyPem = json['key'] as String?;
      final chainPem = json['chain'] as String?;

      if (certPem == null || certPem.isEmpty) {
        return Response(400, body: jsonEncode({'error': 'Certificate PEM is required'}));
      }

      if (keyPem == null || keyPem.isEmpty) {
        return Response(400, body: jsonEncode({'error': 'Private key PEM is required'}));
      }

      // Validate PEM format
      if (!certPem.contains('-----BEGIN CERTIFICATE-----')) {
        return Response(400, body: jsonEncode({'error': 'Invalid certificate PEM format'}));
      }

      if (!keyPem.contains('-----BEGIN') || !keyPem.contains('PRIVATE KEY-----')) {
        return Response(400, body: jsonEncode({'error': 'Invalid private key PEM format'}));
      }

      // Parse certificate to extract metadata
      Map<String, dynamic> certInfo = {};
      String issuer = 'Custom';
      int? notBefore;
      int? notAfter;
      String? subject;
      List<String>? subjectAltNames;

      try {
        final x509 = X509Utils.x509CertificateFromPem(certPem);
        final tbsCert = x509.tbsCertificate;

        // Extract subject (CN)
        if (tbsCert != null) {
          final subjectMap = tbsCert.subject;
          subject = subjectMap['CN'] ?? subjectMap.values.firstOrNull;

          // Extract issuer
          final issuerMap = tbsCert.issuer;
          issuer = issuerMap['CN'] ?? issuerMap['O'] ?? 'Custom';

          // Extract validity dates
          final validity = tbsCert.validity;
          notBefore = validity.notBefore.millisecondsSinceEpoch;
          notAfter = validity.notAfter.millisecondsSinceEpoch;

          // Extract SANs (Subject Alternative Names)
          final extensions = tbsCert.extensions;
          if (extensions != null) {
            subjectAltNames = extensions.subjectAlternativNames;
          }
        }

        certInfo = {
          'subject': subject,
          'issuer': issuer,
          'not_before': notBefore != null ? notBefore ~/ 1000 : null,
          'not_after': notAfter != null ? notAfter ~/ 1000 : null,
          'subject_alt_names': subjectAltNames,
          'serial_number': tbsCert?.serialNumber.toString(),
          'signature_algorithm': x509.signatureAlgorithm,
        };
      } catch (e) {
        // Certificate parsing failed, but we can still store it
        // Just use defaults
        certInfo = {'parse_error': e.toString()};
      }

      // Verify domain matches certificate
      final certDomains = <String>[
        if (subject != null) subject,
        ...?subjectAltNames,
      ];
      final domainMatches = certDomains.isEmpty || certDomains.any((d) {
        if (d.startsWith('*.')) {
          // Wildcard match
          final suffix = d.substring(1); // Remove *
          return domain.endsWith(suffix) || domain == d.substring(2);
        }
        return d == domain;
      });

      if (!domainMatches && certDomains.isNotEmpty) {
        return Response(400, body: jsonEncode({
          'error': 'Certificate does not cover domain "$domain"',
          'certificate_domains': certDomains,
        }));
      }

      // Store certificate
      await redisService.set('fh:domain:$domain:tls:mode', 'custom');
      await redisService.set('fh:domain:$domain:tls:cert', certPem);
      await redisService.set('fh:domain:$domain:tls:key', keyPem);
      if (chainPem != null && chainPem.isNotEmpty) {
        await redisService.set('fh:domain:$domain:tls:chain', chainPem);
      }
      await redisService.set('fh:domain:$domain:tls:status', 'active');
      await redisService.set('fh:domain:$domain:tls:issuer', issuer);
      if (subject != null) {
        await redisService.set('fh:domain:$domain:tls:subject', subject);
      }
      if (notBefore != null) {
        await redisService.set('fh:domain:$domain:tls:issued_at', (notBefore ~/ 1000).toString());
      }
      if (notAfter != null) {
        await redisService.set('fh:domain:$domain:tls:expires_at', (notAfter ~/ 1000).toString());
      }
      if (certInfo['serial_number'] != null) {
        await redisService.set('fh:domain:$domain:tls:serial_number', certInfo['serial_number'].toString());
      }
      if (certInfo['signature_algorithm'] != null) {
        await redisService.set('fh:domain:$domain:tls:signature_algorithm', certInfo['signature_algorithm'].toString());
      }
      if (subjectAltNames != null && subjectAltNames.isNotEmpty) {
        await redisService.set('fh:domain:$domain:tls:subject_alt_names', jsonEncode(subjectAltNames));
      }

      // Publish update notification
      await redisService.publish('fh:routes:updates', jsonEncode({
        'action': 'tls_updated',
        'domain': domain,
        'status': 'active',
      }));

      return Response.ok(
        jsonEncode({
          'uploaded': true,
          'status': 'active',
          'certificate': certInfo,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  /// POST /api/domains/{domain}/tls/acme - Trigger ACME certificate request
  Future<Response> requestAcmeCertificate(Request request, String domain) async {
    final tenantId = await redisService.get('fh:domain:$domain');
    if (tenantId == null) {
      return Response(404, body: jsonEncode({'error': 'Domain not found'}));
    }

    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    // Check if ACME is configured
    final mode = await redisService.get('fh:domain:$domain:tls:mode');
    if (mode != 'acme') {
      return Response(400, body: jsonEncode({'error': 'ACME mode not configured for this domain'}));
    }

    final email = await redisService.get('fh:domain:$domain:tls:acme:email');
    if (email == null || email.isEmpty) {
      return Response(400, body: jsonEncode({'error': 'ACME email not configured'}));
    }

    // Set status to pending
    await redisService.set('fh:domain:$domain:tls:status', 'pending');

    // Publish ACME request for fh-client to handle
    await redisService.publish('fh:routes:updates', jsonEncode({
      'action': 'tls_acme_request',
      'domain': domain,
      'email': email,
    }));

    return Response.ok(
      jsonEncode({
        'requested': true,
        'status': 'pending',
        'message': 'ACME certificate request initiated. This may take a few minutes.',
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/domains/{domain}/tls/status - Get certificate status
  Future<Response> getStatus(Request request, String domain) async {
    final tenantId = await redisService.get('fh:domain:$domain');
    if (tenantId == null) {
      return Response(404, body: jsonEncode({'error': 'Domain not found'}));
    }

    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    final status = await redisService.get('fh:domain:$domain:tls:status') ?? 'unconfigured';
    final expiresAt = await redisService.get('fh:domain:$domain:tls:expires_at');
    final issuer = await redisService.get('fh:domain:$domain:tls:issuer');
    final error = await redisService.get('fh:domain:$domain:tls:error');

    // Calculate days until expiry
    int? daysUntilExpiry;
    if (expiresAt != null) {
      final expiryTs = int.tryParse(expiresAt);
      if (expiryTs != null) {
        final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        daysUntilExpiry = ((expiryTs - now) / 86400).round();
      }
    }

    return Response.ok(
      jsonEncode({
        'domain': domain,
        'status': status,
        'issuer': issuer,
        'expires_at': expiresAt != null ? int.tryParse(expiresAt) : null,
        'days_until_expiry': daysUntilExpiry,
        'error': error,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/tls/summary - Get TLS summary for all domains (dashboard widget)
  Future<Response> getSummary(Request request) async {
    final session = getSession(request);
    if (session == null) {
      return Response(401, body: jsonEncode({'error': 'Not authenticated'}));
    }

    List<Map<String, dynamic>> domains = [];
    int activeCount = 0;
    int expiringCount = 0;
    int errorCount = 0;

    // Get domains based on access level
    List<String> domainList;
    if (session.isSuperAdmin) {
      final domainKeys = await redisService.scan('fh:domain:*:tls:status');
      domainList = domainKeys.map((k) {
        // Extract domain from fh:domain:{domain}:tls:status
        final parts = k.split(':');
        return parts.length >= 3 ? parts[2] : '';
      }).where((d) => d.isNotEmpty).toList();
    } else {
      domainList = (await redisService.smembers('fh:tenant:${session.tenantId}:domains')).cast<String>().toList();
    }

    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    for (final domain in domainList) {
      final status = await redisService.get('fh:domain:$domain:tls:status');
      if (status == null) continue;

      final expiresAt = await redisService.get('fh:domain:$domain:tls:expires_at');
      final issuer = await redisService.get('fh:domain:$domain:tls:issuer');

      int? daysUntilExpiry;
      if (expiresAt != null) {
        final expiryTs = int.tryParse(expiresAt);
        if (expiryTs != null) {
          daysUntilExpiry = ((expiryTs - now) / 86400).round();
        }
      }

      // Count by status
      if (status == 'active') {
        if (daysUntilExpiry != null && daysUntilExpiry <= 30) {
          expiringCount++;
        } else {
          activeCount++;
        }
      } else if (status == 'error' || status == 'expired') {
        errorCount++;
      }

      domains.add({
        'domain': domain,
        'status': status,
        'issuer': issuer,
        'days_until_expiry': daysUntilExpiry,
      });
    }

    // Filter to only expiring domains for the expiring list
    final expiringDomains = domains.where((d) {
      final days = d['days_until_expiry'] as int?;
      return days != null && days > 0 && days <= 30;
    }).toList();

    return Response.ok(
      jsonEncode({
        'active_count': activeCount,
        'expiring_soon_count': expiringCount,
        'error_count': errorCount,
        'not_configured_count': domainList.length - activeCount - expiringCount - errorCount,
        'expiring_domains': expiringDomains,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST /api/domains/{domain}/tls/renew - Force certificate renewal
  Future<Response> renewCertificate(Request request, String domain) async {
    final tenantId = await redisService.get('fh:domain:$domain');
    if (tenantId == null) {
      return Response(404, body: jsonEncode({'error': 'Domain not found'}));
    }

    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    final mode = await redisService.get('fh:domain:$domain:tls:mode');
    if (mode != 'acme') {
      return Response(400, body: jsonEncode({'error': 'Only ACME certificates can be renewed'}));
    }

    // Set status to pending renewal
    await redisService.set('fh:domain:$domain:tls:status', 'pending');

    // Publish renewal request
    await redisService.publish('fh:routes:updates', jsonEncode({
      'action': 'tls_renew_request',
      'domain': domain,
    }));

    return Response.ok(
      jsonEncode({
        'renewing': true,
        'message': 'Certificate renewal initiated.',
      }),
      headers: {'content-type': 'application/json'},
    );
  }
}
