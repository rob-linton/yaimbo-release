import 'dart:math' as math;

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
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [const Color(0xFF0F172A), const Color(0xFF1E293B)]
              : [const Color(0xFFF8FAFC), const Color(0xFFE2E8F0)],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? Colors.white.withAlpha(10) : Colors.black.withAlpha(8),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: CustomPaint(
          painter: _MultiTenantPainter(isDark: isDark, primaryColor: theme.colorScheme.primary),
          child: Stack(
            children: [
              // Central hub with glow
              Center(
                child: Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        theme.colorScheme.primary,
                        theme.colorScheme.primary.withAlpha(200),
                      ],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: theme.colorScheme.primary.withAlpha(80),
                        blurRadius: 30,
                        spreadRadius: 5,
                      ),
                      BoxShadow(
                        color: theme.colorScheme.primary.withAlpha(40),
                        blurRadius: 60,
                        spreadRadius: 15,
                      ),
                    ],
                  ),
                  child: const Icon(Icons.hub_rounded, color: Colors.white, size: 32),
                ),
              ),
              // Orbiting tenant nodes
              ..._buildTenantNodes(context),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildTenantNodes(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tenants = [
      (label: 'Acme', color: const Color(0xFF3B82F6), x: 0.7, y: -0.55),
      (label: 'Tech', color: const Color(0xFF10B981), x: 0.7, y: 0.55),
      (label: 'Data', color: const Color(0xFFF59E0B), x: -0.7, y: 0.55),
      (label: 'API', color: const Color(0xFF8B5CF6), x: -0.7, y: -0.55),
    ];

    return tenants.map((t) {
      return Positioned.fill(
        child: Align(
          alignment: Alignment(t.x, t.y),
          child: _buildTenantNode(context, t.label, t.color, 48.0, isDark),
        ),
      );
    }).toList();
  }

  Widget _buildTenantNode(BuildContext context, String label, Color color, double size, bool isDark) {
    return Container(
      width: size + 20,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: isDark ? color.withAlpha(25) : color.withAlpha(20),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withAlpha(60), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: color.withAlpha(isDark ? 30 : 20),
            blurRadius: 12,
            spreadRadius: 2,
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: color.withAlpha(40),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.layers_rounded, color: color, size: 16),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: color,
              letterSpacing: 0.3,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWafIllustration(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    const wafGreen = Color(0xFF10B981);
    const wafRed = Color(0xFFEF4444);

    return Container(
      height: 300,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [const Color(0xFF0F172A), const Color(0xFF1E293B)]
              : [const Color(0xFFF8FAFC), const Color(0xFFE2E8F0)],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? Colors.white.withAlpha(10) : Colors.black.withAlpha(8),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: CustomPaint(
          painter: _WafPainter(isDark: isDark),
          child: Row(
            children: [
              // Left side - Blocked threats
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildWafLabel(context, 'BLOCKED', wafRed, isDark),
                      const SizedBox(height: 12),
                      _buildWafThreat(context, 'SQLi', 'Score 25', wafRed, isDark),
                      _buildWafThreat(context, 'XSS', 'Score 20', wafRed, isDark),
                      _buildWafThreat(context, 'RCE', 'Score 30', wafRed, isDark),
                    ],
                  ),
                ),
              ),
              // Center - Shield
              SizedBox(
                width: 120,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 80,
                      height: 80,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [wafGreen, wafGreen.withAlpha(180)],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: wafGreen.withAlpha(60),
                            blurRadius: 24,
                            spreadRadius: 4,
                          ),
                          BoxShadow(
                            color: wafGreen.withAlpha(30),
                            blurRadius: 48,
                            spreadRadius: 12,
                          ),
                        ],
                      ),
                      child: const Icon(Icons.security_rounded, color: Colors.white, size: 36),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: wafGreen.withAlpha(isDark ? 30 : 20),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: wafGreen.withAlpha(40)),
                      ),
                      child: Text(
                        'OWASP CRS',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: isDark ? wafGreen : const Color(0xFF059669),
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // Right side - Allowed traffic
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      _buildWafLabel(context, 'ALLOWED', wafGreen, isDark),
                      const SizedBox(height: 12),
                      _buildWafThreat(context, 'GET /api', 'Score 0', wafGreen, isDark),
                      _buildWafThreat(context, 'POST /auth', 'Score 2', wafGreen, isDark),
                      _buildWafThreat(context, 'PUT /data', 'Score 1', wafGreen, isDark),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWafLabel(BuildContext context, String text, Color color, bool isDark) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 9,
        fontWeight: FontWeight.w700,
        color: color.withAlpha(isDark ? 200 : 180),
        letterSpacing: 1.2,
      ),
    );
  }

  Widget _buildWafThreat(BuildContext context, String label, String score, Color color, bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.withAlpha(isDark ? 20 : 15),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withAlpha(40)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: color.withAlpha(30),
                shape: BoxShape.circle,
              ),
              child: Icon(
                color == const Color(0xFFEF4444) ? Icons.close_rounded : Icons.check_rounded,
                color: color,
                size: 12,
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
                Text(
                  score,
                  style: TextStyle(
                    fontSize: 8,
                    color: color.withAlpha(150),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoadBalancingIllustration(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    const lbBlue = Color(0xFF3B82F6);
    const lbGreen = Color(0xFF10B981);
    const lbOrange = Color(0xFFF59E0B);

    return Container(
      height: 300,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [const Color(0xFF0F172A), const Color(0xFF1E293B)]
              : [const Color(0xFFF8FAFC), const Color(0xFFE2E8F0)],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? Colors.white.withAlpha(10) : Colors.black.withAlpha(8),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: CustomPaint(
          painter: _LoadBalancerPainter(isDark: isDark, primaryColor: theme.colorScheme.primary),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                // Incoming traffic indicator
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    color: lbBlue.withAlpha(isDark ? 30 : 20),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: lbBlue.withAlpha(50)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.cloud_outlined, color: lbBlue, size: 18),
                      const SizedBox(width: 8),
                      Text(
                        '9.5K RPS',
                        style: TextStyle(
                          color: lbBlue,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                // Central load balancer
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [theme.colorScheme.primary, theme.colorScheme.primary.withAlpha(200)],
                    ),
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(
                        color: theme.colorScheme.primary.withAlpha(60),
                        blurRadius: 20,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.swap_horiz_rounded, color: Colors.white, size: 20),
                      const SizedBox(width: 8),
                      const Text(
                        'Yaimbo',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                // Backend servers row
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _buildLBServer(context, 'Server 1', lbGreen, '4.8K', true, isDark),
                    _buildLBServer(context, 'Server 2', lbGreen, '4.7K', true, isDark),
                    _buildLBServer(context, 'Server 3', lbOrange, 'Upgrade', false, isDark),
                  ],
                ),
                const SizedBox(height: 16),
                // Status indicator
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: lbGreen.withAlpha(isDark ? 25 : 15),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: lbGreen.withAlpha(40)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: lbGreen,
                          shape: BoxShape.circle,
                          boxShadow: [BoxShadow(color: lbGreen.withAlpha(150), blurRadius: 4)],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Zero-downtime failover active',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: isDark ? lbGreen : const Color(0xFF059669),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLBServer(BuildContext context, String name, Color color, String stat, bool active, bool isDark) {
    return Container(
      width: 80,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withAlpha(isDark ? 20 : 15),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withAlpha(active ? 60 : 40)),
      ),
      child: Column(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: color.withAlpha(30),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              active ? Icons.dns_rounded : Icons.update_rounded,
              color: color,
              size: 18,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            name,
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            stat,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: color.withAlpha(200),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAnalyticsIllustration(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    const metricBlue = Color(0xFF3B82F6);
    const metricGreen = Color(0xFF10B981);
    const metricPurple = Color(0xFF8B5CF6);
    const metricOrange = Color(0xFFF59E0B);

    return Container(
      height: 300,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [const Color(0xFF0F172A), const Color(0xFF1E293B)]
              : [const Color(0xFFF8FAFC), const Color(0xFFE2E8F0)],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? Colors.white.withAlpha(10) : Colors.black.withAlpha(8),
        ),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top row - Key metrics
          Row(
            children: [
              Expanded(child: _buildMetricCard(context, '12.4K', 'RPS', metricBlue, '+12%', isDark)),
              const SizedBox(width: 8),
              Expanded(child: _buildMetricCard(context, '23ms', 'P50', metricGreen, '-5%', isDark)),
              const SizedBox(width: 8),
              Expanded(child: _buildMetricCard(context, '89ms', 'P99', metricPurple, '-2%', isDark)),
              const SizedBox(width: 8),
              Expanded(child: _buildMetricCard(context, '0.02%', 'Err', metricOrange, null, isDark)),
            ],
          ),
          const SizedBox(height: 12),
          // Chart area
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: isDark ? Colors.white.withAlpha(8) : Colors.white.withAlpha(200),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isDark ? Colors.white.withAlpha(10) : Colors.black.withAlpha(5),
                ),
              ),
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
              child: Column(
                children: [
                  // Live indicator
                  Row(
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: metricGreen,
                          shape: BoxShape.circle,
                          boxShadow: [BoxShadow(color: metricGreen.withAlpha(150), blurRadius: 4)],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'LIVE',
                        style: TextStyle(
                          fontSize: 9,
                          color: metricGreen,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: isDark ? Colors.white.withAlpha(10) : Colors.black.withAlpha(5),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '5 min',
                          style: TextStyle(
                            fontSize: 9,
                            color: isDark ? Colors.white54 : Colors.black45,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: CustomPaint(
                      painter: _AnalyticsChartPainter(isDark: isDark),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Bottom row - Status codes
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _buildStatusCodePill(context, '2xx', '98.5%', metricGreen, isDark),
              _buildStatusCodePill(context, '3xx', '1.2%', metricBlue, isDark),
              _buildStatusCodePill(context, '4xx', '0.28%', metricOrange, isDark),
              _buildStatusCodePill(context, '5xx', '0.02%', const Color(0xFFEF4444), isDark),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMetricCard(BuildContext context, String value, String label, Color color, String? change, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: BoxDecoration(
        color: color.withAlpha(isDark ? 20 : 15),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withAlpha(40)),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w500,
              color: color.withAlpha(180),
            ),
          ),
          if (change != null) ...[
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withAlpha(isDark ? 30 : 20),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                change,
                style: TextStyle(
                  fontSize: 8,
                  fontWeight: FontWeight.w600,
                  color: isDark ? const Color(0xFF10B981) : const Color(0xFF059669),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStatusCodePill(BuildContext context, String code, String percent, Color color, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withAlpha(isDark ? 20 : 15),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withAlpha(40)),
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
          const SizedBox(width: 6),
          Text(
            '$code: $percent',
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w600,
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
    const tlsGold = Color(0xFFF59E0B);
    const tlsGreen = Color(0xFF10B981);
    const tlsBlue = Color(0xFF3B82F6);

    return Container(
      height: 300,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [const Color(0xFF0F172A), const Color(0xFF1E293B)]
              : [const Color(0xFFF8FAFC), const Color(0xFFE2E8F0)],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? Colors.white.withAlpha(10) : Colors.black.withAlpha(8),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: CustomPaint(
          painter: _TlsPainter(isDark: isDark),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                // Left side - Certificate card
                Expanded(
                  flex: 5,
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white.withAlpha(8) : Colors.white.withAlpha(200),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: tlsGold.withAlpha(60), width: 1.5),
                      boxShadow: [
                        BoxShadow(
                          color: tlsGold.withAlpha(isDark ? 20 : 10),
                          blurRadius: 20,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [tlsGold, tlsGold.withAlpha(180)],
                            ),
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(color: tlsGold.withAlpha(60), blurRadius: 16),
                            ],
                          ),
                          child: const Icon(Icons.verified_rounded, color: Colors.white, size: 28),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'TLS Certificate',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: isDark ? tlsGold : const Color(0xFFD97706),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          decoration: BoxDecoration(
                            color: tlsGreen.withAlpha(isDark ? 30 : 20),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.check_circle_rounded, color: tlsGreen, size: 14),
                              const SizedBox(width: 4),
                              Text(
                                'Valid · 89 days',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: tlsGreen,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        _buildTlsCertRow('Issuer', "Let's Encrypt", isDark),
                        _buildTlsCertRow('Domain', '*.acme.com', isDark),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: tlsBlue.withAlpha(isDark ? 25 : 15),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.autorenew_rounded, size: 12, color: tlsBlue),
                              const SizedBox(width: 4),
                              Text(
                                'Auto-renew',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w600,
                                  color: tlsBlue,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                // Right side - Protected domains
                Expanded(
                  flex: 4,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'PROTECTED',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          color: tlsGreen.withAlpha(isDark ? 200 : 180),
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(height: 10),
                      _buildTlsDomain(context, 'api.acme.com', tlsGreen, isDark),
                      _buildTlsDomain(context, 'app.acme.com', tlsGreen, isDark),
                      _buildTlsDomain(context, 'www.acme.com', tlsGreen, isDark),
                      _buildTlsDomain(context, 'admin.acme.com', tlsGreen, isDark),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xFF8B5CF6).withAlpha(isDark ? 25 : 15),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFF8B5CF6).withAlpha(40)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.lan_rounded, size: 12, color: const Color(0xFF8B5CF6)),
                            const SizedBox(width: 6),
                            Text(
                              'SNI Multi-Domain',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF8B5CF6),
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
          ),
        ),
      ),
    );
  }

  Widget _buildTlsCertRow(String label, String value, bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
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
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white70 : Colors.black54,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTlsDomain(BuildContext context, String domain, Color color, bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.withAlpha(isDark ? 15 : 10),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withAlpha(30)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lock_rounded, size: 12, color: color),
            const SizedBox(width: 6),
            Text(
              domain,
              style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w500,
                color: isDark ? Colors.white70 : Colors.black54,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDosProtectionIllustration(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    const dosRed = Color(0xFFEF4444);
    const dosBlue = Color(0xFF3B82F6);
    const dosGreen = Color(0xFF10B981);

    return Container(
      height: 300,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [const Color(0xFF0F172A), const Color(0xFF1E293B)]
              : [const Color(0xFFF8FAFC), const Color(0xFFE2E8F0)],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? Colors.white.withAlpha(10) : Colors.black.withAlpha(8),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: CustomPaint(
          painter: _DosPainter(isDark: isDark),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                // Left side - Attack attempts
                Expanded(
                  flex: 4,
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white.withAlpha(6) : Colors.white.withAlpha(180),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: dosRed.withAlpha(40), width: 1),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: dosRed.withAlpha(isDark ? 25 : 15),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Icon(Icons.warning_amber_rounded, size: 14, color: dosRed),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Blocked Attacks',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: isDark ? dosRed : const Color(0xFFDC2626),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        _buildAttackRow(context, 'HTTP Flood', '2.4K/s', Icons.waves),
                        _buildAttackRow(context, 'Slowloris', '156/s', Icons.hourglass_bottom),
                        _buildAttackRow(context, 'Burst Attack', '890/s', Icons.flash_on),
                        _buildAttackRow(context, 'Bot Traffic', '1.2K/s', Icons.smart_toy),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [dosRed.withAlpha(isDark ? 30 : 20), dosRed.withAlpha(isDark ? 15 : 10)],
                            ),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.block_rounded, size: 12, color: dosRed),
                              const SizedBox(width: 5),
                              Text(
                                '4.7K blocked/sec',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: isDark ? dosRed : const Color(0xFFDC2626),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                // Center - Shield
                Expanded(
                  flex: 3,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 80,
                        height: 80,
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            colors: [
                              dosBlue.withAlpha(isDark ? 40 : 30),
                              dosBlue.withAlpha(isDark ? 15 : 10),
                            ],
                          ),
                          shape: BoxShape.circle,
                        ),
                        child: Container(
                          margin: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [dosBlue, dosBlue.withAlpha(200)],
                            ),
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(color: dosBlue.withAlpha(60), blurRadius: 20, spreadRadius: 2),
                            ],
                          ),
                          child: const Icon(Icons.shield_rounded, size: 32, color: Colors.white),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'DoS Shield',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: isDark ? dosBlue : const Color(0xFF2563EB),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: dosGreen.withAlpha(isDark ? 25 : 15),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: const BoxDecoration(
                                color: dosGreen,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            const Text(
                              'Active',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: dosGreen,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                // Right side - Rate limits & allowed traffic
                Expanded(
                  flex: 4,
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white.withAlpha(6) : Colors.white.withAlpha(180),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: dosGreen.withAlpha(40), width: 1),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text(
                              'Rate Limits',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: isDark ? Colors.white.withAlpha(200) : Colors.black.withAlpha(180),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: dosBlue.withAlpha(isDark ? 25 : 15),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Icon(Icons.speed_rounded, size: 14, color: dosBlue),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        _buildRateLimitRow(context, 'Per IP', '100/s', 0.45),
                        _buildRateLimitRow(context, 'Per IP/min', '1000', 0.62),
                        _buildRateLimitRow(context, 'Tenant', '10K/s', 0.78),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [dosGreen.withAlpha(isDark ? 15 : 10), dosGreen.withAlpha(isDark ? 30 : 20)],
                            ),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.check_circle_rounded, size: 12, color: dosGreen),
                              const SizedBox(width: 5),
                              const Text(
                                '12.4K allowed/sec',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: dosGreen,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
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

class _AnalyticsChartPainter extends CustomPainter {
  final bool isDark;

  _AnalyticsChartPainter({required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    // Draw subtle grid lines
    final gridPaint = Paint()
      ..color = (isDark ? Colors.white : Colors.black).withAlpha(isDark ? 15 : 8)
      ..strokeWidth = 1;

    for (var i = 1; i < 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // RPS line (blue)
    _drawSmoothLine(
      canvas,
      size,
      const Color(0xFF3B82F6),
      [0.55, 0.58, 0.62, 0.58, 0.65, 0.60, 0.68, 0.72, 0.68, 0.75, 0.70, 0.78],
      isDark,
    );

    // Latency line (green)
    _drawSmoothLine(
      canvas,
      size,
      const Color(0xFF10B981),
      [0.32, 0.35, 0.30, 0.33, 0.28, 0.32, 0.26, 0.24, 0.28, 0.22, 0.25, 0.20],
      isDark,
    );

    // Errors line (purple, at bottom)
    _drawSmoothLine(
      canvas,
      size,
      const Color(0xFF8B5CF6),
      [0.10, 0.08, 0.12, 0.07, 0.09, 0.06, 0.08, 0.05, 0.07, 0.04, 0.06, 0.05],
      isDark,
    );
  }

  void _drawSmoothLine(Canvas canvas, Size size, Color color, List<double> values, bool isDark) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          color.withAlpha(isDark ? 40 : 30),
          color.withAlpha(0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height))
      ..style = PaintingStyle.fill;

    final path = Path();
    final fillPath = Path();

    final points = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final x = i * size.width / (values.length - 1);
      final y = size.height * (1 - values[i]);
      points.add(Offset(x, y));
    }

    // Create smooth curve using quadratic bezier
    path.moveTo(points[0].dx, points[0].dy);
    fillPath.moveTo(0, size.height);
    fillPath.lineTo(points[0].dx, points[0].dy);

    for (var i = 0; i < points.length - 1; i++) {
      final p0 = points[i];
      final p1 = points[i + 1];
      final midX = (p0.dx + p1.dx) / 2;
      final midY = (p0.dy + p1.dy) / 2;

      path.quadraticBezierTo(p0.dx, p0.dy, midX, midY);
      fillPath.quadraticBezierTo(p0.dx, p0.dy, midX, midY);
    }

    path.lineTo(points.last.dx, points.last.dy);
    fillPath.lineTo(points.last.dx, points.last.dy);
    fillPath.lineTo(size.width, size.height);
    fillPath.close();

    canvas.drawPath(fillPath, fillPaint);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _WafPainter extends CustomPainter {
  final bool isDark;

  _WafPainter({required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);

    // Draw subtle radial lines from center
    final linePaint = Paint()
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;

    // Left side - red lines (blocked)
    for (var i = 0; i < 3; i++) {
      final y = center.dy + (i - 1) * 50;
      linePaint.shader = LinearGradient(
        colors: [
          const Color(0xFFEF4444).withAlpha(0),
          const Color(0xFFEF4444).withAlpha(40),
          const Color(0xFFEF4444).withAlpha(0),
        ],
        stops: const [0.0, 0.3, 0.5],
      ).createShader(Rect.fromLTRB(0, y - 1, center.dx - 60, y + 1));
      canvas.drawLine(Offset(80, y), Offset(center.dx - 60, y), linePaint);
    }

    // Right side - green lines (allowed)
    for (var i = 0; i < 3; i++) {
      final y = center.dy + (i - 1) * 50;
      linePaint.shader = LinearGradient(
        colors: [
          const Color(0xFF10B981).withAlpha(0),
          const Color(0xFF10B981).withAlpha(40),
          const Color(0xFF10B981).withAlpha(0),
        ],
        stops: const [0.5, 0.7, 1.0],
      ).createShader(Rect.fromLTRB(center.dx + 60, y - 1, size.width, y + 1));
      canvas.drawLine(Offset(center.dx + 60, y), Offset(size.width - 80, y), linePaint);
    }

    // Draw subtle hexagon pattern in background
    final hexPaint = Paint()
      ..color = (isDark ? Colors.white : Colors.black).withAlpha(isDark ? 5 : 3)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.5;

    for (var x = 0.0; x < size.width; x += 40) {
      for (var y = 0.0; y < size.height; y += 35) {
        final offset = (y ~/ 35) % 2 == 0 ? 0.0 : 20.0;
        _drawHexagon(canvas, Offset(x + offset, y), 12, hexPaint);
      }
    }
  }

  void _drawHexagon(Canvas canvas, Offset center, double radius, Paint paint) {
    final path = Path();
    for (var i = 0; i < 6; i++) {
      final angle = (i * 60 - 30) * math.pi / 180;
      final point = Offset(
        center.dx + radius * math.cos(angle),
        center.dy + radius * math.sin(angle),
      );
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    path.close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _LoadBalancerPainter extends CustomPainter {
  final bool isDark;
  final Color primaryColor;

  _LoadBalancerPainter({required this.isDark, required this.primaryColor});

  @override
  void paint(Canvas canvas, Size size) {
    final centerX = size.width / 2;

    // Draw vertical flow lines
    final linePaint = Paint()
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;

    // Main incoming line (top to center)
    linePaint.shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.center,
      colors: [
        const Color(0xFF3B82F6).withAlpha(60),
        primaryColor.withAlpha(80),
      ],
    ).createShader(Rect.fromLTWH(centerX - 1, 50, 2, size.height * 0.35));
    canvas.drawLine(
      Offset(centerX, 50),
      Offset(centerX, size.height * 0.42),
      linePaint,
    );

    // Distribution lines (center to servers)
    final serverXPositions = [
      size.width * 0.2,
      size.width * 0.5,
      size.width * 0.8,
    ];
    final serverColors = [
      const Color(0xFF10B981),
      const Color(0xFF10B981),
      const Color(0xFFF59E0B),
    ];

    for (var i = 0; i < 3; i++) {
      final startY = size.height * 0.58;
      final endY = size.height * 0.72;
      linePaint.shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          primaryColor.withAlpha(60),
          serverColors[i].withAlpha(50),
        ],
      ).createShader(Rect.fromLTWH(serverXPositions[i] - 1, startY, 2, endY - startY));
      canvas.drawLine(
        Offset(centerX, startY),
        Offset(serverXPositions[i], endY),
        linePaint,
      );
    }

    // Draw subtle dot pattern
    final dotPaint = Paint()
      ..color = (isDark ? Colors.white : Colors.black).withAlpha(isDark ? 8 : 5);

    for (var x = 20.0; x < size.width; x += 25) {
      for (var y = 20.0; y < size.height; y += 25) {
        canvas.drawCircle(Offset(x, y), 1, dotPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _TlsPainter extends CustomPainter {
  final bool isDark;

  _TlsPainter({required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    // Certificate position (left side)
    final certX = size.width * 0.25;
    final certY = size.height * 0.5;

    // Domain positions (right side)
    final domainX = size.width * 0.75;
    final domainPositions = [
      size.height * 0.3,
      size.height * 0.5,
      size.height * 0.7,
    ];

    // Draw connection lines from certificate to domains
    final linePaint = Paint()
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    const tlsGold = Color(0xFFF59E0B);
    const tlsGreen = Color(0xFF10B981);

    for (var i = 0; i < domainPositions.length; i++) {
      linePaint.shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          tlsGold.withAlpha(50),
          tlsGreen.withAlpha(40),
        ],
      ).createShader(Rect.fromLTWH(certX, domainPositions[i] - 10, domainX - certX, 20));

      final path = Path();
      path.moveTo(certX + 60, certY);
      final controlX1 = certX + (domainX - certX) * 0.4;
      final controlX2 = certX + (domainX - certX) * 0.6;
      path.cubicTo(
        controlX1, certY,
        controlX2, domainPositions[i],
        domainX - 40, domainPositions[i],
      );
      canvas.drawPath(path, linePaint);
    }

    // Draw subtle dot pattern
    final dotPaint = Paint()
      ..color = (isDark ? Colors.white : Colors.black).withAlpha(isDark ? 6 : 4);

    for (var x = 15.0; x < size.width; x += 20) {
      for (var y = 15.0; y < size.height; y += 20) {
        canvas.drawCircle(Offset(x, y), 0.8, dotPaint);
      }
    }

    // Draw decorative lock symbols
    final lockPaint = Paint()
      ..color = tlsGold.withAlpha(isDark ? 15 : 10)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    // Draw a few small lock outlines scattered around
    _drawLockIcon(canvas, Offset(size.width * 0.15, size.height * 0.2), 8, lockPaint);
    _drawLockIcon(canvas, Offset(size.width * 0.85, size.height * 0.15), 6, lockPaint);
    _drawLockIcon(canvas, Offset(size.width * 0.9, size.height * 0.8), 7, lockPaint);
  }

  void _drawLockIcon(Canvas canvas, Offset center, double size, Paint paint) {
    // Draw simple lock shape
    final rect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: center.translate(0, size * 0.2), width: size, height: size * 0.8),
      Radius.circular(size * 0.15),
    );
    canvas.drawRRect(rect, paint);

    // Shackle (top arc)
    final shacklePath = Path();
    shacklePath.addArc(
      Rect.fromCenter(center: center.translate(0, -size * 0.1), width: size * 0.6, height: size * 0.6),
      math.pi,
      math.pi,
    );
    canvas.drawPath(shacklePath, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _DosPainter extends CustomPainter {
  final bool isDark;

  _DosPainter({required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    const dosRed = Color(0xFFEF4444);
    const dosBlue = Color(0xFF3B82F6);
    const dosGreen = Color(0xFF10B981);

    // Draw attack flow lines (left to center)
    final attackPaint = Paint()
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    final attackStartX = size.width * 0.28;
    final shieldX = size.width * 0.5;
    final shieldY = size.height * 0.45;

    // Multiple attack lines converging on shield
    final attackYPositions = [0.25, 0.4, 0.55, 0.7];
    for (var i = 0; i < attackYPositions.length; i++) {
      final startY = size.height * attackYPositions[i];
      attackPaint.shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          dosRed.withAlpha(40),
          dosRed.withAlpha(15),
        ],
      ).createShader(Rect.fromLTWH(attackStartX, startY - 5, shieldX - attackStartX, 10));

      final path = Path();
      path.moveTo(attackStartX, startY);
      path.quadraticBezierTo(
        shieldX - 40, startY + (shieldY - startY) * 0.3,
        shieldX - 20, shieldY,
      );
      canvas.drawPath(path, attackPaint);
    }

    // Draw allowed traffic lines (center to right)
    final allowedPaint = Paint()
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    final allowedEndX = size.width * 0.72;
    final allowedYPositions = [0.3, 0.5, 0.7];
    for (var i = 0; i < allowedYPositions.length; i++) {
      final endY = size.height * allowedYPositions[i];
      allowedPaint.shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          dosBlue.withAlpha(30),
          dosGreen.withAlpha(40),
        ],
      ).createShader(Rect.fromLTWH(shieldX, shieldY - 5, allowedEndX - shieldX, 10));

      final path = Path();
      path.moveTo(shieldX + 20, shieldY);
      path.quadraticBezierTo(
        shieldX + 40, shieldY + (endY - shieldY) * 0.7,
        allowedEndX, endY,
      );
      canvas.drawPath(path, allowedPaint);
    }

    // Draw subtle dot pattern
    final dotPaint = Paint()
      ..color = (isDark ? Colors.white : Colors.black).withAlpha(isDark ? 6 : 4);

    for (var x = 15.0; x < size.width; x += 22) {
      for (var y = 15.0; y < size.height; y += 22) {
        canvas.drawCircle(Offset(x, y), 0.8, dotPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _MultiTenantPainter extends CustomPainter {
  final bool isDark;
  final Color primaryColor;

  _MultiTenantPainter({required this.isDark, required this.primaryColor});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);

    // Draw subtle grid pattern
    final gridPaint = Paint()
      ..color = (isDark ? Colors.white : Colors.black).withAlpha(isDark ? 8 : 5)
      ..strokeWidth = 1;

    for (var i = 0; i < size.width; i += 30) {
      canvas.drawLine(Offset(i.toDouble(), 0), Offset(i.toDouble(), size.height), gridPaint);
    }
    for (var i = 0; i < size.height; i += 30) {
      canvas.drawLine(Offset(0, i.toDouble()), Offset(size.width, i.toDouble()), gridPaint);
    }

    // Draw connection lines from center to tenant positions
    final linePaint = Paint()
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;

    final tenantPositions = [
      (x: 0.7, y: -0.55, color: const Color(0xFF3B82F6)),
      (x: 0.7, y: 0.55, color: const Color(0xFF10B981)),
      (x: -0.7, y: 0.55, color: const Color(0xFFF59E0B)),
      (x: -0.7, y: -0.55, color: const Color(0xFF8B5CF6)),
    ];

    for (final pos in tenantPositions) {
      final endPoint = Offset(
        center.dx + pos.x * size.width * 0.35,
        center.dy + pos.y * size.height * 0.35,
      );

      // Create gradient line
      linePaint.shader = LinearGradient(
        colors: [
          primaryColor.withAlpha(100),
          pos.color.withAlpha(60),
        ],
      ).createShader(Rect.fromPoints(center, endPoint));

      canvas.drawLine(center, endPoint, linePaint);

      // Draw small dots along the line (data flow effect)
      final dotPaint = Paint()..color = pos.color.withAlpha(80);
      for (var t = 0.3; t < 0.8; t += 0.2) {
        final dotPos = Offset(
          center.dx + (endPoint.dx - center.dx) * t,
          center.dy + (endPoint.dy - center.dy) * t,
        );
        canvas.drawCircle(dotPos, 2, dotPaint);
      }
    }

    // Draw concentric rings around center
    final ringPaint = Paint()
      ..color = primaryColor.withAlpha(15)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    canvas.drawCircle(center, 50, ringPaint);
    canvas.drawCircle(center, 80, ringPaint..color = primaryColor.withAlpha(10));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
