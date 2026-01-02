import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';

import '../auth_service.dart';
import '../redis_service.dart';
import '../middleware/auth_middleware.dart';

/// DNS verification handlers for ACME certificate pre-validation
class DnsHandlers {
  final RedisService redisService;
  final AuthService authService;

  DnsHandlers({
    required this.redisService,
    required this.authService,
  });

  /// GET /api/domains/{domain}/dns/check - Check if DNS is pointing to this server
  /// Returns the resolved IP(s) and whether they match the server's public IP
  Future<Response> checkDns(Request request, String domain) async {
    final tenantId = await redisService.get('fh:domain:$domain');
    if (tenantId == null) {
      return Response(404, body: jsonEncode({'error': 'Domain not found'}));
    }

    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    try {
      // Look up the domain's A records
      final results = await InternetAddress.lookup(domain);
      final resolvedIps = results
          .where((r) => r.type == InternetAddressType.IPv4)
          .map((r) => r.address)
          .toList();

      // Get the server's public IP (we'll detect from request or config)
      final serverIp = await _getServerPublicIp();

      // Check if any resolved IP matches our server
      final isPointingToServer = resolvedIps.contains(serverIp);

      return Response.ok(
        jsonEncode({
          'domain': domain,
          'resolved_ips': resolvedIps,
          'server_ip': serverIp,
          'is_pointing_to_server': isPointingToServer,
          'dns_configured': isPointingToServer,
          'message': isPointingToServer
              ? 'DNS is correctly configured'
              : 'DNS is not pointing to this server. Add an A record for $domain pointing to $serverIp',
        }),
        headers: {'content-type': 'application/json'},
      );
    } on SocketException catch (e) {
      return Response.ok(
        jsonEncode({
          'domain': domain,
          'resolved_ips': [],
          'server_ip': await _getServerPublicIp(),
          'is_pointing_to_server': false,
          'dns_configured': false,
          'error': 'DNS lookup failed: ${e.message}',
          'message': 'Could not resolve domain. Ensure DNS records are configured.',
        }),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// GET /api/dns/server-ip - Get this server's public IP address
  Future<Response> getServerIp(Request request) async {
    final session = getSession(request);
    if (session == null) {
      return Response(401, body: jsonEncode({'error': 'Not authenticated'}));
    }

    try {
      final serverIp = await _getServerPublicIp();
      return Response.ok(
        jsonEncode({
          'server_ip': serverIp,
          'message': 'Point your domain A records to this IP address',
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500, body: jsonEncode({
        'error': 'Could not determine server IP: $e',
      }));
    }
  }

  /// GET /api/domains/{domain}/dns/instructions - Get DNS setup instructions
  Future<Response> getInstructions(Request request, String domain) async {
    final tenantId = await redisService.get('fh:domain:$domain');
    if (tenantId == null) {
      return Response(404, body: jsonEncode({'error': 'Domain not found'}));
    }

    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    final serverIp = await _getServerPublicIp();

    return Response.ok(
      jsonEncode({
        'domain': domain,
        'server_ip': serverIp,
        'instructions': {
          'type': 'A',
          'name': domain,
          'value': serverIp,
          'ttl': 300,
        },
        'steps': [
          'Log in to your DNS provider (Cloudflare, Route53, GoDaddy, etc.)',
          'Navigate to DNS management for your domain',
          'Add or update an A record:',
          '  - Name/Host: ${_getRecordName(domain)}',
          '  - Type: A',
          '  - Value/Points to: $serverIp',
          '  - TTL: 300 (5 minutes) or Auto',
          'Save the record and wait a few minutes for propagation',
          'Click "Verify DNS" to check if the record is active',
        ],
        'notes': [
          'DNS changes can take up to 48 hours to propagate globally',
          'For faster testing, you can add an entry to your /etc/hosts file',
          'If using Cloudflare, you may need to disable proxy (orange cloud) initially',
        ],
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// Helper to extract the subdomain/host part for DNS record name
  String _getRecordName(String domain) {
    // For apex domains, return @ or the domain itself
    // For subdomains, return the subdomain part
    final parts = domain.split('.');
    if (parts.length <= 2) {
      return '@'; // Apex domain
    }
    return parts.first; // Subdomain
  }

  /// Get the server's public IP address
  Future<String> _getServerPublicIp() async {
    // First, check if we have a cached/configured IP in Redis
    final configuredIp = await redisService.get('fh:config:server_ip');
    if (configuredIp != null && configuredIp.isNotEmpty) {
      return configuredIp;
    }

    // Try to detect public IP using external service
    try {
      final client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 5);

      // Try multiple IP detection services
      final services = [
        'https://api.ipify.org',
        'https://ifconfig.me/ip',
        'https://icanhazip.com',
      ];

      for (final service in services) {
        try {
          final request = await client.getUrl(Uri.parse(service));
          final response = await request.close();
          if (response.statusCode == 200) {
            final ip = await response.transform(utf8.decoder).join();
            final trimmedIp = ip.trim();

            // Validate it looks like an IP
            if (RegExp(r'^\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}$').hasMatch(trimmedIp)) {
              // Cache it for 5 minutes
              await redisService.set('fh:config:server_ip', trimmedIp, expireSeconds: 300);
              client.close();
              return trimmedIp;
            }
          }
        } catch (_) {
          // Try next service
          continue;
        }
      }
      client.close();
    } catch (_) {
      // Fall through to default
    }

    // Fallback: return a placeholder
    return '0.0.0.0';
  }
}
