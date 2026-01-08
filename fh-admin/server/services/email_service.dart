import 'package:mailer/mailer.dart';
import 'package:mailer/smtp_server.dart';

import '../redis_service.dart';

/// SMTP configuration for sending emails
class SmtpConfig {
  final String host;
  final int port;
  final String? username;
  final String? password;
  final bool ssl;
  final bool ignoreBadCertificate;
  final String fromAddress;
  final String? fromName;

  SmtpConfig({
    required this.host,
    required this.port,
    this.username,
    this.password,
    this.ssl = true,
    this.ignoreBadCertificate = false,
    required this.fromAddress,
    this.fromName,
  });

  factory SmtpConfig.fromMap(Map<String, String> map) {
    return SmtpConfig(
      host: map['host'] ?? 'localhost',
      port: int.tryParse(map['port'] ?? '587') ?? 587,
      username: map['username'],
      password: map['password'],
      ssl: map['ssl'] == 'true',
      ignoreBadCertificate: map['ignore_bad_certificate'] == 'true',
      fromAddress: map['from_address'] ?? 'noreply@yaimbo.example.com',
      fromName: map['from_name'],
    );
  }

  Map<String, String> toMap() => {
        'host': host,
        'port': port.toString(),
        if (username != null) 'username': username!,
        if (password != null) 'password': password!,
        'ssl': ssl.toString(),
        'ignore_bad_certificate': ignoreBadCertificate.toString(),
        'from_address': fromAddress,
        if (fromName != null) 'from_name': fromName!,
      };

  bool get isConfigured => host.isNotEmpty && fromAddress.isNotEmpty;
}

/// Service for sending emails (license expiry notifications)
class EmailService {
  final RedisService redisService;

  EmailService({required this.redisService});

  /// Get SMTP configuration from Redis
  Future<SmtpConfig?> getSmtpConfig() async {
    final config = await redisService.hgetall('fh:config:smtp');
    if (config.isEmpty || config['host'] == null) return null;
    return SmtpConfig.fromMap(config);
  }

  /// Save SMTP configuration to Redis
  Future<void> saveSmtpConfig(SmtpConfig config) async {
    await redisService.del('fh:config:smtp');
    await redisService.hmset('fh:config:smtp', config.toMap());
  }

  /// Test SMTP connection by sending a test email
  Future<bool> testSmtpConnection(String testEmail) async {
    final config = await getSmtpConfig();
    if (config == null || !config.isConfigured) return false;

    try {
      final smtpServer = _createSmtpServer(config);
      final message = Message()
        ..from = Address(config.fromAddress, config.fromName ?? 'Yaimbo')
        ..recipients.add(testEmail)
        ..subject = 'Yaimbo SMTP Test'
        ..text = 'This is a test email from your Yaimbo installation.\n\n'
            'If you received this email, your SMTP settings are configured correctly.';

      await send(message, smtpServer);
      return true;
    } catch (e) {
      return false;
    }
  }

  /// Send license expiry warning email
  Future<bool> sendLicenseExpiryWarning({
    required String recipientEmail,
    required int daysRemaining,
  }) async {
    final config = await getSmtpConfig();
    if (config == null || !config.isConfigured) return false;

    // Check if we've already sent this warning
    final sentKey = 'fh:license:email_sent:$daysRemaining';
    final alreadySent = await redisService.get(sentKey);
    if (alreadySent != null) return true; // Already sent, consider success

    try {
      final smtpServer = _createSmtpServer(config);
      final urgency = daysRemaining <= 3 ? 'URGENT: ' : '';
      final message = Message()
        ..from = Address(config.fromAddress, config.fromName ?? 'Yaimbo')
        ..recipients.add(recipientEmail)
        ..subject = '${urgency}Your Yaimbo license expires in $daysRemaining days'
        ..html = _buildExpiryWarningHtml(daysRemaining)
        ..text = _buildExpiryWarningText(daysRemaining);

      await send(message, smtpServer);

      // Mark as sent
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await redisService.set(sentKey, now.toString());

      return true;
    } catch (e) {
      return false;
    }
  }

  /// Send license expired notification
  Future<bool> sendLicenseExpiredNotification({
    required String recipientEmail,
  }) async {
    final config = await getSmtpConfig();
    if (config == null || !config.isConfigured) return false;

    // Check if we've already sent this
    const sentKey = 'fh:license:email_sent:expired';
    final alreadySent = await redisService.get(sentKey);
    if (alreadySent != null) return true;

    try {
      final smtpServer = _createSmtpServer(config);
      final message = Message()
        ..from = Address(config.fromAddress, config.fromName ?? 'Yaimbo')
        ..recipients.add(recipientEmail)
        ..subject = 'Your Yaimbo license has expired'
        ..html = _buildExpiredHtml()
        ..text = _buildExpiredText();

      await send(message, smtpServer);

      // Mark as sent
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await redisService.set(sentKey, now.toString());

      return true;
    } catch (e) {
      return false;
    }
  }

