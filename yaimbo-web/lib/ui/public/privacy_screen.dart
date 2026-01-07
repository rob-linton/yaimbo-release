import 'package:flutter/material.dart';
import '../widgets/public_layout.dart';

class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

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
                    'Privacy Policy',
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
                      title: 'Overview',
                      content: '''
Yaimbo ("we", "our", or "us") is committed to protecting your privacy. This Privacy Policy explains how we collect, use, disclose, and safeguard your information when you use our web application firewall and reverse proxy service.

We believe in transparency and minimal data collection. We only collect what we need to provide and improve our service.''',
                    ),

                    _buildSection(
                      context,
                      title: 'Information We Collect',
                      content: '''
**Account Information**
When you create an account, we collect:
• Email address
• Password (stored securely using bcrypt hashing)
• Organization name (optional)

**Service Data**
When you use Yaimbo, we process:
• Domain names you configure
• Route configurations
• Request metrics (counts, response codes, latency)

**What We Don't Collect**
We do not collect, store, or log:
• Request bodies or payloads passing through the proxy
• User authentication tokens from your applications
• Personal data of your end users
• IP addresses of requests (unless you enable logging)''',
                    ),

                    _buildSection(
                      context,
                      title: 'How We Use Your Information',
                      content: '''
We use the information we collect to:
• Provide, maintain, and improve our services
• Process your transactions and send related information
• Send technical notices and security alerts
• Respond to your comments, questions, and support requests
• Monitor and analyze usage patterns to improve user experience

We do not sell your personal information to third parties.''',
                    ),

                    _buildSection(
                      context,
                      title: 'Data Storage and Security',
                      content: '''
Your data is stored using industry-standard security practices:
• All data is encrypted in transit using TLS 1.3
• Passwords are hashed using bcrypt with appropriate work factors
• Database access is restricted and audited
• Regular security assessments are performed

For self-hosted deployments, you maintain full control over your data storage and security practices.''',
                    ),

                    _buildSection(
                      context,
                      title: 'Data Retention',
                      content: '''
We retain your account information for as long as your account is active. Metrics data is retained according to your plan:
• Free tier: 24 hours of metrics history
• Professional: 30 days of metrics history
• Enterprise: Configurable retention period

When you delete your account, we remove your personal information within 30 days, except where retention is required by law.''',
                    ),

                    _buildSection(
                      context,
                      title: 'Third-Party Services',
                      content: '''
We may use third-party services that collect information:
• **Payment Processing**: Stripe processes payments. Their privacy policy applies to payment data.
• **Analytics**: We use privacy-respecting analytics to understand service usage. No personal data is shared.

We do not share your information with third parties for their marketing purposes.''',
                    ),

                    _buildSection(
                      context,
                      title: 'Your Rights',
                      content: '''
You have the right to:
• Access the personal information we hold about you
• Correct inaccurate information
• Delete your account and associated data
• Export your configuration data
• Opt out of marketing communications

To exercise these rights, contact us at privacy@yaimbo.example.com.''',
                    ),

                    _buildSection(
                      context,
                      title: 'Cookies',
                      content: '''
We use essential cookies to:
• Keep you signed in to your account
• Remember your preferences

We do not use tracking cookies or third-party advertising cookies.''',
                    ),

                    _buildSection(
                      context,
                      title: 'Changes to This Policy',
                      content: '''
We may update this Privacy Policy from time to time. We will notify you of any changes by posting the new Privacy Policy on this page and updating the "Last updated" date.

Continued use of the service after changes constitutes acceptance of the modified policy.''',
                    ),

                    _buildSection(
                      context,
                      title: 'Contact Us',
                      content: '''
If you have questions about this Privacy Policy, please contact us:
• Email: privacy@yaimbo.example.com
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
