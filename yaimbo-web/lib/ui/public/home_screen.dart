import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../widgets/public_layout.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return PublicLayout(
      child: SingleChildScrollView(
        child: Column(
          children: [
            // Hero Section
            _buildHeroSection(context),
            // Dashboard Hero
            _buildDashboardHero(context),
            // Built with Rust
            _buildRustSection(context),
            // Features Overview
            _buildFeaturesOverview(context),
            // CTA Section
            _buildCtaSection(context),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroSection(BuildContext context) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 800;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: isWide ? 80 : 24,
        vertical: isWide ? 120 : 60,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            theme.colorScheme.primary,
            theme.colorScheme.primary.withOpacity(0.8),
          ],
        ),
      ),
      child: Column(
        children: [
          Text(
            'Intelligent Web Application Firewall',
            style: theme.textTheme.displaySmall?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          Text(
            'WAF protection, multi-tenant load balancing, and real-time metrics.\nAll in one powerful platform.',
            style: theme.textTheme.titleLarge?.copyWith(
              color: Colors.white.withOpacity(0.9),
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 48),
          Wrap(
            spacing: 16,
            runSpacing: 16,
            alignment: WrapAlignment.center,
            children: [
              ElevatedButton(
                onPressed: () => context.go('/pricing'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: theme.colorScheme.primary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 32,
                    vertical: 20,
                  ),
                ),
                child: const Text(
                  'Get Started',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
              OutlinedButton(
                onPressed: () => context.go('/docs'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 32,
                    vertical: 20,
                  ),
                ),
                child: const Text(
                  'Documentation',
                  style: TextStyle(fontSize: 18),
                ),
              ),
              OutlinedButton(
                onPressed: () => context.go('/agencies'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 32,
                    vertical: 20,
                  ),
                ),
                child: const Text(
                  'Agencies',
                  style: TextStyle(fontSize: 18),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDashboardHero(BuildContext context) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 800;
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: isWide ? 80 : 24,
        vertical: isWide ? 60 : 40,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [const Color(0xFF1E3A5F), const Color(0xFF0D2137)]
              : [const Color(0xFF4A90D9), const Color(0xFF2E5A8C)],
        ),
      ),
      child: Column(
        children: [
          // Title row
          if (isWide)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white.withAlpha(30),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(Icons.dashboard, color: Colors.white, size: 32),
                ),
                const SizedBox(width: 20),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Real-Time Dashboard',
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      'Beautiful, flowing charts with instant updates',
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: Colors.white.withAlpha(200),
                      ),
                    ),
                  ],
                ),
              ],
            )
          else
            Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white.withAlpha(30),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(Icons.dashboard, color: Colors.white, size: 32),
                ),
                const SizedBox(height: 16),
                Text(
                  'Real-Time Dashboard',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'Beautiful, flowing charts with instant updates',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: Colors.white.withAlpha(200),
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          const SizedBox(height: 32),
          // Feature highlights
          Wrap(
            spacing: 16,
            runSpacing: 12,
            alignment: WrapAlignment.center,
            children: [
              _buildDashboardFeature(context, Icons.speed, 'Live RPS & Latency'),
              _buildDashboardFeature(context, Icons.trending_up, 'Flowing Charts'),
              _buildDashboardFeature(context, Icons.hub, 'Multi-Instance'),
              _buildDashboardFeature(context, Icons.access_time, 'Sub-Second Updates'),
            ],
          ),
          const SizedBox(height: 32),
          // Dashboard screenshot
          Container(
            constraints: BoxConstraints(maxWidth: isWide ? 1200 : double.infinity),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white.withAlpha(30), width: 2),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withAlpha(50),
                  blurRadius: 20,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset(
                'assets/images/Dashboard.png',
                fit: BoxFit.contain,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDashboardFeature(BuildContext context, IconData icon, String label) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withAlpha(20),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withAlpha(40)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 18),
          const SizedBox(width: 8),
          Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRustSection(BuildContext context) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 800;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: isWide ? 80 : 24,
        vertical: 60,
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFDEA584).withAlpha(25),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Image.asset(
                  'assets/images/rust-logo.png',
                  width: 48,
                  height: 48,
                  color: const Color(0xFFDEA584),
                  colorBlendMode: BlendMode.srcIn,
                ),
              ),
              const SizedBox(width: 20),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Built with Rust',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    'High-performance WAF engineered for extreme throughput',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurface.withAlpha(180),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 40),
          if (isWide)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _buildRustFeatureCard(
                      context,
                      icon: Icons.speed,
                      title: 'Zero-Copy Parsing',
                      description: 'Request data is analyzed in-place without memory allocation overhead. '
                          'No unnecessary copies means maximum throughput.',
                    ),
                  ),
                  const SizedBox(width: 24),
                  Expanded(
                    child: _buildRustFeatureCard(
                      context,
                      icon: Icons.timer_off,
                      title: 'No GC Pauses',
                      description: 'Rust\'s ownership model eliminates garbage collection. '
                          'Consistent sub-millisecond latency with no surprise pauses.',
                    ),
                  ),
                  const SizedBox(width: 24),
                  Expanded(
                    child: _buildRustFeatureCard(
                      context,
                      icon: Icons.security,
                      title: 'Memory Safety',
                      description: 'Compile-time guarantees prevent buffer overflows and memory corruption. '
                          'Security built into the language itself.',
                    ),
                  ),
                  const SizedBox(width: 24),
                  Expanded(
                    child: _buildRustFeatureCard(
                      context,
                      icon: Icons.lock,
                      title: 'Lock-Free Design',
                      description: 'Atomic operations and lock-free data structures eliminate contention. '
                          '40K+ RPS with <500ns overhead.',
                    ),
                  ),
                ],
              ),
            )
          else
            Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _buildRustFeatureCard(
                        context,
                        icon: Icons.speed,
                        title: 'Zero-Copy',
                        description: 'Request data analyzed in-place without memory allocation.',
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: _buildRustFeatureCard(
                        context,
                        icon: Icons.timer_off,
                        title: 'No GC Pauses',
                        description: 'Consistent latency with no garbage collection.',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: _buildRustFeatureCard(
                        context,
                        icon: Icons.security,
                        title: 'Memory Safe',
                        description: 'Compile-time guarantees prevent vulnerabilities.',
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: _buildRustFeatureCard(
                        context,
                        icon: Icons.lock,
                        title: 'Lock-Free',
                        description: 'Atomic operations eliminate contention.',
                      ),
                    ),
                  ],
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildRustFeatureCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String description,
  }) {
    final theme = Theme.of(context);
    const rustColor = Color(0xFFDEA584);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: rustColor.withAlpha(50)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: rustColor.withAlpha(25),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: rustColor, size: 24),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            description,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface.withAlpha(180),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFeaturesOverview(BuildContext context) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 800;

    final features = [
      _FeatureItem(
        icon: Icons.dns,
        title: 'Multi-Tenant',
        description:
            'Serve multiple customers from a single deployment with complete isolation.',
      ),
      _FeatureItem(
        icon: Icons.security,
        title: 'WAF Protection',
        description:
            'OWASP CRS integration with customizable rules and anomaly scoring.',
      ),
      _FeatureItem(
        icon: Icons.speed,
        title: 'Load Balancing',
        description:
            'Weighted round-robin with health checks and automatic failover.',
      ),
      _FeatureItem(
        icon: Icons.analytics,
        title: 'Real-Time Metrics',
        description:
            'Live dashboards with request rates, latency, and error tracking.',
      ),
      _FeatureItem(
        icon: Icons.lock,
        title: 'TLS Management',
        description:
            'Automatic Let\'s Encrypt certificates or upload your own.',
      ),
      _FeatureItem(
        icon: Icons.shield,
        title: 'DoS Protection',
        description: 'Rate limiting and burst detection with adaptive blocking.',
      ),
      _FeatureItem(
        icon: Icons.psychology,
        title: 'AI Assistant',
        description:
            'Intelligent security recommendations powered by AI. (Professional+)',
      ),
    ];

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: isWide ? 80 : 24,
        vertical: 80,
      ),
      child: Column(
        children: [
          Text(
            'Everything You Need',
            style: theme.textTheme.headlineLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Text(
            'A complete WAF solution built for modern infrastructure',
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.onSurface.withOpacity(0.7),
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 48),
          Wrap(
            spacing: 24,
            runSpacing: 24,
            alignment: WrapAlignment.center,
            children: features
                .map((f) => _buildFeatureCard(context, f, isWide))
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildFeatureCard(
    BuildContext context,
    _FeatureItem feature,
    bool isWide,
  ) {
    final theme = Theme.of(context);
    return Container(
      width: isWide ? 350 : double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withOpacity(0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(feature.icon, size: 40, color: theme.colorScheme.primary),
          const SizedBox(height: 16),
          Text(
            feature.title,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            feature.description,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface.withOpacity(0.7),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCtaSection(BuildContext context) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 800;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: isWide ? 80 : 24,
        vertical: 80,
      ),
      color: theme.colorScheme.surfaceContainerHighest,
      child: Column(
        children: [
          Text(
            'Ready to Get Started?',
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Text(
            'Get started for free today. No credit card required.',
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.onSurface.withOpacity(0.7),
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 32),
          ElevatedButton(
            onPressed: () => context.go('/register'),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 20),
            ),
            child: const Text(
              'Get Started Free',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }
}

class _FeatureItem {
  final IconData icon;
  final String title;
  final String description;

  _FeatureItem({
    required this.icon,
    required this.title,
    required this.description,
  });
}
