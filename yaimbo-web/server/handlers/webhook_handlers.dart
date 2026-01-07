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

    // Parse tier from metadata (new pricing system)
    final tier = metadata?['tier'] as String? ?? 'professional';
    final licenseType = metadata?['license_type'] as String? ?? 'monthly';
    final isYearly = licenseType == 'yearly';

    // Generate tier-specific license
    String licenseKey;
    int maxDomains;
    int maxTenants;
    bool apiAccess;

    switch (tier) {
      case 'free':
        licenseKey = await licenseService.generateFreeLicense(
          customerId: customer.id,
          customerName: customer.email.split('@').first,
          email: customerEmail,
        );
        maxDomains = 1;
        maxTenants = 1;
        apiAccess = false;
        break;

      case 'personal':
        licenseKey = await licenseService.generatePersonalLicense(
          customerId: customer.id,
          customerName: customer.email.split('@').first,
          email: customerEmail,
          yearly: isYearly,
        );
        maxDomains = 3;
        maxTenants = 1;
        apiAccess = false;
        break;

      case 'professional':
        licenseKey = await licenseService.generateProfessionalLicense(
          customerId: customer.id,
          customerName: customer.email.split('@').first,
          email: customerEmail,
          yearly: isYearly,
        );
        maxDomains = 10;
        maxTenants = 2;
        apiAccess = true;
        break;

      case 'business':
        licenseKey = await licenseService.generateBusinessLicense(
          customerId: customer.id,
          customerName: customer.email.split('@').first,
          email: customerEmail,
          yearly: isYearly,
        );
        maxDomains = 50;
        maxTenants = 5;
        apiAccess = true;
        break;

      case 'agency':
        licenseKey = await licenseService.generateAgencyLicense(
          customerId: customer.id,
          customerName: customer.email.split('@').first,
          email: customerEmail,
          yearly: isYearly,
        );
        maxDomains = 0; // Unlimited
        maxTenants = 0; // Unlimited (metered billing)
        apiAccess = true;
        break;

      default:
        // Fallback to professional for unknown tiers
        licenseKey = await licenseService.generateProfessionalLicense(
          customerId: customer.id,
          customerName: customer.email.split('@').first,
          email: customerEmail,
          yearly: isYearly,
        );
        maxDomains = 10;
        maxTenants = 2;
        apiAccess = true;
    }

    // Calculate expiry based on tier and license type
    final now = DateTime.now();
    DateTime expiresAt;
    if (tier == 'free') {
      expiresAt = now.add(const Duration(days: 36500)); // 100 years
    } else if (isYearly) {
      expiresAt = now.add(const Duration(days: 365));
    } else {
      expiresAt = now.add(const Duration(days: 30));
    }

    // Store license in database with tier info
    final license = await db.createLicense(
      customerId: customer.id,
      licenseKey: licenseKey,
      maxDomains: maxDomains,
      expiresAt: expiresAt,
      type: tier == 'free' ? 'free' : licenseType,
      stripeSubscriptionId: subscriptionId,
      tier: tier,
      maxTenants: maxTenants,
      apiAccess: apiAccess,
    );

    // For Agency tier, get the subscription item ID for metered billing
    if (tier == 'agency' && subscriptionId != null) {
      try {
        final subscriptionWithItems = await stripe.getSubscriptionWithItems(subscriptionId);
        final subscriptionItemId = subscriptionWithItems?.firstItem?.id;
        if (subscriptionItemId != null) {
          await db.updateLicenseSubscriptionItem(license.id, subscriptionItemId);
          print('Agency license ${license.id}: Stored subscription item $subscriptionItemId for metered billing');
        }
      } catch (e) {
        print('Warning: Failed to get subscription item for Agency license: $e');
        // Non-fatal - billing will still work, but usage won't be reported automatically
      }
    }

    // Send email with license key
    await email.sendLicenseEmail(
      toEmail: customerEmail,
      customerName: customerEmail.split('@').first,
      licenseKey: licenseKey,
      licenseType: tier == 'free' ? 'Free (Forever)' : (isYearly ? 'Yearly' : 'Monthly'),
      maxDomains: maxDomains == 0 ? -1 : maxDomains, // -1 = unlimited
      expiresAt: expiresAt,
      tier: tier,
    );

    print('License generated and emailed: ${license.id} ($tier tier) for $customerEmail');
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
    final license = await db.getLicenseBySubscriptionId(subscriptionId);
    if (license == null) {
      print('Invoice paid: No license found for subscription $subscriptionId');
      return;
    }

    // Get subscription to find the billing period end
    final subscription = await stripe.getSubscription(subscriptionId);

    // Calculate new expiry based on subscription period or fallback to license type
    final newExpiresAt = subscription?.currentPeriodEnd ??
        DateTime.now().add(Duration(days: license.type == 'yearly' ? 365 : 30));

    // Extend license expiry
    await db.extendLicenseExpiry(license.id, newExpiresAt);

    // Ensure license is active (in case it was expired)
    if (license.status != LicenseStatus.active) {
      await db.updateLicenseStatus(license.id, LicenseStatus.active);
    }

    // Get customer for email
    final customer = await db.getCustomerById(license.customerId);
    if (customer != null) {
      await email.sendRenewalEmail(
        toEmail: customer.email,
        customerName: customer.email.split('@').first,
        newExpiresAt: newExpiresAt,
      );
    }

    print('License ${license.id} renewed until ${newExpiresAt.toIso8601String()}');
  }

  /// Handle invoice.payment_failed - Send warning email
  Future<void> _handlePaymentFailed(WebhookEvent event) async {
    final invoice = event.object;
    if (invoice == null) return;

    // Try to get customer email from invoice or look up via Stripe customer ID
    var customerEmail = invoice['customer_email'] as String?;
    final stripeCustomerId = invoice['customer'] as String?;

    if (customerEmail == null && stripeCustomerId != null) {
      // Look up customer by Stripe ID
      final customer = await db.getCustomerByStripeId(stripeCustomerId);
      customerEmail = customer?.email;
    }

    if (customerEmail == null) {
      print('Payment failed: No customer email available');
      return;
    }

    // Send payment failure warning email
    await email.sendPaymentFailedEmail(
      toEmail: customerEmail,
      customerName: customerEmail.split('@').first,
      renewalUrl: 'https://portal.yaimbo.example.com/portal/licenses',
    );

    print('Payment failed email sent to $customerEmail');
  }

  /// Handle customer.subscription.deleted - Mark license as expired
  Future<void> _handleSubscriptionDeleted(WebhookEvent event) async {
    final subscription = event.object;
    if (subscription == null) return;

    final subscriptionId = subscription['id'] as String?;
    if (subscriptionId == null) return;

    // Find license by subscription ID
    final license = await db.getLicenseBySubscriptionId(subscriptionId);
    if (license == null) {
      print('Subscription deleted: No license found for subscription $subscriptionId');
      return;
    }

    // Mark license as expired
    await db.updateLicenseStatus(license.id, LicenseStatus.expired);

    print('License ${license.id} marked as expired due to subscription cancellation');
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
