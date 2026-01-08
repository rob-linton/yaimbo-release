import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:dbcrypt/dbcrypt.dart';
import 'package:uuid/uuid.dart';

import '../services/database_service.dart';
import '../services/email_service.dart';

/// Auth handlers for customer authentication
class AuthHandlers {
  final DatabaseService db;
  final EmailService emailService;
  final String jwtSecret;
  final String baseUrl;
  final Duration tokenExpiry;
  final String? devPassword;

  AuthHandlers({
    required this.db,
    required this.emailService,
    required this.jwtSecret,
    required this.baseUrl,
    this.tokenExpiry = const Duration(days: 7),
    this.devPassword,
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

      // Generate verification token (24h expiry)
      final verificationToken = const Uuid().v4();
      final tokenExpiresAt = DateTime.now().add(const Duration(hours: 24));

      // Create customer with verification token
      final customer = await db.createCustomer(
        email: email,
        passwordHash: passwordHash,
        emailVerified: false,
        verificationToken: verificationToken,
        verificationTokenExpiresAt: tokenExpiresAt,
      );

      // Send verification email
      final emailSent = await emailService.sendVerificationEmail(
        toEmail: email,
        verificationToken: verificationToken,
        baseUrl: baseUrl,
      );

      if (!emailSent) {
        // Email failed to send - delete the customer we just created
        await db.deleteCustomer(customer.id);
        return _errorResponse(500, 'Unable to send verification email. Please try again later.');
      }

      // Return success with verification_required flag (no JWT token)
      return Response.ok(
        jsonEncode({
          'success': true,
          'verification_required': true,
          'email': customer.email,
          'message': 'Please check your email to verify your account',
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Registration failed: $e');
    }
  }

  /// POST /api/auth/login - Login customer (includes developer account)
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

      // Special case: developer account
      if (email == 'developer') {
        if (devPassword == null || devPassword!.isEmpty) {
          return _errorResponse(401, 'Developer login not configured');
        }
        if (password != devPassword) {
          return _errorResponse(401, 'Invalid email or password');
        }
        // Return developer token with synthetic ID
        final token = _generateToken('__developer__', 'developer');
        return Response.ok(
          jsonEncode({
            'success': true,
            'customer': {
              'id': '__developer__',
              'email': 'developer',
              'created_at': DateTime.now().toIso8601String(),
              'is_developer': true,
            },
            'token': token,
          }),
          headers: {'content-type': 'application/json'},
        );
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

      // Check if email is verified
      if (!customer.emailVerified) {
        return Response(403,
          body: jsonEncode({
            'error': 'Email not verified',
            'verification_required': true,
            'email': customer.email,
          }),
          headers: {'content-type': 'application/json'},
        );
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

      // Handle synthetic developer account
      if (customerId == '__developer__') {
        return Response.ok(
          jsonEncode({
            'customer': {
              'id': '__developer__',
              'email': 'developer',
              'created_at': DateTime.now().toIso8601String(),
              'is_developer': true,
            },
            'licenses': [],
          }),
          headers: {'content-type': 'application/json'},
        );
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

      // Handle synthetic developer account
      if (customerId == '__developer__') {
        final token = _generateToken('__developer__', 'developer');
        return Response.ok(
          jsonEncode({
            'success': true,
            'token': token,
          }),
          headers: {'content-type': 'application/json'},
        );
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

  /// POST /api/auth/verify-email - Verify email address with token
  Future<Response> verifyEmail(Request request) async {
    try {
      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;

      final token = data['token'] as String?;

      if (token == null || token.isEmpty) {
        return _errorResponse(400, 'Verification token is required');
      }

      // Find customer by verification token
      final customer = await db.getCustomerByVerificationToken(token);
      if (customer == null) {
        return _errorResponse(400, 'Invalid or expired verification link');
      }

      // Check if token has expired
      if (customer.verificationTokenExpiresAt != null &&
          customer.verificationTokenExpiresAt!.isBefore(DateTime.now())) {
        return _errorResponse(400, 'Verification link has expired. Please request a new one.');
      }

      // Mark email as verified
      await db.verifyCustomerEmail(customer.id);

      // Generate JWT token for immediate login
      final jwtToken = _generateToken(customer.id, customer.email);

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'Email verified successfully',
          'customer': {
            'id': customer.id,
            'email': customer.email,
            'created_at': customer.createdAt.toIso8601String(),
          },
          'token': jwtToken,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Email verification failed: $e');
    }
  }

  /// POST /api/auth/check-verification - Check if email is verified
  Future<Response> checkVerificationStatus(Request request) async {
    try {
      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;

      final email = (data['email'] as String?)?.trim().toLowerCase();

      if (email == null || email.isEmpty) {
        return _errorResponse(400, 'Email is required');
      }

      // Find customer by email
      final customer = await db.getCustomerByEmail(email);
      if (customer == null) {
        // Don't reveal if account exists - just say not verified
        return Response.ok(
          jsonEncode({
            'verified': false,
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      return Response.ok(
        jsonEncode({
          'verified': customer.emailVerified,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to check verification status: $e');
    }
  }

  /// POST /api/auth/resend-verification - Resend verification email
  Future<Response> resendVerification(Request request) async {
    try {
      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;

      final email = (data['email'] as String?)?.trim().toLowerCase();

      if (email == null || email.isEmpty) {
        return _errorResponse(400, 'Email is required');
      }

      // Find customer by email
      final customer = await db.getCustomerByEmail(email);
      if (customer == null) {
        // Return success even if not found (prevent email enumeration)
        return Response.ok(
          jsonEncode({
            'success': true,
            'message': 'If an account exists with this email, a verification link has been sent',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      // Check if already verified
      if (customer.emailVerified) {
        return _errorResponse(400, 'Email is already verified');
      }

      // Check rate limit (3 per hour)
      if (!await db.canResendVerification(customer.id)) {
        return _errorResponse(429, 'Too many verification emails sent. Please try again later.');
      }

      // Generate new verification token
      final verificationToken = const Uuid().v4();
      final tokenExpiresAt = DateTime.now().add(const Duration(hours: 24));

      // Update token in database
      await db.setVerificationToken(customer.id, verificationToken, tokenExpiresAt);

      // Record the resend attempt for rate limiting
      await db.recordVerificationResend(customer.id);

      // Send verification email
      final emailSent = await emailService.sendVerificationEmail(
        toEmail: email,
        verificationToken: verificationToken,
        baseUrl: baseUrl,
      );

      if (!emailSent) {
        return _errorResponse(500, 'Unable to send verification email. Please try again later.');
      }

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'Verification email sent',
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to resend verification email: $e');
    }
  }

  /// DELETE /api/auth/me - Delete current user's account
  Future<Response> deleteAccount(Request request) async {
    try {
      final customerId = request.context['customerId'] as String?;
      if (customerId == null) {
        return _errorResponse(401, 'Not authenticated');
      }

      // Verify customer exists before deletion
      final customer = await db.getCustomerById(customerId);
      if (customer == null) {
        return _errorResponse(404, 'Customer not found');
      }

      // Delete customer and all related data
      await db.deleteCustomer(customerId);

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'Account deleted successfully',
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to delete account: $e');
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
      // Only allow specific unauthenticated endpoints
      // Note: api/licenses/verify requires the license key itself as auth
      // All other license endpoints require JWT authentication
      if (path.startsWith('api/auth/login') ||
          path.startsWith('api/auth/register') ||
          path.startsWith('api/auth/verify-email') ||
          path.startsWith('api/auth/resend-verification') ||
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
