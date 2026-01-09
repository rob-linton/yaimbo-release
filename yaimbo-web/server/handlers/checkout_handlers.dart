import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';

import '../services/stripe_service.dart';
import '../services/database_service.dart';

/// Checkout handlers for creating Stripe checkout sessions
class CheckoutHandlers {
  final StripeService stripe;
  final DatabaseService db;
  final String baseUrl;

  // Price IDs from environment
  late final Map<String, String> _priceIds;

  CheckoutHandlers({
    required this.stripe,
    required this.db,
    required this.baseUrl,
  }) {
    // Load price IDs from environment
    _priceIds = {
      'personal_monthly': Platform.environment['STRIPE_PRICE_PERSONAL_MONTHLY'] ?? '',
      'personal_yearly': Platform.environment['STRIPE_PRICE_PERSONAL_YEARLY'] ?? '',
      'professional_monthly': Platform.environment['STRIPE_PRICE_PROFESSIONAL_MONTHLY'] ?? '',
      'professional_yearly': Platform.environment['STRIPE_PRICE_PROFESSIONAL_YEARLY'] ?? '',
      'business_monthly': Platform.environment['STRIPE_PRICE_BUSINESS_MONTHLY'] ?? '',
      'business_yearly': Platform.environment['STRIPE_PRICE_BUSINESS_YEARLY'] ?? '',
      'agency_monthly': Platform.environment['STRIPE_PRICE_AGENCY_MONTHLY'] ?? '',
      'agency_yearly': Platform.environment['STRIPE_PRICE_AGENCY_YEARLY'] ?? '',
    };
  }

  /// POST /api/stripe/checkout - Create checkout session
  Future<Response> createCheckout(Request request) async {
    try {
      // Get customer ID from auth context
      final customerId = request.context['customerId'] as String?;
      if (customerId == null) {
        return _errorResponse(401, 'Not authenticated');
      }

      // Get customer email
      final customer = await db.getCustomerById(customerId);
      if (customer == null) {
        return _errorResponse(404, 'Customer not found');
      }

      // Parse request body
      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;

      final tier = data['tier'] as String?;
      final yearly = data['yearly'] as bool? ?? false;

      // Validate tier
      if (tier == null || !['personal', 'professional', 'business', 'agency'].contains(tier)) {
        return _errorResponse(400, 'Invalid tier. Must be: personal, professional, business, or agency');
      }

      // Free tier doesn't need checkout
      if (tier == 'free') {
        return _errorResponse(400, 'Free tier does not require checkout');
      }

      // Get price ID for the tier
      final priceKey = '${tier}_${yearly ? 'yearly' : 'monthly'}';
      final priceId = _priceIds[priceKey];

      if (priceId == null || priceId.isEmpty) {
        return _errorResponse(500, 'Price not configured for tier: $priceKey');
      }

      // Build success and cancel URLs
      final successUrl = '$baseUrl/portal/licenses?checkout=success&session_id={CHECKOUT_SESSION_ID}';
      final cancelUrl = '$baseUrl/pricing?checkout=cancelled';

      // Create metadata for webhook processing
      final metadata = {
        'customer_id': customerId,
        'tier': tier,
        'license_type': yearly ? 'yearly' : 'monthly',
      };

      // Create checkout session (use metered for agency)
      CheckoutSession session;
      if (tier == 'agency') {
        session = await stripe.createMeteredCheckoutSession(
          customerEmail: customer.email,
          priceId: priceId,
          successUrl: successUrl,
          cancelUrl: cancelUrl,
          metadata: metadata,
        );
      } else {
        session = await stripe.createCheckoutSession(
          customerId: customerId,
          customerEmail: customer.email,
          priceId: priceId,
          quantity: 1,
          successUrl: successUrl,
          cancelUrl: cancelUrl,
          metadata: metadata,
        );
      }

      return Response.ok(
        jsonEncode({
          'checkout_url': session.url,
          'session_id': session.id,
        }),
        headers: {'content-type': 'application/json'},
      );
    } on StripeException catch (e) {
      print('Stripe error creating checkout: ${e.message}');
      return _errorResponse(400, 'Stripe error: ${e.message}');
    } catch (e) {
      print('Error creating checkout: $e');
      return _errorResponse(500, 'Failed to create checkout session: $e');
    }
  }

  /// GET /api/stripe/checkout/:sessionId - Get checkout session status
  Future<Response> getCheckoutStatus(Request request, String sessionId) async {
    try {
      // For now, just return that we received the session ID
      // In a full implementation, we'd query Stripe for the session status
      return Response.ok(
        jsonEncode({
          'session_id': sessionId,
          'message': 'Use webhooks to track checkout completion',
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to get checkout status: $e');
    }
  }

  /// POST /api/stripe/portal - Create customer portal session for subscription management
  Future<Response> createPortalSession(Request request) async {
    try {
      final customerId = request.context['customerId'] as String?;
      if (customerId == null) {
        return _errorResponse(401, 'Not authenticated');
      }

      final customer = await db.getCustomerById(customerId);
      if (customer == null) {
        return _errorResponse(404, 'Customer not found');
      }

      if (customer.stripeCustomerId == null) {
        return _errorResponse(400, 'No Stripe customer associated with this account');
      }

      // Create billing portal session
      final returnUrl = '$baseUrl/portal/licenses';
      final portalUrl = await stripe.createBillingPortalSession(
        customerId: customer.stripeCustomerId!,
        returnUrl: returnUrl,
      );

      return Response.ok(
        jsonEncode({
          'portal_url': portalUrl,
        }),
        headers: {'content-type': 'application/json'},
      );
    } on StripeException catch (e) {
      return _errorResponse(400, 'Stripe error: ${e.message}');
    } catch (e) {
      return _errorResponse(500, 'Failed to create portal session: $e');
    }
  }

  /// Get the Stripe price ID for a tier and billing period
  ///
  /// Returns null if the price is not configured.
  /// Used by LicenseHandlers for upgrade/downgrade operations.
  String? getPriceId(String tier, bool yearly) {
    final key = '${tier}_${yearly ? 'yearly' : 'monthly'}';
    final priceId = _priceIds[key];
    return (priceId != null && priceId.isNotEmpty) ? priceId : null;
  }

  /// Get tier limits for a given tier
  ///
  /// Returns {maxDomains, maxTenants, apiAccess} for the specified tier.
  static Map<String, dynamic> getTierLimits(String tier) {
    switch (tier) {
      case 'free':
        return {'maxDomains': 1, 'maxTenants': 1, 'apiAccess': false};
      case 'personal':
        return {'maxDomains': 3, 'maxTenants': 1, 'apiAccess': false};
      case 'professional':
        return {'maxDomains': 10, 'maxTenants': 2, 'apiAccess': true};
      case 'business':
        return {'maxDomains': 50, 'maxTenants': 5, 'apiAccess': true};
      case 'agency':
        return {'maxDomains': 0, 'maxTenants': 0, 'apiAccess': true}; // 0 = unlimited
      default:
        return {'maxDomains': 1, 'maxTenants': 1, 'apiAccess': false};
    }
  }

  /// Get tier rank for comparison (higher = better tier)
  static int getTierRank(String tier) {
    switch (tier) {
      case 'free': return 0;
      case 'personal': return 1;
      case 'professional': return 2;
      case 'business': return 3;
      case 'agency': return 4;
      default: return 0;
    }
  }

  Response _errorResponse(int status, String message) {
    return Response(status,
      body: jsonEncode({'error': message}),
      headers: {'content-type': 'application/json'},
    );
  }
}
