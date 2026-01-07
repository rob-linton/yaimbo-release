import 'package:flutter/material.dart';
import '../widgets/public_layout.dart';

class TermsScreen extends StatelessWidget {
  const TermsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 800;

    return PublicLayout(
      child: SingleChildScrollView(
        child: Column(
          children: [
            // Header
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 80 : 24,
                vertical: 40,
              ),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    theme.colorScheme.primary,
                    theme.colorScheme.primary.withAlpha(200),
                  ],
                ),
              ),
              child: Column(
                children: [
                  Text(
                    'Terms of Service',
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Last updated: January 2026',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: Colors.white.withAlpha(200),
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),

            // Content
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 80 : 24,
                vertical: 40,
              ),
              child: Container(
                constraints: const BoxConstraints(maxWidth: 800),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSection(
                      context,
                      title: '1. Agreement to Terms',
                      content: '''
By accessing or using Yaimbo's services, you agree to be bound by these Terms of Service ("Terms"). If you disagree with any part of the terms, you may not access the service.

These Terms apply to all visitors, users, and others who access or use the Service.''',
                    ),

                    _buildSection(
                      context,
                      title: '2. Description of Service',
                      content: '''
Yaimbo provides a web application firewall (WAF) and reverse proxy service that helps protect web applications from common security threats. The service includes:
• Multi-tenant reverse proxy with domain-based routing
• OWASP Core Rule Set (CRS) based web application firewall
• DDoS and rate limiting protection
• Bot detection and blocking
• Real-time metrics and monitoring
• TLS/SSL certificate management

The service is provided "as is" and may be updated, modified, or discontinued at any time.''',
                    ),

                    _buildSection(
                      context,
                      title: '3. User Accounts',
                      content: '''
When you create an account with us, you must provide accurate, complete, and current information. Failure to do so constitutes a breach of the Terms.

You are responsible for:
• Maintaining the security of your account credentials
• All activities that occur under your account
• Notifying us immediately of any unauthorized use

We reserve the right to refuse service, terminate accounts, or remove content at our sole discretion.''',
                    ),

                    _buildSection(
                      context,
                      title: '4. Acceptable Use',
                      content: '''
You agree not to use the Service to:
• Violate any laws or regulations
• Infringe upon the rights of others
• Transmit malware, viruses, or malicious code
• Attempt to gain unauthorized access to any systems
• Interfere with or disrupt the Service
• Use the Service to attack or harm other systems
• Circumvent security measures or rate limits

Violation of these terms may result in immediate termination of your account.''',
                    ),

                    _buildSection(
                      context,
                      title: '5. Service Level and Availability',
                      content: '''
While we strive for high availability, we do not guarantee uninterrupted access to the Service. The Service may be temporarily unavailable due to:
• Scheduled maintenance (we will provide advance notice when possible)
• Unscheduled maintenance for critical security updates
• Factors outside our control (network issues, third-party services)

For self-hosted deployments, availability is your responsibility.''',
                    ),

                    _buildSection(
                      context,
                      title: '6. Pricing and Payment',
                      content: '''
**Free Tier**
The free tier is provided at no cost with limited features and domains. We reserve the right to modify free tier limitations.

**Paid Plans**
Paid plans are billed monthly or annually as specified at time of purchase. Prices are subject to change with 30 days notice.
• Payment is due at the start of each billing period
• Refunds are provided on a case-by-case basis
• Failure to pay may result in service suspension

**Enterprise Plans**
Enterprise pricing is negotiated individually. Custom terms may apply.''',
                    ),

                    _buildSection(
                      context,
                      title: '7. Intellectual Property',
                      content: '''
The Service and its original content, features, and functionality are owned by Yaimbo and are protected by international copyright, trademark, and other intellectual property laws.

**Open Source Components**
Yaimbo includes open source components licensed under their respective licenses (OWASP CRS, various Rust crates, Flutter packages). Attribution and license information is available upon request.

**Your Content**
You retain ownership of any content you configure through the Service (domain configurations, routes, rules). We claim no intellectual property rights over your configurations.''',
                    ),

                    _buildSection(
                      context,
                      title: '8. Limitation of Liability',
                      content: '''
To the maximum extent permitted by law, Yaimbo shall not be liable for any indirect, incidental, special, consequential, or punitive damages, including but not limited to:
• Loss of profits, data, or business opportunities
• Security breaches that bypass the WAF
• Service interruptions or downtime
• Errors or inaccuracies in the Service

Our total liability shall not exceed the amount you paid us in the 12 months preceding the claim.

**Security Disclaimer**
While Yaimbo provides security features, no security solution is 100% effective. The Service should be part of a comprehensive security strategy, not your only defense.''',
                    ),

                    _buildSection(
                      context,
                      title: '9. Indemnification',
                      content: '''
You agree to indemnify and hold harmless Yaimbo and its officers, directors, employees, and agents from any claims, damages, losses, or expenses arising from:
• Your use of the Service
• Your violation of these Terms
• Your violation of any rights of another party
• Content you transmit through the Service''',
                    ),

                    _buildSection(
                      context,
                      title: '10. Termination',
                      content: '''
We may terminate or suspend your account immediately, without prior notice, for any reason, including breach of these Terms.

Upon termination:
• Your right to use the Service will immediately cease
• You may export your configuration data before termination
• We may delete your data after a reasonable retention period

You may terminate your account at any time through the account settings.''',
                    ),

                    _buildSection(
                      context,
                      title: '11. Changes to Terms',
                      content: '''
We reserve the right to modify these Terms at any time. We will notify users of significant changes via:
• Email to the address associated with your account
• Notice on our website

Continued use of the Service after changes constitutes acceptance of the new Terms.''',
                    ),

                    _buildSection(
                      context,
                      title: '12. Governing Law',
                      content: '''
These Terms shall be governed by and construed in accordance with the laws of the place where the operator is established, without regard to its conflict of law provisions.

Any disputes arising from these Terms or the Service shall be resolved in the courts of the place where the operator is established.''',
                    ),

                    _buildSection(
                      context,
                      title: '13. Contact Us',
                      content: '''
If you have questions about these Terms of Service, please contact us:
• Email: legal@yaimbo.example.com
• GitHub: github.com/rob-linton/yaimbo-release''',
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSection(BuildContext context, {required String title, required String content}) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            content.trim(),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface.withAlpha(200),
              height: 1.7,
            ),
          ),
        ],
      ),
    );
  }
}
