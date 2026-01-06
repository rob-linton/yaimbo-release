import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../services/stripe_service.dart';
import '../services/license_generation_service.dart';
import '../services/database_service.dart';
import '../services/email_service.dart';
import '../models/license.dart';

/// Stripe webhook handlers
class WebhookHandlers {
  final StripeService stripe;
  final LicenseGenerationService licenseService;
  final DatabaseService db;
  final EmailService email;

  WebhookHandlers({
    required this.stripe,
    required this.licenseService,
    required this.db,
    required this.email,
  });

  /// POST /api/webhooks/stripe - Handle Stripe webhook events
  Future<Response> stripeWebhook(Request request) async {
    try {
      final payload = await request.readAsString();
      final signature = request.headers['stripe-signature'];

      if (signature == null) {
        return Response(400,
          body: jsonEncode({'error': 'Missing stripe-signature header'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Verify webhook signature
      final event = stripe.verifyWebhook(payload, signature);
      if (event == null) {
        return Response(400,
          body: jsonEncode({'error': 'Invalid webhook signature'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Handle event types
      switch (event.type) {
        case StripeEvents.checkoutSessionCompleted:
          await _handleCheckoutComplete(event);
          break;

        case StripeEvents.invoicePaid:
          await _handleInvoicePaid(event);
          break;

        case StripeEvents.invoicePaymentFailed:
          await _handlePaymentFailed(event);
          break;

        case StripeEvents.customerSubscriptionDeleted:
          await _handleSubscriptionDeleted(event);
          break;

        case StripeEvents.customerSubscriptionUpdated:
          await _handleSubscriptionUpdated(event);
          break;

        default:
          // Ignore unhandled event types
          break;
      }

      return Response.ok(
        jsonEncode({'received': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      // Log error but return 200 to prevent webhook retries for known issues
      print('Webhook error: $e');
      return Response.ok(
        jsonEncode({'received': true, 'error': e.toString()}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// Handle checkout.session.completed - Generate and email license
  Future<void> _handleCheckoutComplete(WebhookEvent event) async {
    final session = event.object;
    if (session == null) return;

    final customerEmail = session['customer_email'] as String?;
    final customerId = session['customer'] as String?;
    final subscriptionId = session['subscription'] as String?;
    final metadata = session['metadata'] as Map<String, dynamic>?;

    if (customerEmail == null) {
      print('Checkout complete: No customer email');
      return;
    }

    // Get or create customer
    var customer = await db.getCustomerByEmail(customerEmail);
    if (customer == null) {
      customer = await db.createCustomer(
        email: customerEmail,
        stripeCustomerId: customerId,
      );
    } else if (customerId != null && customer.stripeCustomerId == null) {
      await db.updateCustomerStripeId(customer.id, customerId);
    }

    // Parse metadata for license details
    final maxDomains = int.tryParse(metadata?['max_domains']?.toString() ?? '5') ?? 5;
    final licenseType = metadata?['license_type'] as String? ?? 'monthly';

    // Calculate expiry based on license type
    final now = DateTime.now();
    DateTime expiresAt;
    switch (licenseType) {
      case 'yearly':
        expiresAt = now.add(const Duration(days: 365));
        break;
      case 'monthly':
      default:
        expiresAt = now.add(const Duration(days: 30));
        break;
    }

    // Generate license key
    final licenseKey = await licenseService.generateLicense(
      customerId: customer.id,
      maxDomains: maxDomains,
      expiresAt: expiresAt,
      type: licenseType,
    );

    // Store license in database
    final license = await db.createLicense(
      customerId: customer.id,
      licenseKey: licenseKey,
      maxDomains: maxDomains,
      expiresAt: expiresAt,
      type: licenseType,
      stripeSubscriptionId: subscriptionId,
    );

    // Send email with license key
    await email.sendLicenseEmail(
      toEmail: customerEmail,
      customerName: customerEmail.split('@').first,
      licenseKey: licenseKey,
      licenseType: licenseType,
      maxDomains: maxDomains,
      expiresAt: expiresAt,
    );

    print('License generated and emailed: ${license.id} for $customerEmail');
  }

  /// Handle invoice.paid - Renew license on subscription renewal
  Future<void> _handleInvoicePaid(WebhookEvent event) async {
    final invoice = event.object;
    if (invoice == null) return;

    // Skip first invoice (handled by checkout.session.completed)
    final billingReason = invoice['billing_reason'] as String?;
    if (billingReason == 'subscription_create') {
      return;
    }

    final subscriptionId = invoice['subscription'] as String?;
    if (subscriptionId == null) return;

    // Find license by subscription ID
    // Note: You'd need to add this method to DatabaseService
    // For now, we'll update expiry via a simulated lookup
    final customerId = invoice['customer'] as String?;
    if (customerId == null) return;

    // Get subscription to find period end
    final subscription = await stripe.getSubscription(subscriptionId);
    if (subscription == null) return;

    // Look up customer by Stripe ID and extend their license
    // This would require a getCustomerByStripeId method
    print('Invoice paid for subscription $subscriptionId - license should be renewed');

    // TODO: Implement license renewal
    // 1. Find license by stripe_subscription_id
    // 2. Extend expires_at based on subscription period
    // 3. Send renewal confirmation email
  }

  /// Handle invoice.payment_failed - Send warning email
  Future<void> _handlePaymentFailed(WebhookEvent event) async {
    final invoice = event.object;
    if (invoice == null) return;

    final customerEmail = invoice['customer_email'] as String?;
    if (customerEmail == null) return;

    // Send warning email
    print('Payment failed for $customerEmail - should send warning email');

    // TODO: Send payment failed warning email
  }

  /// Handle customer.subscription.deleted - Mark license as expired
  Future<void> _handleSubscriptionDeleted(WebhookEvent event) async {
    final subscription = event.object;
    if (subscription == null) return;

    final subscriptionId = subscription['id'] as String?;
    if (subscriptionId == null) return;

    print('Subscription $subscriptionId deleted - license should be marked expired');

    // TODO: Implement license expiration
    // 1. Find license by stripe_subscription_id
    // 2. Update status to expired
  }

  /// Handle customer.subscription.updated - Check for cancellation
  Future<void> _handleSubscriptionUpdated(WebhookEvent event) async {
    final subscription = event.object;
    if (subscription == null) return;

    final cancelAtPeriodEnd = subscription['cancel_at_period_end'] as bool? ?? false;
    final subscriptionId = subscription['id'] as String?;

    if (cancelAtPeriodEnd && subscriptionId != null) {
      print('Subscription $subscriptionId scheduled for cancellation');
      // Could send a "we're sorry to see you go" email
    }
  }
}
