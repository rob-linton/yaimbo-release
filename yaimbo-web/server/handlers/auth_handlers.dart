import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:dbcrypt/dbcrypt.dart';

import '../services/database_service.dart';

/// Auth handlers for customer authentication
class AuthHandlers {
  final DatabaseService db;
  final String jwtSecret;
  final Duration tokenExpiry;

  AuthHandlers({
    required this.db,
    required this.jwtSecret,
    this.tokenExpiry = const Duration(days: 7),
  });

  /// POST /api/auth/register - Register new customer
  Future<Response> register(Request request) async {
    try {
      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;

      final email = (data['email'] as String?)?.trim().toLowerCase();
      final password = data['password'] as String?;

      // Validate input
      if (email == null || email.isEmpty) {
        return _errorResponse(400, 'Email is required');
      }
      if (!_isValidEmail(email)) {
        return _errorResponse(400, 'Invalid email format');
      }
      if (password == null || password.length < 8) {
        return _errorResponse(400, 'Password must be at least 8 characters');
      }

      // Check if email already exists
      final existing = await db.getCustomerByEmail(email);
      if (existing != null) {
        return _errorResponse(409, 'Email already registered');
      }

      // Hash password
      final passwordHash = DBCrypt().hashpw(password, DBCrypt().gensalt());

      // Create customer
      final customer = await db.createCustomer(
        email: email,
        passwordHash: passwordHash,
      );

      // Generate JWT token
      final token = _generateToken(customer.id, customer.email);

      return Response.ok(
        jsonEncode({
          'success': true,
          'customer': {
            'id': customer.id,
            'email': customer.email,
            'created_at': customer.createdAt.toIso8601String(),
          },
          'token': token,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Registration failed: $e');
    }
  }

  /// POST /api/auth/login - Login customer
  Future<Response> login(Request request) async {
    try {
      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;

      final email = (data['email'] as String?)?.trim().toLowerCase();
      final password = data['password'] as String?;

      // Validate input
      if (email == null || email.isEmpty) {
        return _errorResponse(400, 'Email is required');
      }
      if (password == null || password.isEmpty) {
        return _errorResponse(400, 'Password is required');
      }

      // Find customer
      final customer = await db.getCustomerByEmail(email);
      if (customer == null) {
        return _errorResponse(401, 'Invalid email or password');
      }

      // Verify password
      if (customer.passwordHash == null ||
          !DBCrypt().checkpw(password, customer.passwordHash!)) {
        return _errorResponse(401, 'Invalid email or password');
      }

      // Generate JWT token
      final token = _generateToken(customer.id, customer.email);

      return Response.ok(
        jsonEncode({
          'success': true,
          'customer': {
            'id': customer.id,
            'email': customer.email,
            'created_at': customer.createdAt.toIso8601String(),
            'is_developer': customer.isDeveloper,
          },
          'token': token,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Login failed: $e');
    }
  }

  /// GET /api/auth/me - Get current user info
  Future<Response> me(Request request) async {
    try {
      final customerId = request.context['customerId'] as String?;
      if (customerId == null) {
        return _errorResponse(401, 'Not authenticated');
      }

      final customer = await db.getCustomerById(customerId);
      if (customer == null) {
        return _errorResponse(404, 'Customer not found');
      }

      // Get customer's licenses
      final licenses = await db.getLicensesByCustomerId(customerId);

      return Response.ok(
        jsonEncode({
          'customer': {
            'id': customer.id,
            'email': customer.email,
            'created_at': customer.createdAt.toIso8601String(),
            'is_developer': customer.isDeveloper,
          },
          'licenses': licenses.map((l) => l.toJson()).toList(),
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to get user info: $e');
    }
  }

  /// POST /api/auth/refresh - Refresh token
  Future<Response> refresh(Request request) async {
    try {
      final customerId = request.context['customerId'] as String?;
      if (customerId == null) {
        return _errorResponse(401, 'Not authenticated');
      }

      final customer = await db.getCustomerById(customerId);
      if (customer == null) {
        return _errorResponse(404, 'Customer not found');
      }

      // Generate new token
      final token = _generateToken(customer.id, customer.email);

      return Response.ok(
        jsonEncode({
          'success': true,
          'token': token,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Token refresh failed: $e');
    }
  }

  String _generateToken(String customerId, String email) {
    final jwt = JWT({
      'sub': customerId,
      'email': email,
      'iat': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      'exp': DateTime.now().add(tokenExpiry).millisecondsSinceEpoch ~/ 1000,
    });

    return jwt.sign(SecretKey(jwtSecret));
  }

  bool _isValidEmail(String email) {
    return RegExp(r'^[\w\.\-\+]+@[\w\.\-]+\.\w{2,}$').hasMatch(email);
  }

  Response _errorResponse(int status, String message) {
    return Response(status,
      body: jsonEncode({'error': message}),
      headers: {'content-type': 'application/json'},
    );
  }
}

/// Auth middleware to extract customer ID from JWT
Middleware authMiddleware(String jwtSecret) {
  return (Handler handler) {
    return (Request request) async {
      // Skip auth for public endpoints
      final path = request.url.path;
      if (path.startsWith('api/auth/login') ||
          path.startsWith('api/auth/register') ||
          path.startsWith('api/licenses/verify') ||
          path.startsWith('api/public-key') ||
          path.startsWith('api/webhooks') ||
          path.startsWith('api/phone-home') ||
          path.startsWith('api/stripe/config') ||
          path == 'health' ||
          path == 'api/status') {
        return handler(request);
      }

      // Check Authorization header
      final authHeader = request.headers['authorization'];
      if (authHeader == null || !authHeader.startsWith('Bearer ')) {
        return Response(401,
          body: jsonEncode({'error': 'Missing or invalid authorization header'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final token = authHeader.substring(7);

      try {
        final jwt = JWT.verify(token, SecretKey(jwtSecret));
        final payload = jwt.payload as Map<String, dynamic>;
        final customerId = payload['sub'] as String?;

        if (customerId == null) {
          return Response(401,
            body: jsonEncode({'error': 'Invalid token'}),
            headers: {'content-type': 'application/json'},
          );
        }

        // Add customer ID to request context
        final updatedRequest = request.change(context: {
          ...request.context,
          'customerId': customerId,
        });

        return handler(updatedRequest);
      } on JWTExpiredException {
        return Response(401,
          body: jsonEncode({'error': 'Token expired'}),
          headers: {'content-type': 'application/json'},
        );
      } on JWTException catch (e) {
        return Response(401,
          body: jsonEncode({'error': 'Invalid token: ${e.message}'}),
          headers: {'content-type': 'application/json'},
        );
      }
    };
  };
}
