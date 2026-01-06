import 'package:flutter/material.dart';

import '../widgets/public_layout.dart';

class FeaturesScreen extends StatelessWidget {
  const FeaturesScreen({super.key});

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
              color: theme.colorScheme.primary,
              child: Column(
                children: [
                  Text(
                    'Features',
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Everything you need for modern traffic management',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: Colors.white.withOpacity(0.9),
                    ),
                  ),
                ],
              ),
            ),
            // Feature sections
            _buildFeatureSection(
              context,
              title: 'Multi-Tenant Architecture',
              description:
                  'Serve unlimited customers from a single Yaimbo deployment. Each tenant gets isolated configuration, routes, and metrics while sharing the same high-performance proxy infrastructure.',
              features: [
                'Complete tenant isolation',
                'Per-tenant quotas and limits',
                'Independent route configuration',
                'Separate metrics and logging',
                'API key authentication',
              ],
              icon: Icons.dns,
              reversed: false,
            ),
            _buildFeatureSection(
              context,
              title: 'OWASP WAF Protection',
              description:
                  'Built-in Web Application Firewall with OWASP Core Rule Set integration. Protect your applications from common attacks with customizable rules and anomaly scoring.',
              features: [
                'OWASP CRS 4.x support',
                'Paranoia levels 1-4',
                'Custom rule exclusions',
                'Per-path whitelisting',
                'Real-time block logging',
              ],
              icon: Icons.security,
              reversed: true,
            ),
            _buildFeatureSection(
              context,
              title: 'Intelligent Load Balancing',
              description:
                  'Distribute traffic across your backends with weighted round-robin and automatic health checking. Failed upstreams are detected and traffic is seamlessly rerouted.',
              features: [
                'Weighted round-robin',
                'Active health checks',
                'Automatic failover',
                'Connection pooling',
                'WebSocket support',
              ],
              icon: Icons.speed,
              reversed: false,
            ),
            _buildFeatureSection(
              context,
              title: 'Real-Time Analytics',
              description:
                  'Monitor your traffic with live dashboards showing request rates, latency percentiles, error rates, and more. Drill down into per-tenant and per-route metrics.',
              features: [
                'Live streaming metrics',
                'Request rate tracking',
                'Latency percentiles',
                'Error categorization',
                'Historical trends',
              ],
              icon: Icons.analytics,
              reversed: true,
            ),
            _buildFeatureSection(
              context,
              title: 'TLS Certificate Management',
              description:
                  'Automatic TLS certificate provisioning with Let\'s Encrypt, or upload your own certificates. Supports SNI for multi-domain hosting.',
              features: [
                'Automatic Let\'s Encrypt',
                'Custom certificate upload',
                'SNI support',
                'Certificate expiry alerts',
                'Automatic renewal',
              ],
              icon: Icons.lock,
              reversed: false,
            ),
            _buildFeatureSection(
              context,
              title: 'DoS & Bot Protection',
              description:
                  'Protect your services from denial-of-service attacks and malicious bots. Rate limiting, burst detection, and signature-based bot blocking.',
              features: [
                'Per-IP rate limiting',
                'Burst detection',
                'Bot signature matching',
                'Adaptive blocking',
                'IP whitelisting',
              ],
              icon: Icons.shield,
              reversed: true,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeatureSection(
    BuildContext context, {
    required String title,
    required String description,
    required List<String> features,
    required IconData icon,
    required bool reversed,
  }) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 800;

    final content = [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 48, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Text(
              title,
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              description,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurface.withOpacity(0.7),
              ),
            ),
            const SizedBox(height: 24),
            ...features.map(
              (f) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Icon(
                      Icons.check_circle,
                      size: 20,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: Text(f)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      if (isWide) const SizedBox(width: 80),
      if (isWide)
        Expanded(
          child: Container(
            height: 300,
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Center(
              child: Icon(
                icon,
                size: 120,
                color: theme.colorScheme.primary.withOpacity(0.3),
              ),
            ),
          ),
        ),
    ];

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: isWide ? 80 : 24,
        vertical: 60,
      ),
      child: isWide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: reversed ? content.reversed.toList() : content,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [content.first],
            ),
    );
  }
}
