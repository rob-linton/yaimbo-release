import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../widgets/public_layout.dart';

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 800;

    return PublicLayout(
      child: SingleChildScrollView(
        child: Column(
          children: [
            // Hero Section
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
                    'About Yaimbo',
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Enterprise security for everyone.',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: Colors.white.withAlpha(230),
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),

            // The Problem & Mission Section
            _buildMissionSection(context, isWide),

            // Technology Section
            _buildTechnologySection(context, isWide),

            // CTA Section
            _buildCtaSection(context, isWide),
          ],
        ),
      ),
    );
  }

  Widget _buildMissionSection(BuildContext context, bool isWide) {
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: isWide ? 80 : 24,
        vertical: 60,
      ),
      child: Column(
        children: [
          Container(
            constraints: const BoxConstraints(maxWidth: 800),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'The Problem',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'Every day, businesses of all sizes face increasingly sophisticated cyber attacks. SQL injection, cross-site scripting, credential stuffing, DDoS attacks—the threats are relentless and evolving.',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: theme.colorScheme.onSurface.withAlpha(200),
                    height: 1.7,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'The solution has traditionally been enterprise Web Application Firewalls. But here\'s the problem: they\'re either prohibitively expensive, painfully slow, or so complex that only large organizations with dedicated security teams can effectively deploy them.',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: theme.colorScheme.onSurface.withAlpha(200),
                    height: 1.7,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Small and medium businesses—the backbone of our economy—are left exposed. They face the same threats as Fortune 500 companies but without access to the same defenses.',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: theme.colorScheme.onSurface.withAlpha(200),
                    height: 1.7,
                  ),
                ),
                const SizedBox(height: 24),
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withAlpha(15),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: theme.colorScheme.primary.withAlpha(50),
                    ),
                  ),
                  child: Text(
                    '"Everyone deserves access to military-grade security. Not just those who can afford six-figure contracts."',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontStyle: FontStyle.italic,
                      color: theme.colorScheme.primary,
                      height: 1.6,
                    ),
                  ),
                ),
                const SizedBox(height: 40),
                Text(
                  'Our Mission',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'Yaimbo was built with a singular mission: democratize web application security. We believe that improving the world\'s security posture isn\'t just about building better tools—it\'s about making those tools accessible.',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: theme.colorScheme.onSurface.withAlpha(200),
                    height: 1.7,
                  ),
                ),
                const SizedBox(height: 24),
                _buildMissionPoint(
                  context,
                  icon: Icons.speed,
                  title: 'Blazingly Fast',
                  description: 'Written in Rust for maximum performance with minimal latency.',
                ),
                const SizedBox(height: 12),
                _buildMissionPoint(
                  context,
                  icon: Icons.attach_money,
                  title: 'Genuinely Affordable',
                  description: 'Simple per-domain pricing with no hidden fees or enterprise minimums.',
                ),
                const SizedBox(height: 12),
                _buildMissionPoint(
                  context,
                  icon: Icons.terminal,
                  title: 'Refreshingly Simple',
                  description: 'Deploy in minutes with Docker, not months with consultants.',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTechnologySection(BuildContext context, bool isWide) {
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: isWide ? 80 : 24,
        vertical: 60,
      ),
      color: theme.colorScheme.surfaceContainerHighest,
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 800),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Built Different',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'Yaimbo isn\'t just another WAF wrapper. It\'s a ground-up reimagining of what web application security can be when built with modern tools and a clear focus on performance.',
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurface.withAlpha(200),
                  height: 1.7,
                ),
              ),
              const SizedBox(height: 32),
              _buildTechCard(
                context,
                icon: Icons.memory,
                title: 'Rust Core',
                description: 'The reverse proxy is written in Rust, delivering memory safety and performance that interpreted languages simply cannot match.',
              ),
              const SizedBox(height: 16),
              _buildTechCard(
                context,
                icon: Icons.shield,
                title: 'OWASP CRS Integration',
                description: 'Full OWASP Core Rule Set support with configurable paranoia levels and performance-optimized rule execution.',
              ),
              const SizedBox(height: 16),
              _buildTechCard(
                context,
                icon: Icons.hub,
                title: 'Multi-Tenant Architecture',
                description: 'Designed from day one for agencies and MSPs managing multiple client domains from a single deployment.',
              ),
              const SizedBox(height: 16),
              _buildTechCard(
                context,
                icon: Icons.auto_mode,
                title: 'Self-Hosted Freedom',
                description: 'Your infrastructure, your data, your control. No traffic routed through third-party servers.',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTechCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String description,
  }) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: theme.colorScheme.outlineVariant,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withAlpha(25),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: theme.colorScheme.primary, size: 24),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurface.withAlpha(180),
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCtaSection(BuildContext context, bool isWide) {
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: isWide ? 80 : 24,
        vertical: 60,
      ),
      child: Column(
        children: [
          Text(
            'Join the Mission',
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Text(
            'Help us improve the world\'s security posture, one domain at a time.',
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.onSurface.withAlpha(180),
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 32),
          Wrap(
            spacing: 16,
            runSpacing: 16,
            alignment: WrapAlignment.center,
            children: [
              ElevatedButton(
                onPressed: () => launchUrl(Uri.parse('https://github.com/rob-linton/yaimbo-release')),
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
                ),
                child: const Text('Get Started Free'),
              ),
              OutlinedButton.icon(
                onPressed: () => launchUrl(Uri.parse('https://github.com/rob-linton/yaimbo-release')),
                icon: const Icon(Icons.code, size: 18),
                label: const Text('View on GitHub'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMissionPoint(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String description,
  }) {
    final theme = Theme.of(context);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: theme.colorScheme.primary.withAlpha(25),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, color: theme.colorScheme.primary, size: 20),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                description,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurface.withAlpha(180),
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
