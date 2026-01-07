import 'dart:convert';
import 'package:cryptography/cryptography.dart';

/// Service for Ed25519 cryptographic operations
/// Used for license key signing and verification
class CryptoService {
  final Ed25519 _algorithm = Ed25519();

  /// Generate a new Ed25519 keypair
  /// Returns a map with 'privateKey' and 'publicKey' as base64 strings
  Future<Map<String, String>> generateKeypair() async {
    final keyPair = await _algorithm.newKeyPair();
    final privateKeyBytes = await keyPair.extractPrivateKeyBytes();
    final publicKey = await keyPair.extractPublicKey();

    return {
      'privateKey': base64Encode(privateKeyBytes),
      'publicKey': base64Encode(publicKey.bytes),
    };
  }

  /// Sign a message with a private key
  /// [privateKeyBase64] - Base64 encoded private key
  /// [message] - The message to sign
  /// Returns base64 encoded signature
  Future<String> sign(String privateKeyBase64, String message) async {
    final privateKeyBytes = base64Decode(privateKeyBase64);
    final keyPair = await _algorithm.newKeyPairFromSeed(privateKeyBytes);

    final signature = await _algorithm.sign(
      utf8.encode(message),
      keyPair: keyPair,
    );

    return base64Encode(signature.bytes);
  }

  /// Verify a signature
  /// [publicKeyBase64] - Base64 encoded public key
  /// [message] - The original message
  /// [signatureBase64] - Base64 encoded signature
  /// Returns true if signature is valid
  Future<bool> verify(
    String publicKeyBase64,
    String message,
    String signatureBase64,
  ) async {
    try {
      final publicKeyBytes = base64Decode(publicKeyBase64);
      final signatureBytes = base64Decode(signatureBase64);

      final publicKey = SimplePublicKey(
        publicKeyBytes,
        type: KeyPairType.ed25519,
      );

      final signature = Signature(
        signatureBytes,
        publicKey: publicKey,
      );

      return await _algorithm.verify(
        utf8.encode(message),
        signature: signature,
      );
    } catch (e) {
      return false;
    }
  }

  /// Create a license key from payload
  /// Format: base64(payload).base64(signature)
  Future<String> createLicenseKey(
    String privateKeyBase64,
    Map<String, dynamic> payload,
  ) async {
    final payloadJson = jsonEncode(payload);
    final payloadBase64 = base64Encode(utf8.encode(payloadJson));
    final signature = await sign(privateKeyBase64, payloadJson);

    return '$payloadBase64.$signature';
  }

  /// Parse and verify a license key
  /// Returns the payload if valid, null if invalid
  Future<Map<String, dynamic>?> parseLicenseKey(
    String publicKeyBase64,
    String licenseKey,
  ) async {
    try {
      final parts = licenseKey.split('.');
      if (parts.length != 2) return null;

      final payloadBase64 = parts[0];
      final signatureBase64 = parts[1];

      final payloadJson = utf8.decode(base64Decode(payloadBase64));

      final isValid = await verify(publicKeyBase64, payloadJson, signatureBase64);
      if (!isValid) return null;

      return jsonDecode(payloadJson) as Map<String, dynamic>;
    } catch (e) {
      return null;
    }
  }
}

/// Represents a license payload
/// Version 1: Original schema (max_domains only)
/// Version 2: Extended schema (max_tenants, api_access, tier)
class LicensePayload {
  final String licenseId;
  final String customerId;
  final String? customerName;
  final String? email;
  final int maxDomains;
  final int issuedAt;
  final int expiresAt;
  final String type; // 'trial', 'monthly', 'yearly'
  final int version;

  // Version 2 fields (new pricing tiers)
  final int maxTenants; // 0 = unlimited (Agency tier)
  final bool apiAccess; // false for Free/Personal tiers
  final String tier; // 'free', 'personal', 'professional', 'business', 'agency'

  LicensePayload({
    required this.licenseId,
    required this.customerId,
    this.customerName,
    this.email,
    required this.maxDomains,
    required this.issuedAt,
    required this.expiresAt,
    required this.type,
    this.version = 2,
    // Version 2 fields with defaults for backward compatibility
    this.maxTenants = 1,
    this.apiAccess = true,
    this.tier = 'professional', // Default for v1 licenses
  });

  Map<String, dynamic> toJson() => {
        'license_id': licenseId,
        'customer_id': customerId,
        if (customerName != null) 'customer': customerName,
        if (email != null) 'email': email,
        'max_domains': maxDomains,
        'issued_at': issuedAt,
        'expires_at': expiresAt,
        'type': type,
        'version': version,
        // Version 2 fields
        'max_tenants': maxTenants,
        'api_access': apiAccess,
        'tier': tier,
      };

  factory LicensePayload.fromJson(Map<String, dynamic> json) {
    final version = json['version'] as int? ?? 1;

    // Handle v1 licenses: infer tier from max_domains
    String tier;
    int maxTenants;
    bool apiAccess;

    if (version == 1) {
      // Backward compatibility: v1 licenses get professional tier defaults
      tier = 'professional';
      maxTenants = 2;
      apiAccess = true;
    } else {
      // v2+ licenses have explicit tier fields
      tier = json['tier'] as String? ?? 'professional';
      maxTenants = json['max_tenants'] as int? ?? 1;
      apiAccess = json['api_access'] as bool? ?? true;
    }

    return LicensePayload(
      licenseId: json['license_id'] as String,
      customerId: json['customer_id'] as String,
      customerName: json['customer'] as String?,
      email: json['email'] as String?,
      maxDomains: json['max_domains'] as int,
      issuedAt: json['issued_at'] as int,
      expiresAt: json['expires_at'] as int,
      type: json['type'] as String,
      version: version,
      maxTenants: maxTenants,
      apiAccess: apiAccess,
      tier: tier,
    );
  }

  bool get isExpired =>
      DateTime.now().millisecondsSinceEpoch ~/ 1000 > expiresAt;

  int get daysUntilExpiry {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final remaining = expiresAt - now;
    return (remaining / 86400).ceil();
  }

  DateTime get expiresAtDate =>
      DateTime.fromMillisecondsSinceEpoch(expiresAt * 1000);

  DateTime get issuedAtDate =>
      DateTime.fromMillisecondsSinceEpoch(issuedAt * 1000);

  /// Check if this is an unlimited tier (Agency)
  bool get isUnlimitedTenants => maxTenants == 0;

  /// Check if this is an unlimited domains tier (Agency)
  bool get isUnlimitedDomains => maxDomains == 0;
}
