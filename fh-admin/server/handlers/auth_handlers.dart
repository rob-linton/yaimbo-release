import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../auth_service.dart';

class AuthHandlers {
  final AuthService authService;

  AuthHandlers({required this.authService});

  /// POST /api/auth/login
  /// Body options:
  /// - Super admin: { "super_password": "..." }
  /// - Tenant admin: { "tenant_id": "...", "password": "..." }
  /// - Operational user: { "tenant_id": "...", "username": "...", "password": "..." }
  Future<Response> login(Request request) async {
    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      // Check for super admin login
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

    return Response.ok(
      jsonEncode({
        'tenant_id': session.tenantId,
        'is_super_admin': session.isSuperAdmin,
        'role': session.role.name,
        if (session.userId != null) 'user_id': session.userId,
        if (session.username != null) 'username': session.username,
        'expires_at': session.expiresAt.toIso8601String(),
      }),
      headers: {'content-type': 'application/json'},
    );
  }
}
