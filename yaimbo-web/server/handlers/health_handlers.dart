import 'dart:convert';

import 'package:shelf/shelf.dart';

/// Health check handlers
class HealthHandlers {
  /// GET /health - Simple health check
  Response health(Request request) {
    return Response.ok('ok');
  }

  /// GET /api/status - Detailed status
  Response status(Request request) {
    return Response.ok(
      jsonEncode({
        'status': 'ok',
        'service': 'yaimbo-portal',
        'version': '1.0.0',
        'timestamp': DateTime.now().toIso8601String(),
      }),
      headers: {'content-type': 'application/json'},
    );
  }
}
