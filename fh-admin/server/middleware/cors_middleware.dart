import 'package:shelf/shelf.dart';

Middleware createCorsMiddleware({
  bool devMode = false,
  String? corsOrigin,
}) {
  return (Handler innerHandler) {
    return (Request request) async {
      // Determine allowed origin
      String allowedOrigin;
      if (devMode) {
        // In dev mode, allow the specified origin or any origin
        allowedOrigin = corsOrigin ?? request.headers['origin'] ?? '*';
      } else {
        // In production, only allow same-origin
        allowedOrigin = request.headers['origin'] ?? '';
      }

      // Handle preflight requests
      if (request.method == 'OPTIONS') {
        return Response.ok(
          '',
          headers: {
            'Access-Control-Allow-Origin': allowedOrigin,
            'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
            'Access-Control-Allow-Headers': 'Origin, Content-Type, Accept, Authorization, X-API-Key',
            'Access-Control-Max-Age': '86400',
            'Access-Control-Allow-Credentials': 'true',
          },
        );
      }

      // Process the request
      final response = await innerHandler(request);

      // Add CORS headers to response
      return response.change(headers: {
        ...response.headers,
        'Access-Control-Allow-Origin': allowedOrigin,
        'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
        'Access-Control-Allow-Headers': 'Origin, Content-Type, Accept, Authorization, X-API-Key',
        'Access-Control-Allow-Credentials': 'true',
      });
    };
  };
}
