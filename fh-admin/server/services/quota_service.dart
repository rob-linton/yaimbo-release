import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../redis_service.dart';

/// Service for checking tenant quotas before creating resources
class QuotaService {
  final RedisService redisService;

  QuotaService({required this.redisService});

  /// Check if creating a route would exceed quota.
  /// Returns null if OK, or error Response if quota exceeded.
  Future<Response?> checkRouteQuota(String tenantId) async {
    final maxRoutes = int.tryParse(
          await redisService.hget('fh:tenant:$tenantId:quota', 'max_routes') ??
              '',
        ) ??
        0;

    // 0 means unlimited
    if (maxRoutes == 0) return null;

    final currentRoutes =
        await redisService.hlen('fh:tenant:$tenantId:routes');

    if (currentRoutes >= maxRoutes) {
      return Response(
        402, // Payment Required - indicates upgrade needed
        body: jsonEncode({
          'error': 'Route quota exceeded',
          'message':
              'You have reached your limit of $maxRoutes routes. Contact your administrator to upgrade.',
          'current': currentRoutes,
          'limit': maxRoutes,
          'resource': 'routes',
        }),
        headers: {'content-type': 'application/json'},
      );
    }

    return null;
  }

  /// Check if registering a domain would exceed quota.
  /// Returns null if OK, or error Response if quota exceeded.
  Future<Response?> checkDomainQuota(String tenantId) async {
    final maxDomains = int.tryParse(
          await redisService.hget('fh:tenant:$tenantId:quota', 'max_domains') ??
              '',
        ) ??
        0;

    if (maxDomains == 0) return null;

    final currentDomains =
        await redisService.scard('fh:tenant:$tenantId:domains');

    if (currentDomains >= maxDomains) {
      return Response(
        402,
        body: jsonEncode({
          'error': 'Domain quota exceeded',
          'message':
              'You have reached your limit of $maxDomains domains. Contact your administrator to upgrade.',
          'current': currentDomains,
          'limit': maxDomains,
          'resource': 'domains',
        }),
        headers: {'content-type': 'application/json'},
      );
    }

    return null;
  }

  /// Check if creating an API key would exceed quota.
  /// Returns null if OK, or error Response if quota exceeded.
  Future<Response?> checkApiKeyQuota(String tenantId) async {
    final maxApiKeys = int.tryParse(
          await redisService.hget('fh:tenant:$tenantId:quota', 'max_apikeys') ??
              '',
        ) ??
        0;

    if (maxApiKeys == 0) return null;

    final currentApiKeys =
        await redisService.scard('fh:tenant:$tenantId:apikeys');

    if (currentApiKeys >= maxApiKeys) {
      return Response(
        402,
        body: jsonEncode({
          'error': 'API key quota exceeded',
          'message':
              'You have reached your limit of $maxApiKeys API keys. Contact your administrator to upgrade.',
          'current': currentApiKeys,
          'limit': maxApiKeys,
          'resource': 'apikeys',
        }),
        headers: {'content-type': 'application/json'},
      );
    }

    return null;
  }
}
