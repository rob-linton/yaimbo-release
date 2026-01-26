import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../services/database_service.dart';
import '../services/email_service.dart';

/// Handlers for instance-specific operations (email relay, etc.)
class InstanceHandlers {
  final DatabaseService db;
  final EmailService emailService;

  InstanceHandlers({
    required this.db,
    required this.emailService,
  });

  /// POST /api/instances/:id/email/send - Send email via relay
  /// Requires JWT authentication and validates instance binding
  Future<Response> sendEmail(Request request, String instanceId) async {
    try {
      // Get customer ID from JWT context (added by auth middleware)
      final customerId = request.context['customerId'] as String?;
      if (customerId == null) {
        return _errorResponse(401, 'Not authenticated');
      }

      // Get customer's license and validate instance binding
      final license = await db.getFirstActiveLicense(customerId);
      if (license == null) {
        return _errorResponse(403, 'No active license found');
      }

      if (license.boundInstanceId != instanceId) {
        return _errorResponse(403, 'Instance not authorized for this license');
      }

      // Check license status
      if (license.status.name != 'active') {
        return _errorResponse(403, 'License is not active');
      }

      // Parse request body
      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;

      final emailType = data['type'] as String?;
      final toEmail = data['to'] as String?;
      final emailData = data['data'] as Map<String, dynamic>?;

      // Validate input
      if (emailType == null || emailType.isEmpty) {
        return _errorResponse(400, 'Email type is required');
      }
      if (toEmail == null || toEmail.isEmpty) {
        return _errorResponse(400, 'Recipient email is required');
      }
      if (emailData == null) {
        return _errorResponse(400, 'Email data is required');
      }

      // Send email based on type
      bool emailSent;
      switch (emailType) {
        case 'tenant_invitation':
          emailSent = await _sendTenantInvitation(
            toEmail: toEmail,
            tenantId: emailData['tenant_id'] as String?,
            inviteUrl: emailData['invite_url'] as String?,
            companyName: emailData['company_name'] as String?,
          );
          break;

        case 'license_expiry_warning':
          emailSent = await _sendLicenseExpiryWarning(
            toEmail: toEmail,
            daysRemaining: emailData['days_remaining'] as int?,
          );
          break;

        case 'license_expired':
          emailSent = await _sendLicenseExpired(
            toEmail: toEmail,
          );
          break;

        case 'password_reset':
          emailSent = await _sendPasswordReset(
            toEmail: toEmail,
            resetUrl: emailData['reset_url'] as String?,
            tenantId: emailData['tenant_id'] as String?,
          );
          break;

        case 'billing_invoice':
          emailSent = await _sendBillingInvoice(
            toEmail: toEmail,
            tenantId: emailData['tenant_id'] as String?,
            invoiceNumber: emailData['invoice_number'] as String?,
            period: emailData['period'] as String?,
            periodDisplay: emailData['period_display'] as String?,
            totalAmountCents: emailData['total_amount_cents'] as int?,
            currency: emailData['currency'] as String?,
            lineItems: (emailData['line_items'] as List<dynamic>?)
                ?.cast<Map<String, dynamic>>(),
            companyName: emailData['company_name'] as String?,
            companyAddress: emailData['company_address'] as String?,
            companyEmail: emailData['company_email'] as String?,
            paymentTerms: emailData['payment_terms'] as String?,
            paymentInstructions: emailData['payment_instructions'] as String?,
            footerNotes: emailData['footer_notes'] as String?,
            dashboardUrl: emailData['dashboard_url'] as String?,
          );
          break;

        case 'ai_alert':
          emailSent = await _sendAiAlert(
            toEmail: toEmail,
            tenantId: emailData['tenant_id'] as String?,
            tenantName: emailData['tenant_name'] as String?,
            severity: emailData['severity'] as String?,
            alertType: emailData['alert_type'] as String?,
            title: emailData['title'] as String?,
            message: emailData['message'] as String?,
            triggerData: emailData['trigger_data'] as Map<String, dynamic>?,
            recommendedActions: (emailData['recommended_actions'] as List<dynamic>?)
                ?.cast<Map<String, dynamic>>(),
            dashboardUrl: emailData['dashboard_url'] as String?,
          );
          break;

        default:
          return _errorResponse(400, 'Unknown email type: $emailType');
      }

      if (!emailSent) {
        return _errorResponse(500, 'Failed to send email');
      }

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'Email sent successfully',
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(500, 'Failed to send email: $e');
    }
  }

