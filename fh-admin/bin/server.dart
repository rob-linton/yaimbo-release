import 'dart:io';

import 'package:args/args.dart';

import '../server/server.dart';

void main(List<String> arguments) async {
  final parser = ArgParser()
    ..addOption(
      'redis',
      abbr: 'r',
      defaultsTo: 'redis://127.0.0.1:6379',
      help: 'Redis connection string',
    )
    ..addOption(
      'port',
      abbr: 'p',
      defaultsTo: '8888',
      help: 'HTTP server port',
    )
    ..addOption(
      'super-password',
      abbr: 's',
      help: 'Super-admin password (required)',
    )
    ..addOption(
      'cors-origin',
      help: 'CORS origin for development mode',
    )
    ..addFlag(
      'dev',
      help: 'Development mode (enables CORS)',
      defaultsTo: false,
    )
    ..addFlag(
      'open',
      abbr: 'o',
      help: 'Auto-open browser',
      defaultsTo: false,
    )
    ..addFlag(
      'help',
      abbr: 'h',
      help: 'Show help',
      negatable: false,
    );

  final ArgResults args;
  try {
    args = parser.parse(arguments);
  } catch (e) {
    print('Error: $e');
    print('');
    print('Usage: dart run bin/server.dart [options]');
    print(parser.usage);
    exit(1);
  }

  if (args['help'] as bool) {
    print('FrontHouse Admin Server');
    print('');
    print('Usage: dart run bin/server.dart [options]');
    print('');
    print(parser.usage);
    exit(0);
  }

  final superPassword = args['super-password'] as String?;
  if (superPassword == null || superPassword.isEmpty) {
    print('Error: --super-password is required');
    print('');
    print('Usage: dart run bin/server.dart --super-password=yourpassword');
    exit(1);
  }

  final config = ServerConfig(
    redisUrl: args['redis'] as String,
    port: int.parse(args['port'] as String),
    superPassword: superPassword,
    devMode: args['dev'] as bool,
    corsOrigin: args['cors-origin'] as String?,
    autoOpen: args['open'] as bool,
  );

  print('=== FrontHouse Admin Server ===');
  print('Redis: ${config.redisUrl}');
  print('Port: ${config.port}');
  print('Dev mode: ${config.devMode}');
  if (config.corsOrigin != null) {
    print('CORS origin: ${config.corsOrigin}');
  }
  print('');

  await startServer(config);
}
