import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;
import 'package:shelf_router/shelf_router.dart';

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

  // Echo endpoint - returns all request details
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
  print('  GET /health  - Health check (JSON)');
  print('  GET /ping    - Simple ping (text)');
  print('  GET /info    - Server info (JSON)');
  print('  *   /*       - Echo request details (JSON)');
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
