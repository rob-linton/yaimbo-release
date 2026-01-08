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

  /// Send license key to customer
  Future<bool> sendLicenseEmail({
    required String toEmail,
    required String customerName,
    required String licenseKey,
    required String licenseType,
    required int maxDomains,
    required DateTime expiresAt,
    String? tier,
  }) async {
    final subject = 'Your Yaimbo License Key';
    final htmlBody = _buildLicenseEmailHtml(
      customerName: customerName,
      licenseKey: licenseKey,
      licenseType: licenseType,
      maxDomains: maxDomains,
      expiresAt: expiresAt,
      tier: tier,
    );
    final textBody = _buildLicenseEmailText(
      customerName: customerName,
      licenseKey: licenseKey,
      licenseType: licenseType,
      maxDomains: maxDomains,
      expiresAt: expiresAt,
      tier: tier,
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

  String _buildLicenseEmailHtml({
    required String customerName,
    required String licenseKey,
    required String licenseType,
    required int maxDomains,
    required DateTime expiresAt,
    String? tier,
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
    .license-box { background: #1a1a2e; color: #4ade80; padding: 20px; border-radius: 8px; font-family: 'Courier New', monospace; word-break: break-all; margin: 20px 0; font-size: 11px; }
    .details { background: white; padding: 20px; border-radius: 8px; margin: 20px 0; }
    .details table { width: 100%; border-collapse: collapse; }
    .details td { padding: 8px 0; border-bottom: 1px solid #eee; }
    .details td:first-child { font-weight: bold; color: #666; }
    .footer { text-align: center; margin-top: 20px; color: #666; font-size: 12px; }
    .steps { background: white; padding: 20px; border-radius: 8px; margin: 20px 0; }
    .steps ol { margin: 0; padding-left: 20px; }
    .steps li { margin: 10px 0; }
  </style>
</head>
<body>
  <div class="header">
    <h1>Welcome to Yaimbo!</h1>
    <p>Your license key is ready</p>
  </div>
  <div class="content">
    <p>Hi $customerName,</p>
    <p>Thank you for purchasing Yaimbo! Here's your license key:</p>

    <div class="license-box">$licenseKey</div>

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

    <div class="steps">
      <h3>How to Activate</h3>
      <ol>
        <li>Open your Yaimbo admin dashboard</li>
        <li>Go to Settings → License</li>
        <li>Paste your license key and click "Activate"</li>
      </ol>
      <p><em>Alternatively, you can enter just your license ID in the admin dashboard and it will automatically fetch the full key.</em></p>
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

  String _buildLicenseEmailText({
    required String customerName,
    required String licenseKey,
    required String licenseType,
    required int maxDomains,
    required DateTime expiresAt,
    String? tier,
  }) {
    final tierDisplay = _formatTier(tier);
    final domainsDisplay = maxDomains == 0 || maxDomains == -1 ? 'Unlimited' : '$maxDomains';
    return '''
Welcome to Yaimbo!

Hi $customerName,

Thank you for purchasing Yaimbo! Here's your license key:

$licenseKey

License Details:
- Plan: $tierDisplay
- Billing: ${_formatLicenseType(licenseType)}
- Max Domains: $domainsDisplay
- Expires: ${_formatDate(expiresAt)}

How to Activate:
1. Open your Yaimbo admin dashboard
2. Go to Settings → License
3. Paste your license key and click "Activate"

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
      // Production mode - send via SMTP
      final socket = await _connectSmtp();
      if (socket == null) return false;

      await _smtpCommand(socket, null); // Read greeting
      await _smtpCommand(socket, 'EHLO ${smtpConfig!.host}');

      if (smtpConfig!.useTls) {
        await _smtpCommand(socket, 'STARTTLS');
        // Upgrade to TLS would happen here
      }

      if (smtpConfig!.username != null) {
        await _smtpCommand(socket, 'AUTH LOGIN');
        await _smtpCommand(socket, base64Encode(utf8.encode(smtpConfig!.username!)));
        await _smtpCommand(socket, base64Encode(utf8.encode(smtpConfig!.password ?? '')));
      }

      await _smtpCommand(socket, 'MAIL FROM:<${smtpConfig!.fromEmail}>');
      await _smtpCommand(socket, 'RCPT TO:<$to>');
      await _smtpCommand(socket, 'DATA');

      final message = _buildMimeMessage(
        from: smtpConfig!.fromEmail,
        fromName: smtpConfig!.fromName,
        to: to,
        subject: subject,
        htmlBody: htmlBody,
        textBody: textBody,
      );

      socket.write(message);
      socket.write('\r\n.\r\n');
      await _readResponse(socket);

      await _smtpCommand(socket, 'QUIT');
      await socket.close();

      return true;
    } catch (e) {
      print('Email send error: $e');
      return false;
    }
  }

  Future<Socket?> _connectSmtp() async {
    try {
      if (smtpConfig!.useSsl) {
        return await SecureSocket.connect(
          smtpConfig!.host,
          smtpConfig!.port,
          timeout: const Duration(seconds: 30),
        );
      } else {
        return await Socket.connect(
          smtpConfig!.host,
          smtpConfig!.port,
          timeout: const Duration(seconds: 30),
        );
      }
    } catch (e) {
      print('SMTP connection error: $e');
      return null;
    }
  }

  Future<String> _smtpCommand(Socket socket, String? command) async {
    if (command != null) {
      socket.write('$command\r\n');
    }
    return await _readResponse(socket);
  }

  Future<String> _readResponse(Socket socket) async {
    final completer = Completer<String>();
    final buffer = <int>[];

    late StreamSubscription<List<int>> subscription;
    subscription = socket.listen(
      (data) {
        buffer.addAll(data);
        final str = utf8.decode(buffer, allowMalformed: true);
        if (str.contains('\r\n')) {
          subscription.cancel();
          completer.complete(str);
        }
      },
      onError: (e) {
        subscription.cancel();
        completer.completeError(e);
      },
      onDone: () {
        if (!completer.isCompleted) {
          completer.complete(utf8.decode(buffer, allowMalformed: true));
        }
      },
    );

    return completer.future.timeout(
      const Duration(seconds: 30),
      onTimeout: () {
        subscription.cancel();
        return utf8.decode(buffer, allowMalformed: true);
      },
    );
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
