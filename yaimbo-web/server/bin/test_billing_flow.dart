import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:crypto/crypto.dart';

/// Test script for billing flow
/// Usage: dart run bin/test_billing_flow.dart
void main() async {
  final baseUrl = 'http://localhost:8080';
  final webhookSecret = Platform.environment['STRIPE_WEBHOOK_SECRET'] ??
      'whsec_replace_me';

  print('=== Billing Flow Test ===\n');

  // Step 1: Login to get token
  print('1. Logging in...');
  final loginResponse = await http.post(
    Uri.parse('$baseUrl/api/auth/login'),
    headers: {'Content-Type': 'application/json'},
    body: jsonEncode({
      'email': 'stripe-test@example.com',
      'password': 'testpassword123',
    }),
  );

  if (loginResponse.statusCode != 200) {
    print('   FAILED: ${loginResponse.body}');
    exit(1);
  }

  final loginData = jsonDecode(loginResponse.body);
  final token = loginData['token'];
  final customerId = loginData['customer']['id'];
  final customerEmail = loginData['customer']['email'];
  print('   OK: Logged in as $customerEmail (ID: $customerId)');

  // Step 2: Test checkout sessions for each tier
  final tiers = [
    {'tier': 'personal', 'yearly': false},
    {'tier': 'professional', 'yearly': true},
    {'tier': 'business', 'yearly': false},
    {'tier': 'agency', 'yearly': true},
  ];

  print('\n2. Creating checkout sessions...');
  for (final tierConfig in tiers) {
    final response = await http.post(
      Uri.parse('$baseUrl/api/stripe/checkout'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode(tierConfig),
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      print('   OK: ${tierConfig['tier']} ${tierConfig['yearly'] == true ? 'yearly' : 'monthly'} - session: ${data['session_id']}');
    } else {
      print('   FAILED: ${tierConfig['tier']} - ${response.body}');
    }
  }

  // Step 3: Simulate webhook events
  print('\n3. Simulating checkout.session.completed webhooks...');

  final testTiers = ['personal', 'professional', 'business', 'agency'];

  for (final tier in testTiers) {
    final isYearly = tier == 'agency' || tier == 'professional'; // Test both yearly and monthly

    // Create a mock webhook event
    final eventId = 'evt_test_${DateTime.now().millisecondsSinceEpoch}_$tier';
    final subscriptionId = 'sub_test_${DateTime.now().millisecondsSinceEpoch}_$tier';

    final webhookEvent = {
      'id': eventId,
      'type': 'checkout.session.completed',
      'created': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      'data': {
        'object': {
          'id': 'cs_test_$tier',
          'customer_email': customerEmail,
          'customer': 'cus_test_$tier',
          'subscription': subscriptionId,
          'metadata': {
            'customer_id': customerId,
            'tier': tier,
            'license_type': isYearly ? 'yearly' : 'monthly',
          },
        },
      },
    };

    final payload = jsonEncode(webhookEvent);
    final timestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final signedPayload = '$timestamp.$payload';
    final signature = Hmac(sha256, utf8.encode(webhookSecret))
        .convert(utf8.encode(signedPayload))
        .toString();

    final stripeSignature = 't=$timestamp,v1=$signature';

    final response = await http.post(
      Uri.parse('$baseUrl/api/webhooks/stripe'),
      headers: {
        'Content-Type': 'application/json',
        'Stripe-Signature': stripeSignature,
      },
      body: payload,
    );

    if (response.statusCode == 200) {
      print('   OK: $tier ${isYearly ? 'yearly' : 'monthly'} webhook processed');
    } else {
      print('   FAILED: $tier - Status ${response.statusCode}: ${response.body}');
    }
  }

  // Step 4: Verify licenses were created
  print('\n4. Checking licenses in database...');
  final licensesResponse = await http.get(
    Uri.parse('$baseUrl/api/licenses'),
    headers: {
      'Authorization': 'Bearer $token',
    },
  );

  if (licensesResponse.statusCode == 200) {
    final licenses = jsonDecode(licensesResponse.body);
    if (licenses is List) {
      print('   Found ${licenses.length} licenses');
      for (final license in licenses) {
        print('   - ${license['tier'] ?? 'unknown'}: ${license['status']} (expires: ${license['expires_at']})');
      }
    } else {
      print('   Response: $licenses');
    }
  } else {
    print('   Warning: Could not fetch licenses (${licensesResponse.statusCode}): ${licensesResponse.body}');
  }

  // Step 5: Test invoice.paid webhook for renewal
  print('\n5. Testing invoice.paid webhook (renewal)...');

  final invoiceEvent = {
    'id': 'evt_test_invoice_${DateTime.now().millisecondsSinceEpoch}',
    'type': 'invoice.paid',
    'created': DateTime.now().millisecondsSinceEpoch ~/ 1000,
    'data': {
      'object': {
        'id': 'in_test_invoice',
        'customer': 'cus_test_professional',
        'customer_email': customerEmail,
        'subscription': 'sub_test_${DateTime.now().millisecondsSinceEpoch - 1000}_professional',
        'billing_reason': 'subscription_cycle', // Not first invoice
      },
    },
  };

  final invoicePayload = jsonEncode(invoiceEvent);
  final invoiceTimestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final invoiceSignedPayload = '$invoiceTimestamp.$invoicePayload';
  final invoiceSignature = Hmac(sha256, utf8.encode(webhookSecret))
      .convert(utf8.encode(invoiceSignedPayload))
      .toString();

  final invoiceStripeSignature = 't=$invoiceTimestamp,v1=$invoiceSignature';

  final invoiceResponse = await http.post(
    Uri.parse('$baseUrl/api/webhooks/stripe'),
    headers: {
      'Content-Type': 'application/json',
      'Stripe-Signature': invoiceStripeSignature,
    },
    body: invoicePayload,
  );

  print('   Invoice webhook response: ${invoiceResponse.statusCode}');

  // Step 6: Test subscription.deleted webhook
  print('\n6. Testing subscription.deleted webhook...');

  final deleteEvent = {
    'id': 'evt_test_delete_${DateTime.now().millisecondsSinceEpoch}',
    'type': 'customer.subscription.deleted',
    'created': DateTime.now().millisecondsSinceEpoch ~/ 1000,
    'data': {
      'object': {
        'id': 'sub_test_${DateTime.now().millisecondsSinceEpoch - 1000}_business',
        'customer': 'cus_test_business',
      },
    },
  };

  final deletePayload = jsonEncode(deleteEvent);
  final deleteTimestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final deleteSignedPayload = '$deleteTimestamp.$deletePayload';
  final deleteSignature = Hmac(sha256, utf8.encode(webhookSecret))
      .convert(utf8.encode(deleteSignedPayload))
      .toString();

  final deleteStripeSignature = 't=$deleteTimestamp,v1=$deleteSignature';

  final deleteResponse = await http.post(
    Uri.parse('$baseUrl/api/webhooks/stripe'),
    headers: {
      'Content-Type': 'application/json',
      'Stripe-Signature': deleteStripeSignature,
    },
    body: deletePayload,
  );

  print('   Subscription deleted webhook response: ${deleteResponse.statusCode}');

  print('\n=== Test Complete ===');
}
