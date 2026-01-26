import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Email service for license delivery
/// Supports SMTP for production and console output for development
class EmailService {
  final SmtpConfig? smtpConfig;
  final bool devMode;

  EmailService({
    this.smtpConfig,
    this.devMode = false,
  });

  /// Send license notification to customer (directs to portal to view license)
  Future<bool> sendLicenseEmail({
    required String toEmail,
    required String customerName,
    required String licenseKey, // Kept for backwards compatibility but not sent in email
    required String licenseType,
    required int maxDomains,
    required DateTime expiresAt,
    String? tier,
    String? portalUrl,
  }) async {
    final subject = 'Your Yaimbo License is Ready';
    final dashboardUrl = portalUrl ?? 'https://yaimbo.example.com/dashboard';
    final htmlBody = _buildLicenseReadyEmailHtml(
      customerName: customerName,
      licenseType: licenseType,
      maxDomains: maxDomains,
      expiresAt: expiresAt,
      tier: tier,
      dashboardUrl: dashboardUrl,
    );
    final textBody = _buildLicenseReadyEmailText(
      customerName: customerName,
      licenseType: licenseType,
      maxDomains: maxDomains,
      expiresAt: expiresAt,
      tier: tier,
      dashboardUrl: dashboardUrl,
    );

    return _sendEmail(
      to: toEmail,
      subject: subject,
      htmlBody: htmlBody,
      textBody: textBody,
    );
  }

  /// Send license renewal confirmation
  Future<bool> sendRenewalEmail({
    required String toEmail,
    required String customerName,
    required DateTime newExpiresAt,
  }) async {
    final subject = 'Your Yaimbo License Has Been Renewed';
    final htmlBody = '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="UTF-8">
</head>
<body style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; color: #333; max-width: 600px; margin: 0 auto; padding: 20px;">
  <div style="background: linear-gradient(135deg, #667eea 0%, #764ba2 100%); color: white; padding: 30px; text-align: center; border-radius: 8px 8px 0 0;">
    <h1 style="margin: 0; font-size: 24px;">License Renewed!</h1>
  </div>
  <div style="background: #f9f9f9; padding: 30px; border-radius: 0 0 8px 8px;">
    <p style="margin: 0 0 15px 0;">Hi $customerName,</p>
    <p style="margin: 0 0 15px 0;">Great news! Your Yaimbo license has been successfully renewed.</p>
    <p style="margin: 0 0 15px 0;"><strong>New expiry date:</strong> ${_formatDate(newExpiresAt)}</p>
    <p style="margin: 0 0 15px 0;">Your existing license key remains valid - no action required.</p>
    <p style="margin: 0;">Thank you for continuing to use Yaimbo!</p>
  </div>
  <div style="text-align: center; margin-top: 20px; color: #666; font-size: 12px;">
    <p style="margin: 0;">&copy; ${DateTime.now().year} Yaimbo. All rights reserved.</p>
  </div>
</body>
</html>
''';

    return _sendEmail(
      to: toEmail,
      subject: subject,
      htmlBody: htmlBody,
      textBody: 'Hi $customerName,\n\nYour Yaimbo license has been renewed.\nNew expiry date: ${_formatDate(newExpiresAt)}\n\nThank you!',
    );
  }

  /// Send payment failed warning email
  Future<bool> sendPaymentFailedEmail({
    required String toEmail,
    required String customerName,
    required String renewalUrl,
  }) async {
    final subject = 'Action Required: Payment Failed for Your Yaimbo License';

    final htmlBody = '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="UTF-8">
</head>
<body style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; color: #333; max-width: 600px; margin: 0 auto; padding: 20px;">
  <div style="background: #e53e3e; color: white; padding: 30px; text-align: center; border-radius: 8px 8px 0 0;">
    <h1 style="margin: 0; font-size: 24px;">Payment Failed</h1>
  </div>
  <div style="background: #f9f9f9; padding: 30px; border-radius: 0 0 8px 8px;">
    <p style="margin: 0 0 15px 0;">Hi $customerName,</p>
    <p style="margin: 0 0 15px 0;">We were unable to process your payment for your Yaimbo license renewal.</p>
    <p style="margin: 0 0 15px 0;">Please update your payment method to avoid any interruption to your service.</p>
    <p style="text-align: center; margin: 25px 0;">
      <a href="$renewalUrl" style="display: inline-block; background: #667eea; color: white; padding: 12px 24px; text-decoration: none; border-radius: 6px; font-weight: 600;">Update Payment Method</a>
    </p>
    <p style="margin: 0 0 10px 0;"><strong>What happens next?</strong></p>
    <ul style="margin: 0 0 15px 0; padding-left: 20px;">
      <li style="margin: 5px 0;">We'll retry the payment automatically in a few days</li>
      <li style="margin: 5px 0;">If payment continues to fail, your license may expire</li>
      <li style="margin: 5px 0;">Your existing sites will continue to work during this time</li>
    </ul>
    <p style="margin: 0;">If you have any questions, please contact our support team.</p>
  </div>
  <div style="text-align: center; margin-top: 20px; color: #666; font-size: 12px;">
    <p style="margin: 0;">&copy; ${DateTime.now().year} Yaimbo. All rights reserved.</p>
  </div>
</body>
</html>
''';

    return _sendEmail(
      to: toEmail,
      subject: subject,
      htmlBody: htmlBody,
      textBody: 'Hi $customerName,\n\nWe were unable to process your payment for your Yaimbo license renewal.\n\nPlease update your payment method at: $renewalUrl\n\nThank you!',
    );
  }

