import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../widgets/public_layout.dart';

class ContactScreen extends StatelessWidget {
  const ContactScreen({super.key});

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
                vertical: 60,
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
                    'Contact Us',
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'We\'d love to hear from you.',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: Colors.white.withAlpha(230),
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
                vertical: 60,
              ),
              child: Center(
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 800),
                  child: isWide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: _buildContactInfo(context)),
                            const SizedBox(width: 48),
                            Expanded(child: _buildSupportOptions(context)),
                          ],
                        )
                      : Column(
                          children: [
                            _buildContactInfo(context),
                            const SizedBox(height: 48),
                            _buildSupportOptions(context),
                          ],
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContactInfo(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Get in Touch',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 24),
        _buildContactItem(
          context,
          icon: Icons.email_outlined,
          title: 'Email',
          subtitle: 'support@yaimbo.example.com',
          onTap: () => launchUrl(Uri.parse('mailto:support@yaimbo.example.com')),
        ),
        const SizedBox(height: 16),
        _buildContactItem(
          context,
          icon: Icons.schedule_outlined,
          title: 'Timezone',
          subtitle: 'AEST/AEDT (UTC+10/+11)',
          onTap: null,
        ),
        const SizedBox(height: 16),
        _buildContactItem(
          context,
          icon: Icons.markunread_mailbox_outlined,
          title: 'Location',
          subtitle: 'Australia',
          onTap: null,
        ),
      ],
    );
  }

  Widget _buildSupportOptions(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Support & Feedback',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 24),
        _buildContactItem(
          context,
          icon: Icons.bug_report_outlined,
          title: 'Report an Issue',
          subtitle: 'Open an issue on GitHub',
          onTap: () => launchUrl(Uri.parse('https://github.com/rob-linton/yaimbo-release/issues')),
        ),
        const SizedBox(height: 16),
        _buildContactItem(
          context,
          icon: Icons.question_answer_outlined,
          title: 'Discussions',
          subtitle: 'Join the community on GitHub',
          onTap: () => launchUrl(Uri.parse('https://github.com/rob-linton/yaimbo-release/discussions')),
        ),
        const SizedBox(height: 16),
        _buildContactItem(
          context,
          icon: Icons.code,
          title: 'Documentation',
          subtitle: 'Read the docs',
          onTap: () => launchUrl(Uri.parse('https://github.com/rob-linton/yaimbo-release')),
        ),
      ],
    );
  }

  Widget _buildContactItem(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback? onTap,
  }) {
    final theme = Theme.of(context);
    final isClickable = onTap != null;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.primary.withAlpha(25),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                icon,
                color: theme.colorScheme.primary,
                size: 24,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: isClickable
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurface.withAlpha(180),
                    ),
                  ),
                ],
              ),
            ),
            if (isClickable)
              Icon(
                Icons.arrow_forward_ios,
                size: 16,
                color: theme.colorScheme.onSurface.withAlpha(100),
              ),
          ],
        ),
      ),
    );
  }
}
