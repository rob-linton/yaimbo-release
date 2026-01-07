import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../auth_service.dart';
import '../services/license_service.dart';

const String sessionContextKey = 'auth_session';

Middleware createAuthMiddleware(AuthService authService, {LicenseService? licenseService}) {
  return (Handler innerHandler) {
    return (Request request) async {
      AuthSession? session;
      bool isApiKeyAuth = false;

      // Check for API key first (X-API-Key header)
      final apiKey = request.headers['x-api-key'];
      if (apiKey != null && apiKey.startsWith('fh_')) {
        session = await authService.verifyApiKey(apiKey);
        if (session == null) {
          return Response(
            401,
            body: jsonEncode({'error': 'Invalid API key'}),
            headers: {'content-type': 'application/json'},
          );
        }
        isApiKeyAuth = true;
      } else {
        // Fall back to Bearer token authentication
        final authHeader = request.headers['authorization'];

        if (authHeader == null || !authHeader.startsWith('Bearer ')) {
          return Response(
            401,
            body: jsonEncode({'error': 'Authentication required'}),
            headers: {'content-type': 'application/json'},
          );
        }

        final token = authHeader.substring(7);
        session = authService.verifyToken(token);

        if (session == null) {
          return Response(
            401,
            body: jsonEncode({'error': 'Invalid or expired token'}),
            headers: {'content-type': 'application/json'},
          );
        }
      }

      // Check API access for API key authentication
      // Free and Personal tiers don't have API access (dashboard only)
      // Super-admin API keys always have access
      if (isApiKeyAuth && !session.isSuperAdmin && licenseService != null) {
        final apiAccessCheck = await licenseService.checkApiAccess();
        if (apiAccessCheck != null) return apiAccessCheck;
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

/// Check if user has write access (not an operator)
/// Super-admin: always has write access
/// Tenant-admin: always has write access
/// Operator: never has write access
bool hasWriteAccess(Request request) {
  final session = getSession(request);
  if (session == null) return false;
  return session.hasWriteAccess;
}

/// Return 403 if user is an operator (read-only)
Response? checkWriteAccess(Request request) {
  if (!hasWriteAccess(request)) {
    return Response(
      403,
      body: jsonEncode({
        'error': 'Write access denied - operators have read-only access',
      }),
      headers: {'content-type': 'application/json'},
    );
  }
  return null;
}

/// Check if user is a tenant admin (not operator, not super-admin)
bool isTenantAdmin(Request request) {
  final session = getSession(request);
  if (session == null) return false;
  return session.isTenantAdmin;
}

/// Return 403 if user is not a tenant admin (required for user management)
/// Super-admins can also manage tenant users
Response? checkTenantAdmin(Request request, String tenantId) {
  final session = getSession(request);
  if (session == null) {
    return Response(
      403,
      body: jsonEncode({'error': 'Access denied'}),
      headers: {'content-type': 'application/json'},
    );
  }

  // Super-admin can manage any tenant's users
  if (session.isSuperAdmin) return null;

  // Tenant admin can manage their own tenant's users
  if (session.tenantId == tenantId && session.role == TenantRole.admin) {
    return null;
  }

  return Response(
    403,
    body: jsonEncode({'error': 'Tenant admin access required'}),
    headers: {'content-type': 'application/json'},
  );
}

/// Check if user can manage IP blocks (operators CAN do this)
/// This is the exception to the read-only rule for operators
bool canManageBlocks(Request request, String tenantId) {
  final session = getSession(request);
  if (session == null) return false;
  if (session.isSuperAdmin) return true;
  return session.tenantId == tenantId; // Any user in tenant can block IPs
}

/// Return 403 if user cannot manage blocks for tenant
Response? checkBlockAccess(Request request, String tenantId) {
  if (!canManageBlocks(request, tenantId)) {
    return Response(
      403,
      body: jsonEncode({'error': 'Access denied to tenant: $tenantId'}),
      headers: {'content-type': 'application/json'},
    );
  }
  return null;
}
