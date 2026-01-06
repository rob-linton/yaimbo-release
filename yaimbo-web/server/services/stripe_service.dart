import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:crypto/crypto.dart';

/// Stripe integration service for license payments
class StripeService {
  final String secretKey;
  final String webhookSecret;
  final String publishableKey;

  static const _baseUrl = 'https://api.stripe.com/v1';

  StripeService({
    required this.secretKey,
    required this.webhookSecret,
    required this.publishableKey,
  });

  /// Create a checkout session for license purchase
  Future<CheckoutSession> createCheckoutSession({
    required String customerId,
    required String customerEmail,
    required String priceId,
    required int quantity, // number of domains
    required String successUrl,
    required String cancelUrl,
    Map<String, String>? metadata,
  }) async {
    final body = <String, String>{
      'customer_email': customerEmail,
      'payment_method_types[]': 'card',
      'line_items[0][price]': priceId,
      'line_items[0][quantity]': quantity.toString(),
      'mode': 'subscription',
      'success_url': successUrl,
      'cancel_url': cancelUrl,
    };

    if (metadata != null) {
      for (final entry in metadata.entries) {
        body['metadata[${entry.key}]'] = entry.value;
      }
    }

    final response = await _post('/checkout/sessions', body);
    return CheckoutSession.fromJson(response);
  }

  /// Create a Stripe customer
  Future<StripeCustomer> createCustomer({
    required String email,
    String? name,
    Map<String, String>? metadata,
  }) async {
    final body = <String, String>{
      'email': email,
    };

    if (name != null) {
      body['name'] = name;
    }

    if (metadata != null) {
      for (final entry in metadata.entries) {
        body['metadata[${entry.key}]'] = entry.value;
      }
    }

    final response = await _post('/customers', body);
    return StripeCustomer.fromJson(response);
  }

  /// Get customer by ID
  Future<StripeCustomer?> getCustomer(String customerId) async {
    try {
      final response = await _get('/customers/$customerId');
      return StripeCustomer.fromJson(response);
    } catch (e) {
      return null;
    }
  }

  /// Get subscription details
  Future<StripeSubscription?> getSubscription(String subscriptionId) async {
    try {
      final response = await _get('/subscriptions/$subscriptionId');
      return StripeSubscription.fromJson(response);
    } catch (e) {
      return null;
    }
  }

  /// Cancel subscription
  Future<void> cancelSubscription(String subscriptionId) async {
    await _delete('/subscriptions/$subscriptionId');
  }

  /// Verify webhook signature and parse event
  WebhookEvent? verifyWebhook(String payload, String signature) {
    final parts = signature.split(',');
    String? timestamp;
    String? v1Signature;

    for (final part in parts) {
      final kv = part.split('=');
      if (kv.length == 2) {
        if (kv[0] == 't') timestamp = kv[1];
        if (kv[0] == 'v1') v1Signature = kv[1];
      }
    }

    if (timestamp == null || v1Signature == null) {
      return null;
    }

    // Verify signature
    final signedPayload = '$timestamp.$payload';
    final expectedSignature = Hmac(sha256, utf8.encode(webhookSecret))
        .convert(utf8.encode(signedPayload))
        .toString();

    if (expectedSignature != v1Signature) {
      return null;
    }

    // Check timestamp is within tolerance (5 minutes)
    final eventTime = int.tryParse(timestamp);
    if (eventTime == null) return null;

    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if ((now - eventTime).abs() > 300) {
      return null;
    }

    try {
      final json = jsonDecode(payload) as Map<String, dynamic>;
      return WebhookEvent.fromJson(json);
    } catch (e) {
      return null;
    }
  }

  /// Get publishable key for frontend
  String getPublishableKey() => publishableKey;

  // HTTP helpers
  Future<Map<String, dynamic>> _get(String path) async {
    final response = await http.get(
      Uri.parse('$_baseUrl$path'),
      headers: _headers,
    );
    return _handleResponse(response);
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, String> body) async {
    final response = await http.post(
      Uri.parse('$_baseUrl$path'),
      headers: _headers,
      body: body,
    );
    return _handleResponse(response);
  }