  /// Send email verification link
  Future<bool> sendVerificationEmail({
    required String toEmail,
    required String verificationToken,
    required String baseUrl,
  }) async {
    final verifyUrl = '$baseUrl/verify-email?token=$verificationToken';
    final subject = 'Verify Your Email Address';

    final htmlBody = '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="UTF-8">
</head>
<body style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; color: #333; max-width: 600px; margin: 0 auto; padding: 20px;">
  <div style="background: linear-gradient(135deg, #667eea 0%, #764ba2 100%); color: white; padding: 30px; text-align: center; border-radius: 8px 8px 0 0;">
    <h1 style="margin: 0; font-size: 24px;">Verify Your Email</h1>
  </div>
  <div style="background: #f9f9f9; padding: 30px; border-radius: 0 0 8px 8px;">
    <p style="margin: 0 0 15px 0;">Welcome to Yaimbo!</p>
    <p style="margin: 0 0 15px 0;">Please verify your email address to complete your registration and access your account.</p>
    <p style="text-align: center; margin: 25px 0;">
      <a href="$verifyUrl" style="display: inline-block; background: #667eea; color: white; padding: 14px 28px; text-decoration: none; border-radius: 6px; font-weight: 600;">Verify Email Address</a>
    </p>
    <p style="margin: 0 0 15px 0;">This link will expire in 24 hours.</p>
    <p style="margin: 0 0 15px 0;">If you didn't create an account with Yaimbo, you can safely ignore this email.</p>
    <div style="font-size: 12px; color: #666; word-break: break-all; margin-top: 20px; padding: 15px; background: #eee; border-radius: 4px;">
      <strong>Can't click the button?</strong> Copy and paste this link into your browser:<br>
      $verifyUrl
    </div>
  </div>
  <div style="text-align: center; margin-top: 20px; color: #666; font-size: 12px;">
    <p style="margin: 0;">&copy; ${DateTime.now().year} Yaimbo. All rights reserved.</p>
  </div>
</body>
</html>
''';

    final textBody = '''
Verify Your Email Address

Welcome to Yaimbo!

Please verify your email address to complete your registration and access your account.

Click this link to verify:
$verifyUrl

This link will expire in 24 hours.

If you didn't create an account with Yaimbo, you can safely ignore this email.

© ${DateTime.now().year} Yaimbo. All rights reserved.
''';

    return _sendEmail(
      to: toEmail,
      subject: subject,
      htmlBody: htmlBody,
      textBody: textBody,
    );
  }

  /// Send pre-renewal notice email (subscription will auto-renew)
  Future<bool> sendRenewalNotice({
    required String toEmail,
    required String customerName,
    required String tier,
    required int amountCents,
    required String billingPeriod, // 'monthly' or 'yearly'
    required DateTime renewalDate,
    required String manageUrl,
  }) async {
    final formattedAmount = '\$${(amountCents / 100).toStringAsFixed(2)}';
    final periodText = billingPeriod == 'yearly' ? 'year' : 'month';
    final subject = 'Your Yaimbo subscription renews in 7 days';

    final htmlBody = '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="UTF-8">
</head>
<body style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; color: #333; max-width: 600px; margin: 0 auto; padding: 20px;">
  <div style="background: linear-gradient(135deg, #667eea 0%, #764ba2 100%); color: white; padding: 30px; text-align: center; border-radius: 8px 8px 0 0;">
    <h1 style="margin: 0; font-size: 24px;">Subscription Renewal Notice</h1>
  </div>
  <div style="background: #f9f9f9; padding: 30px; border-radius: 0 0 8px 8px;">
    <p style="margin: 0 0 15px 0;">Hi $customerName,</p>
    <p style="margin: 0 0 15px 0;">This is a friendly reminder that your Yaimbo subscription will automatically renew in 7 days.</p>

    <div style="background: white; padding: 20px; border-radius: 8px; margin: 20px 0;">
      <table style="width: 100%; border-collapse: collapse;">
        <tr>
          <td style="padding: 8px 0; border-bottom: 1px solid #eee; font-weight: bold; color: #666;">Plan</td>
          <td style="padding: 8px 0; border-bottom: 1px solid #eee;">${_formatTier(tier)}</td>
        </tr>
        <tr>
          <td style="padding: 8px 0; border-bottom: 1px solid #eee; font-weight: bold; color: #666;">Amount</td>
          <td style="padding: 8px 0; border-bottom: 1px solid #eee;">$formattedAmount/$periodText</td>
        </tr>
        <tr>
          <td style="padding: 8px 0; border-bottom: 1px solid #eee; font-weight: bold; color: #666;">Renewal Date</td>
          <td style="padding: 8px 0; border-bottom: 1px solid #eee;">${_formatDate(renewalDate)}</td>
        </tr>
      </table>
    </div>

    <div style="background: #e8f4fd; border-left: 4px solid #3b82f6; padding: 15px; margin: 20px 0; border-radius: 0 8px 8px 0;">
      <strong>No action needed</strong> - Your service will continue uninterrupted and your payment method will be charged automatically.
    </div>

    <p style="margin: 0 0 15px 0;">If you need to update your payment method or cancel your subscription:</p>
    <p style="text-align: center; margin: 25px 0;">
      <a href="$manageUrl" style="display: inline-block; background: #667eea; color: white; padding: 12px 24px; text-decoration: none; border-radius: 6px; font-weight: 600;">Manage Subscription</a>
    </p>

    <p style="margin: 0;">Thank you for using Yaimbo!</p>
  </div>
  <div style="text-align: center; margin-top: 20px; color: #666; font-size: 12px;">
    <p style="margin: 0;">&copy; ${DateTime.now().year} Yaimbo. All rights reserved.</p>
  </div>
</body>
</html>
''';

    final textBody = '''
Hi $customerName,

Your Yaimbo subscription will automatically renew in 7 days.

Plan: ${_formatTier(tier)}
Amount: $formattedAmount/$periodText
Renewal Date: ${_formatDate(renewalDate)}

No action needed - your service will continue uninterrupted.

To update your payment method or cancel:
$manageUrl

Thank you for using Yaimbo!

© ${DateTime.now().year} Yaimbo. All rights reserved.
''';

    return _sendEmail(
      to: toEmail,
      subject: subject,
      htmlBody: htmlBody,
      textBody: textBody,
    );
  }

  // ============== Relay Email Methods (for fh-admin) ==============

