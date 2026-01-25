import 'dart:convert';
import 'dart:io';

import '../redis_service.dart';
import 'yaimbo_auth_service.dart';
import 'license_service.dart';

/// Result of an email send operation
class EmailSendResult {
  final bool success;
  final String? error;
  final int? statusCode;

  EmailSendResult({
    required this.success,
    this.error,
    this.statusCode,
  });

  factory EmailSendResult.ok() {
    return EmailSendResult(success: true);
  }

  factory EmailSendResult.error(String error, {int? statusCode}) {
    return EmailSendResult(
      success: false,
      error: error,
      statusCode: statusCode,
    );
  }
}

/// Service for sending emails via yaimbo-web relay API
///
/// This service replaces direct SMTP sending with relay through yaimbo-web.
/// All emails are sent via POST /api/instances/:id/email/send on the portal.
///
/// Benefits:
/// - No SMTP configuration needed in fh-admin
/// - Consistent email templates managed by yaimbo-web
/// - Email sending tied to license status
class YaimboEmailService {
  final RedisService redisService;
  final YaimboAuthService authService;
  final LicenseService licenseService;

  /// HTTP client for portal requests
  late final HttpClient _httpClient;

  /// Request timeout
  static const Duration requestTimeout = Duration(seconds: 30);

  YaimboEmailService({
    required this.redisService,
    required this.authService,
    required this.licenseService,
  }) {
    _httpClient = HttpClient();
    _httpClient.connectionTimeout = requestTimeout;
  }

  /// Get the portal URL for email relay
  Future<String> _getPortalUrl() async {
    return await authService.getPortalUrl();
  }

  /// Send an email via yaimbo-web relay
  Future<EmailSendResult> _sendEmail({
    required String type,
    required String to,
    required Map<String, dynamic> data,
  }) async {
    try {
      // Get valid token for authentication
      final token = await authService.getValidToken();
      if (token == null) {
        return EmailSendResult.error(
          'Not authenticated. Please link your Yaimbo account.',
          statusCode: 401,
        );
      }

      final portalUrl = await _getPortalUrl();
      final instanceId = await licenseService.getInstanceId();

      final uri = Uri.parse('$portalUrl/api/instances/$instanceId/email/send');
      final request = await _httpClient.postUrl(uri);

      request.headers.set('Content-Type', 'application/json');
      request.headers.set('Authorization', 'Bearer $token');
      request.write(jsonEncode({
        'type': type,
        'to': to,
        'data': data,
      }));

      final response = await request.close().timeout(requestTimeout);
      final body = await response.transform(utf8.decoder).join();

      if (response.statusCode == 200) {
        return EmailSendResult.ok();
      }

      // Handle errors
      try {
        final responseData = jsonDecode(body) as Map<String, dynamic>;
        return EmailSendResult.error(
          responseData['error'] as String? ?? 'Email send failed',
          statusCode: response.statusCode,
        );
      } catch (_) {
        return EmailSendResult.error(
          'HTTP ${response.statusCode}',
          statusCode: response.statusCode,
        );
      }
    } catch (e) {
      return EmailSendResult.error('Network error: $e');
    }
  }

  // ============================================
  // Email Types
  // ============================================

  /// Send tenant invitation email
  ///
  /// Sends an email with a magic link to verify email and set password.
  Future<EmailSendResult> sendTenantInvitation({
    required String tenantId,
    required String toEmail,
    required String inviteUrl,
    String? companyName,
  }) async {
    return await _sendEmail(
      type: 'tenant_invitation',
      to: toEmail,
      data: {
        'tenant_id': tenantId,
        'invite_url': inviteUrl,
        'company_name': companyName,
      },
    );
  }

  /// Send license expiry warning email
  Future<EmailSendResult> sendLicenseExpiryWarning({
    required String toEmail,
    required int daysRemaining,
  }) async {
    // Check if we've already sent this warning locally
    final sentKey = 'fh:license:email_sent:$daysRemaining';
    final alreadySent = await redisService.get(sentKey);
    if (alreadySent != null) {
      return EmailSendResult.ok(); // Already sent, consider success
    }

    final result = await _sendEmail(
      type: 'license_expiry_warning',
      to: toEmail,
      data: {
        'days_remaining': daysRemaining,
      },
    );

    if (result.success) {
      // Mark as sent locally
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await redisService.set(sentKey, now.toString());
    }

    return result;
  }

  /// Send license expired notification
  Future<EmailSendResult> sendLicenseExpiredNotification({
    required String toEmail,
  }) async {
    // Check if we've already sent this locally
    const sentKey = 'fh:license:email_sent:expired';
    final alreadySent = await redisService.get(sentKey);
    if (alreadySent != null) {
      return EmailSendResult.ok(); // Already sent
    }

    final result = await _sendEmail(
      type: 'license_expired',
      to: toEmail,
      data: {},
    );

    if (result.success) {
      // Mark as sent locally
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await redisService.set(sentKey, now.toString());
    }

    return result;
  }

  /// Send password reset email
  Future<EmailSendResult> sendPasswordReset({
    required String toEmail,
    required String resetUrl,
    String? tenantId,
  }) async {
    return await _sendEmail(
      type: 'password_reset',
      to: toEmail,
      data: {
        'reset_url': resetUrl,
        'tenant_id': tenantId,
      },
    );
  }

