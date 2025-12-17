import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../auth_service.dart';

const String sessionContextKey = 'auth_session';

Middleware createAuthMiddleware(AuthService authService) {
  return (Handler innerHandler) {
    return (Request request) async {
      final authHeader = request.headers['authorization'];

      if (authHeader == null || !authHeader.startsWith('Bearer ')) {
        return Response(
          401,
          body: jsonEncode({'error': 'Authentication required'}),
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

      // Add session to request context
      final updatedRequest = request.change(context: {
        ...request.context,
        sessionContextKey: session,
      });

      return innerHandler(updatedRequest);
    };
  };
}

/// Get the auth session from request context
AuthSession? getSession(Request request) {
  return request.context[sessionContextKey] as AuthSession?;
}

/// Check if the current user can access the given tenant
bool canAccessTenant(Request request, String tenantId) {
  final session = getSession(request);
  if (session == null) return false;
  if (session.isSuperAdmin) return true;
  return session.tenantId == tenantId;
}

/// Check if the current user is a super admin
bool isSuperAdmin(Request request) {
  final session = getSession(request);
  return session?.isSuperAdmin ?? false;
}

/// Get the tenant ID from the session (for tenant-admin, this is their tenant)
String? getSessionTenantId(Request request) {
  final session = getSession(request);
  return session?.tenantId;
}

/// Return 403 if user cannot access tenant
Response? checkTenantAccess(Request request, String tenantId) {
  if (!canAccessTenant(request, tenantId)) {
    return Response(
      403,
      body: jsonEncode({'error': 'Access denied to tenant: $tenantId'}),
      headers: {'content-type': 'application/json'},
    );
  }
  return null;
}

/// Return 403 if user is not super admin
Response? checkSuperAdmin(Request request) {
  if (!isSuperAdmin(request)) {
    return Response(
      403,
      body: jsonEncode({'error': 'Super admin access required'}),
      headers: {'content-type': 'application/json'},
    );
  }
  return null;
}