  /// Send tenant invitation email (relay from fh-admin)
  Future<bool> sendTenantInvitation({
    required String toEmail,
    required String tenantId,
    required String inviteUrl,
    String? companyName,
  }) async {
    final subject = companyName != null
        ? 'Invitation to join $companyName on Yaimbo'
        : 'Invitation to join Yaimbo';

    final displayName = companyName ?? tenantId;

    final htmlBody = '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="UTF-8">
</head>
<body style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; color: #333; max-width: 600px; margin: 0 auto; padding: 20px;">
  <div style="background: linear-gradient(135deg, #667eea 0%, #764ba2 100%); color: white; padding: 30px; text-align: center; border-radius: 8px 8px 0 0;">
    <h1 style="margin: 0; font-size: 24px;">You've Been Invited!</h1>
  </div>
  <div style="background: #f9f9f9; padding: 30px; border-radius: 0 0 8px 8px;">
    <p style="margin: 0 0 15px 0;">You've been invited to join <strong>$displayName</strong> on Yaimbo.</p>
    <p style="margin: 0 0 15px 0;">Click the button below to accept your invitation and set up your account:</p>
    <p style="text-align: center; margin: 25px 0;">
      <a href="$inviteUrl" style="display: inline-block; background: #667eea; color: white; padding: 14px 28px; text-decoration: none; border-radius: 6px; font-weight: 600;">Accept Invitation</a>
    </p>
    <p style="margin: 0 0 15px 0;">This invitation link will expire in 72 hours.</p>
    <div style="font-size: 12px; color: #666; word-break: break-all; margin-top: 20px; padding: 15px; background: #eee; border-radius: 4px;">
      <strong>Can't click the button?</strong> Copy and paste this link into your browser:<br>
      $inviteUrl
    </div>
  </div>
  <div style="text-align: center; margin-top: 20px; color: #666; font-size: 12px;">
    <p style="margin: 0;">&copy; ${DateTime.now().year} Yaimbo. All rights reserved.</p>
  </div>
</body>
</html>
''';

    final textBody = '''
You've Been Invited!

You've been invited to join $displayName on Yaimbo.

Click this link to accept your invitation:
$inviteUrl

This invitation link will expire in 72 hours.

© ${DateTime.now().year} Yaimbo. All rights reserved.
''';

    return _sendEmail(
      to: toEmail,
      subject: subject,
      htmlBody: htmlBody,
      textBody: textBody,
    );
  }

  /// Send license expiry warning email (relay from fh-admin)
  Future<bool> sendLicenseExpiryWarning({
    required String toEmail,
    required int daysRemaining,
  }) async {
    final urgency = daysRemaining <= 3 ? 'URGENT: ' : '';
    final subject = '${urgency}Your Yaimbo License Expires in $daysRemaining Days';
    final headerColor = daysRemaining <= 3 ? '#e53e3e' : '#ed8936';

    final htmlBody = '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="UTF-8">
</head>
<body style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; color: #333; max-width: 600px; margin: 0 auto; padding: 20px;">
  <div style="background: $headerColor; color: white; padding: 30px; text-align: center; border-radius: 8px 8px 0 0;">
    <h1 style="margin: 0 0 10px 0; font-size: 24px;">License Expiring Soon</h1>
    <p style="font-size: 24px; margin: 0;">$daysRemaining days remaining</p>
  </div>
  <div style="background: #f9f9f9; padding: 30px; border-radius: 0 0 8px 8px;">
    <p style="margin: 0 0 15px 0;">Your Yaimbo license will expire in <strong>$daysRemaining days</strong>.</p>
    <p style="margin: 0 0 15px 0;">To ensure uninterrupted service, please renew your license before it expires.</p>
    <p style="text-align: center; margin: 25px 0;">
      <a href="https://yaimbo.example.com/dashboard" style="display: inline-block; background: #667eea; color: white; padding: 14px 28px; text-decoration: none; border-radius: 6px; font-weight: 600;">Renew License</a>
    </p>
    <p style="margin: 0 0 10px 0;"><strong>What happens if I don't renew?</strong></p>
    <ul style="margin: 0; padding-left: 20px;">
      <li style="margin: 5px 0;">Your existing sites will continue to work</li>
      <li style="margin: 5px 0;">You won't be able to add new domains or routes</li>
      <li style="margin: 5px 0;">After 14 days grace period, a header will be added to responses</li>
    </ul>
  </div>
  <div style="text-align: center; margin-top: 20px; color: #666; font-size: 12px;">
    <p style="margin: 0;">&copy; ${DateTime.now().year} Yaimbo. All rights reserved.</p>
  </div>
</body>
</html>
''';

    final textBody = '''
License Expiring Soon - $daysRemaining days remaining

Your Yaimbo license will expire in $daysRemaining days.

To ensure uninterrupted service, please renew at: https://yaimbo.example.com/dashboard

What happens if I don't renew?
- Your existing sites will continue to work
- You won't be able to add new domains or routes
- After 14 days grace period, a header will be added to responses

© ${DateTime.now().year} Yaimbo. All rights reserved.
''';

    return _sendEmail(
      to: toEmail,
      subject: subject,
      htmlBody: htmlBody,
      textBody: textBody,
    );
  }

  /// Send license expired email (relay from fh-admin)
  Future<bool> sendLicenseExpired({
    required String toEmail,
  }) async {
    final subject = 'Your Yaimbo License Has Expired';

    final htmlBody = '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="UTF-8">
</head>
<body style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; color: #333; max-width: 600px; margin: 0 auto; padding: 20px;">
  <div style="background: #e53e3e; color: white; padding: 30px; text-align: center; border-radius: 8px 8px 0 0;">
    <h1 style="margin: 0; font-size: 24px;">License Expired</h1>
  </div>
  <div style="background: #f9f9f9; padding: 30px; border-radius: 0 0 8px 8px;">
    <p style="margin: 0 0 15px 0;">Your Yaimbo license has expired.</p>
    <p style="margin: 0 0 15px 0;">Don't worry - your existing sites are still running. However, you won't be able to add new domains or routes until you renew.</p>
    <p style="text-align: center; margin: 25px 0;">
      <a href="https://yaimbo.example.com/dashboard" style="display: inline-block; background: #38a169; color: white; padding: 14px 28px; text-decoration: none; border-radius: 6px; font-weight: 600;">Renew Now</a>
    </p>
    <p style="margin: 0 0 10px 0;"><strong>Current limitations:</strong></p>
    <ul style="margin: 0 0 15px 0; padding-left: 20px;">
      <li style="margin: 5px 0;">Cannot add new domains or routes</li>
      <li style="margin: 5px 0;">After 14 days grace period, a header will be added to responses</li>
    </ul>
    <p style="margin: 0;">Renew now to restore full functionality and remove any limitations.</p>
  </div>
  <div style="text-align: center; margin-top: 20px; color: #666; font-size: 12px;">
    <p style="margin: 0;">&copy; ${DateTime.now().year} Yaimbo. All rights reserved.</p>
  </div>
</body>
</html>
''';

    final textBody = '''
License Expired

Your Yaimbo license has expired.

Don't worry - your existing sites are still running. However, you won't be able to add new domains or routes until you renew.

Renew now at: https://yaimbo.example.com/dashboard

Current limitations:
- Cannot add new domains or routes
- After 14 days grace period, a header will be added to responses

Renew now to restore full functionality.

© ${DateTime.now().year} Yaimbo. All rights reserved.
''';

    return _sendEmail(
      to: toEmail,
      subject: subject,
      htmlBody: htmlBody,
      textBody: textBody,
    );
  }

  /// Send billing invoice email (relay from fh-admin)
  /// Used by Agency tier customers to email invoices to their tenants
  Future<bool> sendBillingInvoice({
    required String toEmail,
    required String tenantId,
    required String invoiceNumber,
    required String period,
    required String periodDisplay, // e.g., "January 2026"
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
    final subject = 'Invoice $invoiceNumber for $periodDisplay - $companyName';

    final htmlBody = _buildBillingInvoiceHtml(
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

    final textBody = _buildBillingInvoiceText(
      tenantId: tenantId,
      invoiceNumber: invoiceNumber,
      periodDisplay: periodDisplay,
      totalAmountCents: totalAmountCents,
      currency: currency,
      lineItems: lineItems,
      companyName: companyName,
      companyAddress: companyAddress,
      paymentTerms: paymentTerms,
      paymentInstructions: paymentInstructions,
      footerNotes: footerNotes,
    );

    return _sendEmail(
      to: toEmail,
      subject: subject,
      htmlBody: htmlBody,
      textBody: textBody,
    );
  }

  String _buildBillingInvoiceHtml({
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
  }) {
    final formattedTotal = _formatCurrency(totalAmountCents, currency);
    final now = DateTime.now();
    final invoiceDate = _formatDate(now);

    // Build line items HTML
    final lineItemsHtml = lineItems.map((item) {
      final description = item['description'] as String? ?? '';
      final quantity = item['quantity'] as String? ?? '';
      final rate = item['rate'] as String? ?? '';
      final amount = item['amount'] as String? ?? '';
      return '''
        <tr>
          <td style="padding: 12px; border-bottom: 1px solid #eee;">$description</td>
          <td style="padding: 12px; border-bottom: 1px solid #eee; text-align: center;">$quantity</td>
          <td style="padding: 12px; border-bottom: 1px solid #eee; text-align: right;">$rate</td>
          <td style="padding: 12px; border-bottom: 1px solid #eee; text-align: right;">$amount</td>
        </tr>''';
    }).join('\n');

    final paymentSection = (paymentTerms != null && paymentTerms.isNotEmpty) ||
            (paymentInstructions != null && paymentInstructions.isNotEmpty)
        ? '''
    <div style="background: #f0f7ff; padding: 20px; border-radius: 8px; margin: 20px 0;">
      <h3 style="margin: 0 0 10px 0; font-size: 14px; color: #333;">PAYMENT DETAILS</h3>
      ${paymentTerms != null && paymentTerms.isNotEmpty ? '<p style="margin: 5px 0; color: #666;"><strong>Terms:</strong> $paymentTerms</p>' : ''}
      ${paymentInstructions != null && paymentInstructions.isNotEmpty ? '<p style="margin: 5px 0; color: #666;">${paymentInstructions.replaceAll('\n', '<br>')}</p>' : ''}
    </div>'''
        : '';

    final footerSection = footerNotes != null && footerNotes.isNotEmpty
        ? '''
    <div style="margin-top: 20px; padding-top: 20px; border-top: 1px solid #eee; font-size: 12px; color: #666;">
      ${footerNotes.replaceAll('\n', '<br>')}
    </div>'''
        : '';

    final viewInvoiceButton = dashboardUrl != null && dashboardUrl.isNotEmpty
        ? '''
    <p style="text-align: center; margin: 25px 0;">
      <a href="$dashboardUrl" style="display: inline-block; background: #667eea; color: white; padding: 12px 24px; text-decoration: none; border-radius: 6px; font-weight: 600;">View Full Invoice</a>
    </p>'''
        : '';

    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="UTF-8">
</head>
<body style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; color: #333; max-width: 600px; margin: 0 auto; padding: 20px;">
  <div style="background: linear-gradient(135deg, #667eea 0%, #764ba2 100%); color: white; padding: 30px; border-radius: 8px 8px 0 0;">
    <table style="width: 100%;">
      <tr>
        <td>
          <h1 style="margin: 0; font-size: 24px;">INVOICE</h1>
          <p style="margin: 5px 0 0 0; opacity: 0.9;">$companyName</p>
        </td>
        <td style="text-align: right;">
          <p style="margin: 0; font-size: 14px; opacity: 0.9;">$invoiceNumber</p>
          <p style="margin: 5px 0 0 0; font-size: 14px; opacity: 0.9;">$invoiceDate</p>
        </td>
      </tr>
    </table>
  </div>

  <div style="background: #f9f9f9; padding: 30px; border-radius: 0 0 8px 8px;">
    <!-- Bill To -->
    <div style="margin-bottom: 20px;">
      <p style="margin: 0; font-size: 12px; color: #666; text-transform: uppercase;">Bill To</p>
      <p style="margin: 5px 0 0 0; font-weight: bold;">$tenantId</p>
      <p style="margin: 5px 0 0 0; color: #666;">Period: $periodDisplay</p>
    </div>

    <!-- Line Items Table -->
    <div style="background: white; border-radius: 8px; overflow: hidden; margin: 20px 0;">
      <table style="width: 100%; border-collapse: collapse;">
        <thead>
          <tr style="background: #f5f5f5;">
            <th style="padding: 12px; text-align: left; font-size: 12px; color: #666; text-transform: uppercase;">Description</th>
            <th style="padding: 12px; text-align: center; font-size: 12px; color: #666; text-transform: uppercase;">Qty</th>
            <th style="padding: 12px; text-align: right; font-size: 12px; color: #666; text-transform: uppercase;">Rate</th>
            <th style="padding: 12px; text-align: right; font-size: 12px; color: #666; text-transform: uppercase;">Amount</th>
          </tr>
        </thead>
        <tbody>
$lineItemsHtml
        </tbody>
        <tfoot>
          <tr style="background: #f5f5f5;">
            <td colspan="3" style="padding: 12px; text-align: right; font-weight: bold;">TOTAL</td>
            <td style="padding: 12px; text-align: right; font-weight: bold; font-size: 18px; color: #667eea;">$formattedTotal</td>
          </tr>
        </tfoot>
      </table>
    </div>

$paymentSection
$viewInvoiceButton
$footerSection
  </div>

  <div style="text-align: center; margin-top: 20px; color: #666; font-size: 12px;">
    <p style="margin: 0;">This invoice was sent by $companyName via Yaimbo.</p>
  </div>
</body>
</html>
''';
  }

