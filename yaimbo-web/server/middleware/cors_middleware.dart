import 'package:shelf/shelf.dart';

/// CORS middleware for development
Middleware corsMiddleware({
  String origin = '*',
  List<String> methods = const ['GET', 'POST', 'PUT', 'DELETE', 'OPTIONS'],
  List<String> headers = const ['Content-Type', 'Authorization', 'X-API-Key', 'X-Instance-ID'],
}) {
  return (Handler innerHandler) {
    return (Request request) async {
      // Handle preflight OPTIONS requests
      if (request.method == 'OPTIONS') {
        return Response.ok('', headers: {
          'Access-Control-Allow-Origin': origin,
          'Access-Control-Allow-Methods': methods.join(', '),
          'Access-Control-Allow-Headers': headers.join(', '),
          'Access-Control-Max-Age': '86400',
        });
      }

      // Process request and add CORS headers to response
      final response = await innerHandler(request);
      return response.change(headers: {
        'Access-Control-Allow-Origin': origin,
        'Access-Control-Allow-Methods': methods.join(', '),
        'Access-Control-Allow-Headers': headers.join(', '),
      });
    };
  };
}
