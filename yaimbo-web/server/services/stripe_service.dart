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
  ///
  /// [atPeriodEnd] - If true, cancels at the end of the billing period (default).
  /// If false, cancels immediately.
  Future<StripeSubscription> cancelSubscription(
    String subscriptionId, {
    bool atPeriodEnd = true,
  }) async {
    if (atPeriodEnd) {
      // Graceful cancel - subscription continues until period end
      final response = await _post('/subscriptions/$subscriptionId', {
        'cancel_at_period_end': 'true',
      });
      return StripeSubscription.fromJson(response);
    } else {
      // Immediate cancel
      final response = await _delete('/subscriptions/$subscriptionId');
      return StripeSubscription.fromJson(response);
    }
  }

  /// Update subscription to a new price (for upgrades/downgrades)
  ///
  /// [prorationBehavior] can be:
  /// - 'create_prorations' (default): Adds prorated amount to next invoice
  /// - 'always_invoice': Creates an invoice immediately for proration
  /// - 'none': No proration (starts new price at next billing cycle)
  Future<StripeSubscriptionWithItems> updateSubscription(
    String subscriptionId,
    String newPriceId, {
    String prorationBehavior = 'create_prorations',
  }) async {
    // First get the current subscription to find the item ID
    final sub = await getSubscriptionWithItems(subscriptionId);
    if (sub == null || sub.items.isEmpty) {
      throw StripeException('Subscription not found or has no items');
    }

    final itemId = sub.items.first.id;

    // Update the subscription item's price
    final response = await _post('/subscriptions/$subscriptionId', {
      'items[0][id]': itemId,
      'items[0][price]': newPriceId,
      'proration_behavior': prorationBehavior,
    });

    return StripeSubscriptionWithItems.fromJson(response);
  }

  /// Create a checkout session for metered (usage-based) pricing (Agency tier)
  ///
  /// Metered subscriptions bill based on reported usage rather than fixed quantities.
  /// For Agency tier, we report the number of active tenants each billing period.
  Future<CheckoutSession> createMeteredCheckoutSession({
    required String customerEmail,
    required String priceId,
    required String successUrl,
    required String cancelUrl,
    Map<String, String>? metadata,
  }) async {
    final body = <String, String>{
      'customer_email': customerEmail,
      'payment_method_types[]': 'card',
      'line_items[0][price]': priceId,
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

  /// Report usage for a metered subscription (Agency tier) using Billing Meters API
  ///
  /// This should be called periodically (daily recommended) to report
  /// the current tenant count for the Agency subscription.
  ///
  /// [stripeCustomerId] - The Stripe customer ID (cus_xxx)
  /// [quantity] - The number of tenants to report
  /// [eventName] - The meter event name (defaults to 'agency_metered_pricing')
  Future<MeterEvent> reportMeterUsage({
    required String stripeCustomerId,
    required int quantity,
    String eventName = 'agency_metered_pricing',
  }) async {
    final timestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final body = <String, String>{
      'event_name': eventName,
      'timestamp': timestamp.toString(),
      'payload[stripe_customer_id]': stripeCustomerId,
      'payload[value]': quantity.toString(),
    };

    final response = await _post('/billing/meter_events', body);
    return MeterEvent.fromJson(response);
  }

  /// Legacy usage record API (for backwards compatibility with old metered subscriptions)
  /// Note: New subscriptions use Billing Meters API via reportMeterUsage()
  @Deprecated('Use reportMeterUsage for new Billing Meters API')
  Future<UsageRecord> reportUsage({
    required String subscriptionItemId,
    required int quantity,
    int? timestamp,
    String action = 'set',
  }) async {
    final body = <String, String>{
      'quantity': quantity.toString(),
      'action': action,
    };

    if (timestamp != null) {
      body['timestamp'] = timestamp.toString();
    }

    final response = await _post(
      '/subscription_items/$subscriptionItemId/usage_records',
      body,
    );
    return UsageRecord.fromJson(response);
  }

  /// Get subscription with expanded items (needed to get subscription_item_id)
  Future<StripeSubscriptionWithItems?> getSubscriptionWithItems(String subscriptionId) async {
    try {
      final response = await _get('/subscriptions/$subscriptionId?expand[]=items.data');
      return StripeSubscriptionWithItems.fromJson(response);
    } catch (e) {
      return null;
    }
  }

  /// Get usage records for a subscription item
  Future<List<UsageRecordSummary>> getUsageRecordSummaries(String subscriptionItemId) async {
    try {
      final response = await _get('/subscription_items/$subscriptionItemId/usage_record_summaries');
      final data = response['data'] as List<dynamic>? ?? [];
      return data.map((item) => UsageRecordSummary.fromJson(item as Map<String, dynamic>)).toList();
    } catch (e) {
      return [];
    }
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

  /// Create a billing portal session for subscription management
  Future<String> createBillingPortalSession({
    required String customerId,
    required String returnUrl,
  }) async {
    final body = <String, String>{
      'customer': customerId,
      'return_url': returnUrl,
    };

    final response = await _post('/billing_portal/sessions', body);
    return response['url'] as String;
  }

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

  Future<Map<String, dynamic>> _delete(String path) async {
    final response = await http.delete(
      Uri.parse('$_baseUrl$path'),
      headers: _headers,
    );
    return _handleResponse(response);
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

/// Stripe subscription with expanded items (for metered billing)
class StripeSubscriptionWithItems {
  final String id;
  final String customerId;
  final String status;
  final DateTime currentPeriodStart;
  final DateTime currentPeriodEnd;
  final bool cancelAtPeriodEnd;
  final List<SubscriptionItem> items;

  StripeSubscriptionWithItems({
    required this.id,
    required this.customerId,
    required this.status,
    required this.currentPeriodStart,
    required this.currentPeriodEnd,
    required this.cancelAtPeriodEnd,
    required this.items,
  });

  factory StripeSubscriptionWithItems.fromJson(Map<String, dynamic> json) {
    final itemsData = json['items'] as Map<String, dynamic>?;
    final itemsList = itemsData?['data'] as List<dynamic>? ?? [];

    return StripeSubscriptionWithItems(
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
      items: itemsList
          .map((item) => SubscriptionItem.fromJson(item as Map<String, dynamic>))
          .toList(),
    );
  }

  /// Get the first subscription item (most subscriptions have only one)
  SubscriptionItem? get firstItem => items.isNotEmpty ? items.first : null;
}

/// Subscription item (line item within a subscription)
class SubscriptionItem {
  final String id;
  final String priceId;
  final String? productId;
  final int unitAmount; // Price in cents

  SubscriptionItem({
    required this.id,
    required this.priceId,
    this.productId,
    this.unitAmount = 0,
  });

  factory SubscriptionItem.fromJson(Map<String, dynamic> json) {
    final price = json['price'] as Map<String, dynamic>?;
    return SubscriptionItem(
      id: json['id'] as String,
      priceId: price?['id'] as String? ?? '',
      productId: price?['product'] as String?,
      unitAmount: price?['unit_amount'] as int? ?? 0,
    );
  }
}

/// Usage record (result of reporting usage)
class UsageRecord {
  final String id;
  final String subscriptionItem;
  final int quantity;
  final int timestamp;

  UsageRecord({
    required this.id,
    required this.subscriptionItem,
    required this.quantity,
    required this.timestamp,
  });

  factory UsageRecord.fromJson(Map<String, dynamic> json) {
    return UsageRecord(
      id: json['id'] as String,
      subscriptionItem: json['subscription_item'] as String,
      quantity: json['quantity'] as int,
      timestamp: json['timestamp'] as int,
    );
  }
}

/// Usage record summary (aggregated usage for a period)
class UsageRecordSummary {
  final String id;
  final String subscriptionItem;
  final int totalUsage;
  final DateTime periodStart;
  final DateTime periodEnd;

  UsageRecordSummary({
    required this.id,
    required this.subscriptionItem,
    required this.totalUsage,
    required this.periodStart,
    required this.periodEnd,
  });

  factory UsageRecordSummary.fromJson(Map<String, dynamic> json) {
    final period = json['period'] as Map<String, dynamic>?;
    return UsageRecordSummary(
      id: json['id'] as String,
      subscriptionItem: json['subscription_item'] as String,
      totalUsage: json['total_usage'] as int? ?? 0,
      periodStart: DateTime.fromMillisecondsSinceEpoch(
        ((period?['start'] as int?) ?? 0) * 1000,
      ),
      periodEnd: DateTime.fromMillisecondsSinceEpoch(
        ((period?['end'] as int?) ?? 0) * 1000,
      ),
    );
  }
}

/// Meter event (result of reporting usage via Billing Meters API)
class MeterEvent {
  final String identifier;
  final String eventName;
  final int timestamp;
  final Map<String, String> payload;

  MeterEvent({
    required this.identifier,
    required this.eventName,
    required this.timestamp,
    required this.payload,
  });

  factory MeterEvent.fromJson(Map<String, dynamic> json) {
    final payloadRaw = json['payload'] as Map<String, dynamic>? ?? {};
    final payload = payloadRaw.map((k, v) => MapEntry(k, v.toString()));

    return MeterEvent(
      identifier: json['identifier'] as String,
      eventName: json['event_name'] as String,
      timestamp: json['timestamp'] as int,
      payload: payload,
    );
  }
}