  String _buildBillingInvoiceText({
    required String tenantId,
    required String invoiceNumber,
    required String periodDisplay,
    required int totalAmountCents,
    required String currency,
    required List<Map<String, dynamic>> lineItems,
    required String companyName,
    String? companyAddress,
    String? paymentTerms,
    String? paymentInstructions,
    String? footerNotes,
  }) {
    final formattedTotal = _formatCurrency(totalAmountCents, currency);
    final now = DateTime.now();
    final invoiceDate = _formatDate(now);

    final lineItemsText = lineItems.map((item) {
      final description = item['description'] as String? ?? '';
      final amount = item['amount'] as String? ?? '';
      return '  - $description: $amount';
    }).join('\n');

    return '''
INVOICE
$companyName
${companyAddress ?? ''}

Invoice #: $invoiceNumber
Date: $invoiceDate

BILL TO
$tenantId
Period: $periodDisplay

LINE ITEMS
$lineItemsText

TOTAL: $formattedTotal

${paymentTerms != null && paymentTerms.isNotEmpty ? 'Payment Terms: $paymentTerms\n' : ''}
${paymentInstructions != null && paymentInstructions.isNotEmpty ? '\n$paymentInstructions\n' : ''}
${footerNotes != null && footerNotes.isNotEmpty ? '\n$footerNotes\n' : ''}

This invoice was sent by $companyName via Yaimbo.
''';
  }

  String _formatCurrency(int cents, String currency) {
    final amount = (cents / 100).toStringAsFixed(2);
    switch (currency.toUpperCase()) {
      case 'USD':
        return '\$$amount';
      case 'EUR':
        return '\u20AC$amount';
      case 'GBP':
        return '\u00A3$amount';
      default:
        return '$amount $currency';
    }
  }