  /// Send tenant invitation email
  Future<bool> _sendTenantInvitation({
    required String toEmail,
    required String? tenantId,
    required String? inviteUrl,
    String? companyName,
  }) async {
    if (tenantId == null || inviteUrl == null) {
      return false;
    }

    return await emailService.sendTenantInvitation(
      toEmail: toEmail,
      tenantId: tenantId,
      inviteUrl: inviteUrl,
      companyName: companyName,
    );
  }

  /// Send license expiry warning email
  Future<bool> _sendLicenseExpiryWarning({
    required String toEmail,
    required int? daysRemaining,
  }) async {
    if (daysRemaining == null) {
      return false;
    }

    return await emailService.sendLicenseExpiryWarning(
      toEmail: toEmail,
      daysRemaining: daysRemaining,
    );
  }

  /// Send license expired email
  Future<bool> _sendLicenseExpired({
    required String toEmail,
  }) async {
    return await emailService.sendLicenseExpired(
      toEmail: toEmail,
    );
  }

  /// Send password reset email
  Future<bool> _sendPasswordReset({
    required String toEmail,
    required String? resetUrl,
    String? tenantId,
  }) async {
    if (resetUrl == null) {
      return false;
    }

    return await emailService.sendPasswordReset(
      toEmail: toEmail,
      resetUrl: resetUrl,
      tenantId: tenantId,
    );
  }

  /// Send billing invoice email
  Future<bool> _sendBillingInvoice({
    required String toEmail,
    required String? tenantId,
    required String? invoiceNumber,
    required String? period,
    required String? periodDisplay,
    required int? totalAmountCents,
    required String? currency,
    required List<Map<String, dynamic>>? lineItems,
    required String? companyName,
    String? companyAddress,
    String? companyEmail,
    String? paymentTerms,
    String? paymentInstructions,
    String? footerNotes,
    String? dashboardUrl,
  }) async {
    if (tenantId == null ||
        invoiceNumber == null ||
        period == null ||
        periodDisplay == null ||
        totalAmountCents == null ||
        currency == null ||
        lineItems == null ||
        companyName == null) {
      return false;
    }

    return await emailService.sendBillingInvoice(
      toEmail: toEmail,
      tenantId: tenantId,
      invoiceNumber: invoiceNumber,
      period: period,
      periodDisplay: periodDisplay,
      totalAmountCents: totalAmountCents,
      currency: currency,
      lineItems: lineItems,
      companyName: companyName,
      companyAddress: companyAddress,
      companyEmail: companyEmail,
      paymentTerms: paymentTerms,
      paymentInstructions: paymentInstructions,
      footerNotes: footerNotes,
      dashboardUrl: dashboardUrl,
    );
  }

  /// Send AI alert email (relay from fh-admin)
  Future<bool> _sendAiAlert({
    required String toEmail,
    required String? tenantId,
    required String? tenantName,
    required String? severity,
    required String? alertType,
    required String? title,
    required String? message,
    Map<String, dynamic>? triggerData,
    List<Map<String, dynamic>>? recommendedActions,
    String? dashboardUrl,
  }) async {
    if (title == null || message == null) {
      return false;
    }

    return await emailService.sendAiAlert(
      toEmail: toEmail,
      tenantId: tenantId ?? 'unknown',
      tenantName: tenantName ?? tenantId ?? 'Unknown Tenant',
      severity: severity ?? 'info',
      alertType: alertType ?? 'general',
      title: title,
      message: message,
      triggerData: triggerData,
      recommendedActions: recommendedActions,
      dashboardUrl: dashboardUrl,
    );
  }

  Response _errorResponse(int status, String message) {
    return Response(status,
      body: jsonEncode({'error': message}),
      headers: {'content-type': 'application/json'},
    );
  }
}
