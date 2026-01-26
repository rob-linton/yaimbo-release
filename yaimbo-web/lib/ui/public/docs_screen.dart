import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../widgets/public_layout.dart';

class DocsScreen extends StatelessWidget {
  const DocsScreen({super.key});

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
                    'Documentation',
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Everything you need to know about Yaimbo',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: Colors.white.withAlpha(230),
                    ),
                  ),
                ],
              ),
            ),

            // Security Features Section
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 80 : 24,
                vertical: 60,
              ),
              color: theme.colorScheme.surfaceContainerHighest,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.security, color: theme.colorScheme.primary),
                      const SizedBox(width: 12),
                      Text(
                        'Security Features',
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Enterprise-grade protection built into every request',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurface.withAlpha(180),
                    ),
                  ),
                  const SizedBox(height: 32),
                  if (isWide)
                    Column(
                      children: [
                        IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                child: _buildDocCard(
                                  context,
                                  icon: Icons.shield,
                                  title: 'WAF / OWASP CRS',
                                  description: 'High-performance Web Application Firewall with 4-layer optimization. '
                                      '50K+ RPS with full OWASP CRS coverage.',
                                  highlights: ['4-layer optimization', 'Performance tiers', 'Application presets'],
                                  path: '/docs/waf',
                                ),
                              ),
                              const SizedBox(width: 24),
                              Expanded(
                                child: _buildDocCard(
                                  context,
                                  icon: Icons.flash_on,
                                  title: 'DoS Protection',
                                  description: 'Lock-free rate limiting with adaptive thresholds. '
                                      '<500ns latency at 40K+ RPS.',
                                  highlights: ['Adaptive learning', 'Progressive penalties', 'Distributed detection'],
                                  path: '/docs/dos',
                                ),
                              ),
                              const SizedBox(width: 24),
                              Expanded(
                                child: _buildDocCard(
                                  context,
                                  icon: Icons.smart_toy,
                                  title: 'Bot Protection',
                                  description: 'Signature-based bot detection with 4-tier path matching. '
                                      '<1\u03BCs detection time.',
                                  highlights: ['15+ bot categories', 'Auto-block escalation', 'UA/path whitelists'],
                                  path: '/docs/bot',
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),
                        IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                child: _buildDocCard(
                                  context,
                                  icon: Icons.block,
                                  title: 'IP Blocklists',
                                  description: 'Comprehensive IP blocking with MaxMind GeoIP integration. '
                                      'Block by IP, CIDR, country, or ASN.',
                                  highlights: ['GeoIP database', 'Country/ASN blocking', 'Global whitelist'],
                                  path: '/docs/blocklists',
                                ),
                              ),
                              const SizedBox(width: 24),
                              Expanded(
                                child: _buildDocCard(
                                  context,
                                  icon: Icons.history,
                                  title: 'Audit Logging',
                                  description: 'Complete audit trail of all administrative actions. '
                                      'Track who did what and when.',
                                  highlights: ['Action tracking', 'User attribution', 'Event filtering'],
                                  path: '/docs/audit',
                                ),
                              ),
                              const SizedBox(width: 24),
                              Expanded(
                                child: _buildDocCard(
                                  context,
                                  icon: Icons.cable,
                                  title: 'Connection Management',
                                  description: 'Real-time view of active connections per IP. '
                                      'Monitor, block, and manage client connections.',
                                  highlights: ['Per-IP tracking', 'Session blocking', 'Multi-instance aggregation'],
                                  path: '/docs/connections',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  else
                    Column(
                      children: [
                        _buildDocCard(
                          context,
                          icon: Icons.shield,
                          title: 'WAF / OWASP CRS',
                          description: 'High-performance Web Application Firewall with 4-layer optimization. '
                              '50K+ RPS with full OWASP CRS coverage.',
                          highlights: ['4-layer optimization', 'Performance tiers', 'Application presets'],
                          path: '/docs/waf',
                        ),
                        const SizedBox(height: 16),
                        _buildDocCard(
                          context,
                          icon: Icons.flash_on,
                          title: 'DoS Protection',
                          description: 'Lock-free rate limiting with adaptive thresholds. '
                              '<500ns latency at 40K+ RPS.',
                          highlights: ['Adaptive learning', 'Progressive penalties', 'Distributed detection'],
                          path: '/docs/dos',
                        ),
                        const SizedBox(height: 16),
                        _buildDocCard(
                          context,
                          icon: Icons.smart_toy,
                          title: 'Bot Protection',
                          description: 'Signature-based bot detection with 4-tier path matching. '
                              '<1\u03BCs detection time.',
                          highlights: ['15+ bot categories', 'Auto-block escalation', 'UA/path whitelists'],
                          path: '/docs/bot',
                        ),
                        const SizedBox(height: 16),
                        _buildDocCard(
                          context,
                          icon: Icons.block,
                          title: 'IP Blocklists',
                          description: 'Comprehensive IP blocking with MaxMind GeoIP integration. '
                              'Block by IP, CIDR, country, or ASN.',
                          highlights: ['GeoIP database', 'Country/ASN blocking', 'Global whitelist'],
                          path: '/docs/blocklists',
                        ),
                        const SizedBox(height: 16),
                        _buildDocCard(
                          context,
                          icon: Icons.history,
                          title: 'Audit Logging',
                          description: 'Complete audit trail of all administrative actions. '
                              'Track who did what and when.',
                          highlights: ['Action tracking', 'User attribution', 'Event filtering'],
                          path: '/docs/audit',
                        ),
                        const SizedBox(height: 16),
                        _buildDocCard(
                          context,
                          icon: Icons.cable,
                          title: 'Connection Management',
                          description: 'Real-time view of active connections per IP. '
                              'Monitor, block, and manage client connections.',
                          highlights: ['Per-IP tracking', 'Session blocking', 'Multi-instance aggregation'],
                          path: '/docs/connections',
                        ),
                      ],
                    ),
                ],
              ),
            ),

            // AI & Intelligence Section
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 80 : 24,
                vertical: 60,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.psychology, color: theme.colorScheme.primary),
                      const SizedBox(width: 12),
                      Text(
                        'AI & Intelligence',
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary.withAlpha(25),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          'Professional+',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'AI-powered security analysis and configuration assistance',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurface.withAlpha(180),
                    ),
                  ),
                  const SizedBox(height: 32),
                  _buildDocCard(
                    context,
                    icon: Icons.psychology,
                    title: 'AI Security Assistant',
                    description: 'Intelligent WAF configuration with automated analysis, '
                        'false positive detection, and proactive monitoring powered by Claude.',
                    highlights: ['3 operation modes', 'Proactive alerts', 'Auto-tuning'],
                    path: '/docs/ai-assistant',
                  ),
                ],
              ),
            ),

            // Core Features Section
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 80 : 24,
                vertical: 60,
              ),
              color: theme.colorScheme.surfaceContainerHighest,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.hub, color: theme.colorScheme.primary),
                      const SizedBox(width: 12),
                      Text(
                        'Core Features',
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'The foundation of Yaimbo\'s reverse proxy capabilities',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurface.withAlpha(180),
                    ),
                  ),
                  const SizedBox(height: 32),
                  if (isWide)
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: _buildDocCard(
                              context,
                              icon: Icons.apartment,
                              title: 'Multi-Tenancy',
                              description: 'Complete isolation between tenants with per-tenant config, '
                                  'security policies, and metrics.',
                              highlights: ['Data isolation', 'User management', 'Plans & quotas'],
                              path: '/docs/multi-tenancy',
                            ),
                          ),
                          const SizedBox(width: 24),
                          Expanded(
                            child: _buildDocCard(
                              context,
                              icon: Icons.route,
                              title: 'Routes & Load Balancing',
                              description: 'Intelligent routing with weighted round-robin, health checking, '
                                  'and automatic failover.',
                              highlights: ['Weighted round-robin', 'Circuit breaker', 'WebSocket support'],
                              path: '/docs/routes',
                            ),
                          ),
                          const SizedBox(width: 24),
                          Expanded(
                            child: _buildDocCard(
                              context,
                              icon: Icons.dns,
                              title: 'Domains & TLS',
                              description: 'Domain management with DNS verification and automatic '
                                  'certificate provisioning via ACME.',
                              highlights: ['DNS verification', 'Auto certificates', 'Custom cert upload'],
                              path: '/docs/domains',
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    Column(
                      children: [
                        _buildDocCard(
                          context,
                          icon: Icons.apartment,
                          title: 'Multi-Tenancy',
                          description: 'Complete isolation between tenants with per-tenant config, '
                              'security policies, and metrics.',
                          highlights: ['Data isolation', 'User management', 'Plans & quotas'],
                          path: '/docs/multi-tenancy',
                        ),
                        const SizedBox(height: 16),
                        _buildDocCard(
                          context,
                          icon: Icons.route,
                          title: 'Routes & Load Balancing',
                          description: 'Intelligent routing with weighted round-robin, health checking, '
                              'and automatic failover.',
                          highlights: ['Weighted round-robin', 'Circuit breaker', 'WebSocket support'],
                          path: '/docs/routes',
                        ),
                        const SizedBox(height: 16),
                        _buildDocCard(
                          context,
                          icon: Icons.dns,
                          title: 'Domains & TLS',
                          description: 'Domain management with DNS verification and automatic '
                              'certificate provisioning via ACME.',
                          highlights: ['DNS verification', 'Auto certificates', 'Custom cert upload'],
                          path: '/docs/domains',
                        ),
                      ],
                    ),
                ],
              ),
            ),

            // Monitoring Section
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 80 : 24,
                vertical: 60,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.insights, color: theme.colorScheme.primary),
                      const SizedBox(width: 12),
                      Text(
                        'Monitoring & Operations',
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Real-time visibility into your infrastructure',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurface.withAlpha(180),
                    ),
                  ),
                  const SizedBox(height: 32),
                  if (isWide)
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: _buildDocCard(
                              context,
                              icon: Icons.bar_chart,
                              title: 'Metrics & Monitoring',
                              description: 'Real-time metrics with multi-instance aggregation. '
                                  'Fire-and-forget collection with <1\u03BCs overhead.',
                              highlights: ['Multi-instance safe', 'Real-time dashboard', 'Instant updates'],
                              path: '/docs/metrics',
                            ),
                          ),
                          const SizedBox(width: 24),
                          Expanded(
                            child: _buildQuickStartCard(context),
                          ),
                          const SizedBox(width: 24),
                          Expanded(
                            child: _buildGitHubCard(context),
                          ),
                        ],
                      ),
                    )
                  else
                    Column(
                      children: [
                        _buildDocCard(
                          context,
                          icon: Icons.bar_chart,
                          title: 'Metrics & Monitoring',
                          description: 'Real-time metrics with multi-instance aggregation. '
                              'Fire-and-forget collection with <1\u03BCs overhead.',
                          highlights: ['Multi-instance safe', 'Real-time dashboard', 'Instant updates'],
                          path: '/docs/metrics',
                        ),
                        const SizedBox(height: 16),
                        _buildQuickStartCard(context),
                        const SizedBox(height: 16),
                        _buildGitHubCard(context),
                      ],
                    ),
                ],
              ),
            ),

            // Quick Reference
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 80 : 24,
                vertical: 60,
              ),
              color: theme.colorScheme.surfaceContainerHighest,
              child: Column(
                children: [
                  Text(
                    'Quick Reference',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 32),
                  Wrap(
                    spacing: 16,
                    runSpacing: 16,
                    alignment: WrapAlignment.center,
                    children: [
                      _buildQuickLink(context, Icons.api, 'API Reference',
                        'https://github.com/rob-linton/yaimbo-release/blob/main/public/docs/API.md'),
                      _buildQuickLink(context, Icons.storage, 'Redis Schema',
                        'https://github.com/rob-linton/yaimbo-release/blob/main/public/docs/REDIS.md'),
                      _buildQuickLink(context, Icons.settings, 'Configuration',
                        'https://github.com/rob-linton/yaimbo-release/blob/main/public/docs/CONFIGURATION.md'),
                      _buildQuickLink(context, Icons.code, 'GitHub Repo',
                        'https://github.com/rob-linton/yaimbo-release'),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDocCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String description,
    required List<String> highlights,
    required String path,
  }) {
    final theme = Theme.of(context);

    return InkWell(
      onTap: () => context.go(path),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withAlpha(25),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: theme.colorScheme.primary, size: 28),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Icon(Icons.arrow_forward, color: theme.colorScheme.primary),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              description,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurface.withAlpha(180),
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: highlights.map((h) => Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withAlpha(15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  h,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              )).toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickStartCard(BuildContext context) {
    final theme = Theme.of(context);

    return InkWell(
      onTap: () => context.go('/install'),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: theme.colorScheme.primary,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white.withAlpha(50),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.rocket_launch, color: Colors.white, size: 28),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    'Quick Start',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
                const Icon(Icons.arrow_forward, color: Colors.white),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Get Yaimbo running in 3 simple commands. Docker-based installation with everything included.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: Colors.white.withAlpha(220),
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: ['Clone', 'Configure', 'Deploy'].map((h) => Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withAlpha(40),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  h,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              )).toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGitHubCard(BuildContext context) {
    final theme = Theme.of(context);

    return InkWell(
      onTap: () => launchUrl(Uri.parse('https://github.com/rob-linton/yaimbo-release')),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.onSurface.withAlpha(15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(Icons.code, color: theme.colorScheme.onSurface, size: 28),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    'GitHub',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Icon(Icons.open_in_new, color: theme.colorScheme.onSurface.withAlpha(150)),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Installation guides, Docker compose files, and technical documentation. Star us if you find Yaimbo useful!',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurface.withAlpha(180),
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: ['Open Source', 'MIT License', 'Issues'].map((h) => Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: theme.colorScheme.onSurface.withAlpha(15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  h,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurface.withAlpha(180),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              )).toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickLink(BuildContext context, IconData icon, String label, String url) {
    final theme = Theme.of(context);

    return InkWell(
      onTap: () => launchUrl(Uri.parse(url)),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
            Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.open_in_new, size: 14, color: theme.colorScheme.onSurface.withAlpha(150)),
          ],
        ),
      ),
    );
  }

}