  /// Send password reset email (relay from fh-admin)
  Future<bool> sendPasswordReset({
    required String toEmail,
    required String resetUrl,
    String? tenantId,
  }) async {
    final subject = 'Reset Your Yaimbo Password';
    final contextText = tenantId != null ? ' for $tenantId' : '';

    final htmlBody = '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="UTF-8">
</head>
<body style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; color: #333; max-width: 600px; margin: 0 auto; padding: 20px;">
  <div style="background: linear-gradient(135deg, #667eea 0%, #764ba2 100%); color: white; padding: 30px; text-align: center; border-radius: 8px 8px 0 0;">
    <h1 style="margin: 0; font-size: 24px;">Password Reset</h1>
  </div>
  <div style="background: #f9f9f9; padding: 30px; border-radius: 0 0 8px 8px;">
    <p style="margin: 0 0 15px 0;">A password reset was requested$contextText.</p>
    <p style="margin: 0 0 15px 0;">Click the button below to reset your password:</p>
    <p style="text-align: center; margin: 25px 0;">
      <a href="$resetUrl" style="display: inline-block; background: #667eea; color: white; padding: 14px 28px; text-decoration: none; border-radius: 6px; font-weight: 600;">Reset Password</a>
    </p>
    <p style="margin: 0 0 15px 0;">This link will expire in 1 hour.</p>
    <p style="margin: 0 0 15px 0;">If you didn't request this password reset, you can safely ignore this email.</p>
    <div style="font-size: 12px; color: #666; word-break: break-all; margin-top: 20px; padding: 15px; background: #eee; border-radius: 4px;">
      <strong>Can't click the button?</strong> Copy and paste this link into your browser:<br>
      $resetUrl
    </div>
  </div>
  <div style="text-align: center; margin-top: 20px; color: #666; font-size: 12px;">
    <p style="margin: 0;">&copy; ${DateTime.now().year} Yaimbo. All rights reserved.</p>
  </div>
</body>
</html>
''';

    final textBody = '''
Password Reset

A password reset was requested$contextText.

Click this link to reset your password:
$resetUrl

This link will expire in 1 hour.

If you didn't request this password reset, you can safely ignore this email.

© ${DateTime.now().year} Yaimbo. All rights reserved.
''';

    return _sendEmail(
      to: toEmail,
      subject: subject,
      htmlBody: htmlBody,
      textBody: textBody,
    );
  }

  /// Send AI alert email (relay from fh-admin)
  /// Used for AI Assistant notifications (health drops, attacks, false positives, etc.)
  Future<bool> sendAiAlert({
    required String toEmail,
    required String tenantId,
    required String tenantName,
    required String severity, // 'info', 'warning', 'critical'
    required String alertType, // e.g., 'health_score_drop', 'attack_detected', 'test_alert'
    required String title,
    required String message,
    Map<String, dynamic>? triggerData,
    List<Map<String, dynamic>>? recommendedActions,
    String? dashboardUrl,
  }) async {
    final subject = _getAiAlertSubject(severity, title, tenantName);

    final htmlBody = _buildAiAlertHtml(
      tenantId: tenantId,
      tenantName: tenantName,
      severity: severity,
      alertType: alertType,
      title: title,
      message: message,
      triggerData: triggerData,
      recommendedActions: recommendedActions,
      dashboardUrl: dashboardUrl,
    );

    final textBody = _buildAiAlertText(
      tenantId: tenantId,
      tenantName: tenantName,
      severity: severity,
      alertType: alertType,
      title: title,
      message: message,
      triggerData: triggerData,
      recommendedActions: recommendedActions,
      dashboardUrl: dashboardUrl,
    );

    return _sendEmail(
      to: toEmail,
      subject: subject,
      htmlBody: htmlBody,
      textBody: textBody,
    );
  }

  String _getAiAlertSubject(String severity, String title, String tenantName) {
    final prefix = severity == 'critical'
        ? '[CRITICAL] '
        : severity == 'warning'
            ? '[Warning] '
            : '';
    return '$prefix$title - $tenantName';
  }

  String _getAiAlertHeaderColor(String severity) {
    switch (severity) {
      case 'critical':
        return '#e53e3e'; // red
      case 'warning':
        return '#ed8936'; // orange
      default:
        return '#667eea'; // blue (info)
    }
  }

  String _formatAlertType(String alertType) {
    // Convert snake_case to Title Case
    return alertType
        .replaceAll('_', ' ')
        .split(' ')
        .map((word) => word.isNotEmpty
            ? '${word[0].toUpperCase()}${word.substring(1)}'
            : '')
        .join(' ');
  }

  String _buildAiAlertHtml({
    required String tenantId,
    required String tenantName,
    required String severity,
    required String alertType,
    required String title,
    required String message,
    Map<String, dynamic>? triggerData,
    List<Map<String, dynamic>>? recommendedActions,
    String? dashboardUrl,
  }) {
    final headerColor = _getAiAlertHeaderColor(severity);
    final severityDisplay = severity[0].toUpperCase() + severity.substring(1);
    final alertTypeDisplay = _formatAlertType(alertType);
    final now = DateTime.now();

    // Build recommended actions HTML if present
    String actionsHtml = '';
    if (recommendedActions != null && recommendedActions.isNotEmpty) {
      final actionItems = recommendedActions.map((action) {
        final actionTitle = action['title'] as String? ?? 'Action';
        final actionDesc = action['description'] as String? ?? '';
        return '''
          <li style="margin: 10px 0;">
            <strong>$actionTitle</strong>
            ${actionDesc.isNotEmpty ? '<br><span style="color: #666;">$actionDesc</span>' : ''}
          </li>''';
      }).join('\n');

      actionsHtml = '''
    <div style="background: #f0f7ff; padding: 20px; border-radius: 8px; margin: 20px 0;">
      <h3 style="margin: 0 0 10px 0; font-size: 14px; color: #333;">RECOMMENDED ACTIONS</h3>
      <ul style="margin: 0; padding-left: 20px;">
$actionItems
      </ul>
    </div>''';
    }

    // Build trigger data section if present
    String triggerHtml = '';
    if (triggerData != null && triggerData.isNotEmpty) {
      final triggerItems = triggerData.entries.map((e) {
        final key = e.key.replaceAll('_', ' ');
        final keyDisplay = key[0].toUpperCase() + key.substring(1);
        return '''
        <tr>
          <td style="padding: 6px 0; color: #666; font-size: 13px;">$keyDisplay</td>
          <td style="padding: 6px 0; font-size: 13px;">${e.value}</td>
        </tr>''';
      }).join('\n');

      triggerHtml = '''
    <div style="background: #f5f5f5; padding: 15px; border-radius: 8px; margin: 20px 0;">
      <h4 style="margin: 0 0 10px 0; font-size: 12px; color: #666; text-transform: uppercase;">Alert Details</h4>
      <table style="width: 100%; border-collapse: collapse;">
$triggerItems
      </table>
    </div>''';
    }

    // Build dashboard button if URL provided
    final dashboardButton = dashboardUrl != null && dashboardUrl.isNotEmpty
        ? '''
    <p style="text-align: center; margin: 25px 0;">
      <a href="$dashboardUrl" style="display: inline-block; background: #667eea; color: white; padding: 12px 24px; text-decoration: none; border-radius: 6px; font-weight: 600;">View in Dashboard</a>
    </p>'''
        : '';

    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="UTF-8">
</head>
<body style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; color: #333; max-width: 600px; margin: 0 auto; padding: 20px;">
  <div style="background-color: $headerColor; padding: 30px; border-radius: 8px 8px 0 0;">
    <table style="width: 100%;">
      <tr>
        <td>
          <p style="margin: 0 0 5px 0; font-size: 12px; color: #ffffff !important; text-transform: uppercase; -webkit-text-fill-color: #ffffff;">$severityDisplay Alert</p>
          <h1 style="margin: 0; font-size: 22px; color: #ffffff !important; -webkit-text-fill-color: #ffffff;">$title</h1>
        </td>
        <td style="text-align: right; vertical-align: top;">
          <p style="margin: 0; font-size: 12px; color: #ffffff !important; -webkit-text-fill-color: #ffffff;">$alertTypeDisplay</p>
        </td>
      </tr>
    </table>
  </div>

  <div style="background: #f9f9f9; padding: 30px; border-radius: 0 0 8px 8px;">
    <!-- Tenant Info -->
    <div style="margin-bottom: 20px; padding-bottom: 15px; border-bottom: 1px solid #eee;">
      <p style="margin: 0; font-size: 12px; color: #666;">Tenant</p>
      <p style="margin: 5px 0 0 0; font-weight: bold;">$tenantName</p>
      <p style="margin: 2px 0 0 0; font-size: 12px; color: #999;">$tenantId</p>
    </div>

    <!-- Message -->
    <div style="background: white; padding: 20px; border-radius: 8px; margin: 20px 0; border-left: 4px solid $headerColor;">
      <p style="margin: 0; white-space: pre-wrap;">$message</p>
    </div>

$triggerHtml
$actionsHtml
$dashboardButton

    <p style="margin: 20px 0 0 0; font-size: 12px; color: #666; text-align: center;">
      Alert generated at ${_formatDateTime(now)}
    </p>
  </div>

  <div style="text-align: center; margin-top: 20px; color: #666; font-size: 12px;">
    <p style="margin: 0;">This alert was sent by Yaimbo AI Assistant.</p>
    <p style="margin: 5px 0 0 0;">&copy; ${now.year} Yaimbo. All rights reserved.</p>
  </div>
</body>
</html>
''';
  }

