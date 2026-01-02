import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../services/initialization_service.dart';

/// Handlers for first-run setup endpoints
/// These endpoints are unauthenticated but only work before initialization is complete
class SetupHandlers {
  final InitializationService initService;

  SetupHandlers({required this.initService});

  /// GET /api/setup/status - Check initialization state (no auth required)
  Future<Response> getStatus(Request request) async {
    final status = await initService.getStatus();

    return Response.ok(
      jsonEncode(status),
      headers: {'content-type': 'application/json'},
    );
  }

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

    // Require password to be set first
    if (!await initService.hasSuperAdminPassword()) {
      return Response(
        400,
        body: jsonEncode({
          'error': 'Super-admin password must be set before completing setup',
        }),
        headers: {'content-type': 'application/json'},
      );
    }

    try {
      // Seed all default data
      await initService.seedAllDefaults();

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
}
