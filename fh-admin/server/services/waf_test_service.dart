import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../redis_service.dart';

/// A WAF test that could not be carried out
class WafTestException implements Exception {
  final int statusCode;
  final String message;
  final String hint;

  WafTestException(this.statusCode, this.message, this.hint);

  @override
  String toString() => '$message. $hint';
}

/// Runs a sample request through the real WAF engine without proxying it.
///
/// fh-client only answers in test mode when the request carries a one-time
/// token that exists in Redis, so outsiders cannot use it to probe the rules.
class WafTestService {
  final RedisService redis;

  WafTestService(this.redis);

  Future<Map<String, dynamic>> run(
    String tenantId, {
    required String method,
    required String path,
    Map<String, dynamic> headers = const {},
    String? body,
  }) async {
    // Without this, "@other-host/" would change which server is called
    if (!path.startsWith('/')) {
      throw WafTestException(400, 'Invalid path', 'The path must start with /');
    }

    final domains = await redis.smembers('fh:tenant:$tenantId:domains');
    if (domains.isEmpty) {
      throw WafTestException(400, 'Tenant has no domains configured',
          'Add a domain to the tenant before testing WAF rules');
    }

    final random = Random.secure();
    final token = List.generate(
        32, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    await redis.set('fh:waf_test:$token', '1', expireSeconds: 30);

    final baseUrl =
        Platform.environment['FH_CLIENT_URL'] ?? 'http://localhost:8080';
    final request = http.Request(method, Uri.parse('$baseUrl$path'));
    request.headers.addAll({
      for (final entry in headers.entries)
        if (!const {'host', 'x-fh-waf-test'}.contains(entry.key.toLowerCase()))
          entry.key: entry.value.toString(),
      'Host': domains.first,
      'X-FH-WAF-Test': token,
    });
    if (body != null && body.isNotEmpty) request.body = body;

    final client = http.Client();
    try {
      final response =
          await client.send(request).timeout(const Duration(seconds: 10));
      final text = await response.stream.bytesToString();
      if (response.headers['x-waf-test-result'] != 'true') {
        throw WafTestException(
            502,
            'Unexpected response from fh-client (${response.statusCode})',
            'Ensure fh-client is running and WAF is enabled for this tenant');
      }
      return jsonDecode(text) as Map<String, dynamic>;
    } finally {
      client.close();
    }
  }
}
