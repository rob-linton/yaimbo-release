import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';

import '../services/initialization_service.dart';
import '../services/yaimbo_auth_service.dart';
import '../redis_service.dart';

/// Handlers for first-run setup endpoints
/// These endpoints are unauthenticated but only work before initialization is complete
class SetupHandlers {
  final InitializationService initService;
  final RedisService redisService;
  final YaimboAuthService? yaimboAuthService;

  SetupHandlers({
    required this.initService,
    required this.redisService,
    this.yaimboAuthService,
  });

  /// GET /api/setup/status - Check initialization state (no auth required)
  Future<Response> getStatus(Request request) async {
    final status = await initService.getStatus();

    // Add account link status if yaimboAuthService is available
    if (yaimboAuthService != null) {
      final isLinked = await yaimboAuthService!.isLinked();
      final accountEmail = await yaimboAuthService!.getAccountEmail();
      status['account_linked'] = isLinked;
      status['account_email'] = accountEmail;

      // New setup flow: needs_setup is true if not linked to yaimbo
      status['needs_setup'] = !status['initialized'] || !isLinked;
    }

    return Response.ok(
      jsonEncode(status),
      headers: {'content-type': 'application/json'},
    );
  }

  // ============================================
  // Yaimbo Account Authentication (New Flow)
  // ============================================