  /// Clear sent flags (for testing or after license renewal)
  Future<void> clearSentFlags() async {
    for (final days in [14, 7, 3, 1]) {
      await redisService.del('fh:license:email_sent:$days');
    }
    await redisService.del('fh:license:email_sent:expired');
  }

  /// Send tenant invitation email
  ///
  /// Sends an email with a magic link to verify email and set password.
  /// Returns true if sent successfully, false otherwise.
  Future<bool> sendTenantInvitation({
    required String tenantId,
    required String email,
    required String inviteUrl,
    String? companyName,
  }) async {
    final config = await getSmtpConfig();
    if (config == null || !config.isConfigured) return false;

    try {
      final smtpServer = _createSmtpServer(config);
      final message = Message()
        ..from = Address(config.fromAddress, config.fromName ?? 'Yaimbo')
        ..recipients.add(email)
        ..subject = "You've been invited to Yaimbo"
        ..html = _buildInvitationHtml(inviteUrl, companyName)
        ..text = _buildInvitationText(inviteUrl, companyName);

      await send(message, smtpServer);
      return true;
    } catch (e) {
      return false;
    }
  }

  /// Build HTML email for tenant invitation
  String _buildInvitationHtml(String inviteUrl, String? companyName) {
    final greeting = companyName != null && companyName.isNotEmpty
        ? 'Welcome, $companyName!'
        : 'Welcome to Yaimbo!';

    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; color: #333; max-width: 600px; margin: 0 auto; padding: 20px; }
    .header { background: linear-gradient(135deg, #667eea 0%, #764ba2 100%); color: white; padding: 30px; text-align: center; border-radius: 8px 8px 0 0; }
    .content { background: #f9f9f9; padding: 30px; border-radius: 0 0 8px 8px; }
    .btn { display: inline-block; background: #667eea; color: white; padding: 14px 28px; text-decoration: none; border-radius: 6px; font-weight: 600; margin: 20px 0; }
    .btn:hover { background: #5a6fd6; }
    .footer { text-align: center; margin-top: 20px; color: #666; font-size: 12px; }
    .note { background: #e8f4fd; border-left: 4px solid #3b82f6; padding: 15px; margin: 20px 0; border-radius: 0 8px 8px 0; }
    .link-fallback { font-size: 12px; color: #666; word-break: break-all; margin-top: 20px; padding: 15px; background: #eee; border-radius: 4px; }
  </style>
</head>
<body>
  <div class="header">
    <h1>$greeting</h1>
  </div>
  <div class="content">
    <p>You've been set up as a tenant on Yaimbo.</p>
    <p>Click the button below to verify your email address and set your password:</p>
    <p style="text-align: center;">
      <a href="$inviteUrl" class="btn">Get Started</a>
    </p>
    <div class="note">
      <strong>Note:</strong> This link expires in 72 hours. If you didn't expect this invitation, you can safely ignore this email.
    </div>
    <div class="link-fallback">
      <strong>Can't click the button?</strong> Copy and paste this link into your browser:<br>
      $inviteUrl
    </div>
  </div>
  <div class="footer">
    <p>&copy; \${DateTime.now().year} Yaimbo. All rights reserved.</p>
  </div>
</body>
</html>
''';
  }

  /// Build plain text email for tenant invitation
  String _buildInvitationText(String inviteUrl, String? companyName) {
    final greeting = companyName != null && companyName.isNotEmpty
        ? 'Welcome, $companyName!'
        : 'Welcome to Yaimbo!';

    return '''
$greeting

You've been set up as a tenant on Yaimbo.

Click the link below to verify your email address and set your password:

$inviteUrl

This link expires in 72 hours.

If you didn't expect this invitation, you can safely ignore this email.

© \${DateTime.now().year} Yaimbo. All rights reserved.
''';
  }

  /// Create SMTP server from config
  SmtpServer _createSmtpServer(SmtpConfig config) {
    if (config.ssl) {
      return SmtpServer(
        config.host,
        port: config.port,
        username: config.username,
        password: config.password,
        ssl: true,
        ignoreBadCertificate: config.ignoreBadCertificate,
      );
    } else {
      return SmtpServer(
        config.host,
        port: config.port,
        username: config.username,
        password: config.password,
        ssl: false,
        allowInsecure: true,
        ignoreBadCertificate: config.ignoreBadCertificate,
      );
    }
  }

  /// Build HTML email for expiry warning
  String _buildExpiryWarningHtml(int daysRemaining) {
    final urgencyColor = daysRemaining <= 3 ? '#e53e3e' : '#ed8936';
    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; color: #333; max-width: 600px; margin: 0 auto; padding: 20px; }
    .header { background: $urgencyColor; color: white; padding: 30px; text-align: center; border-radius: 8px 8px 0 0; }
    .content { background: #f9f9f9; padding: 30px; border-radius: 0 0 8px 8px; }
    .btn { display: inline-block; background: #667eea; color: white; padding: 14px 28px; text-decoration: none; border-radius: 6px; font-weight: 600; margin: 20px 0; }
    .btn:hover { background: #5a6fd6; }
    .footer { text-align: center; margin-top: 20px; color: #666; font-size: 12px; }
    .link-fallback { font-size: 12px; color: #666; word-break: break-all; margin-top: 20px; padding: 15px; background: #eee; border-radius: 4px; }
  </style>
</head>
<body>
  <div class="header">
    <h1>License Expiring Soon</h1>
    <p style="font-size: 24px; margin: 0;">$daysRemaining day${daysRemaining == 1 ? '' : 's'} remaining</p>
  </div>
  <div class="content">
    <p>Your Yaimbo license is about to expire. To continue using all features without interruption, please renew your license before expiration.</p>
    <p><strong>What happens after expiration:</strong></p>
    <ul>
      <li>14-day grace period: You can still use Yaimbo but cannot add new domains or routes</li>
      <li>After grace period: A header is added to responses indicating license status</li>
      <li>Your sites will continue working - Yaimbo never disrupts your traffic</li>
    </ul>
    <p style="text-align: center; margin-top: 30px;">
      <a href="https://yaimbo.example.com/portal" class="btn">Renew License</a>
    </p>
    <div class="link-fallback">
      <strong>Can't click the button?</strong> Copy and paste this link into your browser:<br>
      https://yaimbo.example.com/portal
    </div>
  </div>
  <div class="footer">
    <p>&copy; \${DateTime.now().year} Yaimbo. All rights reserved.</p>
  </div>
</body>
</html>
''';
  }

  /// Build plain text email for expiry warning
  String _buildExpiryWarningText(int daysRemaining) {
    return '''
LICENSE EXPIRING SOON

Your license expires in $daysRemaining day${daysRemaining == 1 ? '' : 's'}

Your Yaimbo license is about to expire. To continue using all features without interruption, please renew your license before expiration.

What happens after expiration:
- 14-day grace period: You can still use Yaimbo but cannot add new domains or routes
- After grace period: A header is added to responses indicating license status
- Your sites will continue working - Yaimbo never disrupts your traffic

Renew at: https://yaimbo.example.com/portal

© \${DateTime.now().year} Yaimbo. All rights reserved.
''';
  }

  /// Build HTML email for expired notification
  String _buildExpiredHtml() {
    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; color: #333; max-width: 600px; margin: 0 auto; padding: 20px; }
    .header { background: #e53e3e; color: white; padding: 30px; text-align: center; border-radius: 8px 8px 0 0; }
    .content { background: #f9f9f9; padding: 30px; border-radius: 0 0 8px 8px; }
    .btn { display: inline-block; background: #28a745; color: white; padding: 14px 28px; text-decoration: none; border-radius: 6px; font-weight: 600; margin: 20px 0; }
    .btn:hover { background: #218838; }
    .footer { text-align: center; margin-top: 20px; color: #666; font-size: 12px; }
    .link-fallback { font-size: 12px; color: #666; word-break: break-all; margin-top: 20px; padding: 15px; background: #eee; border-radius: 4px; }
  </style>
</head>
<body>
  <div class="header">
    <h1>License Expired</h1>
  </div>
  <div class="content">
    <p>Your Yaimbo license has expired. You are now in the 14-day grace period.</p>
    <p><strong>Current restrictions:</strong></p>
    <ul>
      <li>Cannot add new domains</li>
      <li>Cannot create new routes</li>
      <li>Existing configuration continues to work</li>
    </ul>
    <p><strong>After the grace period:</strong></p>
    <ul>
      <li>An X-Yaimbo-License header will be added to responses</li>
      <li>Your sites will continue working normally</li>
    </ul>
    <p style="text-align: center; margin-top: 30px;">
      <a href="https://yaimbo.example.com/portal" class="btn">Renew Now</a>
    </p>
    <div class="link-fallback">
      <strong>Can't click the button?</strong> Copy and paste this link into your browser:<br>
      https://yaimbo.example.com/portal
    </div>
  </div>
  <div class="footer">
    <p>&copy; \${DateTime.now().year} Yaimbo. All rights reserved.</p>
  </div>
</body>
</html>
''';
  }

  /// Build plain text email for expired notification
  String _buildExpiredText() {
    return '''
LICENSE EXPIRED

Your Yaimbo license has expired. You are now in the 14-day grace period.

Current restrictions:
- Cannot add new domains
- Cannot create new routes
- Existing configuration continues to work

After the grace period:
- An X-Yaimbo-License header will be added to responses
- Your sites will continue working normally

Renew at: https://yaimbo.example.com/portal

© \${DateTime.now().year} Yaimbo. All rights reserved.
''';
  }
}
