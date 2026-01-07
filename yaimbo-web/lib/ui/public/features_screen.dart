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
              ? [const Color(0xFF1a237e), const Color(0xFF0d1421)]
              : [const Color(0xFFE8EAF6), const Color(0xFFC5CAE9)],
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Stack(
        children: [
          // Tenant boxes
          Positioned(
            left: 30,
            top: 40,
            child: _buildTenantBox(context, 'Tenant A', Colors.blue),
          ),
          Positioned(
            right: 30,
            top: 40,
            child: _buildTenantBox(context, 'Tenant B', Colors.green),
          ),
          Positioned(
            left: 30,
            bottom: 40,
            child: _buildTenantBox(context, 'Tenant C', Colors.orange),
          ),
          Positioned(
            right: 30,
            bottom: 40,
            child: _buildTenantBox(context, 'Tenant D', Colors.purple),
          ),
          // Center proxy
          Center(
            child: Container(
              padding: const EdgeInsets.all(20),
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
              child: const Icon(Icons.hub, color: Colors.white, size: 32),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTenantBox(BuildContext context, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: color.withAlpha(30),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withAlpha(100)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.business, color: color, size: 18),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWafIllustration(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      height: 300,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [const Color(0xFF1B5E20), const Color(0xFF0d1421)]
              : [const Color(0xFFE8F5E9), const Color(0xFFC8E6C9)],
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Stack(
        children: [
          // Shield in center
          Center(
            child: Container(
              padding: const EdgeInsets.all(30),
              decoration: BoxDecoration(
                color: Colors.green.withAlpha(30),
                shape: BoxShape.circle,
              ),
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.green.withAlpha(50),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.shield,
                  size: 60,
                  color: isDark ? Colors.green[300] : Colors.green[700],
                ),
              ),
            ),
          ),
          // Blocked threats
          Positioned(
            left: 30,
            top: 50,
            child: _buildThreatIndicator(context, 'SQL Injection', Icons.close, Colors.red),
          ),
          Positioned(
            right: 30,
            top: 80,
            child: _buildThreatIndicator(context, 'XSS Attack', Icons.close, Colors.red),
          ),
          Positioned(
            left: 40,
            bottom: 60,
            child: _buildThreatIndicator(context, 'Path Traversal', Icons.close, Colors.red),
          ),
          // Allowed traffic
          Positioned(
            right: 40,
            bottom: 50,
            child: _buildThreatIndicator(context, 'Valid Request', Icons.check, Colors.green),
          ),
        ],
      ),
    );
  }

  Widget _buildThreatIndicator(BuildContext context, String label, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withAlpha(25),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withAlpha(80)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 14),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w500,
              fontSize: 11,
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
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [const Color(0xFF0277BD), const Color(0xFF0d1421)]
              : [const Color(0xFFE1F5FE), const Color(0xFFB3E5FC)],
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          // Incoming traffic
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.blue.withAlpha(40),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.cloud, color: isDark ? Colors.blue[200] : Colors.blue[700], size: 20),
                const SizedBox(width: 8),
                Text(
                  'Incoming Traffic',
                  style: TextStyle(
                    color: isDark ? Colors.blue[200] : Colors.blue[700],
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // Arrow down
          Icon(Icons.arrow_downward, color: isDark ? Colors.blue[200] : Colors.blue[600]),
          const SizedBox(height: 16),
          // Load balancer
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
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
                Icon(Icons.shuffle, color: Colors.white, size: 20),
                SizedBox(width: 8),
                Text(
                  'Load Balancer',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // Arrows to backends
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.arrow_downward, color: isDark ? Colors.blue[200] : Colors.blue[600], size: 20),
              const SizedBox(width: 40),
              Icon(Icons.arrow_downward, color: isDark ? Colors.blue[200] : Colors.blue[600], size: 20),
              const SizedBox(width: 40),
              Icon(Icons.arrow_downward, color: isDark ? Colors.blue[200] : Colors.blue[600], size: 20),
            ],
          ),
          const SizedBox(height: 16),
          // Backend servers
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _buildServerBox(context, 'Server 1', Colors.green, true),
              _buildServerBox(context, 'Server 2', Colors.green, true),
              _buildServerBox(context, 'Server 3', Colors.red, false),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildServerBox(BuildContext context, String label, Color statusColor, bool healthy) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: statusColor.withAlpha(20),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: statusColor.withAlpha(100)),
      ),
      child: Column(
        children: [
          Icon(Icons.dns, color: statusColor, size: 20),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: statusColor,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            healthy ? 'Healthy' : 'Down',
            style: TextStyle(
              fontSize: 9,
              color: statusColor.withAlpha(180),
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
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [const Color(0xFF4A148C), const Color(0xFF0d1421)]
              : [const Color(0xFFF3E5F5), const Color(0xFFE1BEE7)],
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Metric cards row
          Row(
            children: [
              Expanded(child: _buildMetricCard(context, '12.4K', 'RPS', Colors.blue)),
              const SizedBox(width: 12),
              Expanded(child: _buildMetricCard(context, '23ms', 'Latency', Colors.green)),
              const SizedBox(width: 12),
              Expanded(child: _buildMetricCard(context, '0.02%', 'Errors', Colors.orange)),
            ],
          ),
          const SizedBox(height: 20),
          // Mini chart visualization
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: isDark ? Colors.white.withAlpha(10) : Colors.white.withAlpha(150),
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.all(16),
              child: CustomPaint(
                painter: _ChartPainter(
                  color: isDark ? Colors.purple[200]! : Colors.purple[400]!,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricCard(BuildContext context, String value, String label, Color color) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withAlpha(25),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withAlpha(60)),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              color: color.withAlpha(180),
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
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [const Color(0xFFFF6F00), const Color(0xFF0d1421)]
              : [const Color(0xFFFFF3E0), const Color(0xFFFFE0B2)],
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Stack(
        children: [
          // Certificate visual
          Center(
            child: Container(
              width: 180,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: isDark ? Colors.white.withAlpha(15) : Colors.white.withAlpha(200),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isDark ? Colors.amber.withAlpha(100) : Colors.amber.withAlpha(150),
                  width: 2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.amber.withAlpha(30),
                    blurRadius: 20,
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.workspace_premium,
                    size: 48,
                    color: isDark ? Colors.amber[300] : Colors.amber[700],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'TLS Certificate',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.amber[200] : Colors.amber[800],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.green.withAlpha(30),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.check_circle, color: Colors.green[600], size: 14),
                        const SizedBox(width: 4),
                        Text(
                          'Valid',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.green[600],
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '*.example.com',
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark ? Colors.white60 : Colors.black54,
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Lock icon
          Positioned(
            right: 30,
            top: 30,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.green.withAlpha(30),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.lock, color: Colors.green[600], size: 24),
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
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [const Color(0xFFB71C1C), const Color(0xFF0d1421)]
              : [const Color(0xFFFFEBEE), const Color(0xFFFFCDD2)],
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Stack(
        children: [
          // Shield barrier
          Center(
            child: Container(
              width: 200,
              height: 140,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.blue.withAlpha(isDark ? 60 : 80),
                    Colors.blue.withAlpha(isDark ? 30 : 40),
                  ],
                ),
                borderRadius: BorderRadius.circular(100),
                border: Border.all(
                  color: Colors.blue.withAlpha(100),
                  width: 3,
                ),
              ),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.shield,
                      size: 48,
                      color: isDark ? Colors.blue[200] : Colors.blue[600],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Protected',
                      style: TextStyle(
                        color: isDark ? Colors.blue[200] : Colors.blue[700],
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // Blocked attacks (left side)
          Positioned(
            left: 20,
            top: 40,
            child: _buildAttackArrow(context, '→', Colors.red),
          ),
          Positioned(
            left: 10,
            top: 100,
            child: _buildAttackArrow(context, '→', Colors.red),
          ),
          Positioned(
            left: 25,
            bottom: 60,
            child: _buildAttackArrow(context, '→', Colors.red),
          ),
          // Blocked indicator
          Positioned(
            left: 60,
            top: 130,
            child: Icon(Icons.block, color: Colors.red.withAlpha(180), size: 28),
          ),
          // Allowed traffic (right side)
          Positioned(
            right: 30,
            top: 100,
            child: _buildAllowedTraffic(context),
          ),
        ],
      ),
    );
  }

  Widget _buildAttackArrow(BuildContext context, String arrow, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withAlpha(30),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.bug_report, color: color, size: 14),
          const SizedBox(width: 4),
          Text(
            arrow,
            style: TextStyle(color: color, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  Widget _buildAllowedTraffic(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.green.withAlpha(30),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.green.withAlpha(80)),
      ),
      child: Column(
        children: [
          Icon(Icons.check_circle, color: Colors.green[600], size: 20),
          const SizedBox(height: 4),
          Text(
            'Allowed',
            style: TextStyle(
              fontSize: 10,
              color: Colors.green[600],
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _ChartPainter extends CustomPainter {
  final Color color;

  _ChartPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;

    final fillPaint = Paint()
      ..color = color.withAlpha(50)
      ..style = PaintingStyle.fill;

    final path = Path();
    final fillPath = Path();

    // Generate a simple wave pattern
    final points = <Offset>[];
    for (var i = 0; i <= 10; i++) {
      final x = i * size.width / 10;
      final y = size.height * 0.5 +
          (i % 2 == 0 ? -20 : 20) * (1 + (i / 10));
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
