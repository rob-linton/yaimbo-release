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
                      color: Colors.white.withAlpha(230),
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
              illustration: _buildMultiTenantIllustration(context),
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
              illustration: _buildWafIllustration(context),
            ),
            _buildFeatureSection(
              context,
              title: 'Intelligent Load Balancing',
              description:
                  'Say goodbye to 504 errors. Yaimbo buffers requests and transparently reroutes them if a server fails mid-response. Upgrade or restart servers anytime without draining connections first.',
              features: [
                'Zero-downtime server upgrades',
                'Mid-request failover recovery',
                'Weighted round-robin distribution',
                'Active health monitoring',
                'Full WebSocket support',
              ],
              icon: Icons.speed,
              reversed: false,
              illustration: _buildLoadBalancingIllustration(context),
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
              illustration: _buildAnalyticsIllustration(context),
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
              illustration: _buildTlsIllustration(context),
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
              illustration: _buildDosProtectionIllustration(context),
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
    Widget? illustration,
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
                color: theme.colorScheme.onSurface.withAlpha(179),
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
          child: illustration ?? _buildDefaultIllustration(context, icon),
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

  Widget _buildDefaultIllustration(BuildContext context, IconData icon) {
    final theme = Theme.of(context);
    return Container(
      height: 300,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Center(
        child: Icon(
          icon,
          size: 120,
          color: theme.colorScheme.primary.withAlpha(77),
        ),
      ),
    );
  }

  Widget _buildMultiTenantIllustration(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      height: 300,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: CustomPaint(
        painter: _ConnectionLinePainter(
          color: isDark ? Colors.white.withAlpha(30) : Colors.black.withAlpha(20),
        ),
        child: Stack(
          children: [
            // Tenant boxes with stats
            Positioned(
              left: 20,
              top: 30,
              child: _buildTenantBox(context, 'Acme Corp', Colors.blue, '12 routes', '2.4K RPS'),
            ),
            Positioned(
              right: 20,
              top: 30,
              child: _buildTenantBox(context, 'TechStart', Colors.green, '8 routes', '890 RPS'),
            ),
            Positioned(
              left: 20,
              bottom: 30,
              child: _buildTenantBox(context, 'DataFlow', Colors.orange, '24 routes', '5.1K RPS'),
            ),
            Positioned(
              right: 20,
              bottom: 30,
              child: _buildTenantBox(context, 'CloudAPI', Colors.purple, '6 routes', '1.2K RPS'),
            ),
            // Center proxy hub
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: theme.colorScheme.primary.withAlpha(100),
                          blurRadius: 20,
                          spreadRadius: 5,
                        ),
                      ],
                    ),
                    child: const Icon(Icons.hub, color: Colors.white, size: 28),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withAlpha(30),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Yaimbo Proxy',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTenantBox(BuildContext context, String label, Color color, String routes, String rps) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withAlpha(25),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withAlpha(80)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.business, color: color, size: 14),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w600,
                  fontSize: 11,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildTenantStat(Icons.route, routes, color),
              const SizedBox(width: 8),
              _buildTenantStat(Icons.speed, rps, color),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTenantStat(IconData icon, String value, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 10, color: color.withAlpha(150)),
        const SizedBox(width: 3),
        Text(
          value,
          style: TextStyle(
            fontSize: 9,
            color: color.withAlpha(180),
          ),
        ),
      ],
    );
  }

  Widget _buildWafIllustration(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      height: 300,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Stack(
        children: [
          // Shield in center with OWASP badge
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: Colors.green.withAlpha(30),
                    shape: BoxShape.circle,
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.green.withAlpha(50),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.shield,
                      size: 48,
                      color: isDark ? Colors.green[300] : Colors.green[700],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: isDark ? Colors.green.withAlpha(40) : Colors.green.withAlpha(30),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'OWASP CRS 4.x',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.green[300] : Colors.green[700],
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Blocked threats (left side)
          Positioned(
            left: 15,
            top: 35,
            child: _buildThreatIndicator(context, 'SQL Injection', Icons.close, Colors.red, 'Score: 25'),
          ),
          Positioned(
            left: 20,
            top: 85,
            child: _buildThreatIndicator(context, 'XSS Attack', Icons.close, Colors.red, 'Score: 20'),
          ),
          Positioned(
            left: 10,
            bottom: 85,
            child: _buildThreatIndicator(context, 'Path Traversal', Icons.close, Colors.red, 'Score: 15'),
          ),
          Positioned(
            left: 25,
            bottom: 35,
            child: _buildThreatIndicator(context, 'RCE Attempt', Icons.close, Colors.red, 'Score: 30'),
          ),
          // Allowed traffic (right side)
          Positioned(
            right: 20,
            top: 50,
            child: _buildThreatIndicator(context, 'GET /api/users', Icons.check, Colors.green, 'Score: 0'),
          ),
          Positioned(
            right: 15,
            top: 100,
            child: _buildThreatIndicator(context, 'POST /login', Icons.check, Colors.green, 'Score: 2'),
          ),
          Positioned(
            right: 25,
            bottom: 70,
            child: _buildThreatIndicator(context, 'GET /products', Icons.check, Colors.green, 'Score: 0'),
          ),
          // Anomaly threshold indicator
          Positioned(
            right: 20,
            bottom: 25,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: isDark ? Colors.amber.withAlpha(30) : Colors.amber.withAlpha(40),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: Colors.amber.withAlpha(80)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.warning_amber, size: 12, color: isDark ? Colors.amber[300] : Colors.amber[700]),
                  const SizedBox(width: 4),
                  Text(
                    'Threshold: 5',
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w500,
                      color: isDark ? Colors.amber[300] : Colors.amber[700],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildThreatIndicator(BuildContext context, String label, IconData icon, Color color, String score) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: color.withAlpha(20),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withAlpha(60)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color, size: 12),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w500,
                  fontSize: 10,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            score,
            style: TextStyle(
              color: color.withAlpha(180),
              fontSize: 8,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoadBalancingIllustration(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      height: 300,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          // Incoming traffic with RPS
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.blue.withAlpha(40),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.cloud, color: isDark ? Colors.blue[200] : Colors.blue[700], size: 16),
                    const SizedBox(width: 6),
                    Text(
                      '9.5K RPS',
                      style: TextStyle(
                        color: isDark ? Colors.blue[200] : Colors.blue[700],
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          // Arrow down
          Icon(Icons.arrow_downward, color: isDark ? Colors.blue[200] : Colors.blue[600], size: 18),
          // Load balancer with buffered requests indicator
          Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary,
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: [
                    BoxShadow(
                      color: theme.colorScheme.primary.withAlpha(80),
                      blurRadius: 12,
                    ),
                  ],
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.shuffle, color: Colors.white, size: 16),
                    SizedBox(width: 6),
                    Text(
                      'Yaimbo',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.green.withAlpha(30),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  'Requests buffered for failover',
                  style: TextStyle(
                    fontSize: 8,
                    color: isDark ? Colors.green[300] : Colors.green[700],
                  ),
                ),
              ),
            ],
          ),
          // Weighted arrows to backends
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _buildWeightedArrow(context, '50%', true),
              const SizedBox(width: 20),
              _buildWeightedArrow(context, '50%', true),
              const SizedBox(width: 20),
              _buildWeightedArrow(context, '0%', false),
            ],
          ),
          // Backend servers with more detail
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _buildServerBox(context, 'backend-1', Colors.green, true, '4.8K RPS'),
              _buildServerBox(context, 'backend-2', Colors.green, true, '4.7K RPS'),
              _buildServerBox(context, 'backend-3', Colors.red, false, 'Upgrading'),
            ],
          ),
          // Failover indicator
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.orange.withAlpha(30),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: Colors.orange.withAlpha(60)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.autorenew, size: 12, color: isDark ? Colors.orange[300] : Colors.orange[700]),
                const SizedBox(width: 4),
                Text(
                  'Server 3 requests auto-rerouted to healthy servers',
                  style: TextStyle(
                    fontSize: 9,
                    color: isDark ? Colors.orange[300] : Colors.orange[700],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWeightedArrow(BuildContext context, String weight, bool active) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = active
        ? (isDark ? Colors.blue[200]! : Colors.blue[600]!)
        : (isDark ? Colors.red[300]! : Colors.red[400]!);

    return Column(
      children: [
        Text(
          weight,
          style: TextStyle(
            fontSize: 9,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
        Icon(
          active ? Icons.arrow_downward : Icons.block,
          color: color,
          size: 16,
        ),
      ],
    );
  }

  Widget _buildServerBox(BuildContext context, String label, Color statusColor, bool healthy, String detail) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: statusColor.withAlpha(20),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: statusColor.withAlpha(100)),
      ),
      child: Column(
        children: [
          Icon(Icons.dns, color: statusColor, size: 18),
          const SizedBox(height: 3),
          Text(
            label,
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w600,
              color: statusColor,
            ),
          ),
          const SizedBox(height: 2),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: statusColor.withAlpha(30),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              detail,
              style: TextStyle(
                fontSize: 8,
                color: statusColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAnalyticsIllustration(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      height: 300,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top row - Key metrics
          Row(
            children: [
              Expanded(child: _buildMetricCard(context, '12.4K', 'RPS', Colors.blue, '+12%')),
              const SizedBox(width: 8),
              Expanded(child: _buildMetricCard(context, '23ms', 'P50', Colors.green, '-5%')),
              const SizedBox(width: 8),
              Expanded(child: _buildMetricCard(context, '89ms', 'P99', Colors.purple, '-2%')),
              const SizedBox(width: 8),
              Expanded(child: _buildMetricCard(context, '0.02%', 'Errors', Colors.orange, null)),
            ],
          ),
          const SizedBox(height: 12),
          // Chart area with time labels
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: isDark ? Colors.white.withAlpha(10) : Colors.white.withAlpha(150),
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
              child: Column(
                children: [
                  // Live indicator
                  Row(
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          color: Colors.green,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Live',
                        style: TextStyle(
                          fontSize: 9,
                          color: isDark ? Colors.green[300] : Colors.green[700],
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'Last 5 minutes',
                        style: TextStyle(
                          fontSize: 9,
                          color: isDark ? Colors.white54 : Colors.black45,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: CustomPaint(
                      painter: _MultiLineChartPainter(
                        isDark: isDark,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  // Time labels
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('-5m', style: TextStyle(fontSize: 8, color: isDark ? Colors.white38 : Colors.black38)),
                      Text('-4m', style: TextStyle(fontSize: 8, color: isDark ? Colors.white38 : Colors.black38)),
                      Text('-3m', style: TextStyle(fontSize: 8, color: isDark ? Colors.white38 : Colors.black38)),
                      Text('-2m', style: TextStyle(fontSize: 8, color: isDark ? Colors.white38 : Colors.black38)),
                      Text('-1m', style: TextStyle(fontSize: 8, color: isDark ? Colors.white38 : Colors.black38)),
                      Text('now', style: TextStyle(fontSize: 8, color: isDark ? Colors.white38 : Colors.black38)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          // Bottom row - Status codes
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _buildStatusCodePill(context, '2xx', '98.5%', Colors.green),
              _buildStatusCodePill(context, '3xx', '1.2%', Colors.blue),
              _buildStatusCodePill(context, '4xx', '0.28%', Colors.orange),
              _buildStatusCodePill(context, '5xx', '0.02%', Colors.red),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMetricCard(BuildContext context, String value, String label, Color color, String? change) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isPositive = change != null && change.startsWith('+');
    final isNegative = change != null && change.startsWith('-');

    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: color.withAlpha(20),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withAlpha(50)),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 9,
              color: color.withAlpha(180),
            ),
          ),
          if (change != null) ...[
            const SizedBox(height: 2),
            Text(
              change,
              style: TextStyle(
                fontSize: 8,
                fontWeight: FontWeight.w500,
                color: isPositive
                    ? (isDark ? Colors.green[300] : Colors.green[700])
                    : isNegative
                        ? (isDark ? Colors.green[300] : Colors.green[700])
                        : (isDark ? Colors.white54 : Colors.black54),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStatusCodePill(BuildContext context, String code, String percent, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withAlpha(20),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withAlpha(50)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            '$code: $percent',
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w500,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTlsIllustration(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      height: 300,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          // Left side - Certificate card
          Expanded(
            flex: 3,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isDark ? Colors.white.withAlpha(10) : Colors.white.withAlpha(180),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isDark ? Colors.amber.withAlpha(80) : Colors.amber.withAlpha(120),
                  width: 1.5,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.workspace_premium,
                    size: 36,
                    color: isDark ? Colors.amber[300] : Colors.amber[700],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'TLS Certificate',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: isDark ? Colors.amber[200] : Colors.amber[800],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.green.withAlpha(30),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.check_circle, color: Colors.green[600], size: 12),
                        const SizedBox(width: 4),
                        Text(
                          'Valid',
                          style: TextStyle(
                            fontSize: 10,
                            color: Colors.green[600],
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  // Certificate details
                  _buildCertDetail(context, 'Domain', '*.acme.com'),
                  _buildCertDetail(context, 'Issuer', "Let's Encrypt"),
                  _buildCertDetail(context, 'Expires', '89 days'),
                  const SizedBox(height: 8),
                  // Auto-renew badge
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.blue.withAlpha(30),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.autorenew, size: 10, color: isDark ? Colors.blue[300] : Colors.blue[700]),
                        const SizedBox(width: 4),
                        Text(
                          'Auto-renew enabled',
                          style: TextStyle(
                            fontSize: 8,
                            color: isDark ? Colors.blue[300] : Colors.blue[700],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          // Right side - Domain list
          Expanded(
            flex: 2,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Protected Domains',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.white70 : Colors.black54,
                  ),
                ),
                const SizedBox(height: 8),
                _buildDomainRow(context, 'api.acme.com', true),
                _buildDomainRow(context, 'app.acme.com', true),
                _buildDomainRow(context, 'www.acme.com', true),
                _buildDomainRow(context, 'admin.acme.com', true),
                const SizedBox(height: 12),
                // SNI support badge
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.purple.withAlpha(30),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.purple.withAlpha(50)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.lan, size: 10, color: isDark ? Colors.purple[300] : Colors.purple[700]),
                      const SizedBox(width: 4),
                      Text(
                        'SNI Multi-Domain',
                        style: TextStyle(
                          fontSize: 8,
                          fontWeight: FontWeight.w500,
                          color: isDark ? Colors.purple[300] : Colors.purple[700],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCertDetail(BuildContext context, String label, String value) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label: ',
            style: TextStyle(
              fontSize: 9,
              color: isDark ? Colors.white38 : Colors.black38,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w500,
              color: isDark ? Colors.white70 : Colors.black54,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDomainRow(BuildContext context, String domain, bool secure) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.lock,
            size: 10,
            color: Colors.green[600],
          ),
          const SizedBox(width: 4),
          Text(
            domain,
            style: TextStyle(
              fontSize: 9,
              color: isDark ? Colors.white70 : Colors.black54,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDosProtectionIllustration(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      height: 300,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          // Left side - Attack attempts
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Blocked Attacks',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.red[300] : Colors.red[700],
                  ),
                ),
                const SizedBox(height: 8),
                _buildAttackRow(context, 'HTTP Flood', '2.4K/s', Icons.waves),
                _buildAttackRow(context, 'Slowloris', '156/s', Icons.hourglass_bottom),
                _buildAttackRow(context, 'Burst Attack', '890/s', Icons.flash_on),
                _buildAttackRow(context, 'Bot Traffic', '1.2K/s', Icons.smart_toy),
                const SizedBox(height: 10),
                // Blocked counter
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.red.withAlpha(30),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.red.withAlpha(50)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.block, size: 12, color: isDark ? Colors.red[300] : Colors.red[700]),
                      const SizedBox(width: 4),
                      Text(
                        '4.7K blocked/sec',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w600,
                          color: isDark ? Colors.red[300] : Colors.red[700],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // Center - Shield
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.blue.withAlpha(isDark ? 40 : 50),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.blue.withAlpha(100),
                      width: 2,
                    ),
                  ),
                  child: Icon(
                    Icons.shield,
                    size: 40,
                    color: isDark ? Colors.blue[200] : Colors.blue[600],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'DoS Shield',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.blue[200] : Colors.blue[700],
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.green.withAlpha(30),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'Active',
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w500,
                      color: Colors.green[600],
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Right side - Rate limits & allowed traffic
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  'Rate Limits',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.white70 : Colors.black54,
                  ),
                ),
                const SizedBox(height: 8),
                _buildRateLimitRow(context, 'Per IP', '100/s', 0.45),
                _buildRateLimitRow(context, 'Per IP/min', '1000', 0.62),
                _buildRateLimitRow(context, 'Tenant', '10K/s', 0.78),
                const SizedBox(height: 10),
                // Allowed counter
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.green.withAlpha(30),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.green.withAlpha(50)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.check_circle, size: 12, color: Colors.green[600]),
                      const SizedBox(width: 4),
                      Text(
                        '12.4K allowed/sec',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w600,
                          color: Colors.green[600],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAttackRow(BuildContext context, String name, String rate, IconData icon) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: isDark ? Colors.red[300] : Colors.red[600]),
          const SizedBox(width: 6),
          Text(
            name,
            style: TextStyle(
              fontSize: 9,
              color: isDark ? Colors.white70 : Colors.black54,
            ),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: Colors.red.withAlpha(20),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              rate,
              style: TextStyle(
                fontSize: 8,
                fontWeight: FontWeight.w500,
                color: isDark ? Colors.red[300] : Colors.red[700],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRateLimitRow(BuildContext context, String label, String limit, double usage) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label: ',
            style: TextStyle(
              fontSize: 9,
              color: isDark ? Colors.white54 : Colors.black38,
            ),
          ),
          Text(
            limit,
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w500,
              color: isDark ? Colors.white70 : Colors.black54,
            ),
          ),
          const SizedBox(width: 6),
          // Mini usage bar
          Container(
            width: 30,
            height: 4,
            decoration: BoxDecoration(
              color: isDark ? Colors.white.withAlpha(30) : Colors.black.withAlpha(20),
              borderRadius: BorderRadius.circular(2),
            ),
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: usage,
              child: Container(
                decoration: BoxDecoration(
                  color: usage > 0.7 ? Colors.orange : Colors.green,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MultiLineChartPainter extends CustomPainter {
  final bool isDark;

  _MultiLineChartPainter({required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    // RPS line (blue)
    _drawLine(
      canvas,
      size,
      isDark ? Colors.blue[300]! : Colors.blue[500]!,
      [0.6, 0.55, 0.65, 0.58, 0.7, 0.62, 0.68, 0.72, 0.65, 0.75],
    );

    // Latency line (green)
    _drawLine(
      canvas,
      size,
      isDark ? Colors.green[300]! : Colors.green[500]!,
      [0.3, 0.35, 0.28, 0.32, 0.25, 0.3, 0.27, 0.22, 0.28, 0.24],
    );

    // Errors line (orange, at bottom)
    _drawLine(
      canvas,
      size,
      isDark ? Colors.orange[300]! : Colors.orange[500]!,
      [0.08, 0.06, 0.09, 0.05, 0.07, 0.04, 0.06, 0.05, 0.03, 0.04],
    );
  }

  void _drawLine(Canvas canvas, Size size, Color color, List<double> values) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final fillPaint = Paint()
      ..color = color.withAlpha(30)
      ..style = PaintingStyle.fill;

    final path = Path();
    final fillPath = Path();

    final points = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final x = i * size.width / (values.length - 1);
      final y = size.height * (1 - values[i]);
      points.add(Offset(x, y));
    }

    path.moveTo(points[0].dx, points[0].dy);
    fillPath.moveTo(0, size.height);
    fillPath.lineTo(points[0].dx, points[0].dy);

    for (var i = 1; i < points.length; i++) {
      path.lineTo(points[i].dx, points[i].dy);
      fillPath.lineTo(points[i].dx, points[i].dy);
    }

    fillPath.lineTo(size.width, size.height);
    fillPath.close();

    canvas.drawPath(fillPath, fillPaint);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ConnectionLinePainter extends CustomPainter {
  final Color color;

  _ConnectionLinePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    final center = Offset(size.width / 2, size.height / 2);

    // Draw lines from corners to center
    final corners = [
      Offset(size.width * 0.22, size.height * 0.22),
      Offset(size.width * 0.78, size.height * 0.22),
      Offset(size.width * 0.22, size.height * 0.78),
      Offset(size.width * 0.78, size.height * 0.78),
    ];

    for (final corner in corners) {
      canvas.drawLine(corner, center, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
