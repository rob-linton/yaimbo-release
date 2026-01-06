// Manual License Generator for Yaimbo
//
// Usage: dart run bin/generate_license.dart [options]
//
// This script generates a signed license key for testing or manual issuance.
// The private key must be available as YAIMBO_LICENSE_PRIVATE_KEY env var.
//
// Examples:
//   # Generate a 1-year license for 10 domains
//   dart run bin/generate_license.dart --customer="Acme Corp" --email="admin@acme.com" --domains=10 --years=1
//
//   # Generate a 30-day trial license
//   dart run bin/generate_license.dart --customer="Test User" --email="test@example.com" --domains=5 --days=30
//
//   # Generate an unlimited domains license
//   dart run bin/generate_license.dart --customer="Enterprise" --email="admin@big.co" --domains=0 --years=2

import 'dart:convert';
import 'dart:io';
import 'package:args/args.dart';
import 'package:cryptography/cryptography.dart';
import 'package:uuid/uuid.dart';

Future<void> main(List<String> args) async {
  final parser = ArgParser()
    ..addOption('customer',
        abbr: 'c', help: 'Customer name', mandatory: true)
    ..addOption('email',
        abbr: 'e', help: 'Customer email', mandatory: true)
    ..addOption('domains',
        abbr: 'd',
        help: 'Maximum domains (0 = unlimited)',
        defaultsTo: '10')
    ..addOption('days', help: 'License duration in days (alternative to years)')
    ..addOption('years',
        abbr: 'y', help: 'License duration in years', defaultsTo: '1')
    ..addOption('type',
        abbr: 't',
        help: 'License type (monthly/yearly)',
        defaultsTo: 'yearly',
        allowed: ['monthly', 'yearly'])
    ..addOption('private-key',
        help: 'Base64-encoded Ed25519 private key (or use YAIMBO_LICENSE_PRIVATE_KEY env)')
    ..addFlag('json',
        abbr: 'j', negatable: false, help: 'Output as JSON')
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show this help');

  late ArgResults results;
  try {
    results = parser.parse(args);
  } catch (e) {
    print('Error: $e\n');
    print('Usage: dart run bin/generate_license.dart [options]\n');
    print(parser.usage);
    exit(1);
  }

  if (results['help'] as bool) {
    print('Yaimbo License Generator\n');
    print('Usage: dart run bin/generate_license.dart [options]\n');
    print(parser.usage);
    print('\nExamples:');
    print('  dart run bin/generate_license.dart --customer="Acme Corp" --email="admin@acme.com" --domains=10 --years=1');
    print('  dart run bin/generate_license.dart --customer="Test" --email="test@example.com" --domains=5 --days=30');
    exit(0);
  }

  // Get private key
  final privateKeyArg = results['private-key'] as String?;
  final privateKeyBase64 = privateKeyArg ?? Platform.environment['YAIMBO_LICENSE_PRIVATE_KEY'];

  if (privateKeyBase64 == null || privateKeyBase64.isEmpty) {
    stderr.writeln('Error: Private key not provided.');
    stderr.writeln('Either set YAIMBO_LICENSE_PRIVATE_KEY environment variable or use --private-key option.');
    stderr.writeln('\nGenerate a keypair first: dart run bin/generate_keypair.dart');
    exit(1);
  }

  // Parse options
  final customer = results['customer'] as String;
  final email = results['email'] as String;
  final maxDomains = int.tryParse(results['domains'] as String) ?? 10;
  final licenseType = results['type'] as String;
  final jsonOutput = results['json'] as bool;

  // Calculate expiry
  final now = DateTime.now();
  DateTime expiresAt;

  final daysArg = results['days'] as String?;
  if (daysArg != null) {
    final days = int.tryParse(daysArg) ?? 365;
    expiresAt = now.add(Duration(days: days));
  } else {
    final years = int.tryParse(results['years'] as String) ?? 1;
    expiresAt = DateTime(now.year + years, now.month, now.day, now.hour, now.minute, now.second);
  }

  // Generate license ID
  final licenseId = const Uuid().v4();

  // Build payload
  final payload = {
    'license_id': licenseId,
    'customer': customer,
    'email': email,
    'max_domains': maxDomains,
    'issued_at': now.millisecondsSinceEpoch ~/ 1000,
    'expires_at': expiresAt.millisecondsSinceEpoch ~/ 1000,
    'type': licenseType,
    'version': 1,
  };

  try {
    // Decode private key
    final privateKeyBytes = base64Decode(privateKeyBase64);

    // Create Ed25519 keypair from private key bytes
    final algorithm = Ed25519();
    final keyPair = await algorithm.newKeyPairFromSeed(privateKeyBytes);

    // Encode payload
    final payloadJson = jsonEncode(payload);
    final payloadBytes = utf8.encode(payloadJson);
    final payloadBase64 = base64Encode(payloadBytes);

    // Sign payload
    final signature = await algorithm.sign(payloadBytes, keyPair: keyPair);
    final signatureBase64 = base64Encode(signature.bytes);

    // Build license key
    final licenseKey = '$payloadBase64.$signatureBase64';

    if (jsonOutput) {
      print(jsonEncode({
        'license_key': licenseKey,
        'license_id': licenseId,
        'customer': customer,
        'email': email,
        'max_domains': maxDomains,
        'issued_at': now.toIso8601String(),
        'expires_at': expiresAt.toIso8601String(),
        'type': licenseType,
      }));
    } else {
      print('');
      print('=' * 70);
      print('  YAIMBO LICENSE GENERATED');
      print('=' * 70);
      print('');
      print('License Details:');
      print('  License ID:   $licenseId');
      print('  Customer:     $customer');
      print('  Email:        $email');
      print('  Max Domains:  ${maxDomains == 0 ? "Unlimited" : maxDomains}');
      print('  Type:         $licenseType');
      print('  Issued:       ${now.toIso8601String()}');
      print('  Expires:      ${expiresAt.toIso8601String()}');
      print('');
      print('-' * 70);
      print('LICENSE KEY (copy this entire string):');
      print('-' * 70);
      print('');
      print(licenseKey);
      print('');
      print('-' * 70);
      print('');
      print('Instructions:');
      print('1. Go to the Yaimbo admin dashboard Settings > License');
      print('2. Click "Upload License Key"');
      print('3. Paste the license key above');
      print('4. Click "Validate & Save"');
      print('');
    }
  } catch (e) {
    stderr.writeln('Error generating license: $e');
    stderr.writeln('\nMake sure the private key is valid Ed25519 seed (32 bytes, base64 encoded).');
    exit(1);
  }
}
