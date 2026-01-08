import 'dart:async';

import '../redis_service.dart';
import 'license_service.dart';
import 'license_fetch_service.dart';
import 'phone_home_service.dart';
import 'email_service.dart';
import 'yaimbo_email_service.dart';

/// Background service that checks license expiry, fetches renewals, and sends analytics
class LicenseScheduler {
  final RedisService redisService;
  final LicenseService licenseService;
  final LicenseFetchService licenseFetchService;
  final PhoneHomeService phoneHomeService;
  final EmailService emailService;
  final YaimboEmailService? yaimboEmailService;

  Timer? _timer;
  bool _running = false;

  /// Check interval (default: 1 hour)
  static const checkInterval = Duration(hours: 1);

  /// Days before expiry to send warnings
  static const warningDays = [14, 7, 3, 1];

  LicenseScheduler({
    required this.redisService,
    required this.licenseService,
    required this.licenseFetchService,
    required this.phoneHomeService,
    required this.emailService,
    this.yaimboEmailService,
  });

  /// Start the background scheduler
  void start() {
    if (_running) return;
    _running = true;

    // Run check immediately on start
    _runCheck();

    // Schedule periodic checks
    _timer = Timer.periodic(checkInterval, (_) => _runCheck());

    // ignore: avoid_print
    print('License scheduler started (check interval: ${checkInterval.inHours}h)');
  }

  /// Stop the background scheduler
  void stop() {
    _timer?.cancel();
    _timer = null;
    _running = false;
    // ignore: avoid_print
    print('License scheduler stopped');
  }

  /// Run a license expiry check
  Future<void> _runCheck() async {
    try {
      // 1. Check for license renewals (auto-fetch mode)
      await _checkForRenewals();

      // 2. Send phone-home report (if enabled)
      await _checkPhoneHome();

      // 3. Get license status
      final status = await licenseService.getLicenseStatus();

      // Get admin email for notifications (from linked yaimbo account)
      final adminEmail = await redisService.get('fh:account:email');
      if (adminEmail == null || adminEmail.isEmpty) {
        // No email configured - skip notifications
        return;
      }

      // Handle different statuses
      switch (status) {
        case LicenseStatus.active:
          // Check if license is expiring soon
          await _checkExpiryWarnings(adminEmail);
          break;

        case LicenseStatus.expired:
          // License just expired - send notification
          // Prefer yaimbo relay, fall back to local SMTP
          final yaimboAvailable = yaimboEmailService != null && await yaimboEmailService!.isAvailable();
          if (yaimboAvailable) {
            await yaimboEmailService!.sendLicenseExpiredNotification(toEmail: adminEmail);
          } else {
            await emailService.sendLicenseExpiredNotification(recipientEmail: adminEmail);
          }
          break;

        default:
          // No action needed for other statuses (unlicensed, expiredNoGrace, exceeded, released)
          break;
      }
    } catch (e) {
      // Log error but don't crash scheduler
      // ignore: avoid_print
      print('License scheduler error: $e');
    }
  }

  /// Check for license renewals from the portal (auto-fetch mode)
  Future<void> _checkForRenewals() async {
    try {
      final mode = await redisService.get('fh:license:mode');
      if (mode != 'auto') return; // Not in auto-fetch mode

      // Check if an update is available
      final hasUpdate = await licenseFetchService.checkForUpdates();
      if (!hasUpdate) return;

      // Refresh the license from portal
      final result = await licenseFetchService.refreshLicense();
      if (result != null && result.success) {
        // ignore: avoid_print
        print('License auto-refreshed from portal');
      }
    } catch (e) {
      // Non-critical - log and continue
      // ignore: avoid_print
      print('License auto-refresh error: $e');
    }
  }

  /// Send phone-home report (if enabled and due)
  Future<void> _checkPhoneHome() async {
    try {
      final shouldReport = await phoneHomeService.shouldSendReport();
      if (!shouldReport) return;

      final success = await phoneHomeService.sendReport();
      if (success) {
        // ignore: avoid_print
        print('Phone-home report sent successfully');
      }
    } catch (e) {
      // Non-critical - log and continue
      // ignore: avoid_print
      print('Phone-home error: $e');
    }
  }

  /// Check and send license expiry warnings
  Future<void> _checkExpiryWarnings(String adminEmail) async {
    final licenseKey = await licenseService.getLicenseKey();
    if (licenseKey == null) return;

    final payload = licenseService.parseLicensePayload(licenseKey);
    if (payload == null || payload.isExpired) return;

    final daysUntilExpiry = payload.daysUntilExpiry;

    // Send warning if we're at one of the warning thresholds
    for (final days in warningDays) {
      if (daysUntilExpiry == days) {
        // Prefer yaimbo relay, fall back to local SMTP
        final yaimboAvailable = yaimboEmailService != null && await yaimboEmailService!.isAvailable();
        if (yaimboAvailable) {
          await yaimboEmailService!.sendLicenseExpiryWarning(
            toEmail: adminEmail,
            daysRemaining: days,
          );
        } else {
          await emailService.sendLicenseExpiryWarning(
            recipientEmail: adminEmail,
            daysRemaining: days,
          );
        }
        break;
      }
    }
  }

  /// Force an immediate check (for testing)
  Future<void> runCheckNow() async {
    await _runCheck();
  }
}