  Future<void> _delete(String path) async {
    final response = await http.delete(
      Uri.parse('$_baseUrl$path'),
      headers: _headers,
    );
    if (response.statusCode >= 400) {
      throw StripeException(_parseError(response.body));
    }
  }

  Map<String, String> get _headers => {
    'Authorization': 'Bearer $secretKey',
    'Content-Type': 'application/x-www-form-urlencoded',
  };

  Map<String, dynamic> _handleResponse(http.Response response) {
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode >= 400) {
      throw StripeException(_parseError(response.body));
    }
    return json;
  }

  String _parseError(String body) {
    try {
      final json = jsonDecode(body) as Map<String, dynamic>;
      final error = json['error'] as Map<String, dynamic>?;
      return error?['message'] as String? ?? 'Unknown Stripe error';
    } catch (e) {
      return 'Unknown Stripe error';
    }
  }
}

class StripeException implements Exception {
  final String message;
  StripeException(this.message);

  @override
  String toString() => 'StripeException: $message';
}

/// Checkout session model
class CheckoutSession {
  final String id;
  final String url;
  final String? customerId;
  final String status;

  CheckoutSession({
    required this.id,
    required this.url,
    this.customerId,
    required this.status,
  });

  factory CheckoutSession.fromJson(Map<String, dynamic> json) {
    return CheckoutSession(
      id: json['id'] as String,
      url: json['url'] as String,
      customerId: json['customer'] as String?,
      status: json['status'] as String? ?? 'open',
    );
  }
}

/// Stripe customer model
class StripeCustomer {
  final String id;
  final String email;
  final String? name;
  final DateTime created;

  StripeCustomer({
    required this.id,
    required this.email,
    this.name,
    required this.created,
  });

  factory StripeCustomer.fromJson(Map<String, dynamic> json) {
    return StripeCustomer(
      id: json['id'] as String,
      email: json['email'] as String,
      name: json['name'] as String?,
      created: DateTime.fromMillisecondsSinceEpoch(
        (json['created'] as int) * 1000,
      ),
    );
  }
}

/// Stripe subscription model
class StripeSubscription {
  final String id;
  final String customerId;
  final String status;
  final DateTime currentPeriodStart;
  final DateTime currentPeriodEnd;
  final bool cancelAtPeriodEnd;

  StripeSubscription({
    required this.id,
    required this.customerId,
    required this.status,
    required this.currentPeriodStart,
    required this.currentPeriodEnd,
    required this.cancelAtPeriodEnd,
  });

  factory StripeSubscription.fromJson(Map<String, dynamic> json) {
    return StripeSubscription(
      id: json['id'] as String,
      customerId: json['customer'] as String,
      status: json['status'] as String,
      currentPeriodStart: DateTime.fromMillisecondsSinceEpoch(
        (json['current_period_start'] as int) * 1000,
      ),
      currentPeriodEnd: DateTime.fromMillisecondsSinceEpoch(
        (json['current_period_end'] as int) * 1000,
      ),
      cancelAtPeriodEnd: json['cancel_at_period_end'] as bool? ?? false,
    );
  }
}

/// Webhook event model
class WebhookEvent {
  final String id;
  final String type;
  final Map<String, dynamic> data;
  final DateTime created;

  WebhookEvent({
    required this.id,
    required this.type,
    required this.data,
    required this.created,
  });

  factory WebhookEvent.fromJson(Map<String, dynamic> json) {
    return WebhookEvent(
      id: json['id'] as String,
      type: json['type'] as String,
      data: json['data'] as Map<String, dynamic>,
      created: DateTime.fromMillisecondsSinceEpoch(
        (json['created'] as int) * 1000,
      ),
    );
  }

  /// Get the object from the event data
  Map<String, dynamic>? get object => data['object'] as Map<String, dynamic>?;
}

/// Common Stripe event types
class StripeEvents {
  static const checkoutSessionCompleted = 'checkout.session.completed';
  static const invoicePaid = 'invoice.paid';
  static const invoicePaymentFailed = 'invoice.payment_failed';
  static const customerSubscriptionDeleted = 'customer.subscription.deleted';
  static const customerSubscriptionUpdated = 'customer.subscription.updated';
}
