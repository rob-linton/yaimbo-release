import 'dart:async';

import 'package:shelf/shelf.dart';

/// Rate limit configuration for a specific endpoint pattern
class RateLimitConfig {
  final int maxRequests;
  final Duration window;

  const RateLimitConfig({
    required this.maxRequests,
    required this.window,
  });
}

/// In-memory rate limiter using sliding window algorithm.
/// Very permissive limits to avoid breaking legitimate use.
class RateLimiter {
  // Map of "ip:pattern" -> list of request timestamps
  final Map<String, List<DateTime>> _requests = {};

  // Cleanup timer
  Timer? _cleanupTimer;

  // Rate limit configurations by endpoint pattern
  // Limits are generous to support E2E testing while still protecting against abuse
  final Map<String, RateLimitConfig> _configs = {
    '/api/auth/login': const RateLimitConfig(
      maxRequests: 300, // Generous for E2E tests (was 60)
      window: Duration(minutes: 1),
    ),
    '/api/auth/invite/validate': const RateLimitConfig(
      maxRequests: 100, // Generous for E2E tests (was 40)
      window: Duration(minutes: 1),
    ),
    '/api/setup/': const RateLimitConfig(
      maxRequests: 200, // Generous for E2E tests (was 120)
      window: Duration(minutes: 1),
    ),
  };

  // Default config for unmatched endpoints
  static const _defaultConfig = RateLimitConfig(
    maxRequests: 200,
    window: Duration(minutes: 1),
  );

  RateLimiter() {
    // Start cleanup timer to remove stale entries every 5 minutes
    _cleanupTimer = Timer.periodic(const Duration(minutes: 5), (_) => _cleanup());
  }

  /// Stop the cleanup timer
  void dispose() {
    _cleanupTimer?.cancel();
    _cleanupTimer = null;
  }

  /// Get the rate limit config for a given path
  RateLimitConfig _getConfig(String path) {
    // Check for exact match first
    if (_configs.containsKey(path)) {
      return _configs[path]!;
    }

    // Check for prefix match (e.g., /api/setup/ matches /api/setup/login)
    for (final entry in _configs.entries) {
      if (entry.key.endsWith('/') && path.startsWith(entry.key)) {
        return entry.value;
      }
    }

    return _defaultConfig;
  }

  /// Extract client IP from request, respecting X-Forwarded-For
  String _getClientIp(Request request) {
    // Check X-Forwarded-For header (set by reverse proxy)
    final xff = request.headers['x-forwarded-for'];
    if (xff != null && xff.isNotEmpty) {
      // Take the first IP (original client)
      return xff.split(',').first.trim();
    }

    // Fall back to connection info (may not be available in all contexts)
    // Use a placeholder if we can't determine IP
    return request.headers['x-real-ip'] ?? 'unknown';
  }

  /// Check if a request is allowed. Returns null if allowed,
  /// or a 429 Response if rate limited.
  Response? check(Request request) {
    final ip = _getClientIp(request);
    final path = request.url.path;
    final config = _getConfig('/${request.url.path}');

    final key = '$ip:$path';
    final now = DateTime.now();
    final windowStart = now.subtract(config.window);

    // Get or create request list for this key
    final requests = _requests.putIfAbsent(key, () => []);

    // Remove requests outside the window
    requests.removeWhere((t) => t.isBefore(windowStart));

    // Check if over limit
    if (requests.length >= config.maxRequests) {
      // Calculate retry-after based on oldest request in window
      final oldestRequest = requests.first;
      final retryAfter = oldestRequest.add(config.window).difference(now);
      final retrySeconds = retryAfter.inSeconds.clamp(1, 60);

      // Log rate limiting (useful for monitoring)
      // ignore: avoid_print
      print('[RateLimit] IP $ip exceeded limit on $path (${requests.length}/${config.maxRequests})');

      return Response(
        429,
        body: '{"error":"Too many requests. Please try again later."}',
        headers: {
          'content-type': 'application/json',
          'Retry-After': '$retrySeconds',
          'X-RateLimit-Limit': '${config.maxRequests}',
          'X-RateLimit-Remaining': '0',
          'X-RateLimit-Reset': '${now.add(Duration(seconds: retrySeconds)).millisecondsSinceEpoch ~/ 1000}',
        },
      );
    }

    // Record this request
    requests.add(now);

    return null; // Request allowed
  }

  /// Clean up stale entries (requests older than any window)
  void _cleanup() {
    final now = DateTime.now();
    // Use longest possible window (1 minute) for cleanup threshold
    final threshold = now.subtract(const Duration(minutes: 2));

    _requests.removeWhere((key, requests) {
      // Remove all old requests
      requests.removeWhere((t) => t.isBefore(threshold));
      // Remove the key if no requests remain
      return requests.isEmpty;
    });
  }
}

/// Create rate limiting middleware
Middleware createRateLimitMiddleware(RateLimiter rateLimiter) {
  return (Handler innerHandler) {
    return (Request request) {
      // Skip rate limiting for GET requests (health checks, etc.)
      if (request.method == 'GET') {
        return innerHandler(request);
      }

      // Check rate limit for POST/PUT/DELETE
      final limitResponse = rateLimiter.check(request);
      if (limitResponse != null) {
        return limitResponse;
      }

      return innerHandler(request);
    };
  };
}
