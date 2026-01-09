import 'dart:async';
import 'dart:convert';

import 'package:shelf/shelf.dart';

/// Rate limit tier configuration
typedef RateLimitTier = ({int requests, Duration window});

/// In-memory rate limiter with configurable tiers
///
/// Uses sliding window approach: tracks timestamps of requests and counts
/// how many occurred within the window.
///
/// Very relaxed limits by design - we prefer system functionality over
/// strict blocking. These limits only trigger on obvious bot/attack traffic.
class RateLimiter {
  /// IP -> list of request timestamps
  final Map<String, List<DateTime>> _requests = {};

  /// Timer for periodic cleanup of expired entries
  Timer? _cleanupTimer;

  /// Very relaxed tier definitions to ensure legitimate use is never blocked
  ///
  /// Login: 50/15min - Even with automation testing or multiple users behind NAT
  /// Register: 20/hour - Allows for many attempts, testing, shared IPs
  /// General: 300/min - 5 req/sec sustained; only obvious bots hit this
  static const RateLimitTier loginLimit = (requests: 50, window: Duration(minutes: 15));
  static const RateLimitTier registerLimit = (requests: 20, window: Duration(hours: 1));
  static const RateLimitTier generalLimit = (requests: 300, window: Duration(minutes: 1));

  RateLimiter() {
    // Run cleanup every minute to prevent memory growth
    _cleanupTimer = Timer.periodic(const Duration(minutes: 1), (_) => cleanup());
  }

  /// Check if a request is allowed for the given key (usually IP) and tier
  bool isAllowed(String key, RateLimitTier tier) {
    final now = DateTime.now();
    final windowStart = now.subtract(tier.window);

    // Get or create request list for this key
    final requests = _requests[key] ?? [];

    // Count requests within the window
    final recentRequests = requests.where((t) => t.isAfter(windowStart)).length;

    return recentRequests < tier.requests;
  }

  /// Record a request for the given key
  void recordRequest(String key) {
    final now = DateTime.now();
    _requests.putIfAbsent(key, () => []);
    _requests[key]!.add(now);
  }

  /// Get seconds until the rate limit resets for the given key and tier
  int getRetryAfter(String key, RateLimitTier tier) {
    final requests = _requests[key];
    if (requests == null || requests.isEmpty) {
      return 0;
    }

    final now = DateTime.now();
    final windowStart = now.subtract(tier.window);

    // Find the oldest request within the window
    final oldestInWindow = requests
        .where((t) => t.isAfter(windowStart))
        .fold<DateTime?>(null, (oldest, t) => oldest == null || t.isBefore(oldest) ? t : oldest);

    if (oldestInWindow == null) {
      return 0;
    }

    // Calculate when that request will expire from the window
    final expiresAt = oldestInWindow.add(tier.window);
    final seconds = expiresAt.difference(now).inSeconds;

    return seconds > 0 ? seconds : 0;
  }

  /// Remove expired entries to prevent memory growth
  void cleanup() {
    final now = DateTime.now();
    // Use the longest window (register = 1 hour) for cleanup threshold
    final threshold = now.subtract(const Duration(hours: 1));

    _requests.forEach((key, timestamps) {
      timestamps.removeWhere((t) => t.isBefore(threshold));
    });

    // Remove empty entries
    _requests.removeWhere((key, timestamps) => timestamps.isEmpty);
  }

  /// Dispose of the cleanup timer
  void dispose() {
    _cleanupTimer?.cancel();
    _cleanupTimer = null;
  }
}

/// Global rate limiter instance (shared across all requests)
final _rateLimiter = RateLimiter();

/// Rate limiting middleware for Shelf
///
/// Applies rate limits to incoming requests based on client IP and path.
/// Uses very relaxed limits that only trigger on obvious abuse.
///
/// [pathTiers] maps URL path prefixes to rate limit tiers.
/// If a path matches multiple entries, the first match wins.
///
/// Example:
/// ```dart
/// rateLimitMiddleware(pathTiers: {
///   'api/auth/login': RateLimiter.loginLimit,
///   'api/auth/register': RateLimiter.registerLimit,
/// })
/// ```
Middleware rateLimitMiddleware({
  Map<String, RateLimitTier>? pathTiers,
}) {
  return (Handler handler) {
    return (Request request) async {
      // Get client IP from headers or connection
      // In production behind a reverse proxy, use X-Forwarded-For
      final ip = _getClientIp(request);

      // Find the tier for this path
      final path = request.url.path;
      RateLimitTier? tier;

      if (pathTiers != null) {
        for (final entry in pathTiers.entries) {
          if (path.startsWith(entry.key)) {
            tier = entry.value;
            break;
          }
        }
      }

      // If no tier configured for this path, allow the request
      if (tier == null) {
        return handler(request);
      }

      // Create a unique key combining IP and path prefix for rate limiting
      // This allows different limits per endpoint while sharing IP tracking
      final rateLimitKey = '$ip:${tier.hashCode}';

      // Check rate limit
      if (!_rateLimiter.isAllowed(rateLimitKey, tier)) {
        final retryAfter = _rateLimiter.getRetryAfter(rateLimitKey, tier);

        return Response(
          429,
          body: jsonEncode({
            'error': 'Too many requests. Please try again later.',
            'retry_after': retryAfter,
          }),
          headers: {
            'content-type': 'application/json',
            'retry-after': retryAfter.toString(),
          },
        );
      }

      // Record this request
      _rateLimiter.recordRequest(rateLimitKey);

      // Continue to handler
      return handler(request);
    };
  };
}

/// Extract client IP from request
///
/// Checks in order:
/// 1. X-Forwarded-For header (first IP in chain)
/// 2. X-Real-IP header
/// 3. CF-Connecting-IP header (Cloudflare)
/// 4. Fallback to 'unknown'
String _getClientIp(Request request) {
  // X-Forwarded-For may contain multiple IPs: "client, proxy1, proxy2"
  final forwarded = request.headers['x-forwarded-for'];
  if (forwarded != null && forwarded.isNotEmpty) {
    // Take the first (original client) IP
    final firstIp = forwarded.split(',').first.trim();
    if (firstIp.isNotEmpty) {
      return firstIp;
    }
  }

  // X-Real-IP (common with nginx)
  final realIp = request.headers['x-real-ip'];
  if (realIp != null && realIp.isNotEmpty) {
    return realIp;
  }

  // CF-Connecting-IP (Cloudflare)
  final cfIp = request.headers['cf-connecting-ip'];
  if (cfIp != null && cfIp.isNotEmpty) {
    return cfIp;
  }

  // No IP available (shouldn't happen in production)
  return 'unknown';
}
