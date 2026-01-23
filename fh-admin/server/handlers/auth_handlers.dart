import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../auth_service.dart';
import '../middleware/auth_middleware.dart';
import '../services/access_service.dart';
import '../services/license_service.dart';
import '../services/yaimbo_auth_service.dart';

class AuthHandlers {
  final AuthService authService;
  final LicenseService? licenseService;
  final YaimboAuthService? yaimboAuthService;
  final AccessService? accessService;

  AuthHandlers({
    required this.authService,
    this.licenseService,
    this.yaimboAuthService,
    this.accessService,
  });

  /// POST /api/auth/login
  /// Body options:
  /// - Yaimbo account (super admin): { "email": "...", "password": "..." }
  /// - Legacy super admin: { "super_password": "..." }
  /// - Tenant admin: { "tenant_id": "...", "password": "..." }
  /// - Operational user: { "tenant_id": "...", "username": "...", "password": "..." }
  Future<Response> login(Request request) async {
    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      // Check for yaimbo account login (email + password)
      if (json.containsKey('email') && json.containsKey('password') && !json.containsKey('tenant_id')) {
        return await _handleYaimboLogin(
          json['email'] as String,
          json['password'] as String,
        );
      }

      // Tenant or user login
      final tenantId = json['tenant_id'] as String?;
      final password = json['password'] as String?;
      final username = json['username'] as String?;

      if (tenantId == null || password == null) {
        return Response(
          400,
          body: jsonEncode({'error': 'tenant_id and password are required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Check if tenant logins are blocked due to license status
      if (licenseService != null) {
        final status = await licenseService!.getLicenseStatus();
        final blockReason = licenseService!.getTenantLoginBlockReason(status);
        if (blockReason != null) {
          return Response(
            403,
            body: jsonEncode({
              'error': 'license_restricted',
              'message': blockReason,
            }),
            headers: {'content-type': 'application/json'},
          );
        }
      }

      // Use combined login method that handles both cases
      final token = await authService.login(
        tenantId,
        password,
        username: username,
      );

      if (token == null) {
        return Response(
          401,
          body: jsonEncode({'error': 'Invalid credentials or tenant disabled'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Get session info to return role details
      final session = authService.verifyToken(token);

      // Get license tier for tenant login response
      String? licenseTier;
      if (licenseService != null) {
        try {
          licenseTier = await licenseService!.getCurrentTier();
        } catch (_) {
          // Ignore license service errors
        }
      }

      return Response.ok(
        jsonEncode({
          'token': token,
          'tenant_id': tenantId,
          'is_super_admin': false,
          'role': session?.role.name ?? 'admin',
          if (session?.userId != null) 'user_id': session!.userId,
          if (session?.username != null) 'username': session!.username,
          if (licenseTier != null) 'license_tier': licenseTier,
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

  /// Handle yaimbo account login (new flow)
  Future<Response> _handleYaimboLogin(String email, String password) async {
    if (yaimboAuthService == null) {
      return Response(
        503,
        body: jsonEncode({'error': 'Yaimbo authentication not configured'}),
        headers: {'content-type': 'application/json'},
      );
    }

    final result = await yaimboAuthService!.login(email, password);

    if (result.verificationRequired) {
      return Response(
        403,
        body: jsonEncode({
          'error': 'email_not_verified',
          'message': 'Please verify your email address before logging in.',
        }),
        headers: {'content-type': 'application/json'},
      );
    }

    if (!result.success) {
      return Response(
        result.statusCode ?? 401,
        body: jsonEncode({'error': result.error ?? 'Invalid credentials'}),
        headers: {'content-type': 'application/json'},
      );
    }

    // Check access list authorization
    if (accessService != null) {
      final customerId = result.customerId;
      if (customerId == null) {
        return Response(
          401,
          body: jsonEncode({'error': 'No customer ID returned from portal'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Try migration for existing instances
      await accessService!.migrateIfNeeded();

      // Check if access list exists and user is authorized
      final hasAccessList = await accessService!.hasAccessList();
      if (hasAccessList) {
        final isAuthorized = await accessService!.isAuthorized(customerId);
        if (!isAuthorized) {
          return Response(
            403,
            body: jsonEncode({
              'error': 'access_denied',
              'message': 'You are not authorized to access this instance. Contact the instance administrator.',
            }),
            headers: {'content-type': 'application/json'},
          );
        }

        // Update email in case it changed on portal
        await accessService!.updateUserEmail(customerId, email);
      }
      // If no access list exists (legacy instance), allow login but it's unprotected
    }

    // Create a local session token for the super admin
    final token = await authService.loginAsSuperAdminViaYaimbo(email);

    if (token == null) {
      return Response(
        500,
        body: jsonEncode({'error': 'Failed to create session'}),
        headers: {'content-type': 'application/json'},
      );
    }

    return Response.ok(
      jsonEncode({
        'token': token,
        'tenant_id': '__super__',
        'is_super_admin': true,
        'role': 'admin',
        'email': result.email,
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
  }

  /// POST /api/auth/logout
  Future<Response> logout(Request request) async {
    final authHeader = request.headers['authorization'];
    if (authHeader != null && authHeader.startsWith('Bearer ')) {
      final token = authHeader.substring(7);
      await authService.invalidateSession(token);
    }

    return Response.ok(
      jsonEncode({'success': true}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET /api/auth/session
  /// Returns current session info if authenticated
  Future<Response> getSession(Request request) async {
    final authHeader = request.headers['authorization'];
    if (authHeader == null || !authHeader.startsWith('Bearer ')) {
      return Response(
        401,
        body: jsonEncode({'error': 'Not authenticated'}),
        headers: {'content-type': 'application/json'},
      );
    }

    final token = authHeader.substring(7);
    final session = authService.verifyToken(token);

    if (session == null) {
      return Response(
        401,
        body: jsonEncode({'error': 'Invalid or expired token'}),
        headers: {'content-type': 'application/json'},
      );
    }

    // Build response with session info
    final responseData = <String, dynamic>{
      'tenant_id': session.tenantId,
      'is_super_admin': session.isSuperAdmin,
      'role': session.role.name,
      if (session.userId != null) 'user_id': session.userId,
      if (session.username != null) 'username': session.username,
      'expires_at': session.expiresAt.toIso8601String(),
    };

    // Add license info if service is available
    if (licenseService != null) {
      try {
        final status = await licenseService!.getLicenseStatus();
        final tier = await licenseService!.getCurrentTier();

        responseData['license'] = {
          'status': status.name,
          'can_write': status == LicenseStatus.active,
          'tier': tier,
        };
      } catch (_) {
        // License service error - don't block auth
      }
    }

    return Response.ok(
      jsonEncode(responseData),
      headers: {'content-type': 'application/json'},
    );
  }

  // ============================================
  // Super Admin Profile Management
  // ============================================

  /// GET /api/admin/profile - Get super admin profile
  Future<Response> getAdminProfile(Request request) async {
    final check = checkSuperAdmin(request);
    if (check != null) return check;

    final email = await authService.getSuperAdminEmail();

    return Response.ok(
      jsonEncode({
        'email': email,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT /api/admin/profile - Update super admin profile
  Future<Response> updateAdminProfile(Request request) async {
    final check = checkSuperAdmin(request);
    if (check != null) return check;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final email = json['email'] as String?;

      if (email != null) {
        await authService.setSuperAdminEmail(email);
      }

      return Response.ok(
        jsonEncode({'success': true}),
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

  /// PUT /api/admin/password - Update super admin password
  /// Password changes are now managed via the Yaimbo portal
  Future<Response> updateAdminPassword(Request request) async {
    final check = checkSuperAdmin(request);
    if (check != null) return check;

    return Response(
      400,
      body: jsonEncode({
        'error': 'Password changes are managed via your Yaimbo account',
        'message': 'Visit portal.yaimbo.example.com to change your password',
      }),
      headers: {'content-type': 'application/json'},
    );
  }
}