  String _buildAiAlertText({
    required String tenantId,
    required String tenantName,
    required String severity,
    required String alertType,
    required String message,
    required String title,
    Map<String, dynamic>? triggerData,
    List<Map<String, dynamic>>? recommendedActions,
    String? dashboardUrl,
  }) {
    final severityDisplay = severity.toUpperCase();
    final alertTypeDisplay = _formatAlertType(alertType);
    final now = DateTime.now();

    String triggerText = '';
    if (triggerData != null && triggerData.isNotEmpty) {
      final items = triggerData.entries.map((e) {
        final key = e.key.replaceAll('_', ' ');
        final keyDisplay = key[0].toUpperCase() + key.substring(1);
        return '  $keyDisplay: ${e.value}';
      }).join('\n');
      triggerText = '\nAlert Details:\n$items\n';
    }

    String actionsText = '';
    if (recommendedActions != null && recommendedActions.isNotEmpty) {
      final items = recommendedActions.map((action) {
        final actionTitle = action['title'] as String? ?? 'Action';
        final actionDesc = action['description'] as String? ?? '';
        return '  - $actionTitle${actionDesc.isNotEmpty ? ': $actionDesc' : ''}';
      }).join('\n');
      actionsText = '\nRecommended Actions:\n$items\n';
    }

    final dashboardText = dashboardUrl != null && dashboardUrl.isNotEmpty
        ? '\nView in Dashboard: $dashboardUrl\n'
        : '';

    return '''
[$severityDisplay] $title
$alertTypeDisplay

Tenant: $tenantName ($tenantId)

$message
$triggerText$actionsText$dashboardText
Alert generated at ${_formatDateTime(now)}

This alert was sent by Yaimbo AI Assistant.

(c) ${now.year} Yaimbo. All rights reserved.
''';
  }

