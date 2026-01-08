import 'dart:async';

import '../models/license.dart';
import 'database_service.dart';
import 'email_service.dart';
import 'stripe_service.dart';

/// Scheduler service for sending pre-renewal notification emails
///
/// Runs daily to check for subscriptions renewing in 7 days and sends
/// notification emails to customers about upcoming charges.
class RenewalScheduler {
  final DatabaseService db;
  final StripeService stripe;
  final EmailService email;
  final String baseUrl;

  Timer? _timer;
  bool _isRunning = false;

  /// Check interval - runs once per day
  static const checkInterval = Duration(hours: 24);

  /// Days before renewal to send notification
  static const notificationDays = 7;

  RenewalScheduler({
    required this.db,
    required this.stripe,
    required this.email,
    required this.baseUrl,
  });

  /// Start the scheduler
  void start() {
    if (_timer != null) return;

    print('RenewalScheduler: Starting (checks every ${checkInterval.inHours} hours)');

    // Run immediately on start, then schedule periodic checks
    _checkUpcomingRenewals();

    _timer = Timer.periodic(checkInterval, (_) {
      _checkUpcomingRenewals();
    });
  }

  /// Stop the scheduler
  void stop() {
    _timer?.cancel();
    _timer = null;
    print('RenewalScheduler: Stopped');
  }

  /// Check for upcoming subscription renewals and send notifications
  Future<void> _checkUpcomingRenewals() async {
    if (_isRunning) {
      print('RenewalScheduler: Already running, skipping');
      return;
    }

    _isRunning = true;
    print('RenewalScheduler: Checking for upcoming renewals...');

    try {
      // Get all active licenses with Stripe subscriptions
      final licenses = await db.getActiveSubscriptionLicenses();
      print('RenewalScheduler: Found ${licenses.length} active subscription licenses');

      var notificationsSent = 0;

      for (final license in licenses) {
        try {
          final sent = await _processLicense(license);
          if (sent) notificationsSent++;
        } catch (e) {
          print('RenewalScheduler: Error processing license ${license.id}: $e');
        }
      }

      print('RenewalScheduler: Completed. Sent $notificationsSent notifications.');
    } catch (e) {
      print('RenewalScheduler: Error checking renewals: $e');
    } finally {
      _isRunning = false;
    }
  }

  /// Process a single license for renewal notification
  /// Returns true if a notification was actually sent
  Future<bool> _processLicense(License license) async {
    if (license.stripeSubscriptionId == null) return false;

    // Get subscription details from Stripe (with items for pricing info)
    final subscription = await stripe.getSubscriptionWithItems(license.stripeSubscriptionId!);
    if (subscription == null) {
      print('RenewalScheduler: Could not fetch subscription ${license.stripeSubscriptionId}');
      return false;
    }

    // Check if subscription is active and will renew
    if (subscription.status != 'active') {
      return false;
    }

    // Skip if subscription is set to cancel at period end
    if (subscription.cancelAtPeriodEnd) {
      return false;
    }

    // Calculate days until renewal
    final now = DateTime.now();
    final renewalDate = subscription.currentPeriodEnd;
    final daysUntilRenewal = renewalDate.difference(now).inDays;

    // Only send notification if renewal is in approximately 7 days (6-8 day window)
    if (daysUntilRenewal < 6 || daysUntilRenewal > 8) {
      return false;
    }

    // Check if we've already sent a notification for this billing period
    // We use the current_period_end timestamp as a unique identifier
    final notificationKey = '${license.id}:${renewalDate.millisecondsSinceEpoch}';
    final alreadySent = await db.hasRenewalNotificationBeenSent(notificationKey);
    if (alreadySent) {
      return false;
    }

    // Get customer email
    final customer = await db.getCustomerById(license.customerId);
    if (customer == null) {
      print('RenewalScheduler: Could not find customer ${license.customerId}');
      return false;
    }

    // Get subscription amount from the subscription items
    final amountCents = subscription.items.isNotEmpty
        ? subscription.items.first.unitAmount
        : 0;

    // Send renewal notification email
    final manageUrl = '$baseUrl/portal/account';

    final sent = await email.sendRenewalNotice(
      toEmail: customer.email,
      customerName: customer.email.split('@').first, // Use email prefix as name
      tier: license.tier,
      amountCents: amountCents,
      billingPeriod: license.type,
      renewalDate: renewalDate,
      manageUrl: manageUrl,
    );

    if (sent) {
      // Mark notification as sent
      await db.markRenewalNotificationSent(notificationKey);
      print('RenewalScheduler: Sent renewal notice to ${customer.email} for license ${license.id}');
      return true;
    } else {
      print('RenewalScheduler: Failed to send renewal notice to ${customer.email}');
      return false;
    }
  }

  /// Force run the renewal check (for testing/manual trigger)
  Future<void> runNow() async {
    await _checkUpcomingRenewals();
  }
}
