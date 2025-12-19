import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;
import 'package:shelf_router/shelf_router.dart';
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

late String serverName;
late int serverPort;
late DateTime startTime;

void main(List<String> args) async {
  final parser = ArgParser()
    ..addOption('port', abbr: 'p', defaultsTo: '8001', help: 'Port to listen on')
    ..addOption('name', abbr: 'n', defaultsTo: 'backend-1', help: 'Server name for identification')
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show help');

  final results = parser.parse(args);

  if (results['help'] as bool) {
    print('FrontHouse Test Backend Server\n');
    print('Usage: dart run bin/server.dart [options]\n');
    print(parser.usage);
    exit(0);
  }

  serverPort = int.parse(results['port'] as String);
  serverName = results['name'] as String;
  startTime = DateTime.now();

  final app = Router();

  // Health check endpoint - returns JSON status
  app.get('/health', _healthHandler);

  // Simple ping endpoint
  app.get('/ping', _pingHandler);

  // Info endpoint - detailed server information
  app.get('/info', _infoHandler);

  // Error simulation endpoints - return specific status codes
  app.all('/error/<code>', _errorHandler);

  // Redirect simulation - returns 301/302
  app.get('/redirect', _redirectHandler);

  // WebSocket echo endpoint - echoes messages back with server info
  app.get('/ws', _wsEchoHandler);

  // WebSocket hold endpoint - keeps connection alive for testing gauges
  app.get('/ws/hold', _wsHoldHandler);

  // Echo endpoint - returns all request details (catch-all, must be last)
  app.all('/<path|.*>', _echoHandler);

  final handler = Pipeline()
      .addMiddleware(logRequests())
      .addHandler(app.call);

  final server = await io.serve(handler, InternetAddress.anyIPv4, serverPort);

  print('');
  print('=== FrontHouse Test Backend ===');
  print('  Server name: $serverName');
  print('  Listening on: http://${server.address.host}:${server.port}');
  print('');
  print('Endpoints:');
  print('  GET  /health   - Health check (JSON)');
  print('  GET  /ping     - Simple ping (text)');
  print('  GET  /info     - Server info (JSON)');
  print('  GET  /ws       - WebSocket echo (sends back messages)');
  print('  GET  /ws/hold  - WebSocket hold (keeps connection alive)');
  print('  *    /*        - Echo request details (JSON)');
  print('');
}

Response _healthHandler(Request request) {
  return Response.ok(
    jsonEncode({
      'status': 'ok',
      'server': serverName,
      'port': serverPort,
      'timestamp': DateTime.now().toIso8601String(),
    }),
    headers: {'Content-Type': 'application/json'},
  );
}

Response _pingHandler(Request request) {
  return Response.ok('pong from $serverName\n');
}

Response _errorHandler(Request request, String code) {
  final statusCode = int.tryParse(code) ?? 500;
  final statusMessages = {
    400: 'Bad Request',
    401: 'Unauthorized',
    403: 'Forbidden',
    404: 'Not Found',
    405: 'Method Not Allowed',
    500: 'Internal Server Error',
    502: 'Bad Gateway',
    503: 'Service Unavailable',
    504: 'Gateway Timeout',
  };
  final message = statusMessages[statusCode] ?? 'Error';

  return Response(
    statusCode,
    body: jsonEncode({
      'error': message,
      'status': statusCode,
      'server': serverName,
      'timestamp': DateTime.now().toIso8601String(),
    }),
    headers: {'Content-Type': 'application/json'},
  );
}

Response _redirectHandler(Request request) {
  // Randomly choose between 301 and 302
  final isPermanent = DateTime.now().millisecond % 2 == 0;
  return Response(
    isPermanent ? 301 : 302,
    headers: {
      'Location': '/health',
      'Content-Type': 'text/plain',
    },
    body: 'Redirecting to /health',
  );
}

Response _infoHandler(Request request) {
  final uptime = DateTime.now().difference(startTime);

  return Response.ok(
    JsonEncoder.withIndent('  ').convert({
      'server': {
        'name': serverName,
        'port': serverPort,
        'started_at': startTime.toIso8601String(),
        'uptime_seconds': uptime.inSeconds,
      },
      'request': {
        'method': request.method,
        'path': request.url.path,
        'query': request.url.queryParameters,
      },
      'headers': _headersToMap(request.headers),
      'timestamp': DateTime.now().toIso8601String(),
    }),
    headers: {'Content-Type': 'application/json'},
  );
}

Future<Response> _echoHandler(Request request) async {
  String? body;
  if (request.method == 'POST' || request.method == 'PUT' || request.method == 'PATCH') {
    try {
      body = await request.readAsString();
    } catch (e) {
      body = '<error reading body: $e>';
    }
  }

  final response = {
    'server': serverName,
    'request': {
      'method': request.method,
      'path': '/${request.url.path}',
      'query': request.url.queryParameters,
      'headers': _headersToMap(request.headers),
    },
    if (body != null && body.isNotEmpty) 'body': body,
    'response': {
      'handled_by': serverName,
      'port': serverPort,
      'timestamp': DateTime.now().toIso8601String(),
    },
  };

  return Response.ok(
    JsonEncoder.withIndent('  ').convert(response),
    headers: {'Content-Type': 'application/json'},
  );
}

Map<String, String> _headersToMap(Map<String, dynamic> headers) {
  return headers.map((key, value) => MapEntry(key, value.toString()));
}

/// WebSocket echo handler - echoes messages back with server name
Handler get _wsEchoHandler => webSocketHandler((WebSocketChannel webSocket) {
      print('[WebSocket] Client connected to /ws');

      webSocket.stream.listen(
        (message) {
          print('[WebSocket] Received: $message');
          // Echo back with server info
          webSocket.sink.add('echo from $serverName: $message');
        },
        onDone: () {
          print('[WebSocket] Client disconnected from /ws');
        },
        onError: (error) {
          print('[WebSocket] Error: $error');
        },
      );
    });

/// WebSocket hold handler - keeps connection open for testing connection gauges
Handler get _wsHoldHandler => webSocketHandler((WebSocketChannel webSocket) {
      print('[WebSocket] Hold connection opened');

      webSocket.stream.listen(
        (message) {
          // Respond to ping messages
          if (message == 'ping') {
            webSocket.sink.add('pong from $serverName');
          }
        },
        onDone: () {
          print('[WebSocket] Hold connection closed');
        },
        onError: (error) {
          print('[WebSocket] Hold error: $error');
        },
      );
    });
