/// Script to generate a new Ed25519 keypair for license signing
///
/// Usage: dart run bin/generate_keypair.dart
///
/// This will output the keypair to stdout. Store the private key securely
/// (environment variable or secrets manager) and embed the public key in
/// fh-admin and fh-client code.

import 'dart:io';

import '../services/crypto_service.dart';

Future<void> main() async {
  print('Generating Ed25519 keypair for Yaimbo license signing...\n');

  final cryptoService = CryptoService();
  final keypair = await cryptoService.generateKeypair();

  print('='.padRight(60, '='));
  print('PRIVATE KEY (keep secret - use environment variable)');
  print('='.padRight(60, '='));
  print(keypair['privateKey']);
  print('');

  print('='.padRight(60, '='));
  print('PUBLIC KEY (safe to embed in code)');
  print('='.padRight(60, '='));
  print(keypair['publicKey']);
  print('');

  print('='.padRight(60, '='));
  print('ENVIRONMENT VARIABLE FORMAT');
  print('='.padRight(60, '='));
  print('YAIMBO_LICENSE_PRIVATE_KEY=${keypair['privateKey']}');
  print('YAIMBO_LICENSE_PUBLIC_KEY=${keypair['publicKey']}');
  print('');

  print('='.padRight(60, '='));
  print('RUST CODE (for fh-client)');
  print('='.padRight(60, '='));
  print('''
const LICENSE_PUBLIC_KEY: &str = "${keypair['publicKey']}";
''');

  print('='.padRight(60, '='));
  print('DART CODE (for fh-admin)');
  print('='.padRight(60, '='));
  print('''
const licensePublicKey = '${keypair['publicKey']}';
''');

  // Optionally save to a .env file
  print('\nWould you like to save to .env file? (y/n)');
  final response = stdin.readLineSync()?.toLowerCase();
  if (response == 'y' || response == 'yes') {
    final envFile = File('.env');
    final content = '''
# Yaimbo License Signing Keys
# Generated: ${DateTime.now().toIso8601String()}
YAIMBO_LICENSE_PRIVATE_KEY=${keypair['privateKey']}
YAIMBO_LICENSE_PUBLIC_KEY=${keypair['publicKey']}
''';
    await envFile.writeAsString(content);
    print('Saved to .env file');
  }
}
