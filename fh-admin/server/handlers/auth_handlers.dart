import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../auth_service.dart';
import '../middleware/auth_middleware.dart';
import '../services/license_service.dart';
import '../services/yaimbo_auth_service.dart';

class AuthHandlers {
  final AuthService authService;
  final LicenseService? licenseService;
  final YaimboAuthService? yaimboAuthService;

  AuthHandlers({
    required this.authService,
    this.licenseService,
    this.yaimboAuthService,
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

      // NEW: Check for yaimbo account login (email + password)
      if (json.containsKey('email') && json.containsKey('password') && !json.containsKey('tenant_id')) {
        return await _handleYaimboLogin(
          json['email'] as String,
          json['password'] as String,
        );
      }

      // Legacy: Check for super admin login with super_password
      if (json.containsKey('super_password')) {
        final password = json['super_password'] as String;
        final token = await authService.loginAsSuperAdmin(password);

        if (token == null) {
          return Response(
            401,
            body: jsonEncode({'error': 'Invalid super admin password'}),
            headers: {'content-type': 'application/json'},
          );
        }

        return Response.ok(
          jsonEncode({
            'token': token,
            'tenant_id': '__super__',
            'is_super_admin': true,
            'role': 'admin',
          }),
          headers: {'content-type': 'application/json'},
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

      return Response.ok(
        jsonEncode({
          'token': token,
          'tenant_id': tenantId,
          'is_super_admin': false,
          'role': session?.role.name ?? 'admin',
          if (session?.userId != null) 'user_id': session!.userId,
          if (session?.username != null) 'username': session!.username,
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

        responseData['license'] = {
          'status': status.name,
          'can_write': status == LicenseStatus.active,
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
  Future<Response> updateAdminPassword(Request request) async {
    final check = checkSuperAdmin(request);
    if (check != null) return check;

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
          await authService.updateSuperAdminPassword(currentPassword, newPassword);

      if (!success) {
        return Response(
          401,
          body: jsonEncode({'error': 'Current password is incorrect'}),
          headers: {'content-type': 'application/json'},
        );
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
}
