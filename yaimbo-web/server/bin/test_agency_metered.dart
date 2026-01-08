import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:crypto/crypto.dart';

/// Test script for agency metered billing
/// Tests the usage reporting via phone-home endpoint
void main() async {
  final baseUrl = 'http://localhost:8080';
  final webhookSecret = Platform.environment['STRIPE_WEBHOOK_SECRET'] ??
      'whsec_replace_me';

  print('=== Agency Metered Billing Test ===\n');

  // Step 1: Login and get customer info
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
  print('   OK: Logged in as $customerEmail');

  // Step 2: Create an agency license via webhook simulation
  print('\n2. Creating agency license via webhook...');

  // We need to simulate the checkout.session.completed webhook
  // with a real Stripe customer ID so the meter events work
  final stripeCustomerId = 'cus_replace_me'; // Test customer we created earlier
  final subscriptionId = 'sub_replace_me'; // Test subscription

  final webhookEvent = {
    'id': 'evt_test_agency_${DateTime.now().millisecondsSinceEpoch}',
    'type': 'checkout.session.completed',
    'created': DateTime.now().millisecondsSinceEpoch ~/ 1000,
    'data': {
      'object': {
        'id': 'cs_test_agency_meter',
        'customer_email': customerEmail,
        'customer': stripeCustomerId,
        'subscription': subscriptionId,
        'metadata': {
          'customer_id': customerId,
          'tier': 'agency',
          'license_type': 'monthly',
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

  final webhookResponse = await http.post(
    Uri.parse('$baseUrl/api/webhooks/stripe'),
    headers: {
      'Content-Type': 'application/json',
      'Stripe-Signature': stripeSignature,
    },
    body: payload,
  );

  if (webhookResponse.statusCode == 200) {
    print('   OK: Agency license created');
  } else {
    print('   FAILED: ${webhookResponse.statusCode} - ${webhookResponse.body}');
    exit(1);
  }

  // Wait for license to be created
  await Future.delayed(const Duration(seconds: 2));

  // Step 3: Get the license key
  print('\n3. Fetching license key...');

  // We need to query the database for the license
  // For now, let's use the developer endpoint if available
  final devResponse = await http.get(
    Uri.parse('$baseUrl/api/developer/licenses'),
    headers: {'Authorization': 'Bearer $token'},
  );

  String? licenseKey;
  if (devResponse.statusCode == 200) {
    final licenses = jsonDecode(devResponse.body) as List<dynamic>;
    // Find the agency license
    for (final license in licenses) {
      if (license['tier'] == 'agency') {
        licenseKey = license['license_key'] as String?;
        print('   OK: Found agency license: ${license['id']}');
        break;
      }
    }
  }

  if (licenseKey == null) {
    print('   SKIPPED: No agency license found (developer endpoint may not exist)');
    print('   Testing meter event API directly...');

    // Step 4: Test meter event directly via Stripe API
    print('\n4. Testing meter event via Stripe API...');

    final stripeSecretKey = Platform.environment['STRIPE_SECRET_KEY'];
    if (stripeSecretKey == null) {
      print('   FAILED: STRIPE_SECRET_KEY not set');
      exit(1);
    }

    final meterResponse = await http.post(
      Uri.parse('https://api.stripe.com/v1/billing/meter_events'),
      headers: {
        'Authorization': 'Basic ${base64Encode(utf8.encode('$stripeSecretKey:'))}',
        'Content-Type': 'application/x-www-form-urlencoded',
      },
      body: 'event_name=agency_metered_pricing'
          '&timestamp=${DateTime.now().millisecondsSinceEpoch ~/ 1000}'
          '&payload[stripe_customer_id]=$stripeCustomerId'
          '&payload[value]=10',
    );

    if (meterResponse.statusCode == 200) {
      print('   OK: Meter event reported successfully');
      final meterData = jsonDecode(meterResponse.body);
      print('   Event ID: ${meterData['identifier']}');
      print('   Reported: 10 tenants');
    } else {
      print('   FAILED: ${meterResponse.statusCode} - ${meterResponse.body}');
    }

    // Step 5: Verify the meter event in Stripe
    print('\n5. Checking meter event summaries...');

    // Get subscription item to check usage
    final subResponse = await http.get(
      Uri.parse('https://api.stripe.com/v1/subscriptions/$subscriptionId?expand[]=items.data'),
      headers: {
        'Authorization': 'Basic ${base64Encode(utf8.encode('$stripeSecretKey:'))}',
      },
    );

    if (subResponse.statusCode == 200) {
      final subData = jsonDecode(subResponse.body);
      final items = subData['items']['data'] as List<dynamic>;
      if (items.isNotEmpty) {
        final itemId = items[0]['id'];
        print('   Subscription item: $itemId');
        print('   Note: Meter events are aggregated at billing time');
      }
    }
  } else {
    // Step 4: Test phone-home endpoint with the license
    print('\n4. Testing phone-home endpoint...');

    final phoneHomeResponse = await http.post(
      Uri.parse('$baseUrl/api/phone-home'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'license_key': licenseKey,
        'instance_id': 'test-instance-${DateTime.now().millisecondsSinceEpoch}',
        'domain_count': 5,
        'tenant_count': 10,
        'total_requests': 50000,
        'total_bytes_in': 1000000,
        'total_bytes_out': 5000000,
      }),
    );

    if (phoneHomeResponse.statusCode == 200) {
      final data = jsonDecode(phoneHomeResponse.body);
      print('   OK: Phone-home report accepted');
      print('   Report ID: ${data['report_id']}');
      print('   Usage reported to Stripe: ${data['usage_reported']}');
    } else {
      print('   FAILED: ${phoneHomeResponse.statusCode} - ${phoneHomeResponse.body}');
    }
  }

  print('\n=== Test Complete ===');
  print('\nTo verify in Stripe Dashboard:');
  print('1. Go to https://dashboard.stripe.com/test/billing/meters');
  print('2. Click on "agency_metered_pricing" meter');
  print('3. Check the Events tab for recent usage');
}
