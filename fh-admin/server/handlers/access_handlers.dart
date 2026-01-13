import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';

import '../redis_service.dart';
import '../services/access_service.dart';
import '../services/license_service.dart';
import '../middleware/auth_middleware.dart';

/// Handlers for instance access list management
///
/// These endpoints manage which portal users can access this instance
/// as super-admin. Only super-admins can manage the access list.
class AccessHandlers {
  final RedisService redisService;
  final AccessService accessService;
  final LicenseService licenseService;

  /// HTTP client for portal requests
  late final HttpClient _httpClient;

  /// Default portal URL
  static const String defaultPortalUrl = 'https://portal.yaimbo.example.com';

  /// Request timeout
  static const Duration requestTimeout = Duration(seconds: 30);

  AccessHandlers({
    required this.redisService,
    required this.accessService,
    required this.licenseService,
  }) {
    _httpClient = HttpClient();
    _httpClient.connectionTimeout = requestTimeout;
  }

  /// Get the configured portal URL
  Future<String> _getPortalUrl() async {
    final url = await redisService.get('fh:license:portal_url');
    return url ?? defaultPortalUrl;
  }

  /// GET `/api/admin/access` - List authorized users
  Future<Response> listUsers(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    final users = await accessService.getAuthorizedUsers();

    return Response.ok(
      jsonEncode({
        'users': users.map((u) => u.toJson()).toList(),
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST `/api/admin/access` - Add user to access list
  ///
  /// Body: { "customer_id": "...", "email": "..." }
  Future<Response> addUser(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      final customerId = json['customer_id'] as String?;
      final email = json['email'] as String?;

      if (customerId == null || customerId.isEmpty) {
        return Response(
          400,
          body: jsonEncode({'error': 'customer_id is required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      if (email == null || email.isEmpty) {
        return Response(
          400,
          body: jsonEncode({'error': 'email is required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Check if already authorized
      final isAlreadyAuthorized = await accessService.isAuthorized(customerId);
      if (isAlreadyAuthorized) {
        return Response(
          409,
          body: jsonEncode({'error': 'User is already authorized'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Get current user's email for audit
      final currentEmail = await redisService.get('fh:account:email');
      final addedBy = currentEmail ?? '__admin__';

      await accessService.addUser(customerId, email, addedBy);

      return Response.ok(
        jsonEncode({
          'added': true,
          'customer_id': customerId,
          'email': email,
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

  /// DELETE `/api/admin/access/:customerId` - Remove user from access list
  Future<Response> removeUser(Request request, String customerId) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    // Check if user exists
    final isAuthorized = await accessService.isAuthorized(customerId);
    if (!isAuthorized) {
      return Response(
        404,
        body: jsonEncode({'error': 'User not found in access list'}),
        headers: {'content-type': 'application/json'},
      );
    }

    // Try to remove (will fail if last user)
    final removed = await accessService.removeUser(customerId);
    if (!removed) {
      return Response(
        400,
        body: jsonEncode({
          'error': 'Cannot remove the last authorized user. This would lock you out.',
        }),
        headers: {'content-type': 'application/json'},
      );
    }

    return Response.ok(
      jsonEncode({'removed': true}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET `/api/admin/access/lookup?email=...` - Lookup portal user by email
  ///
  /// Calls the yaimbo-web portal to verify the user exists and get their customer_id.
  Future<Response> lookupUser(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    final email = request.url.queryParameters['email'];
    if (email == null || email.isEmpty) {
      return Response(
        400,
        body: jsonEncode({'error': 'email query parameter is required'}),
        headers: {'content-type': 'application/json'},
      );
    }

    try {
      final portalUrl = await _getPortalUrl();
      final token = await redisService.get('fh:account:token');

      if (token == null) {
        return Response(
          400,
          body: jsonEncode({
            'error': 'Instance not linked to portal. Please link your account first.',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      // Call portal lookup endpoint
      final uri = Uri.parse('$portalUrl/api/customers/lookup?email=${Uri.encodeComponent(email)}');
      final httpRequest = await _httpClient.getUrl(uri);
      httpRequest.headers.set('Authorization', 'Bearer $token');

      final response = await httpRequest.close().timeout(requestTimeout);
      final body = await response.transform(utf8.decoder).join();

      if (response.statusCode == 200) {
        final data = jsonDecode(body) as Map<String, dynamic>;

        // Check if already authorized
        final customerId = data['customer_id'] as String?;
        final alreadyAuthorized = customerId != null
            ? await accessService.isAuthorized(customerId)
            : false;

        return Response.ok(
          jsonEncode({
            'found': true,
            'customer_id': data['customer_id'],
            'email': data['email'],
            'already_authorized': alreadyAuthorized,
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      if (response.statusCode == 404) {
        return Response.ok(
          jsonEncode({
            'found': false,
            'email': email,
            'message': 'No user found with this email on the portal',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      if (response.statusCode == 401) {
        return Response(
          401,
          body: jsonEncode({
            'error': 'Portal session expired. Please re-link your account.',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      // Other error
      return Response(
        500,
        body: jsonEncode({'error': 'Portal lookup failed: HTTP ${response.statusCode}'}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(
        500,
        body: jsonEncode({'error': 'Portal lookup failed: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// Dispose of HTTP client
  void dispose() {
    _httpClient.close();
  }
}
