import 'dart:convert';
import 'package:uuid/uuid.dart';

import 'crypto_service.dart';

/// Service for generating and managing license keys
class LicenseGenerationService {
  final CryptoService _cryptoService;
  final String _privateKey;
  final String _publicKey;

  LicenseGenerationService({
    required String privateKey,
    required String publicKey,
  })  : _privateKey = privateKey,
        _publicKey = publicKey,
        _cryptoService = CryptoService();

  /// Get the public key (safe to share with clients for verification)
  String get publicKey => _publicKey;

  /// Generate a new license key
  Future<String> generateLicense({
    required String customerId,
    String? customerName,
    String? email,
    required int maxDomains,
    required DateTime expiresAt,
    required String type,
  }) async {
    final now = DateTime.now();
    final payload = LicensePayload(
      licenseId: const Uuid().v4(),
      customerId: customerId,
      customerName: customerName,
      email: email,
      maxDomains: maxDomains,
      issuedAt: now.millisecondsSinceEpoch ~/ 1000,
      expiresAt: expiresAt.millisecondsSinceEpoch ~/ 1000,
      type: type,
    );

    return await _cryptoService.createLicenseKey(_privateKey, payload.toJson());
  }

  /// Generate a monthly license (30 days from now)
  Future<String> generateMonthlyLicense({
    required String customerId,
    String? customerName,
    String? email,
    required int maxDomains,
  }) async {
    final expiresAt = DateTime.now().add(const Duration(days: 30));
    return generateLicense(
      customerId: customerId,
      customerName: customerName,
      email: email,
      maxDomains: maxDomains,
      expiresAt: expiresAt,
      type: 'monthly',
    );
  }

  /// Generate a yearly license (365 days from now)
  Future<String> generateYearlyLicense({
    required String customerId,
    String? customerName,
    String? email,
    required int maxDomains,
  }) async {
    final expiresAt = DateTime.now().add(const Duration(days: 365));
    return generateLicense(
      customerId: customerId,
      customerName: customerName,
      email: email,
      maxDomains: maxDomains,
      expiresAt: expiresAt,
      type: 'yearly',
    );
  }

  /// Generate a trial license (30 days, limited domains)
  Future<String> generateTrialLicense({
    required String customerId,
    String? email,
    int maxDomains = 5,
  }) async {
    final expiresAt = DateTime.now().add(const Duration(days: 30));
    return generateLicense(
      customerId: customerId,
      email: email,
      maxDomains: maxDomains,
      expiresAt: expiresAt,
      type: 'trial',
    );
  }

  /// Verify and parse a license key
  Future<LicensePayload?> verifyLicense(String licenseKey) async {
    final payload = await _cryptoService.parseLicenseKey(_publicKey, licenseKey);
    if (payload == null) return null;
    return LicensePayload.fromJson(payload);
  }

  /// Check if a license key is valid and not expired
  Future<LicenseValidationResult> validateLicense(String licenseKey) async {
    final payload = await verifyLicense(licenseKey);

    if (payload == null) {
      return LicenseValidationResult(
        isValid: false,
        error: 'Invalid license key signature',
      );
    }

    if (payload.isExpired) {
      return LicenseValidationResult(
        isValid: false,
        error: 'License has expired',
        payload: payload,
      );
    }

    return LicenseValidationResult(
      isValid: true,
      payload: payload,
    );
  }
}

/// Result of license validation
class LicenseValidationResult {
  final bool isValid;
  final String? error;
  final LicensePayload? payload;

  LicenseValidationResult({
    required this.isValid,
    this.error,
    this.payload,
  });

  Map<String, dynamic> toJson() => {
        'valid': isValid,
        if (error != null) 'error': error,
        if (payload != null) ...{
          'license_id': payload!.licenseId,
          'customer_id': payload!.customerId,
          'max_domains': payload!.maxDomains,
          'expires_at': payload!.expiresAt,
          'days_remaining': payload!.daysUntilExpiry,
          'type': payload!.type,
        },
      };
}
