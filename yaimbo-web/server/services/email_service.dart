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
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; color: #333; max-width: 600px; margin: 0 auto; padding: 20px; }
    .header { background: linear-gradient(135deg, #667eea 0%, #764ba2 100%); color: white; padding: 30px; text-align: center; border-radius: 8px 8px 0 0; }
    .content { background: #f9f9f9; padding: 30px; border-radius: 0 0 8px 8px; }
    .footer { text-align: center; margin-top: 20px; color: #666; font-size: 12px; }
  </style>
</head>
<body>
  <div class="header">
    <h1>License Renewed!</h1>
  </div>
  <div class="content">
    <p>Hi $customerName,</p>
    <p>Great news! Your Yaimbo license has been successfully renewed.</p>
    <p><strong>New expiry date:</strong> ${_formatDate(newExpiresAt)}</p>
    <p>Your existing license key remains valid - no action required.</p>
    <p>Thank you for continuing to use Yaimbo!</p>
  </div>
  <div class="footer">
    <p>&copy; ${DateTime.now().year} Yaimbo. All rights reserved.</p>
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
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; color: #333; max-width: 600px; margin: 0 auto; padding: 20px; }
    .header { background: #e53e3e; color: white; padding: 30px; text-align: center; border-radius: 8px 8px 0 0; }
    .content { background: #f9f9f9; padding: 30px; border-radius: 0 0 8px 8px; }
    .btn { display: inline-block; background: #667eea; color: white; padding: 12px 24px; text-decoration: none; border-radius: 6px; margin: 20px 0; }
    .footer { text-align: center; margin-top: 20px; color: #666; font-size: 12px; }
  </style>
</head>
<body>
  <div class="header">
    <h1>Payment Failed</h1>
  </div>
  <div class="content">
    <p>Hi $customerName,</p>
    <p>We were unable to process your payment for your Yaimbo license renewal.</p>
    <p>Please update your payment method to avoid any interruption to your service.</p>
    <p style="text-align: center;">
      <a href="$renewalUrl" class="btn">Update Payment Method</a>
    </p>
    <p><strong>What happens next?</strong></p>
    <ul>
      <li>We'll retry the payment automatically in a few days</li>
      <li>If payment continues to fail, your license may expire</li>
      <li>Your existing sites will continue to work during this time</li>
    </ul>
    <p>If you have any questions, please contact our support team.</p>
  </div>
  <div class="footer">
    <p>&copy; ${DateTime.now().year} Yaimbo. All rights reserved.</p>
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
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; color: #333; max-width: 600px; margin: 0 auto; padding: 20px; }
    .header { background: linear-gradient(135deg, #667eea 0%, #764ba2 100%); color: white; padding: 30px; text-align: center; border-radius: 8px 8px 0 0; }
    .content { background: #f9f9f9; padding: 30px; border-radius: 0 0 8px 8px; }
    .btn { display: inline-block; background: #667eea; color: white; padding: 14px 28px; text-decoration: none; border-radius: 6px; margin: 20px 0; font-weight: 600; }
    .btn:hover { background: #5a6fd6; }
    .footer { text-align: center; margin-top: 20px; color: #666; font-size: 12px; }
    .link-fallback { font-size: 12px; color: #666; word-break: break-all; margin-top: 20px; padding: 15px; background: #eee; border-radius: 4px; }
  </style>
</head>
<body>
  <div class="header">
    <h1>Verify Your Email</h1>
  </div>
  <div class="content">
    <p>Welcome to Yaimbo!</p>
    <p>Please verify your email address to complete your registration and access your account.</p>
    <p style="text-align: center;">
      <a href="$verifyUrl" class="btn">Verify Email Address</a>
    </p>
    <p>This link will expire in 24 hours.</p>
    <p>If you didn't create an account with Yaimbo, you can safely ignore this email.</p>
    <div class="link-fallback">
      <strong>Can't click the button?</strong> Copy and paste this link into your browser:<br>
      $verifyUrl
    </div>
  </div>
  <div class="footer">
    <p>&copy; ${DateTime.now().year} Yaimbo. All rights reserved.</p>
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
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; color: #333; max-width: 600px; margin: 0 auto; padding: 20px; }
    .header { background: linear-gradient(135deg, #667eea 0%, #764ba2 100%); color: white; padding: 30px; text-align: center; border-radius: 8px 8px 0 0; }
    .content { background: #f9f9f9; padding: 30px; border-radius: 0 0 8px 8px; }
    .details { background: white; padding: 20px; border-radius: 8px; margin: 20px 0; }
    .details table { width: 100%; border-collapse: collapse; }
    .details td { padding: 8px 0; border-bottom: 1px solid #eee; }
    .details td:first-child { font-weight: bold; color: #666; }
    .btn { display: inline-block; background: #667eea; color: white; padding: 12px 24px; text-decoration: none; border-radius: 6px; margin: 20px 0; }
    .footer { text-align: center; margin-top: 20px; color: #666; font-size: 12px; }
    .notice { background: #e8f4fd; border-left: 4px solid #3b82f6; padding: 15px; margin: 20px 0; border-radius: 0 8px 8px 0; }
  </style>
</head>
<body>
  <div class="header">
    <h1>Subscription Renewal Notice</h1>
  </div>
  <div class="content">
    <p>Hi $customerName,</p>
    <p>This is a friendly reminder that your Yaimbo subscription will automatically renew in 7 days.</p>

    <div class="details">
      <table>
        <tr>
          <td>Plan</td>
          <td>${_formatTier(tier)}</td>
        </tr>
        <tr>
          <td>Amount</td>
          <td>$formattedAmount/$periodText</td>
        </tr>
        <tr>
          <td>Renewal Date</td>
          <td>${_formatDate(renewalDate)}</td>
        </tr>
      </table>
    </div>

    <div class="notice">
      <strong>No action needed</strong> - Your service will continue uninterrupted and your payment method will be charged automatically.
    </div>

    <p>If you need to update your payment method or cancel your subscription:</p>
    <p style="text-align: center;">
      <a href="$manageUrl" class="btn">Manage Subscription</a>
    </p>

    <p>Thank you for using Yaimbo!</p>
  </div>
  <div class="footer">
    <p>&copy; ${DateTime.now().year} Yaimbo. All rights reserved.</p>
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
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; color: #333; max-width: 600px; margin: 0 auto; padding: 20px; }
    .header { background: linear-gradient(135deg, #667eea 0%, #764ba2 100%); color: white; padding: 30px; text-align: center; border-radius: 8px 8px 0 0; }
    .content { background: #f9f9f9; padding: 30px; border-radius: 0 0 8px 8px; }
    .btn { display: inline-block; background: #667eea; color: white; padding: 14px 28px; text-decoration: none; border-radius: 6px; margin: 20px 0; font-weight: 600; }
    .btn:hover { background: #5a6fd6; }
    .footer { text-align: center; margin-top: 20px; color: #666; font-size: 12px; }
    .link-fallback { font-size: 12px; color: #666; word-break: break-all; margin-top: 20px; padding: 15px; background: #eee; border-radius: 4px; }
  </style>
</head>
<body>
  <div class="header">
    <h1>You've Been Invited!</h1>
  </div>
  <div class="content">
    <p>You've been invited to join <strong>$displayName</strong> on Yaimbo.</p>
    <p>Click the button below to accept your invitation and set up your account:</p>
    <p style="text-align: center;">
      <a href="$inviteUrl" class="btn">Accept Invitation</a>
    </p>
    <p>This invitation link will expire in 72 hours.</p>
    <div class="link-fallback">
      <strong>Can't click the button?</strong> Copy and paste this link into your browser:<br>
      $inviteUrl
    </div>
  </div>
  <div class="footer">
    <p>&copy; ${DateTime.now().year} Yaimbo. All rights reserved.</p>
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
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; color: #333; max-width: 600px; margin: 0 auto; padding: 20px; }
    .header { background: $headerColor; color: white; padding: 30px; text-align: center; border-radius: 8px 8px 0 0; }
    .content { background: #f9f9f9; padding: 30px; border-radius: 0 0 8px 8px; }
    .btn { display: inline-block; background: #667eea; color: white; padding: 14px 28px; text-decoration: none; border-radius: 6px; margin: 20px 0; font-weight: 600; }
    .footer { text-align: center; margin-top: 20px; color: #666; font-size: 12px; }
  </style>
</head>
<body>
  <div class="header">
    <h1>License Expiring Soon</h1>
    <p style="font-size: 24px; margin: 0;">$daysRemaining days remaining</p>
  </div>
  <div class="content">
    <p>Your Yaimbo license will expire in <strong>$daysRemaining days</strong>.</p>
    <p>To ensure uninterrupted service, please renew your license before it expires.</p>
    <p style="text-align: center;">
      <a href="https://yaimbo.example.com/dashboard" class="btn">Renew License</a>
    </p>
    <p><strong>What happens if I don't renew?</strong></p>
    <ul>
      <li>Your existing sites will continue to work</li>
      <li>You won't be able to add new domains or routes</li>
      <li>After 14 days grace period, a header will be added to responses</li>
    </ul>
  </div>
  <div class="footer">
    <p>&copy; ${DateTime.now().year} Yaimbo. All rights reserved.</p>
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
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; color: #333; max-width: 600px; margin: 0 auto; padding: 20px; }
    .header { background: #e53e3e; color: white; padding: 30px; text-align: center; border-radius: 8px 8px 0 0; }
    .content { background: #f9f9f9; padding: 30px; border-radius: 0 0 8px 8px; }
    .btn { display: inline-block; background: #38a169; color: white; padding: 14px 28px; text-decoration: none; border-radius: 6px; margin: 20px 0; font-weight: 600; }
    .footer { text-align: center; margin-top: 20px; color: #666; font-size: 12px; }
  </style>
</head>
<body>
  <div class="header">
    <h1>License Expired</h1>
  </div>
  <div class="content">
    <p>Your Yaimbo license has expired.</p>
    <p>Don't worry - your existing sites are still running. However, you won't be able to add new domains or routes until you renew.</p>
    <p style="text-align: center;">
      <a href="https://yaimbo.example.com/dashboard" class="btn">Renew Now</a>
    </p>
    <p><strong>Current limitations:</strong></p>
    <ul>
      <li>Cannot add new domains or routes</li>
      <li>After 14 days grace period, a header will be added to responses</li>
    </ul>
    <p>Renew now to restore full functionality and remove any limitations.</p>
  </div>
  <div class="footer">
    <p>&copy; ${DateTime.now().year} Yaimbo. All rights reserved.</p>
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
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; color: #333; max-width: 600px; margin: 0 auto; padding: 20px; }
    .header { background: linear-gradient(135deg, #667eea 0%, #764ba2 100%); color: white; padding: 30px; text-align: center; border-radius: 8px 8px 0 0; }
    .content { background: #f9f9f9; padding: 30px; border-radius: 0 0 8px 8px; }
    .btn { display: inline-block; background: #667eea; color: white; padding: 14px 28px; text-decoration: none; border-radius: 6px; margin: 20px 0; font-weight: 600; }
    .btn:hover { background: #5a6fd6; }
    .footer { text-align: center; margin-top: 20px; color: #666; font-size: 12px; }
    .link-fallback { font-size: 12px; color: #666; word-break: break-all; margin-top: 20px; padding: 15px; background: #eee; border-radius: 4px; }
  </style>
</head>
<body>
  <div class="header">
    <h1>Password Reset</h1>
  </div>
  <div class="content">
    <p>A password reset was requested$contextText.</p>
    <p>Click the button below to reset your password:</p>
    <p style="text-align: center;">
      <a href="$resetUrl" class="btn">Reset Password</a>
    </p>
    <p>This link will expire in 1 hour.</p>
    <p>If you didn't request this password reset, you can safely ignore this email.</p>
    <div class="link-fallback">
      <strong>Can't click the button?</strong> Copy and paste this link into your browser:<br>
      $resetUrl
    </div>
  </div>
  <div class="footer">
    <p>&copy; ${DateTime.now().year} Yaimbo. All rights reserved.</p>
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

    final htmlBody = '''
<!DOCTYPE html>
<html>
<head>
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; color: #333; max-width: 600px; margin: 0 auto; padding: 20px; }
    .header { background: ${daysRemaining <= 3 ? '#e53e3e' : '#ed8936'}; color: white; padding: 30px; text-align: center; border-radius: 8px 8px 0 0; }
    .content { background: #f9f9f9; padding: 30px; border-radius: 0 0 8px 8px; }
    .btn { display: inline-block; background: #667eea; color: white; padding: 12px 24px; text-decoration: none; border-radius: 6px; margin: 20px 0; }
    .footer { text-align: center; margin-top: 20px; color: #666; font-size: 12px; }
  </style>
</head>
<body>
  <div class="header">
    <h1>License Expiring Soon</h1>
    <p style="font-size: 24px; margin: 0;">$daysRemaining days remaining</p>
  </div>
  <div class="content">
    <p>Hi $customerName,</p>
    <p>Your Yaimbo license will expire in <strong>$daysRemaining days</strong>.</p>
    <p>To ensure uninterrupted service, please renew your license before it expires.</p>
    <p style="text-align: center;">
      <a href="$renewalUrl" class="btn">Renew License</a>
    </p>
    <p><strong>What happens if I don't renew?</strong></p>
    <ul>
      <li>Your existing sites will continue to work</li>
      <li>You won't be able to add new domains or routes</li>
      <li>After 14 days grace period, a header will be added to responses</li>
    </ul>
  </div>
  <div class="footer">
    <p>&copy; ${DateTime.now().year} Yaimbo. All rights reserved.</p>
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
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; color: #333; max-width: 600px; margin: 0 auto; padding: 20px; }
    .header { background: linear-gradient(135deg, #667eea 0%, #764ba2 100%); color: white; padding: 30px; text-align: center; border-radius: 8px 8px 0 0; }
    .content { background: #f9f9f9; padding: 30px; border-radius: 0 0 8px 8px; }
    .details { background: white; padding: 20px; border-radius: 8px; margin: 20px 0; }
    .details table { width: 100%; border-collapse: collapse; }
    .details td { padding: 8px 0; border-bottom: 1px solid #eee; }
    .details td:first-child { font-weight: bold; color: #666; }
    .btn { display: inline-block; background: #667eea; color: white; padding: 14px 28px; text-decoration: none; border-radius: 6px; margin: 20px 0; font-weight: 600; }
    .btn:hover { background: #5a6fd6; }
    .footer { text-align: center; margin-top: 20px; color: #666; font-size: 12px; }
    .steps { background: white; padding: 20px; border-radius: 8px; margin: 20px 0; }
    .steps ol { margin: 0; padding-left: 20px; }
    .steps li { margin: 10px 0; }
    .link-fallback { font-size: 12px; color: #666; word-break: break-all; margin-top: 20px; padding: 15px; background: #eee; border-radius: 4px; }
  </style>
</head>
<body>
  <div class="header">
    <h1>Welcome to Yaimbo!</h1>
    <p>Your license is ready</p>
  </div>
  <div class="content">
    <p>Hi $customerName,</p>
    <p>Thank you for choosing Yaimbo! Your license is ready and waiting for you in your dashboard.</p>

    <div class="details">
      <table>
        <tr>
          <td>Plan</td>
          <td>$tierDisplay</td>
        </tr>
        <tr>
          <td>Billing</td>
          <td>${_formatLicenseType(licenseType)}</td>
        </tr>
        <tr>
          <td>Max Domains</td>
          <td>$domainsDisplay</td>
        </tr>
        <tr>
          <td>Expires</td>
          <td>${_formatDate(expiresAt)}</td>
        </tr>
      </table>
    </div>

    <p style="text-align: center;">
      <a href="$dashboardUrl" class="btn">View License in Dashboard</a>
    </p>

    <div class="steps">
      <h3>How to Activate</h3>
      <ol>
        <li>Log in to your Yaimbo portal dashboard</li>
        <li>Copy your license key from the dashboard</li>
        <li>Open your Yaimbo admin instance</li>
        <li>Go to Settings → License and paste your key</li>
      </ol>
    </div>

    <div class="link-fallback">
      <strong>Can't click the button?</strong> Copy and paste this link into your browser:<br>
      $dashboardUrl
    </div>

    <p>If you have any questions, please contact our support team.</p>
  </div>
  <div class="footer">
    <p>&copy; ${DateTime.now().year} Yaimbo. All rights reserved.</p>
    <p>This email was sent to you because you purchased a Yaimbo license.</p>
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
1. Log in to your Yaimbo portal dashboard
2. Copy your license key from the dashboard
3. Open your Yaimbo admin instance
4. Go to Settings → License and paste your key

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
    if (devMode || smtpConfig == null) {
      // Development mode - print to console
      print('═' * 60);
      print('EMAIL (Dev Mode)');
      print('═' * 60);
      print('To: $to');
      print('Subject: $subject');
      print('─' * 60);
      print(textBody);
      print('═' * 60);
      return true;
    }

    try {
      // Production mode - send via SMTP using SmtpSession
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

    return '''
From: $fromHeader
To: $to
Subject: $subject
MIME-Version: 1.0
Content-Type: multipart/alternative; boundary="$boundary"

--$boundary
Content-Type: text/plain; charset="UTF-8"
Content-Transfer-Encoding: 7bit

$textBody

--$boundary
Content-Type: text/html; charset="UTF-8"
Content-Transfer-Encoding: 7bit

$htmlBody

--$boundary--
''';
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
