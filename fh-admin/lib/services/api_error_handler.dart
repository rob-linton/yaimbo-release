import 'dart:async';
import 'dart:io';
import 'api_client.dart';

/// User-friendly error messages for common API errors
class ApiErrorHandler {
  /// Convert an API exception to a user-friendly message
  static String getUserMessage(dynamic error) {
    if (error is ApiException) {
      return _getMessageForStatusCode(error.statusCode, error.message);
    }

    if (error is SocketException) {
      return 'Unable to connect to the server. Please check your network connection.';
    }

    if (error is TimeoutException) {
      return 'The request timed out. Please try again.';
    }

    if (error is FormatException) {
      return 'Received an invalid response from the server.';
    }

    // Generic error
    final message = error.toString();
    if (message.contains('Connection refused')) {
      return 'Unable to connect to the server. Is the backend running?';
    }
    if (message.contains('Network is unreachable')) {
      return 'Network is unreachable. Please check your connection.';
    }
    if (message.contains('handshake')) {
      return 'SSL/TLS connection failed. Please check your security settings.';
    }

    return 'An unexpected error occurred. Please try again.';
  }

  static String _getMessageForStatusCode(int statusCode, String serverMessage) {
    switch (statusCode) {
      // 4xx Client errors
      case 400:
        return _parseServerMessage(serverMessage) ?? 'Invalid request. Please check your input.';
      case 401:
        return 'Your session has expired. Please log in again.';
      case 403:
        return 'You do not have permission to perform this action.';
      case 404:
        return _parseServerMessage(serverMessage) ?? 'The requested resource was not found.';
      case 409:
        return _parseServerMessage(serverMessage) ?? 'A conflict occurred. The resource may already exist.';
      case 422:
        return _parseServerMessage(serverMessage) ?? 'The provided data is invalid.';
      case 429:
        return 'Too many requests. Please wait a moment and try again.';

      // 5xx Server errors
      case 500:
        return 'A server error occurred. Please try again later.';
      case 502:
        return 'The server is temporarily unavailable. Please try again.';
      case 503:
        return 'The service is temporarily unavailable. Please try again later.';
      case 504:
        return 'The server took too long to respond. Please try again.';

      default:
        if (statusCode >= 400 && statusCode < 500) {
          return _parseServerMessage(serverMessage) ?? 'Request failed. Please check your input.';
        }
        if (statusCode >= 500) {
          return 'A server error occurred. Please try again later.';
        }
        return _parseServerMessage(serverMessage) ?? 'An error occurred.';
    }
  }

  /// Parse server message to extract meaningful error
  static String? _parseServerMessage(String message) {
    if (message.isEmpty || message == 'Unknown error') {
      return null;
    }

    // Handle common server error patterns
    if (message.contains('already exists')) {
      return message;
    }
    if (message.contains('not found')) {
      return message;
    }
    if (message.contains('invalid')) {
      return message;
    }
    if (message.contains('required')) {
      return message;
    }

    // Return the message if it seems user-friendly (short and no technical jargon)
    if (message.length < 100 && !message.contains('Exception') && !message.contains('Error:')) {
      return message;
    }

    return null;
  }

  /// Check if an error is retryable
  static bool isRetryable(dynamic error) {
    if (error is ApiException) {
      // Retry on server errors and rate limiting
      return error.statusCode >= 500 || error.statusCode == 429;
    }

    if (error is SocketException || error is TimeoutException) {
      return true;
    }

    final message = error.toString();
    return message.contains('Connection refused') ||
        message.contains('Network is unreachable') ||
        message.contains('Connection reset');
  }
}

/// Retry helper for API calls
class ApiRetry {
  /// Execute a function with exponential backoff retry
  static Future<T> withRetry<T>(
    Future<T> Function() fn, {
    int maxAttempts = 3,
    Duration initialDelay = const Duration(milliseconds: 500),
    double backoffMultiplier = 2.0,
    bool Function(dynamic)? shouldRetry,
  }) async {
    int attempt = 0;
    Duration delay = initialDelay;

    while (true) {
      try {
        attempt++;
        return await fn();
      } catch (e) {
        final canRetry = shouldRetry?.call(e) ?? ApiErrorHandler.isRetryable(e);

        if (!canRetry || attempt >= maxAttempts) {
          rethrow;
        }

        // Wait before retrying
        await Future.delayed(delay);
        delay = Duration(
          milliseconds: (delay.inMilliseconds * backoffMultiplier).round(),
        );
      }
    }
  }
}

/// Extension on ApiClient for retry-enabled calls
extension ApiClientRetry on ApiClient {
  /// GET with automatic retry
  Future<Map<String, dynamic>> getWithRetry(String path, {int maxAttempts = 3}) {
    return ApiRetry.withRetry(
      () => get(path),
      maxAttempts: maxAttempts,
    );
  }

  /// POST with automatic retry (only for idempotent operations)
  Future<Map<String, dynamic>> postWithRetry(
    String path, [
    Map<String, dynamic>? body,
    int maxAttempts = 3,
  ]) {
    return ApiRetry.withRetry(
      () => post(path, body),
      maxAttempts: maxAttempts,
    );
  }
}
