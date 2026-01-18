import 'dart:convert';
import 'dart:io';
import 'package:shelf/shelf.dart';
import 'package:crypto/crypto.dart';
import '../services/database_service.dart';
import '../services/email_service.dart';

/// Early access signup handler
///
/// POST /api/early-access/signup
/// Body: { "email": "user@example.com" }
///
/// Response (regular signup):
/// { "success": true, "message": "Thank you for signing up!" }
///
/// Response (bypass email):
/// { "success": true, "bypass_token": "jwt_token_here" }
Future<Response> handleEarlyAccessSignup(
  Request request,
  DatabaseService? db,
  EmailService emailService,
) async {
  try {
    final body = await request.readAsString();
    final data = jsonDecode(body) as Map<String, dynamic>;

    final email = (data['email'] as String?)?.trim().toLowerCase();

    if (email == null || email.isEmpty) {
      return Response(400,
        body: jsonEncode({'error': 'Email is required'}),
        headers: {'content-type': 'application/json'},
      );
    }

    // Basic email validation
    if (!email.contains('@') || !email.contains('.')) {
      return Response(400,
        body: jsonEncode({'error': 'Invalid email format'}),
        headers: {'content-type': 'application/json'},
      );
    }

    // Get bypass email from environment variable
    final bypassEmail = Platform.environment['EARLY_ACCESS_BYPASS_EMAIL']?.trim().toLowerCase();

    // Check if this is the bypass email
    if (bypassEmail != null && email == bypassEmail) {
      // Generate a simple bypass token (hash of email + secret)
      final secret = Platform.environment['JWT_SECRET'] ?? 'default_secret';
      final tokenData = '$email:$secret:bypass';
      final bytes = utf8.encode(tokenData);
      final digest = sha256.convert(bytes);
      final bypassToken = digest.toString();

      return Response.ok(
        jsonEncode({
          'success': true,
          'bypass_token': bypassToken,
        }),
        headers: {'content-type': 'application/json'},
      );
    }

    // Store email in database if available
    if (db != null) {
      try {
        await db.storeEarlyAccessSignup(email);
      } catch (e) {
        // Log error but don't fail the request
        print('Warning: Could not store early access signup: $e');
      }
    }

    // Send notification email to support@yaimbo.example.com
    try {
      await emailService.sendEarlyAccessNotification(email);
    } catch (e) {
      // Log error but don't fail the request
      print('Warning: Could not send early access notification: $e');
    }

    // Regular signup - return success message
    return Response.ok(
      jsonEncode({
        'success': true,
        'message': 'Thank you for signing up! We\'ll notify you when we launch.',
      }),
      headers: {'content-type': 'application/json'},
    );
  } catch (e) {
    print('Error in early access signup: $e');
    return Response.internalServerError(
      body: jsonEncode({'error': 'Internal server error'}),
      headers: {'content-type': 'application/json'},
    );
  }
}
