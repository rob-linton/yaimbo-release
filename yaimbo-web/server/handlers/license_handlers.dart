import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../services/license_generation_service.dart';
import '../services/database_service.dart';
import '../services/stripe_service.dart';
import '../models/license.dart';
import 'checkout_handlers.dart';

/// License API handlers
class LicenseHandlers {
  final LicenseGenerationService licenseService;
  final DatabaseService db;
  final StripeService? stripe;
  final CheckoutHandlers? checkoutHandlers;

  LicenseHandlers({
    required this.licenseService,
    required this.db,
    this.stripe,
    this.checkoutHandlers,
  });

  /// GET /api/licenses/:id/download - Download license key by ID
  /// Used by fh-admin for auto-fetch activation
  /// Requires: JWT authentication, customer must own the license
  Future<Response> download(Request request, String id) async {
    try {
      // Verify authentication
      final customerId = request.context['customerId'] as String?;
      if (customerId == null) {
        return Response(401,
          body: jsonEncode({'error': 'Authentication required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final license = await db.getLicenseById(id);

      if (license == null) {
        return Response.notFound(
          jsonEncode({'error': 'License not found'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Verify customer owns this license
      if (license.customerId != customerId) {
        return Response(403,
          body: jsonEncode({'error': 'Access denied - you do not own this license'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Check instance binding if X-Instance-ID header is provided
      final instanceId = request.headers['x-instance-id'];
      if (instanceId != null && license.boundInstanceId != null) {
        if (license.boundInstanceId != instanceId) {
          return Response(409,
            body: jsonEncode({
              'error': 'license_bound_to_other_instance',
              'bound_to': license.boundInstanceId,
              'bound_at': license.boundAt?.toIso8601String(),
            }),
            headers: {'content-type': 'application/json'},
          );
        }
      }

      // Return license data
      return Response.ok(
        jsonEncode({
          'license_id': license.id,
          'license_key': license.licenseKey,
          'status': license.status.name,
          'max_domains': license.maxDomains,
          'issued_at': license.issuedAt.toIso8601String(),
          'expires_at': license.expiresAt.toIso8601String(),
          'type': license.type,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Internal server error: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// GET /api/licenses/:id/status - Check license status
  /// Used by fh-admin for auto-refresh to detect renewals
  /// Requires: JWT authentication, customer must own the license
  Future<Response> status(Request request, String id) async {
    try {
      // Verify authentication
      final customerId = request.context['customerId'] as String?;
      if (customerId == null) {
        return Response(401,
          body: jsonEncode({'error': 'Authentication required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final license = await db.getLicenseById(id);

      if (license == null) {
        return Response.notFound(
          jsonEncode({'error': 'License not found'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Verify customer owns this license
      if (license.customerId != customerId) {
        return Response(403,
          body: jsonEncode({'error': 'Access denied - you do not own this license'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Calculate actual status based on expiry
      String actualStatus = license.status.name;
      if (license.status == LicenseStatus.active && license.isExpired) {
        actualStatus = 'expired';
      }

      return Response.ok(
        jsonEncode({
          'license_id': id,
          'status': actualStatus,
          'expires_at': license.expiresAt.toIso8601String(),
          'days_until_expiry': license.daysUntilExpiry,
          'is_bound': license.isBound,
          'bound_instance_id': license.boundInstanceId,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Internal server error: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// POST /api/licenses/:id/activate - Activate license by ID
  /// Binds license to instance
  /// Requires: JWT authentication, customer must own the license
  Future<Response> activate(Request request, String id) async {
    try {
      // Verify authentication
      final customerId = request.context['customerId'] as String?;
      if (customerId == null) {
        return Response(401,
          body: jsonEncode({'error': 'Authentication required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;
      final instanceId = data['instance_id'] as String?;

      if (instanceId == null || instanceId.isEmpty) {
        return Response(400,
          body: jsonEncode({'error': 'instance_id is required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final license = await db.getLicenseById(id);

      if (license == null) {
        return Response.notFound(
          jsonEncode({'error': 'License not found'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Verify customer owns this license
      if (license.customerId != customerId) {
        return Response(403,
          body: jsonEncode({'error': 'Access denied - you do not own this license'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Check if license is already bound to a different instance
      if (license.boundInstanceId != null && license.boundInstanceId != instanceId) {
        return Response(409,
          body: jsonEncode({
            'error': 'license_bound_to_other_instance',
            'message': 'This license is already activated on another instance',
            'bound_to': license.boundInstanceId,
            'bound_at': license.boundAt?.toIso8601String(),
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      // Check license status
      if (license.status == LicenseStatus.revoked) {
        return Response(403,
          body: jsonEncode({
            'error': 'license_revoked',
            'message': 'This license has been revoked',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      // Bind license to instance if not already bound
      if (license.boundInstanceId == null) {
        await db.bindLicenseToInstance(id, instanceId);
      }

      // Return the license key
      return Response.ok(
        jsonEncode({
          'license_id': license.id,
          'license_key': license.licenseKey,
          'status': license.status.name,
          'max_domains': license.maxDomains,
          'issued_at': license.issuedAt.toIso8601String(),
          'expires_at': license.expiresAt.toIso8601String(),
          'type': license.type,
          'bound_at': DateTime.now().toIso8601String(),
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Internal server error: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// POST /api/licenses/:id/release - Release instance binding
  /// Allows license to be transferred to a new instance
  /// Requires: JWT authentication, customer must own the license
  Future<Response> release(Request request, String id) async {
    try {
      // Verify authentication
      final customerId = request.context['customerId'] as String?;
      if (customerId == null) {
        return Response(401,
          body: jsonEncode({'error': 'Authentication required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final license = await db.getLicenseById(id);

      if (license == null) {
        return Response.notFound(
          jsonEncode({'error': 'License not found'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Verify customer owns this license
      if (license.customerId != customerId) {
        return Response(403,
          body: jsonEncode({'error': 'Access denied - you do not own this license'}),
          headers: {'content-type': 'application/json'},
        );
      }

      if (!license.isBound) {
        return Response(400,
          body: jsonEncode({
            'error': 'not_bound',
            'message': 'This license is not bound to any instance',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      await db.releaseLicenseBinding(id);

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'License binding released. License can now be activated on a new instance.',
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Internal server error: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// POST /api/licenses/lookup - Find licenses for authenticated customer
  /// Used by fh-admin for email-based activation
  /// Requires: JWT authentication - returns only licenses owned by the authenticated customer
  Future<Response> lookupByEmail(Request request) async {
    try {
      // Verify authentication
      final customerId = request.context['customerId'] as String?;
      if (customerId == null) {
        return Response(401,
          body: jsonEncode({'error': 'Authentication required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Get customer to verify they exist
      final customer = await db.getCustomerById(customerId);
      if (customer == null) {
        return Response(401,
          body: jsonEncode({'error': 'Invalid customer'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Get all licenses for the authenticated customer (not arbitrary email)
      final licenses = await db.getLicensesByCustomerId(customerId);

      if (licenses.isEmpty) {
        return Response.notFound(
          jsonEncode({'error': 'No licenses found for this account'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Return summary (not full keys) for selection
      return Response.ok(
        jsonEncode({
          'count': licenses.length,
          'licenses': licenses.map((l) => <String, dynamic>{
            'id': l.id,
            'tier': l.tier,
            'type': l.type,
            'status': l.status.name,
            'max_domains': l.maxDomains,
            'max_tenants': l.maxTenants,
            'expires_at': l.expiresAt.toIso8601String(),
            'is_expired': l.isExpired,
            'bound_instance_id': l.boundInstanceId,
            'is_bound': l.isBound,
          }).toList(),
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Internal server error: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// POST /api/licenses/verify - Verify a license key
  /// Public endpoint for offline verification
  Future<Response> verify(Request request) async {
    try {
      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;
      final licenseKey = data['license_key'] as String?;

      if (licenseKey == null || licenseKey.isEmpty) {
        return Response(400,
          body: jsonEncode({'error': 'license_key is required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final result = await licenseService.validateLicense(licenseKey);
      return Response.ok(
        jsonEncode(result.toJson()),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400,
        body: jsonEncode({'error': 'Invalid request: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// POST /api/licenses/:id/upgrade - Upgrade license to a higher tier
  /// Requires: JWT authentication, customer must own the license
  Future<Response> upgrade(Request request, String id) async {
    try {
      // Check services are available
      if (stripe == null || checkoutHandlers == null) {
        return _errorResponse(503, 'Subscription management not available');
      }

      // Verify authentication
      final customerId = request.context['customerId'] as String?;
      if (customerId == null) {
        return _errorResponse(401, 'Authentication required');
      }

      // Parse request body
      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;
      final newTier = data['tier'] as String?;
      final yearly = data['yearly'] as bool? ?? false;

      if (newTier == null) {
        return _errorResponse(400, 'tier is required');
      }

      // Validate tier
      final validTiers = ['personal', 'professional', 'business', 'agency'];
      if (!validTiers.contains(newTier)) {
        return _errorResponse(400, 'Invalid tier. Must be: ${validTiers.join(', ')}');
      }

      // Get license
      final license = await db.getLicenseById(id);
      if (license == null) {
        return _errorResponse(404, 'License not found');
      }

      // Verify ownership
      if (license.customerId != customerId) {
        return _errorResponse(403, 'Access denied - you do not own this license');
      }

      // Check license is active
      if (license.status != LicenseStatus.active) {
        return _errorResponse(400, 'License is not active');
      }

      // Verify this is an upgrade (new tier rank > current tier rank)
      final currentRank = CheckoutHandlers.getTierRank(license.tier);
      final newRank = CheckoutHandlers.getTierRank(newTier);

      if (newRank <= currentRank) {
        return _errorResponse(400, 'Can only upgrade to a higher tier. Use /downgrade for lower tiers.');
      }

      // Handle free tier upgrade - need to create checkout session
      if (license.tier == 'free' || license.stripeSubscriptionId == null) {
        // Get customer
        final customer = await db.getCustomerById(customerId);
        if (customer == null) {
          return _errorResponse(404, 'Customer not found');
        }

        // Get price ID
        final priceId = checkoutHandlers!.getPriceId(newTier, yearly);
        if (priceId == null) {
          return _errorResponse(500, 'Price not configured for tier: $newTier');
        }

        // Create checkout session
        final baseUrl = request.requestedUri.origin;
        final successUrl = '$baseUrl/portal/licenses?checkout=success&session_id={CHECKOUT_SESSION_ID}';
        final cancelUrl = '$baseUrl/portal/licenses?checkout=cancelled';

        final metadata = {
          'customer_id': customerId,
          'tier': newTier,
          'license_type': yearly ? 'yearly' : 'monthly',
          'upgrade_from_license': id,
        };

        CheckoutSession session;
        if (newTier == 'agency') {
          session = await stripe!.createMeteredCheckoutSession(
            customerEmail: customer.email,
            priceId: priceId,
            successUrl: successUrl,
            cancelUrl: cancelUrl,
            metadata: metadata,
          );
        } else {
          session = await stripe!.createCheckoutSession(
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
            'success': false,
            'requires_checkout': true,
            'checkout_url': session.url,
            'session_id': session.id,
            'message': 'Please complete checkout to upgrade',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      // Paid tier upgrade - update Stripe subscription
      final priceId = checkoutHandlers!.getPriceId(newTier, yearly);
      if (priceId == null) {
        return _errorResponse(500, 'Price not configured for tier: $newTier');
      }

      try {
        // Update Stripe subscription
        await stripe!.updateSubscription(
          license.stripeSubscriptionId!,
          priceId,
          prorationBehavior: 'create_prorations',
        );

        // Update license in database
        final tierLimits = CheckoutHandlers.getTierLimits(newTier);
        await db.updateLicense(id, {
          'tier': newTier,
          'max_domains': tierLimits['maxDomains'],
          'max_tenants': tierLimits['maxTenants'],
          'api_access': tierLimits['apiAccess'],
          'type': yearly ? 'yearly' : 'monthly',
        });

        // Get updated license
        final updatedLicense = await db.getLicenseById(id);

        return Response.ok(
          jsonEncode({
            'success': true,
            'message': 'License upgraded to $newTier',
            'license': _licenseToJson(updatedLicense!),
          }),
          headers: {'content-type': 'application/json'},
        );
      } on StripeException catch (e) {
        return _errorResponse(400, 'Stripe error: ${e.message}');
      }
    } catch (e) {
      print('Error upgrading license: $e');
      return _errorResponse(500, 'Failed to upgrade license: $e');
    }
  }

  /// POST /api/licenses/:id/downgrade - Downgrade license to a lower tier
  /// Requires: JWT authentication, customer must own the license
  Future<Response> downgrade(Request request, String id) async {
    try {
      // Check services are available
      if (stripe == null || checkoutHandlers == null) {
        return _errorResponse(503, 'Subscription management not available');
      }

      // Verify authentication
      final customerId = request.context['customerId'] as String?;
      if (customerId == null) {
        return _errorResponse(401, 'Authentication required');
      }

      // Parse request body
      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;
      final newTier = data['tier'] as String?;
      final yearly = data['yearly'] as bool? ?? false;

      if (newTier == null) {
        return _errorResponse(400, 'tier is required');
      }

      // Validate tier (free is a valid downgrade target)
      final validTiers = ['free', 'personal', 'professional', 'business'];
      if (!validTiers.contains(newTier)) {
        return _errorResponse(400, 'Invalid tier. Must be: ${validTiers.join(', ')}');
      }

      // Get license
      final license = await db.getLicenseById(id);
      if (license == null) {
        return _errorResponse(404, 'License not found');
      }

      // Verify ownership
      if (license.customerId != customerId) {
        return _errorResponse(403, 'Access denied - you do not own this license');
      }

      // Check license is active
      if (license.status != LicenseStatus.active) {
        return _errorResponse(400, 'License is not active');
      }

      // Must have a subscription to downgrade
      if (license.stripeSubscriptionId == null) {
        return _errorResponse(400, 'No subscription to downgrade. This is a free license.');
      }

      // Verify this is a downgrade (new tier rank < current tier rank)
      final currentRank = CheckoutHandlers.getTierRank(license.tier);
      final newRank = CheckoutHandlers.getTierRank(newTier);

      if (newRank >= currentRank) {
        return _errorResponse(400, 'Can only downgrade to a lower tier. Use /upgrade for higher tiers.');
      }

      try {
        if (newTier == 'free') {
          // Downgrade to free = cancel subscription
          await stripe!.cancelSubscription(
            license.stripeSubscriptionId!,
            atPeriodEnd: true,
          );

          // Update license (will become free when subscription ends)
          // For now, mark it as pending cancellation but keep current tier until period end
          return Response.ok(
            jsonEncode({
              'success': true,
              'message': 'Subscription cancelled. License will become free tier on ${license.expiresAt.toIso8601String()}',
              'cancels_at': license.expiresAt.toIso8601String(),
            }),
            headers: {'content-type': 'application/json'},
          );
        }

        // Paid tier downgrade - update Stripe subscription
        final priceId = checkoutHandlers!.getPriceId(newTier, yearly);
        if (priceId == null) {
          return _errorResponse(500, 'Price not configured for tier: $newTier');
        }

        // Update Stripe subscription
        await stripe!.updateSubscription(
          license.stripeSubscriptionId!,
          priceId,
          prorationBehavior: 'create_prorations',
        );

        // Update license in database
        final tierLimits = CheckoutHandlers.getTierLimits(newTier);
        await db.updateLicense(id, {
          'tier': newTier,
          'max_domains': tierLimits['maxDomains'],
          'max_tenants': tierLimits['maxTenants'],
          'api_access': tierLimits['apiAccess'],
          'type': yearly ? 'yearly' : 'monthly',
        });

        // Get updated license
        final updatedLicense = await db.getLicenseById(id);

        return Response.ok(
          jsonEncode({
            'success': true,
            'message': 'License downgraded to $newTier',
            'license': _licenseToJson(updatedLicense!),
          }),
          headers: {'content-type': 'application/json'},
        );
      } on StripeException catch (e) {
        return _errorResponse(400, 'Stripe error: ${e.message}');
      }
    } catch (e) {
      print('Error downgrading license: $e');
      return _errorResponse(500, 'Failed to downgrade license: $e');
    }
  }

  /// POST /api/licenses/:id/cancel - Cancel license subscription
  /// Keeps license valid until end of billing period
  /// Requires: JWT authentication, customer must own the license
  Future<Response> cancel(Request request, String id) async {
    try {
      // Check services are available
      if (stripe == null) {
        return _errorResponse(503, 'Subscription management not available');
      }

      // Verify authentication
      final customerId = request.context['customerId'] as String?;
      if (customerId == null) {
        return _errorResponse(401, 'Authentication required');
      }

      // Get license
      final license = await db.getLicenseById(id);
      if (license == null) {
        return _errorResponse(404, 'License not found');
      }

      // Verify ownership
      if (license.customerId != customerId) {
        return _errorResponse(403, 'Access denied - you do not own this license');
      }

      // Check license is active
      if (license.status != LicenseStatus.active) {
        return _errorResponse(400, 'License is not active');
      }

      // Must have a subscription to cancel
      if (license.stripeSubscriptionId == null) {
        return _errorResponse(400, 'No subscription to cancel. This is a free license.');
      }

      try {
        // Cancel at period end
        final sub = await stripe!.cancelSubscription(
          license.stripeSubscriptionId!,
          atPeriodEnd: true,
        );

        // Return success with cancellation date
        return Response.ok(
          jsonEncode({
            'success': true,
            'message': 'Subscription cancelled. License remains valid until ${license.expiresAt.toIso8601String()}',
            'cancels_at': license.expiresAt.toIso8601String(),
            'cancel_at_period_end': sub.cancelAtPeriodEnd,
          }),
          headers: {'content-type': 'application/json'},
        );
      } on StripeException catch (e) {
        return _errorResponse(400, 'Stripe error: ${e.message}');
      }
    } catch (e) {
      print('Error cancelling license: $e');
      return _errorResponse(500, 'Failed to cancel license: $e');
    }
  }

  // Helper to convert License to JSON
  Map<String, dynamic> _licenseToJson(License license) {
    return {
      'id': license.id,
      'tier': license.tier,
      'type': license.type,
      'status': license.status.name,
      'max_domains': license.maxDomains,
      'max_tenants': license.maxTenants,
      'api_access': license.apiAccess,
      'issued_at': license.issuedAt.toIso8601String(),
      'expires_at': license.expiresAt.toIso8601String(),
      'is_expired': license.isExpired,
      'bound_instance_id': license.boundInstanceId,
      'is_bound': license.isBound,
    };
  }

  Response _errorResponse(int status, String message) {
    return Response(status,
      body: jsonEncode({'error': message}),
      headers: {'content-type': 'application/json'},
    );
  }
}
