// Ed25519 Keypair Generator for Yaimbo License System
//
// Usage: dart run bin/generate_keypair.dart [--output-dir=<path>]
//
// This script generates an Ed25519 keypair for signing and verifying
// license keys. Run this ONCE and store the keys securely.
//
// Output:
//   - Private key: Store in YAIMBO_LICENSE_PRIVATE_KEY env var (portal only)
//   - Public key: Embed in fh-admin/fh-client code for offline validation

import 'dart:convert';
import 'dart:io';
import 'package:args/args.dart';
import 'package:cryptography/cryptography.dart';

Future<void> main(List<String> args) async {
  final parser = ArgParser()
    ..addOption('output-dir',
        abbr: 'o',
        help: 'Directory to save key files (optional)',
        defaultsTo: '')
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show this help');

  final results = parser.parse(args);

  if (results['help'] as bool) {
    print('Yaimbo License Keypair Generator\n');
    print('Usage: dart run bin/generate_keypair.dart [options]\n');
    print(parser.usage);
    exit(0);
  }

  print('');
  print('=' * 60);
  print('  YAIMBO LICENSE KEYPAIR GENERATOR');
  print('=' * 60);
  print('');

  // Generate Ed25519 keypair
  final algorithm = Ed25519();
  final keyPair = await algorithm.newKeyPair();

  // Extract keys
  final privateKeyBytes = await keyPair.extractPrivateKeyBytes();
  final publicKey = await keyPair.extractPublicKey();

  // Encode as base64
  final privateKeyBase64 = base64Encode(privateKeyBytes);
  final publicKeyBase64 = base64Encode(publicKey.bytes);

  print('Keypair generated successfully!\n');

  // Output to console
  print('-' * 60);
  print('PRIVATE KEY (keep secret - portal only)');
  print('-' * 60);
  print('');
  print('Set as environment variable:');
  print('  export YAIMBO_LICENSE_PRIVATE_KEY="$privateKeyBase64"');
  print('');
  print('Base64 value:');
  print('  $privateKeyBase64');
  print('');

  print('-' * 60);
  print('PUBLIC KEY (embed in fh-admin/fh-client code)');
  print('-' * 60);
  print('');
  print('Dart constant:');
  print("  static const String licensePublicKey = '$publicKeyBase64';");
  print('');
  print('Rust constant:');
  print('  const LICENSE_PUBLIC_KEY: &str = "$publicKeyBase64";');
  print('');
  print('Base64 value:');
  print('  $publicKeyBase64');
  print('');

  // Optionally save to files
  final outputDir = results['output-dir'] as String;
  if (outputDir.isNotEmpty) {
    final dir = Directory(outputDir);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }

    final privateKeyFile = File('${dir.path}/license_private_key.txt');
    final publicKeyFile = File('${dir.path}/license_public_key.txt');

    privateKeyFile.writeAsStringSync(privateKeyBase64);
    publicKeyFile.writeAsStringSync(publicKeyBase64);

    print('-' * 60);
    print('FILES SAVED');
    print('-' * 60);
    print('');
    print('  Private key: ${privateKeyFile.path}');
    print('  Public key:  ${publicKeyFile.path}');
    print('');
    print('WARNING: Keep the private key file secure!');
    print('         Add to .gitignore if in repository.');
    print('');
  }

  print('=' * 60);
  print('  IMPORTANT SECURITY NOTES');
  print('=' * 60);
  print('');
  print('1. The PRIVATE KEY must NEVER be committed to git');
  print('2. Store the private key in a secrets manager or env var');
  print('3. The private key is ONLY needed by the license portal');
  print('4. The public key can be safely embedded in compiled code');
  print('5. If the private key is compromised, generate a new keypair');
  print('   and issue new licenses to all customers');
  print('');
}