  String _formatDateTime(DateTime dt) {
    final months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final hour = dt.hour.toString().padLeft(2, '0');
    final minute = dt.minute.toString().padLeft(2, '0');
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year} at $hour:$minute UTC';
  }

  // ============== End Relay Email Methods ==============

  /// Send expiry warning email
  Future<bool> sendExpiryWarningEmail({
    required String toEmail,
    required String customerName,
    required int daysRemaining,
    required String renewalUrl,
  }) async {
    final urgency = daysRemaining <= 3 ? 'URGENT: ' : '';
    final subject = '${urgency}Your Yaimbo License Expires in $daysRemaining Days';

    final headerColor = daysRemaining <= 3 ? '#e53e3e' : '#ed8936';
    final htmlBody = '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="UTF-8">
</head>
<body style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; color: #333; max-width: 600px; margin: 0 auto; padding: 20px;">
  <div style="background: $headerColor; color: white; padding: 30px; text-align: center; border-radius: 8px 8px 0 0;">
    <h1 style="margin: 0 0 10px 0; font-size: 24px;">License Expiring Soon</h1>
    <p style="font-size: 24px; margin: 0;">$daysRemaining days remaining</p>
  </div>
  <div style="background: #f9f9f9; padding: 30px; border-radius: 0 0 8px 8px;">
    <p style="margin: 0 0 15px 0;">Hi $customerName,</p>
    <p style="margin: 0 0 15px 0;">Your Yaimbo license will expire in <strong>$daysRemaining days</strong>.</p>
    <p style="margin: 0 0 15px 0;">To ensure uninterrupted service, please renew your license before it expires.</p>
    <p style="text-align: center; margin: 25px 0;">
      <a href="$renewalUrl" style="display: inline-block; background: #667eea; color: white; padding: 12px 24px; text-decoration: none; border-radius: 6px; font-weight: 600;">Renew License</a>
    </p>
    <p style="margin: 0 0 10px 0;"><strong>What happens if I don't renew?</strong></p>
    <ul style="margin: 0; padding-left: 20px;">
      <li style="margin: 5px 0;">Your existing sites will continue to work</li>
      <li style="margin: 5px 0;">You won't be able to add new domains or routes</li>
      <li style="margin: 5px 0;">After 14 days grace period, a header will be added to responses</li>
    </ul>
  </div>
  <div style="text-align: center; margin-top: 20px; color: #666; font-size: 12px;">
    <p style="margin: 0;">&copy; ${DateTime.now().year} Yaimbo. All rights reserved.</p>
  </div>
</body>
</html>
''';

    return _sendEmail(
      to: toEmail,
      subject: subject,
      htmlBody: htmlBody,
      textBody: 'Hi $customerName,\n\nYour Yaimbo license expires in $daysRemaining days.\n\nRenew at: $renewalUrl\n\nThank you!',
    );
  }

  String _buildLicenseReadyEmailHtml({
    required String customerName,
    required String licenseType,
    required int maxDomains,
    required DateTime expiresAt,
    String? tier,
    required String dashboardUrl,
  }) {
    final tierDisplay = _formatTier(tier);
    final domainsDisplay = maxDomains == 0 || maxDomains == -1 ? 'Unlimited' : '$maxDomains';
    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="UTF-8">
</head>
<body style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; color: #333; max-width: 600px; margin: 0 auto; padding: 20px;">
  <div style="background: linear-gradient(135deg, #667eea 0%, #764ba2 100%); color: white; padding: 30px; text-align: center; border-radius: 8px 8px 0 0;">
    <h1 style="margin: 0 0 10px 0; font-size: 24px;">Welcome to Yaimbo!</h1>
    <p style="margin: 0; opacity: 0.9;">Your license is ready</p>
  </div>
  <div style="background: #f9f9f9; padding: 30px; border-radius: 0 0 8px 8px;">
    <p style="margin: 0 0 15px 0;">Hi $customerName,</p>
    <p style="margin: 0 0 15px 0;">Thank you for choosing Yaimbo! Your license is ready and waiting for you in your dashboard.</p>

    <div style="background: white; padding: 20px; border-radius: 8px; margin: 20px 0;">
      <table style="width: 100%; border-collapse: collapse;">
        <tr>
          <td style="padding: 8px 0; border-bottom: 1px solid #eee; font-weight: bold; color: #666;">Plan</td>
          <td style="padding: 8px 0; border-bottom: 1px solid #eee;">$tierDisplay</td>
        </tr>
        <tr>
          <td style="padding: 8px 0; border-bottom: 1px solid #eee; font-weight: bold; color: #666;">Billing</td>
          <td style="padding: 8px 0; border-bottom: 1px solid #eee;">${_formatLicenseType(licenseType)}</td>
        </tr>
        <tr>
          <td style="padding: 8px 0; border-bottom: 1px solid #eee; font-weight: bold; color: #666;">Max Domains</td>
          <td style="padding: 8px 0; border-bottom: 1px solid #eee;">$domainsDisplay</td>
        </tr>
        <tr>
          <td style="padding: 8px 0; border-bottom: 1px solid #eee; font-weight: bold; color: #666;">Expires</td>
          <td style="padding: 8px 0; border-bottom: 1px solid #eee;">${_formatDate(expiresAt)}</td>
        </tr>
      </table>
    </div>

    <p style="text-align: center; margin: 25px 0;">
      <a href="$dashboardUrl" style="display: inline-block; background: #667eea; color: white; padding: 14px 28px; text-decoration: none; border-radius: 6px; font-weight: 600;">View License in Dashboard</a>
    </p>

    <div style="background: white; padding: 20px; border-radius: 8px; margin: 20px 0;">
      <h3 style="margin: 0 0 15px 0; font-size: 16px;">How to Activate</h3>
      <ol style="margin: 0; padding-left: 20px;">
        <li style="margin: 10px 0;">Open your Yaimbo admin dashboard</li>
        <li style="margin: 10px 0;">Go to Settings → License</li>
        <li style="margin: 10px 0;">Click "Activate License"</li>
      </ol>
      <p style="margin: 15px 0 0 0; color: #666; font-size: 13px;">
        Your license will be automatically detected since your instance is linked to your portal account.
      </p>
    </div>

    <div style="font-size: 12px; color: #666; word-break: break-all; margin-top: 20px; padding: 15px; background: #eee; border-radius: 4px;">
      <strong>Can't click the button?</strong> Copy and paste this link into your browser:<br>
      $dashboardUrl
    </div>

    <p style="margin: 15px 0 0 0;">If you have any questions, please contact our support team.</p>
  </div>
  <div style="text-align: center; margin-top: 20px; color: #666; font-size: 12px;">
    <p style="margin: 0 0 5px 0;">&copy; ${DateTime.now().year} Yaimbo. All rights reserved.</p>
    <p style="margin: 0;">This email was sent to you because you purchased a Yaimbo license.</p>
  </div>
</body>
</html>
''';
  }

  String _buildLicenseReadyEmailText({
    required String customerName,
    required String licenseType,
    required int maxDomains,
    required DateTime expiresAt,
    String? tier,
    required String dashboardUrl,
  }) {
    final tierDisplay = _formatTier(tier);
    final domainsDisplay = maxDomains == 0 || maxDomains == -1 ? 'Unlimited' : '$maxDomains';
    return '''
Welcome to Yaimbo!

Hi $customerName,

Thank you for choosing Yaimbo! Your license is ready and waiting for you in your dashboard.

License Details:
- Plan: $tierDisplay
- Billing: ${_formatLicenseType(licenseType)}
- Max Domains: $domainsDisplay
- Expires: ${_formatDate(expiresAt)}

View your license in the dashboard:
$dashboardUrl

How to Activate:
1. Open your Yaimbo admin dashboard
2. Go to Settings → License
3. Click "Activate License"

Your license will be automatically detected since your instance is linked to your portal account.

If you have any questions, please contact our support team.

© ${DateTime.now().year} Yaimbo. All rights reserved.
''';
  }

  Future<bool> _sendEmail({
    required String to,
    required String subject,
    required String htmlBody,
    required String textBody,
  }) async {
    if (smtpConfig == null) {
      // SMTP not configured - cannot send email
      return false;
    }

    try {
      // Send via SMTP using SmtpSession
      final session = await _SmtpSession.connect(smtpConfig!);
      if (session == null) return false;

      try {
        await session.readResponse(); // Read greeting
        await session.command('EHLO ${smtpConfig!.host}');

        if (smtpConfig!.username != null) {
          await session.command('AUTH LOGIN');
          await session.command(base64Encode(utf8.encode(smtpConfig!.username!)));
          await session.command(base64Encode(utf8.encode(smtpConfig!.password ?? '')));
        }

        await session.command('MAIL FROM:<${smtpConfig!.fromEmail}>');
        await session.command('RCPT TO:<$to>');
        await session.command('DATA');

        final message = _buildMimeMessage(
          from: smtpConfig!.fromEmail,
          fromName: smtpConfig!.fromName,
          to: to,
          subject: subject,
          htmlBody: htmlBody,
          textBody: textBody,
        );

        session.write(message);
        session.write('\r\n.\r\n');
        await session.readResponse();

        await session.command('QUIT');
        await session.close();

        return true;
      } catch (e) {
        await session.close();
        rethrow;
      }
    } catch (e) {
      print('Email send error: $e');
      return false;
    }
  }

  String _buildMimeMessage({
    required String from,
    required String? fromName,
    required String to,
    required String subject,
    required String htmlBody,
    required String textBody,
  }) {
    final boundary = 'boundary_${DateTime.now().millisecondsSinceEpoch}';
    final fromHeader = fromName != null ? '$fromName <$from>' : from;

    // CRITICAL: SMTP requires CRLF (\r\n) line endings, not just \n
    // Use 8bit encoding since we have UTF-8 content (like © symbol)
    // Normalize line endings in body content - remove any \r and split by \n
    final cleanTextBody = textBody.replaceAll('\r', '');
    final cleanHtmlBody = htmlBody.replaceAll('\r', '');

    final lines = [
      'From: $fromHeader',
      'To: $to',
      'Subject: $subject',
      'MIME-Version: 1.0',
      'Content-Type: multipart/alternative; boundary="$boundary"',
      '',
      '--$boundary',
      'Content-Type: text/plain; charset="UTF-8"',
      'Content-Transfer-Encoding: 8bit',
      '',
      ...cleanTextBody.split('\n'),
      '',
      '--$boundary',
      'Content-Type: text/html; charset="UTF-8"',
      'Content-Transfer-Encoding: 8bit',
      '',
      ...cleanHtmlBody.split('\n'),
      '',
      '--$boundary--',
    ];

    final message = lines.join('\r\n');
    return message;
  }

  String _formatDate(DateTime date) {
    final months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${months[date.month - 1]} ${date.day}, ${date.year}';
  }

  String _formatLicenseType(String type) {
    switch (type) {
      case 'monthly':
        return 'Monthly Subscription';
      case 'yearly':
        return 'Yearly Subscription';
      case 'trial':
        return 'Trial License';
      case 'free':
        return 'Free (Forever)';
      default:
        return type;
    }
  }

  String _formatTier(String? tier) {
    switch (tier) {
      case 'free':
        return 'Free';
      case 'personal':
        return 'Personal';
      case 'professional':
        return 'Professional';
      case 'business':
        return 'Business';
      case 'agency':
        return 'Agency';
      default:
        return tier ?? 'Professional';
    }
  }

  /// Send early access signup notification to support@yaimbo.example.com
  Future<bool> sendEarlyAccessNotification(String signupEmail) async {
    final subject = 'New Early Access Signup';
    final htmlBody = '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="UTF-8">
</head>
<body style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; color: #333; max-width: 600px; margin: 0 auto; padding: 20px;">
  <div style="background: linear-gradient(135deg, #667eea 0%, #764ba2 100%); color: white; padding: 30px; text-align: center; border-radius: 8px 8px 0 0;">
    <h1 style="margin: 0; font-size: 24px;">New Early Access Signup</h1>
  </div>
  <div style="background: #f9f9f9; padding: 30px; border-radius: 0 0 8px 8px;">
    <p style="margin: 0 0 15px 0;">A new user has signed up for early access to Yaimbo:</p>
    <div style="background: white; padding: 15px; border-radius: 4px; margin: 20px 0;">
      <p style="margin: 0; font-weight: bold;">Email:</p>
      <p style="margin: 5px 0 0 0; font-family: monospace; color: #667eea;">$signupEmail</p>
    </div>
    <p style="margin: 0 0 15px 0;"><strong>Signed up at:</strong> ${_formatDate(DateTime.now())}</p>
  </div>
  <div style="text-align: center; margin-top: 20px; color: #666; font-size: 12px;">
    <p style="margin: 0;">&copy; ${DateTime.now().year} Yaimbo. All rights reserved.</p>
  </div>
</body>
</html>
''';

    final textBody = '''
New Early Access Signup

A new user has signed up for early access to Yaimbo:

Email: $signupEmail
Signed up at: ${_formatDate(DateTime.now())}
''';

    return _sendEmail(
      to: 'support@yaimbo.example.com',
      subject: subject,
      htmlBody: htmlBody,
      textBody: textBody,
    );
  }
}

/// SMTP configuration
class SmtpConfig {
  final String host;
  final int port;
  final String? username;
  final String? password;
  final bool useTls;
  final bool useSsl;
  final String fromEmail;
  final String? fromName;

  SmtpConfig({
    required this.host,
    required this.port,
    this.username,
    this.password,
    this.useTls = true,
    this.useSsl = false,
    required this.fromEmail,
    this.fromName,
  });

  factory SmtpConfig.fromEnv() {
    return SmtpConfig(
      host: Platform.environment['SMTP_HOST'] ?? 'localhost',
      port: int.parse(Platform.environment['SMTP_PORT'] ?? '587'),
      username: Platform.environment['SMTP_USERNAME'],
      password: Platform.environment['SMTP_PASSWORD'],
      useTls: Platform.environment['SMTP_TLS'] != 'false',
      useSsl: Platform.environment['SMTP_SSL'] == 'true',
      fromEmail: Platform.environment['SMTP_FROM_EMAIL'] ?? 'noreply@yaimbo.example.com',
      fromName: Platform.environment['SMTP_FROM_NAME'] ?? 'Yaimbo',
    );
  }
}

/// SMTP session handler that uses a single stream subscription
class _SmtpSession {
  final Socket _socket;
  final List<int> _buffer = [];
  late final StreamSubscription<List<int>> _subscription;
  Completer<String>? _pendingResponse;

  _SmtpSession(this._socket) {
    _subscription = _socket.listen(
      (data) {
        _buffer.addAll(data);
        _tryComplete();
      },
      onError: (e) {
        if (_pendingResponse != null && !_pendingResponse!.isCompleted) {
          _pendingResponse!.completeError(e);
        }
      },
      onDone: () {
        if (_pendingResponse != null && !_pendingResponse!.isCompleted) {
          _pendingResponse!.complete(utf8.decode(_buffer, allowMalformed: true));
        }
      },
    );
  }

  void _tryComplete() {
    if (_pendingResponse == null || _pendingResponse!.isCompleted) return;

    final str = utf8.decode(_buffer, allowMalformed: true);
    // SMTP responses end with \r\n
    // Multi-line responses have hyphen after 3-digit code, final line has space
    // e.g., "250-SIZE\r\n250-PIPELINING\r\n250 OK\r\n"
    if (!str.contains('\r\n')) return;

    // Check if we have a complete response (final line with space after code)
    final lines = str.split('\r\n');
    for (final line in lines) {
      if (line.isEmpty) continue;
      // Final line of response: 3 digits + space (e.g., "250 OK")
      if (line.length >= 4 && RegExp(r'^\d{3} ').hasMatch(line)) {
        _buffer.clear();
        _pendingResponse!.complete(str);
        return;
      }
      // Single line response without continuation
      if (line.length >= 3 && RegExp(r'^\d{3}$').hasMatch(line.substring(0, 3)) &&
          (line.length == 3 || line[3] == ' ')) {
        _buffer.clear();
        _pendingResponse!.complete(str);
        return;
      }
    }

    // Check if the last complete line indicates end of multi-line
    final lastCompleteLineEnd = str.lastIndexOf('\r\n');
    if (lastCompleteLineEnd > 0) {
      final beforeLast = str.substring(0, lastCompleteLineEnd);
      final lastLineStart = beforeLast.lastIndexOf('\r\n');
      final lastLine = lastLineStart >= 0
          ? beforeLast.substring(lastLineStart + 2)
          : beforeLast;
      if (lastLine.length >= 4 && RegExp(r'^\d{3} ').hasMatch(lastLine)) {
        _buffer.clear();
        _pendingResponse!.complete(str);
      }
    }
  }

  static Future<_SmtpSession?> connect(SmtpConfig config) async {
    try {
      print('SMTP: Connecting to ${config.host}:${config.port} (SSL: ${config.useSsl})');
      Socket socket;
      if (config.useSsl) {
        socket = await SecureSocket.connect(
          config.host,
          config.port,
          timeout: const Duration(seconds: 30),
        );
      } else {
        socket = await Socket.connect(
          config.host,
          config.port,
          timeout: const Duration(seconds: 30),
        );
      }
      print('SMTP: Connected');
      return _SmtpSession(socket);
    } catch (e) {
      print('SMTP connection error: $e');
      return null;
    }
  }

  Future<String> readResponse() async {
    _pendingResponse = Completer<String>();
    // Check if we already have buffered data
    if (_buffer.isNotEmpty) {
      _tryComplete();
    }
    // If already completed by buffered data, return immediately
    if (_pendingResponse!.isCompleted) {
      return _pendingResponse!.future;
    }
    return _pendingResponse!.future.timeout(
      const Duration(seconds: 10),
      onTimeout: () {
        print('SMTP: Response timeout, buffer: ${utf8.decode(_buffer, allowMalformed: true)}');
        final result = utf8.decode(_buffer, allowMalformed: true);
        _buffer.clear();
        return result;
      },
    );
  }

  Future<String> command(String cmd) async {
    final displayCmd = cmd.length > 50 ? '${cmd.substring(0, 50)}...' : cmd;
    print('SMTP> $displayCmd');
    _socket.write('$cmd\r\n');
    await _socket.flush();
    final response = await readResponse();
    print('SMTP< ${response.trim()}');
    return response;
  }

  void write(String data) {
    _socket.write(data);
  }

  Future<void> close() async {
    await _subscription.cancel();
    await _socket.close();
  }
}