  /// POST /api/setup/login - Login with yaimbo-web account
  /// Body: { "email": "...", "password": "..." }
  Future<Response> yaimboLogin(Request request) async {
    // Only allow during setup - after initialization, use /api/auth/login
    if (await initService.isInitialized()) {
      return Response(
        403,
        body: jsonEncode({'error': 'Setup already complete. Use /api/auth/login instead.'}),
        headers: {'content-type': 'application/json'},
      );
    }

    if (yaimboAuthService == null) {
      return Response(
        503,
        body: jsonEncode({'error': 'Yaimbo auth service not configured'}),
        headers: {'content-type': 'application/json'},
      );
    }

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final email = json['email'] as String?;
      final password = json['password'] as String?;

      if (email == null || email.isEmpty) {
        return Response(
          400,
          body: jsonEncode({'error': 'Email is required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      if (password == null || password.isEmpty) {
        return Response(
          400,
          body: jsonEncode({'error': 'Password is required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final result = await yaimboAuthService!.login(email, password);

      if (result.verificationRequired) {
        return Response(
          202,
          body: jsonEncode({
            'verification_required': true,
            'email': result.email,
            'message': 'Please verify your email address',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      if (!result.success) {
        return Response(
          result.statusCode ?? 401,
          body: jsonEncode({'error': result.error ?? 'Login failed'}),
          headers: {'content-type': 'application/json'},
        );
      }

      return Response.ok(
        jsonEncode({
          'success': true,
          'email': result.email,
          'customer_id': result.customerId,
          'license': result.license != null
              ? {
                  'id': result.license!.id,
                  'tier': result.license!.tier,
                  'status': result.license!.status,
                }
              : null,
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

  /// POST /api/setup/register - Register new yaimbo-web account
  /// Body: { "email": "...", "password": "..." }
  Future<Response> yaimboRegister(Request request) async {
    // Only allow during setup
    if (await initService.isInitialized()) {
      return Response(
        403,
        body: jsonEncode({'error': 'Setup already complete'}),
        headers: {'content-type': 'application/json'},
      );
    }

    if (yaimboAuthService == null) {
      return Response(
        503,
        body: jsonEncode({'error': 'Yaimbo auth service not configured'}),
        headers: {'content-type': 'application/json'},
      );
    }

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final email = json['email'] as String?;
      final password = json['password'] as String?;

      if (email == null || email.isEmpty) {
        return Response(
          400,
          body: jsonEncode({'error': 'Email is required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      if (password == null || password.isEmpty) {
        return Response(
          400,
          body: jsonEncode({'error': 'Password is required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Validate password meets requirements
      if (password.length < 8) {
        return Response(
          400,
          body: jsonEncode({'error': 'Password must be at least 8 characters'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final result = await yaimboAuthService!.register(email, password);

      if (result.verificationRequired) {
        return Response(
          201,
          body: jsonEncode({
            'verification_required': true,
            'email': email,
            'message': 'Account created. Please check your email to verify.',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      if (!result.success) {
        return Response(
          result.statusCode ?? 400,
          body: jsonEncode({'error': result.error ?? 'Registration failed'}),
          headers: {'content-type': 'application/json'},
        );
      }

      return Response.ok(
        jsonEncode({
          'success': true,
          'email': email,
          'message': 'Account created successfully',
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

  /// POST /api/setup/check-verification - Check if email is verified
  /// Body: { "email": "..." }
  Future<Response> checkVerification(Request request) async {
    // Only allow during setup
    if (await initService.isInitialized()) {
      return Response(
        403,
        body: jsonEncode({'error': 'Setup already complete'}),
        headers: {'content-type': 'application/json'},
      );
    }

    if (yaimboAuthService == null) {
      return Response(
        503,
        body: jsonEncode({'error': 'Yaimbo auth service not configured'}),
        headers: {'content-type': 'application/json'},
      );
    }

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final email = json['email'] as String?;

      if (email == null || email.isEmpty) {
        return Response(
          400,
          body: jsonEncode({'error': 'Email is required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final verified = await yaimboAuthService!.checkVerificationStatus(email);

      return Response.ok(
        jsonEncode({
          'email': email,
          'verified': verified,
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

  /// POST /api/setup/resend-verification - Resend verification email
  /// Body: { "email": "..." }
  Future<Response> resendVerification(Request request) async {
    // Only allow during setup
    if (await initService.isInitialized()) {
      return Response(
        403,
        body: jsonEncode({'error': 'Setup already complete'}),
        headers: {'content-type': 'application/json'},
      );
    }

    if (yaimboAuthService == null) {
      return Response(
        503,
        body: jsonEncode({'error': 'Yaimbo auth service not configured'}),
        headers: {'content-type': 'application/json'},
      );
    }

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final email = json['email'] as String?;

      if (email == null || email.isEmpty) {
        return Response(
          400,
          body: jsonEncode({'error': 'Email is required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final success = await yaimboAuthService!.resendVerification(email);

      if (!success) {
        return Response(
          500,
          body: jsonEncode({'error': 'Failed to resend verification email'}),
          headers: {'content-type': 'application/json'},
        );
      }

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'Verification email sent',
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

  // ============================================
  // Legacy Password Setup (kept for backward compatibility)
  // ============================================

  /// POST /api/setup/password - Set super-admin password (only works once)
  Future<Response> setPassword(Request request) async {
    // Check if already initialized
    if (await initService.hasSuperAdminPassword()) {
      return Response(
        403,
        body: jsonEncode({
          'error': 'Super-admin password has already been set',
        }),
        headers: {'content-type': 'application/json'},
      );
    }

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final password = json['password'] as String?;
      final confirmPassword = json['confirm_password'] as String?;

      if (password == null || password.isEmpty) {
        return Response(
          400,
          body: jsonEncode({'error': 'password is required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Validate password
      final validationError = InitializationService.validatePassword(password);
      if (validationError != null) {
        return Response(
          400,
          body: jsonEncode({'error': validationError}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Check passwords match if confirmation provided
      if (confirmPassword != null && password != confirmPassword) {
        return Response(
          400,
          body: jsonEncode({'error': 'Passwords do not match'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Get optional email
      final email = json['email'] as String?;

      await initService.setSuperAdminPassword(password, email: email);

      return Response.ok(
        jsonEncode({'success': true, 'message': 'Super-admin password set'}),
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

  /// POST /api/setup/tenant - Create default tenant (only during setup)
  Future<Response> createTenant(Request request) async {
    // Check if already initialized
    if (await initService.isInitialized()) {
      return Response(
        403,
        body: jsonEncode({
          'error': 'Setup has already been completed',
        }),
        headers: {'content-type': 'application/json'},
      );
    }

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final password = json['password'] as String?;

      if (password == null || password.isEmpty) {
        return Response(
          400,
          body: jsonEncode({'error': 'password is required for default tenant'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Validate password
      final validationError = InitializationService.validatePassword(password);
      if (validationError != null) {
        return Response(
          400,
          body: jsonEncode({'error': validationError}),
          headers: {'content-type': 'application/json'},
        );
      }

      await initService.createDefaultTenant(password);

      return Response.ok(
        jsonEncode({'success': true, 'message': 'Default tenant created', 'tenant_id': 'default'}),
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

  /// POST /api/setup/complete - Complete setup and seed all defaults
  Future<Response> complete(Request request) async {
    // Check if already initialized
    if (await initService.isInitialized()) {
      return Response(
        403,
        body: jsonEncode({
          'error': 'Setup has already been completed',
        }),
        headers: {'content-type': 'application/json'},
      );
    }

    // New flow: Require yaimbo account to be linked (if service available)
    if (yaimboAuthService != null) {
      final isLinked = await yaimboAuthService!.isLinked();
      if (!isLinked) {
        return Response(
          400,
          body: jsonEncode({
            'error': 'Yaimbo account must be linked before completing setup. Please log in or create an account.',
          }),
          headers: {'content-type': 'application/json'},
        );
      }
    } else {
      // Fallback: Require legacy password to be set if no yaimbo service
      if (!await initService.hasSuperAdminPassword()) {
        return Response(
          400,
          body: jsonEncode({
            'error': 'Super-admin password must be set before completing setup',
          }),
          headers: {'content-type': 'application/json'},
        );
      }
    }

    try {
      // Seed all default data
      await initService.seedAllDefaults();

      // Register TLS domain to default tenant if configured during setup
      final tlsDomain = await redisService.get('fh:setup:tls:domain');
      if (tlsDomain != null && tlsDomain.isNotEmpty) {
        final now = DateTime.now().millisecondsSinceEpoch;

        // Register domain to default tenant
        await redisService.set('fh:domain:$tlsDomain', 'default');
        await redisService.set('fh:domain:$tlsDomain:verified_at', now.toString());
        await redisService.sadd('fh:tenant:default:domains', tlsDomain);
        await redisService.sadd('fh:tenant:default:domains:verified', tlsDomain);

        // Notify fh-client of new domain
        await redisService.publish('fh:routes:updates', jsonEncode({
          'action': 'domain_added',
          'domain': tlsDomain,
          'tenant_id': 'default',
        }));

        // Clean up temporary setup keys
        await redisService.del('fh:setup:tls:domain');
        await redisService.del('fh:setup:tls:email');

        // ignore: avoid_print
        print('[Setup] Registered TLS domain $tlsDomain to default tenant');
      }

      // Mark as initialized
      await initService.markInitialized();

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'Setup completed successfully',
          'initialized': true,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(
        500,
        body: jsonEncode({'error': 'Failed to complete setup: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// GET /api/setup/server-ip - Get server's public IP (no auth, setup only)
  Future<Response> getServerIp(Request request) async {
    // Check if setup is already complete
    if (await initService.isInitialized()) {
      return Response(
        403,
        body: jsonEncode({'error': 'Setup already complete'}),
        headers: {'content-type': 'application/json'},
      );
    }

    try {
      final serverIp = await _getServerPublicIp();
      return Response.ok(
        jsonEncode({'server_ip': serverIp}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(
        500,
        body: jsonEncode({'error': 'Could not determine server IP: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// POST /api/setup/dns-check - Check DNS for a domain (no auth, setup only)
  Future<Response> checkDns(Request request) async {
    // Check if setup is already complete
    if (await initService.isInitialized()) {
      return Response(
        403,
        body: jsonEncode({'error': 'Setup already complete'}),
        headers: {'content-type': 'application/json'},
      );
    }

    try {
      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;
      final domain = data['domain'] as String?;

      if (domain == null || domain.isEmpty) {
        return Response(
          400,
          body: jsonEncode({'error': 'Domain required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      try {
        final resolvedAddresses = await InternetAddress.lookup(domain);
        final ips = resolvedAddresses
            .where((a) => a.type == InternetAddressType.IPv4)
            .map((a) => a.address)
            .toList();
        final serverIp = await _getServerPublicIp();
        final isPointingToServer = ips.contains(serverIp);

        return Response.ok(
          jsonEncode({
            'domain': domain,
            'resolved_ips': ips,
            'server_ip': serverIp,
            'is_pointing_to_server': isPointingToServer,
            'dns_configured': isPointingToServer,
            'message': isPointingToServer
                ? 'DNS is correctly configured'
                : ips.isEmpty
                    ? 'No A record found for $domain'
                    : 'DNS resolves to ${ips.join(", ")} but should point to $serverIp',
          }),
          headers: {'content-type': 'application/json'},
        );
      } on SocketException catch (e) {
        final serverIp = await _getServerPublicIp();
        return Response.ok(
          jsonEncode({
            'domain': domain,
            'resolved_ips': <String>[],
            'server_ip': serverIp,
            'is_pointing_to_server': false,
            'dns_configured': false,
            'error': 'DNS lookup failed: ${e.message}',
          }),
          headers: {'content-type': 'application/json'},
        );
      }
    } catch (e) {
      return Response(
        400,
        body: jsonEncode({'error': 'Invalid request: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// GET /api/setup/tls/status - Get TLS certificate status during setup
  Future<Response> getTlsStatus(Request request) async {
    final domain = request.url.queryParameters['domain'];
    // ignore: avoid_print
    print('[TLS Status] GET /api/setup/tls/status called with domain=$domain');

    if (domain == null || domain.isEmpty) {
      // ignore: avoid_print
      print('[TLS Status] ERROR: domain query parameter missing or empty');
      return Response(
        400,
        body: jsonEncode({'error': 'domain query parameter required'}),
        headers: {'content-type': 'application/json'},
      );
    }

    final statusKey = 'fh:domain:$domain:tls:status';
    final status = await redisService.get(statusKey);
    final error = await redisService.get('fh:domain:$domain:tls:error');
    final mode = await redisService.get('fh:domain:$domain:tls:mode');
    final expiresAt = await redisService.get('fh:domain:$domain:tls:expires_at');
    final issuedAt = await redisService.get('fh:domain:$domain:tls:issued_at');

    // ignore: avoid_print
    print('[TLS Status] Redis key "$statusKey" = "$status"');
    // ignore: avoid_print
    print('[TLS Status] Full response: domain=$domain, status=${status ?? 'not_configured'}, mode=${mode ?? 'off'}, error=$error');

    return Response.ok(
      jsonEncode({
        'domain': domain,
        'mode': mode ?? 'off',
        'status': status ?? 'not_configured',
        'error': error,
        'expires_at': expiresAt != null ? int.tryParse(expiresAt) : null,
        'issued_at': issuedAt != null ? int.tryParse(issuedAt) : null,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST /api/setup/tls - Request ACME certificate during setup
  Future<Response> requestTlsCertificate(Request request) async {
    // ignore: avoid_print
    print('[TLS Setup] POST /api/setup/tls called');

    // Check if setup is already complete
    if (await initService.isInitialized()) {
      // ignore: avoid_print
      print('[TLS Setup] ERROR: Setup already complete, rejecting request');
      return Response(
        403,
        body: jsonEncode({'error': 'Setup already complete'}),
        headers: {'content-type': 'application/json'},
      );
    }

    try {
      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;
      final domain = data['domain'] as String?;
      final email = data['email'] as String?;
      final staging = data['staging'] as bool? ?? true;

      // ignore: avoid_print
      print('[TLS Setup] Request data: domain=$domain, email=$email, staging=$staging');

      if (domain == null || domain.isEmpty) {
        // ignore: avoid_print
        print('[TLS Setup] ERROR: Domain required but missing');
        return Response(
          400,
          body: jsonEncode({'error': 'Domain required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      if (email == null || email.isEmpty) {
        // ignore: avoid_print
        print('[TLS Setup] ERROR: Email required but missing');
        return Response(
          400,
          body: jsonEncode({'error': 'Email required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Check if certificate is already active - don't overwrite!
      final statusKey = 'fh:domain:$domain:tls:status';
      final existingStatus = await redisService.get(statusKey);
      // ignore: avoid_print
      print('[TLS Setup] Checking existing status: key="$statusKey", value="$existingStatus"');

      if (existingStatus == 'active') {
        // ignore: avoid_print
        print('[TLS Setup] Certificate already active for $domain, returning immediately');
        return Response.ok(
          jsonEncode({
            'success': true,
            'message': 'Certificate is already active.',
            'domain': domain,
            'status': 'active',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      // Store TLS configuration for the domain
      // ignore: avoid_print
      print('[TLS Setup] Setting status to "pending" for $domain');
      await redisService.set('fh:domain:$domain:tls:mode', 'acme');
      await redisService.set('fh:domain:$domain:tls:status', 'pending');
      await redisService.set('fh:domain:$domain:tls:acme:email', email);
      await redisService.set('fh:domain:$domain:tls:acme:staging', staging ? 'true' : 'false');

      // Store the domain for setup (will be associated with default tenant on complete)
      await redisService.set('fh:setup:tls:domain', domain);
      await redisService.set('fh:setup:tls:email', email);

      // Notify fh-client to request the certificate immediately
      await redisService.publish('fh:routes:updates', jsonEncode({
        'action': 'tls_acme_request',
        'domain': domain,
      }));

      // ignore: avoid_print
      print('[TLS Setup] TLS config saved for $domain, published tls_acme_request');

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'TLS configuration saved. Certificate will be requested when setup completes.',
          'domain': domain,
          'staging': staging,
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

  /// Helper to get server's public IP address
  Future<String> _getServerPublicIp() async {
    // First, check if we have a cached/configured IP in Redis
    final configuredIp = await redisService.get('fh:config:server_ip');
    if (configuredIp != null && configuredIp.isNotEmpty) {
      return configuredIp;
    }

    // Try to detect public IP using external service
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
    throw Exception('Could not determine server public IP from any service');
  }
}
