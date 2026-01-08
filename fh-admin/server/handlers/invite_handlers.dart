import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../auth_service.dart';
import '../middleware/auth_middleware.dart';
import '../redis_service.dart';
import '../services/email_service.dart';
import '../services/yaimbo_email_service.dart';

class InviteHandlers {
  final RedisService redisService;
  final AuthService authService;
  final EmailService emailService;
  final YaimboEmailService? yaimboEmailService;

  InviteHandlers({
    required this.redisService,
    required this.authService,
    required this.emailService,
    this.yaimboEmailService,
  });

  /// POST /api/tenants/:id/invite - Send/resend invitation email
  /// Super-admin only
  Future<Response> sendInvite(Request request, String id) async {
    final check = checkSuperAdmin(request);
    if (check != null) return check;

    final tenantId = id;

    try {
      // Check tenant exists
      final exists = await redisService.sismember('fh:tenants', tenantId);
      if (!exists) {
        return Response(
          404,
          body: jsonEncode({'error': 'Tenant not found'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Get tenant email from metadata
      final metadata = await redisService.hgetall('fh:tenant:$tenantId:metadata');
      final email = metadata['email'];
      if (email == null || email.isEmpty) {
        return Response(
          400,
          body: jsonEncode({'error': 'Tenant has no email address configured'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Check if email sending is available
      // Prefer yaimbo relay (no local SMTP needed), fall back to local SMTP
      final yaimboAvailable = yaimboEmailService != null && await yaimboEmailService!.isAvailable();
      final smtpConfig = await emailService.getSmtpConfig();
      final smtpAvailable = smtpConfig != null && smtpConfig.isConfigured;

      if (!yaimboAvailable && !smtpAvailable) {
        return Response(
          400,
          body: jsonEncode({
            'error': 'Email not configured',
            'message': 'Link your Yaimbo account in Setup, or configure SMTP settings in Global Settings to send invitation emails',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      // Generate invite token
      final token = await authService.generateInviteToken(tenantId);

      // Build invite URL
      // Get base URL from request headers or use a default
      final host = request.requestedUri.host;
      final port = request.requestedUri.port;
      final scheme = request.headers['x-forwarded-proto'] ?? request.requestedUri.scheme;
      final baseUrl = port == 80 || port == 443 || port == 8888
          ? '$scheme://$host'
          : '$scheme://$host:$port';
      final inviteUrl = '$baseUrl/_admin/invite/$token';

      // Get company name for personalized email
      final companyName = metadata['company_name'];

      // Send invitation email - prefer yaimbo relay
      bool sent;
      if (yaimboAvailable) {
        final result = await yaimboEmailService!.sendTenantInvitation(
          tenantId: tenantId,
          toEmail: email,
          inviteUrl: inviteUrl,
          companyName: companyName,
        );
        sent = result.success;
      } else {
        sent = await emailService.sendTenantInvitation(
          tenantId: tenantId,
          email: email,
          inviteUrl: inviteUrl,
          companyName: companyName,
        );
      }

      if (!sent) {
        return Response(
          500,
          body: jsonEncode({'error': 'Failed to send invitation email'}),
          headers: {'content-type': 'application/json'},
        );
      }

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'Invitation email sent',
          'email': email,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(
        500,
        body: jsonEncode({'error': 'Failed to send invitation: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// GET /api/tenants/:id/invite/status - Get invitation status
  /// Super-admin only
  Future<Response> getInviteStatus(Request request, String id) async {
    final check = checkSuperAdmin(request);
    if (check != null) return check;

    final tenantId = id;

    try {
      // Check tenant exists
      final exists = await redisService.sismember('fh:tenants', tenantId);
      if (!exists) {
        return Response(
          404,
          body: jsonEncode({'error': 'Tenant not found'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final status = await authService.getInviteStatus(tenantId);

      return Response.ok(
        jsonEncode(status),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(
        500,
        body: jsonEncode({'error': 'Failed to get invite status: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// POST /api/auth/invite/validate - Validate invite token and log in
  /// No auth required - this IS the login mechanism for new tenants
  Future<Response> validateInvite(Request request) async {
    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final token = json['token'] as String?;

      if (token == null || token.isEmpty) {
        return Response(
          400,
          body: jsonEncode({'error': 'Token is required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final result = await authService.validateInviteToken(token);

      if (result == null) {
        return Response(
          400,
          body: jsonEncode({
            'error': 'invalid_token',
            'message': 'This invitation link is invalid or has expired. Please contact your administrator to request a new invitation.',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      return Response.ok(
        jsonEncode({
          'success': true,
          'token': result['token'],
          'tenant_id': result['tenant_id'],
          'must_set_password': result['must_set_password'],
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

  /// POST /api/auth/set-password - Set initial password
  /// JWT required (issued during invite validation)
  Future<Response> setPassword(Request request) async {
    // Get session from context (injected by auth middleware)
    final session = request.context['session'] as AuthSession?;
    if (session == null) {
      return Response(
        401,
        body: jsonEncode({'error': 'Authentication required'}),
        headers: {'content-type': 'application/json'},
      );
    }

    // Super admins should use the admin password change endpoint
    if (session.isSuperAdmin) {
      return Response(
        403,
        body: jsonEncode({'error': 'Use /api/admin/password for super admin password changes'}),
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
          body: jsonEncode({'error': 'Password is required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      if (password.length < 12) {
        return Response(
          400,
          body: jsonEncode({'error': 'Password must be at least 12 characters'}),
          headers: {'content-type': 'application/json'},
        );
      }

      if (confirmPassword != null && password != confirmPassword) {
        return Response(
          400,
          body: jsonEncode({'error': 'Passwords do not match'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final success = await authService.setInitialPassword(session.tenantId, password);

      if (!success) {
        return Response(
          400,
          body: jsonEncode({
            'error': 'password_already_set',
            'message': 'Password has already been set. Use the change password feature to update your password.',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'Password has been set successfully',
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
}