  /// Send quota warning email (at 90% usage)
  ///
  /// Sends notification to tenant when approaching quota limit.
  /// Deduplicates: only sends once per warning period.
  Future<EmailSendResult> sendQuotaWarning({
    required String toEmail,
    required String tenantId,
    required String type, // 'rps' or 'bandwidth'
    required int currentValue,
    required int maxValue,
    required int percentage,
    String? tenantName,
  }) async {
    // Deduplication: only send once per warning per type per month
    final sentKey = 'fh:tenant:$tenantId:quota_email_sent:warning:$type';
    final alreadySent = await redisService.get(sentKey);
    if (alreadySent != null) {
      return EmailSendResult.ok(); // Already sent this warning
    }

    final result = await _sendEmail(
      type: 'quota_warning',
      to: toEmail,
      data: {
        'tenant_id': tenantId,
        'tenant_name': tenantName ?? tenantId,
        'quota_type': type,
        'current_value': currentValue,
        'max_value': maxValue,
        'percentage': percentage,
      },
    );

    if (result.success) {
      // Mark as sent (clear when warning clears or month changes)
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await redisService.set(sentKey, now.toString());
    }

    return result;
  }

  /// Send quota breach notification (at 100% usage)
  ///
  /// Sends notification when quota limit is exceeded.
  /// Unlike warnings, breaches can be sent multiple times if tenant
  /// drops below and exceeds again.
  Future<EmailSendResult> sendQuotaBreach({
    required String toEmail,
    required String tenantId,
    required String type, // 'rps' or 'bandwidth'
    required int currentValue,
    required int maxValue,
    String? tenantName,
  }) async {
    // Deduplication: only send once per breach per type per month
    final sentKey = 'fh:tenant:$tenantId:quota_email_sent:breach:$type';
    final alreadySent = await redisService.get(sentKey);
    if (alreadySent != null) {
      return EmailSendResult.ok(); // Already notified this breach
    }

    final result = await _sendEmail(
      type: 'quota_breach',
      to: toEmail,
      data: {
        'tenant_id': tenantId,
        'tenant_name': tenantName ?? tenantId,
        'quota_type': type,
        'current_value': currentValue,
        'max_value': maxValue,
      },
    );

    if (result.success) {
      // Mark as sent
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await redisService.set(sentKey, now.toString());
    }

    return result;
  }

  /// Send billing invoice email to tenant
  ///
  /// Used by Agency tier customers to email invoices to their tenants.
  Future<EmailSendResult> sendBillingInvoice({
    required String toEmail,
    required String tenantId,
    required String invoiceNumber,
    required String period,
    required String periodDisplay,
    required int totalAmountCents,
    required String currency,
    required List<Map<String, dynamic>> lineItems,
    required String companyName,
    String? companyAddress,
    String? companyEmail,
    String? paymentTerms,
    String? paymentInstructions,
    String? footerNotes,
    String? dashboardUrl,
  }) async {
    return await _sendEmail(
      type: 'billing_invoice',
      to: toEmail,
      data: {
        'tenant_id': tenantId,
        'invoice_number': invoiceNumber,
        'period': period,
        'period_display': periodDisplay,
        'total_amount_cents': totalAmountCents,
        'currency': currency,
        'line_items': lineItems,
        'company_name': companyName,
        'company_address': companyAddress,
        'company_email': companyEmail,
        'payment_terms': paymentTerms,
        'payment_instructions': paymentInstructions,
        'footer_notes': footerNotes,
        'dashboard_url': dashboardUrl,
      },
    );
  }

  /// Send AI Assistant alert email
  ///
  /// Sends notifications when AI monitoring detects issues.
  /// Used for health score drops, attacks, false positives, etc.
  Future<EmailSendResult> sendAiAlert({
    required String toEmail,
    required String tenantId,
    required String tenantName,
    required String severity, // 'info', 'warning', 'critical'
    required String alertType, // e.g., 'health_score_drop', 'attack_detected'
    required String title,
    required String message,
    Map<String, dynamic>? triggerData,
    List<Map<String, dynamic>>? recommendedActions,
    String? dashboardUrl,
  }) async {
    return await _sendEmail(
      type: 'ai_alert',
      to: toEmail,
      data: {
        'tenant_id': tenantId,
        'tenant_name': tenantName,
        'severity': severity,
        'alert_type': alertType,
        'title': title,
        'message': message,
        'trigger_data': triggerData,
        'recommended_actions': recommendedActions,
        'dashboard_url': dashboardUrl,
        'timestamp': DateTime.now().toIso8601String(),
      },
    );
  }

  /// Clear quota email sent flags for a tenant
  ///
  /// Call when quota warning is cleared (usage drops below threshold)
  /// or at the start of a new billing cycle.
  Future<void> clearQuotaEmailFlags(String tenantId, {String? type}) async {
    if (type != null) {
      await redisService.del('fh:tenant:$tenantId:quota_email_sent:warning:$type');
      await redisService.del('fh:tenant:$tenantId:quota_email_sent:breach:$type');
    } else {
      // Clear all quota email flags for this tenant
      for (final quotaType in ['rps', 'bandwidth']) {
        await redisService.del('fh:tenant:$tenantId:quota_email_sent:warning:$quotaType');
        await redisService.del('fh:tenant:$tenantId:quota_email_sent:breach:$quotaType');
      }
    }
  }

  // ============================================
  // Utility Methods
  // ============================================

  /// Clear sent flags (for testing or after license renewal)
  Future<void> clearSentFlags() async {
    for (final days in [14, 7, 3, 1]) {
      await redisService.del('fh:license:email_sent:$days');
    }
    await redisService.del('fh:license:email_sent:expired');
  }

  /// Check if email relay is available
  ///
  /// Returns true if the account is linked and we have a valid token.
  Future<bool> isAvailable() async {
    return await authService.isLinked();
  }

  /// Dispose of HTTP client
  void dispose() {
    _httpClient.close();
  }
}
