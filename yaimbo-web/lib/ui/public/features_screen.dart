import 'dart:async';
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
                    textAlign: TextAlign.center,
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
              widget: const _TenantSwitcherWidget(),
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
              widget: const _ThreatScannerWidget(),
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
              widget: const _ServerSimulatorWidget(),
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
              widget: const _TrafficClickerWidget(),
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
              widget: const _DomainProtectorWidget(),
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
              widget: const _ShieldDefenseWidget(),
            ),
            _buildFeatureSection(
              context,
              title: 'AI Security Assistant',
              description:
                  'Get intelligent, AI-powered recommendations for WAF configuration and threat analysis. Available on Professional tier and above.',
              features: [
                'AI-powered WAF rule recommendations',
                'Intelligent threat analysis',
                'Proactive security monitoring',
                'Automated false positive detection',
                'Email alerts for security issues',
              ],
              icon: Icons.psychology,
              reversed: false,
              widget: const _AiAssistantWidget(),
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
    required Widget widget,
  }) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 800;

    final textContent = Column(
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
    );

    final widgetContent = SizedBox(height: 300, child: widget);

    if (isWide) {
      final content = [
        Expanded(child: textContent),
        const SizedBox(width: 80),
        Expanded(child: widgetContent),
      ];

      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 80, vertical: 60),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: reversed ? content.reversed.toList() : content,
        ),
      );
    } else {
      // Mobile: widget on top, text below
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(height: 220, child: widget),
            const SizedBox(height: 24),
            textContent,
          ],
        ),
      );
    }
  }
}

// =============================================================================
// 1. TENANT TRAFFIC SPLITTER WIDGET - Multi-Tenant Architecture
// =============================================================================

class _TenantSwitcherWidget extends StatefulWidget {
  const _TenantSwitcherWidget();

  @override
  State<_TenantSwitcherWidget> createState() => _TenantSwitcherWidgetState();
}

class _TrafficRequest {
  final String domain;
  final int tenantIndex;
  final Color color;
  double progress = 0;
  final int id;
  bool hasReachedRouter = false;
  bool isExploding = false;
  double explosionProgress = 0;

  _TrafficRequest({
    required this.domain,
    required this.tenantIndex,
    required this.color,
    required this.id,
  });
}

class _TenantExplosionParticle {
  double x;
  double y;
  final double vx;
  final double vy;
  double life;
  final Color color;
  final int id;
  final int tenantIndex;

  _TenantExplosionParticle({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.color,
    required this.id,
    required this.tenantIndex,
    this.life = 1.0,
  });
}

class _TenantSwitcherWidgetState extends State<_TenantSwitcherWidget>
    with SingleTickerProviderStateMixin {
  final List<_TrafficRequest> _requests = [];
  final List<_TenantExplosionParticle> _explosions = [];
  final List<int> _tenantCounts = [0, 0, 0, 0];
  final List<bool> _tenantEnabled = [true, true, true, true];
  Timer? _spawnTimer;
  Timer? _moveTimer;
  int _nextId = 0;
  int _nextExplosionId = 0;
  late AnimationController _routerPulse;

  static const _tenants = [
    (name: 'acme.io', color: Color(0xFF3B82F6)),
    (name: 'tech.co', color: Color(0xFF10B981)),
    (name: 'data.dev', color: Color(0xFFF59E0B)),
    (name: 'api.app', color: Color(0xFF8B5CF6)),
  ];

  static const _routerPosition = 0.35; // Where router is horizontally

  @override
  void initState() {
    super.initState();
    _routerPulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _startSimulation();
  }

  void _startSimulation() {
    _spawnTimer = Timer.periodic(const Duration(milliseconds: 400), (_) {
      if (_requests.length < 12) {
        _spawnRequest();
      }
    });

    _moveTimer = Timer.periodic(const Duration(milliseconds: 16), (_) {
      setState(() {
        for (final req in _requests) {
          if (req.isExploding) {
            // Animate explosion progress for blocked requests
            req.explosionProgress += 0.05;
          } else if (!req.hasReachedRouter) {
            req.progress += 0.02;
            if (req.progress >= _routerPosition) {
              req.hasReachedRouter = true;
              _routerPulse.forward(from: 0);
              // If tenant is disabled, start explosion
              if (!_tenantEnabled[req.tenantIndex]) {
                req.isExploding = true;
                _spawnExplosion(req);
              }
            }
          } else if (_tenantEnabled[req.tenantIndex]) {
            // Only continue if tenant is enabled
            req.progress += 0.025;
          } else if (!req.isExploding) {
            // Tenant became disabled while request was waiting - explode it
            req.isExploding = true;
            _spawnExplosion(req);
          }
        }

        // Update explosion particles
        for (final particle in _explosions) {
          particle.life -= 0.03;
        }
        _explosions.removeWhere((p) => p.life <= 0);

        // Remove requests that reached their tenant (only if enabled) or finished exploding
        _requests.removeWhere((req) {
          if (req.isExploding) {
            return req.explosionProgress >= 1.0;
          }
          if (req.progress >= 1.0 && _tenantEnabled[req.tenantIndex]) {
            _tenantCounts[req.tenantIndex]++;
            return true;
          }
          return false;
        });
      });
    });
  }

  void _spawnRequest() {
    final random = math.Random();
    final tenantIndex = random.nextInt(4);
    final tenant = _tenants[tenantIndex];

    _requests.add(
      _TrafficRequest(
        domain: tenant.name,
        tenantIndex: tenantIndex,
        color: tenant.color,
        id: _nextId++,
      ),
    );
  }

  void _spawnExplosion(_TrafficRequest req) {
    final random = math.Random();
    // Create 8-12 particles with the tenant's color
    final particleCount = 8 + random.nextInt(5);
    for (int i = 0; i < particleCount; i++) {
      final angle = random.nextDouble() * math.pi * 2;
      final speed = 1.0 + random.nextDouble() * 2.0;
      _explosions.add(
        _TenantExplosionParticle(
          x: _routerPosition,
          y: 0,
          vx: math.cos(angle) * speed,
          vy: math.sin(angle) * speed,
          color: req.color,
          id: _nextExplosionId++,
          tenantIndex: req.tenantIndex,
        ),
      );
    }
  }

  @override
  void dispose() {
    _spawnTimer?.cancel();
    _moveTimer?.cancel();
    _routerPulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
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
          color: isDark
              ? Colors.white.withAlpha(10)
              : Colors.black.withAlpha(8),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final widgetWidth = constraints.maxWidth;
            final widgetHeight = constraints.maxHeight;
            return Stack(
              children: [
                // Background lanes painter
                Positioned.fill(
                  child: CustomPaint(
                    painter: _TenantLanesPainter(isDark: isDark),
                  ),
                ),

                // Yaimbo logo hub in the middle-left
                Positioned(
                  left: widgetWidth * _routerPosition - 25,
                  top: widgetHeight / 2 - 25,
                  child: AnimatedBuilder(
                    animation: _routerPulse,
                    builder: (context, child) {
                      final glow = _routerPulse.value;
                      return Container(
                        width: 50,
                        height: 50,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              const Color(0xFF8B5CF6),
                              const Color(0xFF7C3AED),
                            ],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(
                                0xFF8B5CF6,
                              ).withAlpha((60 + glow * 60).toInt()),
                              blurRadius: 15 + glow * 10,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                        child: const Center(
                          child: Text(
                            'Y',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 28,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),

                // Flying requests
                ..._requests.map(
                  (req) => _buildFlyingRequest(
                    req,
                    isDark,
                    widgetWidth,
                    widgetHeight,
                  ),
                ),

                // Explosion particles
                ..._explosions.map(
                  (p) => _buildExplosionParticle(p, widgetWidth, widgetHeight),
                ),

                // Tenant destinations on the right
                ..._buildTenantDestinations(isDark, widgetWidth, widgetHeight),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildFlyingRequest(
    _TrafficRequest req,
    bool isDark,
    double widgetWidth,
    double widgetHeight,
  ) {
    // Calculate position based on progress
    double x, y;

    if (!req.hasReachedRouter) {
      // Moving toward router (left to center-left)
      x = req.progress * widgetWidth;
      y = widgetHeight / 2;
    } else {
      // Moving from router to tenant lane
      final routerX = widgetWidth * _routerPosition;
      final routerY = widgetHeight / 2;
      final targetY = _getTenantY(req.tenantIndex, widgetHeight);
      final targetX = widgetWidth - 80;

      final t = (req.progress - _routerPosition) / (1.0 - _routerPosition);
      x = routerX + (targetX - routerX) * t;
      y =
          routerY +
          (targetY - routerY) * math.min(t * 2, 1.0); // Quick vertical move
    }

    // Handle exploding requests - fade and shrink
    double opacity = 1.0;
    double scale = 1.0;
    if (req.isExploding) {
      opacity = (1.0 - req.explosionProgress).clamp(0.0, 1.0);
      scale = (1.0 - req.explosionProgress * 0.5).clamp(0.5, 1.0);
      if (opacity <= 0) {
        return const SizedBox.shrink();
      }
    }

    return Positioned(
      left: x,
      top: y - 10,
      child: Transform.scale(
        scale: scale,
        child: Opacity(
          opacity: opacity,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            decoration: BoxDecoration(
              color: req.color.withAlpha(isDark ? 40 : 25),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: req.color.withAlpha(80)),
            ),
            child: Text(
              req.domain,
              style: TextStyle(
                fontSize: 8,
                fontWeight: FontWeight.w600,
                color: req.color,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildExplosionParticle(
    _TenantExplosionParticle p,
    double widgetWidth,
    double widgetHeight,
  ) {
    // Calculate screen position - explosion happens at router
    final routerX = widgetWidth * _routerPosition;
    final routerY = widgetHeight / 2;

    // Particles spread from router position
    final screenX = routerX + (1.0 - p.life) * p.vx * 25;
    final screenY = routerY + (1.0 - p.life) * p.vy * 25;

    return Positioned(
      left: screenX,
      top: screenY,
      child: Opacity(
        opacity: p.life.clamp(0.0, 1.0),
        child: Container(
          width: 6 * p.life,
          height: 6 * p.life,
          decoration: BoxDecoration(
            color: p.color,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: p.color.withAlpha(100),
                blurRadius: 4,
                spreadRadius: 1,
              ),
            ],
          ),
        ),
      ),
    );
  }

  double _getTenantY(int index, double height) {
    // Distribute 4 tenants vertically
    final spacing = (height - 80) / 3;
    return 40 + index * spacing;
  }

  List<Widget> _buildTenantDestinations(
    bool isDark,
    double widgetWidth,
    double widgetHeight,
  ) {
    return List.generate(4, (i) {
      final tenant = _tenants[i];
      final y = _getTenantY(i, widgetHeight);
      final isEnabled = _tenantEnabled[i];

      return Positioned(
        key: ValueKey('tenant_dest_$i'),
        right: 10,
        top: y - 18,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: () {
              setState(() {
                _tenantEnabled[i] = !_tenantEnabled[i];
                // When re-enabled, requests at router will start moving again
              });
            },
            child: AnimatedOpacity(
              key: ValueKey('tenant_opacity_$i'),
              duration: const Duration(milliseconds: 200),
              opacity: isEnabled ? 1.0 : 0.4,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: tenant.color.withAlpha(isDark ? 30 : 20),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isEnabled
                        ? tenant.color.withAlpha(60)
                        : (isDark ? Colors.white24 : Colors.black26),
                    width: isEnabled ? 1 : 2,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isEnabled ? Icons.dns_rounded : Icons.block_rounded,
                      size: 14,
                      color: isEnabled
                          ? tenant.color
                          : (isDark ? Colors.white54 : Colors.black45),
                    ),
                    const SizedBox(width: 6),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          tenant.name,
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                            color: isEnabled
                                ? tenant.color
                                : (isDark ? Colors.white54 : Colors.black45),
                          ),
                        ),
                        Text(
                          isEnabled ? '${_tenantCounts[i]} req' : 'disabled',
                          style: TextStyle(
                            fontSize: 8,
                            color: isDark ? Colors.white54 : Colors.black45,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}

class _TenantLanesPainter extends CustomPainter {
  final bool isDark;

  _TenantLanesPainter({required this.isDark});

  static const _colors = [
    Color(0xFF3B82F6),
    Color(0xFF10B981),
    Color(0xFFF59E0B),
    Color(0xFF8B5CF6),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final routerX = size.width * 0.35;
    final routerY = size.height / 2;

    // Draw subtle grid
    final gridPaint = Paint()
      ..color = (isDark ? Colors.white : Colors.black).withAlpha(isDark ? 6 : 4)
      ..strokeWidth = 1;

    for (var x = 0.0; x < size.width; x += 25) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (var y = 0.0; y < size.height; y += 25) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // Draw input lane
    final inputPaint = Paint()
      ..color = (isDark ? Colors.white : Colors.black).withAlpha(20)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;

    canvas.drawLine(
      Offset(0, routerY),
      Offset(routerX - 25, routerY),
      inputPaint,
    );

    // Draw output lanes to each tenant
    for (var i = 0; i < 4; i++) {
      final spacing = (size.height - 80) / 3;
      final targetY = 40 + i * spacing;
      final targetX = size.width - 80;

      final lanePaint = Paint()
        ..color = _colors[i].withAlpha(30)
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke;

      final path = Path()
        ..moveTo(routerX + 25, routerY)
        ..quadraticBezierTo(routerX + 60, routerY, routerX + 80, targetY)
        ..lineTo(targetX, targetY);

      canvas.drawPath(path, lanePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _TenantLanesPainter oldDelegate) =>
      isDark != oldDelegate.isDark;
}

// =============================================================================
// 2. THREAT SCANNER WIDGET - OWASP WAF Protection (Brick Wall Design)
// =============================================================================

class _ThreatScannerWidget extends StatefulWidget {
  const _ThreatScannerWidget();

  @override
  State<_ThreatScannerWidget> createState() => _ThreatScannerWidgetState();
}

class _RequestData {
  final String label;
  final bool isMalicious;
  final bool willBeBlocked;
  double progress = 0;
  final int id;
  bool hasHitWall = false;
  double explosionProgress = 0; // 0 = not exploding, 0-1 = exploding animation

  _RequestData({
    required this.label,
    required this.isMalicious,
    required this.willBeBlocked,
    required this.id,
  });
}

class _ExplosionParticle {
  final double x;
  final double y;
  final double vx;
  final double vy;
  double life;
  final Color color;
  final int id;

  _ExplosionParticle({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.color,
    required this.id,
    this.life = 1.0,
  });
}

class _ThreatScannerWidgetState extends State<_ThreatScannerWidget>
    with SingleTickerProviderStateMixin {
  final List<_RequestData> _requests = [];
  final List<_ExplosionParticle> _explosions = [];
  int _blockedCount = 0;
  int _passedCount = 0;
  int _paranoiaLevel = 2;
  Timer? _spawnTimer;
  Timer? _moveTimer;
  int _nextId = 0;
  int _nextExplosionId = 0;
  late AnimationController _wallPulse;

  static const _attackLabels = ['SQLi', 'XSS', 'RCE', 'LFI', 'SSRF', 'XXE'];
  static const _cleanLabels = [
    'GET /api',
    'POST /auth',
    'PUT /data',
    'GET /users',
  ];

  static const _wallPosition = 0.5;

  @override
  void initState() {
    super.initState();
    _wallPulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _startSimulation();
  }

  double _getBlockRate(int paranoia) {
    return switch (paranoia) {
      0 => 0.0,
      1 => 0.5,
      2 => 0.75,
      3 => 0.875,
      4 => 1.0,
      _ => 0.75,
    };
  }

  void _startSimulation() {
    _spawnTimer = Timer.periodic(const Duration(milliseconds: 700), (_) {
      if (_requests.length < 8) {
        _spawnRequest();
      }
    });

    _moveTimer = Timer.periodic(const Duration(milliseconds: 16), (_) {
      setState(() {
        for (final req in _requests) {
          // If blocked and hit wall, don't move further - just animate explosion
          if (req.willBeBlocked && req.hasHitWall) {
            req.explosionProgress += 0.05; // Explosion animation speed
          } else {
            req.progress += 0.015;
          }
        }

        for (final req in _requests) {
          if (!req.hasHitWall && req.progress >= _wallPosition) {
            req.hasHitWall = true;
            if (req.willBeBlocked) {
              _blockedCount++;
              _wallPulse.forward(from: 0);
              // Spawn explosion particles
              _spawnExplosion(req);
            } else if (!req.isMalicious) {
              // Count clean traffic that passes through
              _passedCount++;
            }
          }
        }

        // Update explosion particles
        for (final particle in _explosions) {
          particle.life -= 0.03;
        }
        _explosions.removeWhere((p) => p.life <= 0);

        // Remove requests that passed through or finished exploding
        _requests.removeWhere((req) {
          if (req.willBeBlocked && req.hasHitWall) {
            return req.explosionProgress >= 1.0;
          }
          return req.progress >= 1.0;
        });
      });
    });
  }

  void _spawnExplosion(_RequestData req) {
    final random = math.Random();
    final baseX = _wallPosition;
    final baseY = 70 + (req.id % 4) * 45.0;

    // Create 8-12 particles
    final particleCount = 8 + random.nextInt(5);
    for (int i = 0; i < particleCount; i++) {
      final angle = random.nextDouble() * math.pi * 2;
      final speed = 1.0 + random.nextDouble() * 2.0;
      _explosions.add(
        _ExplosionParticle(
          x: baseX,
          y: baseY,
          vx: math.cos(angle) * speed,
          vy: math.sin(angle) * speed,
          color: const Color(0xFFEF4444),
          id: _nextExplosionId++,
        ),
      );
    }
  }

  void _spawnRequest() {
    final random = math.Random();
    final isMalicious = random.nextDouble() < 0.5;

    bool willBeBlocked = false;
    String label;

    if (isMalicious) {
      label = _attackLabels[random.nextInt(_attackLabels.length)];
      final blockRate = _getBlockRate(_paranoiaLevel);
      willBeBlocked = random.nextDouble() < blockRate;
    } else {
      label = _cleanLabels[random.nextInt(_cleanLabels.length)];
      willBeBlocked = false;
    }

    _requests.add(
      _RequestData(
        label: label,
        isMalicious: isMalicious,
        willBeBlocked: willBeBlocked,
        id: _nextId++,
      ),
    );
  }

  @override
  void dispose() {
    _spawnTimer?.cancel();
    _moveTimer?.cancel();
    _wallPulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const wafGreen = Color(0xFF10B981);
    const wafRed = Color(0xFFEF4444);

    return Container(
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
          color: isDark
              ? Colors.white.withAlpha(10)
              : Colors.black.withAlpha(8),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final widgetWidth = constraints.maxWidth;
            return Stack(
              children: [
                // Brick wall
                Positioned.fill(
                  child: AnimatedBuilder(
                    animation: _wallPulse,
                    builder: (context, child) {
                      return CustomPaint(
                        painter: _BrickWallPainter(
                          isDark: isDark,
                          pulseValue: _wallPulse.value,
                        ),
                      );
                    },
                  ),
                ),

                // Yaimbo logo under the wall
                Positioned(
                  left: widgetWidth * 0.5 - 14,
                  bottom: 8,
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(6),
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF8B5CF6), Color(0xFF7C3AED)],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF8B5CF6).withAlpha(40),
                          blurRadius: 8,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                    child: const Center(
                      child: Text(
                        'Y',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),

                // Flying requests
                ..._requests.map(
                  (req) => _buildFlyingRequest(req, isDark, widgetWidth),
                ),

                // Explosion particles
                ..._explosions.map(
                  (p) => _buildExplosionParticle(p, widgetWidth),
                ),

                // Paranoia level slider
                Positioned(
                  top: 12,
                  left: 12,
                  right: 12,
                  child: Row(
                    children: [
                      Text(
                        'Paranoia: $_paranoiaLevel',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: isDark ? Colors.white70 : Colors.black54,
                        ),
                      ),
                      Expanded(
                        child: SliderTheme(
                          data: SliderThemeData(
                            trackHeight: 3,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 6,
                            ),
                            activeTrackColor: wafGreen,
                            inactiveTrackColor: wafGreen.withAlpha(30),
                            thumbColor: wafGreen,
                            overlayColor: wafGreen.withAlpha(20),
                          ),
                          child: Slider(
                            value: _paranoiaLevel.toDouble(),
                            min: 0,
                            max: 4,
                            divisions: 4,
                            onChanged: (v) =>
                                setState(() => _paranoiaLevel = v.round()),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Counters
                Positioned(
                  bottom: 12,
                  left: 12,
                  child: _buildCounter(
                    'Blocked',
                    _blockedCount,
                    wafRed,
                    Icons.block_rounded,
                    isDark,
                  ),
                ),
                Positioned(
                  bottom: 12,
                  right: 12,
                  child: _buildCounter(
                    'Passed',
                    _passedCount,
                    wafGreen,
                    Icons.check_circle_rounded,
                    isDark,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildFlyingRequest(
    _RequestData req,
    bool isDark,
    double widgetWidth,
  ) {
    final color = req.isMalicious
        ? const Color(0xFFEF4444)
        : const Color(0xFF10B981);

    // Calculate position - blocked requests stop at wall
    double displayProgress = req.progress;
    if (req.willBeBlocked && req.hasHitWall) {
      displayProgress = _wallPosition; // Stop at wall
    }

    // Fade out blocked requests as they explode
    double opacity = 1.0;
    if (req.willBeBlocked && req.hasHitWall) {
      opacity = (1.0 - req.explosionProgress).clamp(0.0, 1.0);
      if (opacity <= 0) {
        return const SizedBox.shrink();
      }
    }

    // Scale down blocked requests as they explode (shrink effect)
    double scale = 1.0;
    if (req.willBeBlocked && req.hasHitWall) {
      scale = (1.0 - req.explosionProgress * 0.5).clamp(0.5, 1.0);
    }

    // Use widget width for positioning (requests travel from 0 to ~90% of width)
    final travelWidth = widgetWidth * 0.9;
    return Positioned(
      left: displayProgress * travelWidth + 10,
      top: 70 + (req.id % 4) * 45.0,
      child: Transform.scale(
        scale: scale,
        child: Opacity(
          opacity: opacity,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: color.withAlpha(isDark ? 30 : 20),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: color.withAlpha(60)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  req.isMalicious ? Icons.warning_rounded : Icons.check_rounded,
                  size: 12,
                  color: color,
                ),
                const SizedBox(width: 4),
                Text(
                  req.label,
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildExplosionParticle(_ExplosionParticle p, double widgetWidth) {
    // Calculate screen position from normalized coordinates
    // Use same travel width as flying requests for consistency
    final travelWidth = widgetWidth * 0.9;
    final screenX = p.x * travelWidth + 10 + (1.0 - p.life) * p.vx * 30;
    final screenY = p.y + (1.0 - p.life) * p.vy * 30;

    return Positioned(
      left: screenX,
      top: screenY,
      child: Opacity(
        opacity: p.life.clamp(0.0, 1.0),
        child: Container(
          width: 6 * p.life,
          height: 6 * p.life,
          decoration: BoxDecoration(
            color: p.color,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: p.color.withAlpha(100),
                blurRadius: 4,
                spreadRadius: 1,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCounter(
    String label,
    int count,
    Color color,
    IconData icon,
    bool isDark,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withAlpha(isDark ? 25 : 15),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withAlpha(40)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Text(
            '$count',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _BrickWallPainter extends CustomPainter {
  final bool isDark;
  final double pulseValue;

  _BrickWallPainter({required this.isDark, required this.pulseValue});

  @override
  void paint(Canvas canvas, Size size) {
    final wallX = size.width * 0.5;
    final wallWidth = 20.0;
    final brickHeight = 12.0;
    final mortarGap = 2.0;

    // Wall starts below slider and ends above counters
    final wallTop = 50.0;
    final wallBottom = size.height - 50.0;
    final wallHeight = wallBottom - wallTop;

    final brickColor = isDark
        ? const Color(0xFF7C3AED)
        : const Color(0xFF8B5CF6);
    final mortarColor = isDark
        ? const Color(0xFF1E1B4B)
        : const Color(0xFFEDE9FE);

    final wallRect = Rect.fromLTWH(
      wallX - wallWidth / 2,
      wallTop,
      wallWidth,
      wallHeight,
    );
    canvas.drawRect(wallRect, Paint()..color = mortarColor);

    final brickPaint = Paint()..color = brickColor;

    int row = 0;
    for (
      double y = wallTop + mortarGap;
      y < wallBottom;
      y += brickHeight + mortarGap
    ) {
      final offset = (row % 2 == 0) ? 0.0 : wallWidth * 0.3;
      final brickRect = Rect.fromLTWH(
        wallX - wallWidth / 2 + mortarGap + offset * 0.1,
        y,
        wallWidth - mortarGap * 2,
        brickHeight,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(brickRect, const Radius.circular(2)),
        brickPaint,
      );
      row++;
    }

    if (pulseValue > 0) {
      final glowPaint = Paint()
        ..color = brickColor.withAlpha((100 * pulseValue).toInt())
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 15 + pulseValue * 10);
      canvas.drawRect(
        Rect.fromLTWH(
          wallX - wallWidth / 2 - 10,
          wallTop,
          wallWidth + 20,
          wallHeight,
        ),
        glowPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BrickWallPainter oldDelegate) =>
      isDark != oldDelegate.isDark || pulseValue != oldDelegate.pulseValue;
}

// =============================================================================
// 3. SERVER SIMULATOR WIDGET - Intelligent Load Balancing
// =============================================================================

class _ServerSimulatorWidget extends StatefulWidget {
  const _ServerSimulatorWidget();

  @override
  State<_ServerSimulatorWidget> createState() => _ServerSimulatorWidgetState();
}

class _ServerState {
  bool isOnline;
  String name;
  Color color;
  int requestCount = 0;

  _ServerState({
    required this.isOnline,
    required this.name,
    required this.color,
  });
}

class _TrafficDot {
  double progress;
  int targetServer;
  final int id;

  _TrafficDot({
    required this.progress,
    required this.targetServer,
    required this.id,
  });
}

class _ServerSimulatorWidgetState extends State<_ServerSimulatorWidget>
    with SingleTickerProviderStateMixin {
  late List<_ServerState> _servers;
  final List<_TrafficDot> _dots = [];
  Timer? _spawnTimer;
  Timer? _moveTimer;
  int _nextDotId = 0;
  late AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _servers = [
      _ServerState(
        isOnline: true,
        name: 'Server 1',
        color: const Color(0xFF10B981),
      ),
      _ServerState(
        isOnline: true,
        name: 'Server 2',
        color: const Color(0xFF10B981),
      ),
      _ServerState(
        isOnline: true,
        name: 'Server 3',
        color: const Color(0xFF10B981),
      ),
    ];

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);

    _startSimulation();
  }

  void _startSimulation() {
    _spawnTimer = Timer.periodic(const Duration(milliseconds: 300), (_) {
      if (_dots.length < 15) {
        _spawnDot();
      }
    });

    _moveTimer = Timer.periodic(const Duration(milliseconds: 16), (_) {
      setState(() {
        for (final dot in _dots) {
          dot.progress += 0.02;
        }

        final toRemove = <_TrafficDot>[];
        for (final dot in _dots) {
          if (dot.progress >= 1.0) {
            if (_servers[dot.targetServer].isOnline) {
              _servers[dot.targetServer].requestCount++;
            }
            toRemove.add(dot);
          }
        }
        _dots.removeWhere(toRemove.contains);
      });
    });
  }

  void _spawnDot() {
    final onlineServers = _servers
        .asMap()
        .entries
        .where((e) => e.value.isOnline)
        .toList();
    if (onlineServers.isEmpty) return;

    final targetIndex =
        onlineServers[math.Random().nextInt(onlineServers.length)].key;
    _dots.add(
      _TrafficDot(progress: 0, targetServer: targetIndex, id: _nextDotId++),
    );
  }

  void _toggleServer(int index) {
    setState(() {
      _servers[index].isOnline = !_servers[index].isOnline;
      _servers[index].color = _servers[index].isOnline
          ? const Color(0xFF10B981)
          : const Color(0xFFF59E0B);

      // Redistribute in-flight dots
      for (final dot in _dots) {
        if (dot.targetServer == index &&
            !_servers[index].isOnline &&
            dot.progress < 0.5) {
          final onlineServers = _servers
              .asMap()
              .entries
              .where((e) => e.value.isOnline)
              .toList();
          if (onlineServers.isNotEmpty) {
            dot.targetServer =
                onlineServers[math.Random().nextInt(onlineServers.length)].key;
          }
        }
      }
    });
  }

  @override
  void dispose() {
    _spawnTimer?.cancel();
    _moveTimer?.cancel();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const lbBlue = Color(0xFF3B82F6);

    return Container(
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
          color: isDark
              ? Colors.white.withAlpha(10)
              : Colors.black.withAlpha(8),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: CustomPaint(
          painter: _TrafficFlowPainter(
            dots: _dots,
            servers: _servers,
            isDark: isDark,
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                // Incoming traffic indicator
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: lbBlue.withAlpha(isDark ? 30 : 20),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: lbBlue.withAlpha(50)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.cloud_outlined, color: lbBlue, size: 16),
                      const SizedBox(width: 6),
                      Text(
                        'Incoming Traffic',
                        style: TextStyle(
                          color: lbBlue,
                          fontWeight: FontWeight.w600,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),

                const Spacer(),

                // Load balancer - Yaimbo logo
                AnimatedBuilder(
                  animation: _pulseController,
                  builder: (context, child) {
                    return Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF8B5CF6), Color(0xFF7C3AED)],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF8B5CF6).withAlpha(
                              60 + (_pulseController.value * 40).toInt(),
                            ),
                            blurRadius: 15 + _pulseController.value * 10,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                      child: const Center(
                        child: Text(
                          'Y',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    );
                  },
                ),

                const Spacer(),

                // Server boxes - positioned to match traffic flow lines
                LayoutBuilder(
                  builder: (context, constraints) {
                    final serverXs = [0.1, 0.5, 0.9];
                    const boxWidth = 75.0;
                    return SizedBox(
                      height: 80,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: List.generate(3, (i) {
                          final x =
                              constraints.maxWidth * serverXs[i] - boxWidth / 2;
                          return Positioned(
                            left: x,
                            child: _buildServerBox(i, isDark),
                          );
                        }),
                      ),
                    );
                  },
                ),

                const SizedBox(height: 8),

                // Hint
                Text(
                  'Tap servers to toggle offline',
                  style: TextStyle(
                    fontSize: 9,
                    color: isDark ? Colors.white38 : Colors.black26,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildServerBox(int index, bool isDark) {
    final server = _servers[index];

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => _toggleServer(index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: 75,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: server.color.withAlpha(isDark ? 25 : 15),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: server.color.withAlpha(60)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: server.color.withAlpha(40),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Icon(
                  server.isOnline ? Icons.dns_rounded : Icons.power_off_rounded,
                  size: 16,
                  color: server.color,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                server.name,
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w600,
                  color: server.color,
                ),
              ),
              Text(
                server.isOnline ? '${server.requestCount}' : 'Offline',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: server.color.withAlpha(180),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TrafficFlowPainter extends CustomPainter {
  final List<_TrafficDot> dots;
  final List<_ServerState> servers;
  final bool isDark;

  _TrafficFlowPainter({
    required this.dots,
    required this.servers,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final centerX = size.width / 2;
    final topY = 50.0;
    final lbY = size.height * 0.45;
    final serverY = size.height * 0.78;
    final serverXs = [size.width * 0.1, size.width * 0.5, size.width * 0.9];

    // Draw flow lines
    final linePaint = Paint()
      ..color = (isDark ? Colors.white : Colors.black).withAlpha(
        isDark ? 15 : 10,
      )
      ..strokeWidth = 1.5;

    // Top to LB
    canvas.drawLine(
      Offset(centerX, topY),
      Offset(centerX, lbY - 20),
      linePaint,
    );

    // LB to servers
    for (var i = 0; i < 3; i++) {
      if (servers[i].isOnline) {
        canvas.drawLine(
          Offset(centerX, lbY + 20),
          Offset(serverXs[i], serverY - 55),
          linePaint,
        );
      }
    }

    // Draw traffic dots
    for (final dot in dots) {
      final color = const Color(0xFF3B82F6);
      double x, y;

      if (dot.progress < 0.35) {
        // Moving to LB
        final t = dot.progress / 0.35;
        x = centerX;
        y = topY + (lbY - 20 - topY) * t;
      } else {
        // Moving to server
        final t = (dot.progress - 0.35) / 0.65;
        final targetX = serverXs[dot.targetServer];
        x = centerX + (targetX - centerX) * t;
        y = (lbY + 20) + (serverY - 55 - lbY - 20) * t;
      }

      final dotPaint = Paint()..color = color;
      canvas.drawCircle(Offset(x, y), 3, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _TrafficFlowPainter oldDelegate) => true;
}

// =============================================================================
// 4. TRAFFIC CLICKER WIDGET - Real-Time Analytics
// =============================================================================

class _TrafficClickerWidget extends StatefulWidget {
  const _TrafficClickerWidget();

  @override
  State<_TrafficClickerWidget> createState() => _TrafficClickerWidgetState();
}

class _TrafficClickerWidgetState extends State<_TrafficClickerWidget>
    with SingleTickerProviderStateMixin {
  int _totalRequests = 0;
  int _currentRps = 0;
  int _requestsThisSecond = 0;
  final List<int> _chartData = List.filled(60, 0, growable: true);
  Timer? _rpsTimer;
  Timer? _chartTimer;
  Timer? _burstTimer;
  Timer? _autoTrafficTimer;
  late AnimationController _rippleController;
  final math.Random _random = math.Random();

  @override
  void initState() {
    super.initState();
    _rippleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );

    // Update RPS every second
    _rpsTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() {
        _currentRps = _requestsThisSecond;
        _requestsThisSecond = 0;
      });
    });

    // Shift chart data - faster updates for smoother animation
    _chartTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      setState(() {
        _chartData.removeAt(0);
        _chartData.add(_currentRps);
      });
    });

    // Auto-generate background traffic for visual interest
    _autoTrafficTimer = Timer.periodic(const Duration(milliseconds: 300), (_) {
      if (!mounted) return;
      // Random small bursts: 0-3 requests at varying intervals
      final count = _random.nextInt(4);
      if (count > 0) {
        _addRequestsSilent(count);
      }
    });
  }

  void _addRequests(int count) {
    setState(() {
      _totalRequests += count;
      _requestsThisSecond += count;
    });
    _rippleController.forward(from: 0);
  }

  // Silent version for auto-traffic (no ripple animation)
  void _addRequestsSilent(int count) {
    setState(() {
      _totalRequests += count;
      _requestsThisSecond += count;
    });
  }

  @override
  void dispose() {
    _rpsTimer?.cancel();
    _chartTimer?.cancel();
    _burstTimer?.cancel();
    _autoTrafficTimer?.cancel();
    _rippleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const metricBlue = Color(0xFF3B82F6);
    const metricGreen = Color(0xFF10B981);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => _addRequests(1),
        onLongPressStart: (_) {
          // Burst mode
          _burstTimer = Timer.periodic(const Duration(milliseconds: 50), (
            timer,
          ) {
            if (!mounted) {
              timer.cancel();
              return;
            }
            _addRequests(5);
          });
        },
        onLongPressEnd: (_) {
          _burstTimer?.cancel();
          _burstTimer = null;
        },
        child: Container(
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
              color: isDark
                  ? Colors.white.withAlpha(10)
                  : Colors.black.withAlpha(8),
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Stack(
              children: [
                // Chart
                Positioned.fill(
                  child: CustomPaint(
                    painter: _LiveChartPainter(
                      data: _chartData,
                      isDark: isDark,
                    ),
                  ),
                ),

                // Ripple effect - positioned above the chart baseline
                Positioned(
                  top: 60,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: AnimatedBuilder(
                      animation: _rippleController,
                      builder: (context, child) {
                        return Container(
                          width: 100 + _rippleController.value * 50,
                          height: 100 + _rippleController.value * 50,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: metricBlue.withAlpha(
                              (30 * (1 - _rippleController.value)).toInt(),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),

                // Metrics overlay
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _buildMetricBox(
                            'RPS',
                            '$_currentRps',
                            metricBlue,
                            isDark,
                          ),
                          const SizedBox(width: 8),
                          _buildMetricBox(
                            'Total',
                            '$_totalRequests',
                            metricGreen,
                            isDark,
                          ),
                        ],
                      ),
                      const Spacer(),
                      Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: metricBlue.withAlpha(isDark ? 40 : 30),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.touch_app_rounded,
                                size: 18,
                                color: metricBlue,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Tap to generate traffic',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: metricBlue,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Center(
                        child: Text(
                          'Hold for burst mode',
                          style: TextStyle(
                            fontSize: 9,
                            color: isDark ? Colors.white38 : Colors.black26,
                          ),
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

  Widget _buildMetricBox(String label, String value, Color color, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.black.withAlpha(60)
            : Colors.white.withAlpha(220),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withAlpha(50)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 9,
              color: isDark ? Colors.white54 : Colors.black45,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _LiveChartPainter extends CustomPainter {
  final List<int> data;
  final bool isDark;

  _LiveChartPainter({required this.data, required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    if (data.isEmpty) return;

    final maxVal = data.reduce(math.max).clamp(10, 1000);
    final points = <Offset>[];

    for (var i = 0; i < data.length; i++) {
      final x = i * size.width / (data.length - 1);
      final y =
          size.height -
          (data[i] / maxVal) * size.height * 0.45 -
          size.height * 0.38;
      points.add(Offset(x, y));
    }

    // Fill - end at baseline level, not bottom
    final baselineY = size.height * 0.62;
    final fillPath = Path();
    fillPath.moveTo(0, baselineY);
    for (final p in points) {
      fillPath.lineTo(p.dx, p.dy);
    }
    fillPath.lineTo(size.width, baselineY);
    fillPath.close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          const Color(0xFF3B82F6).withAlpha(isDark ? 40 : 30),
          const Color(0xFF3B82F6).withAlpha(0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

    canvas.drawPath(fillPath, fillPaint);

    // Line
    if (points.length > 1) {
      final linePath = Path();
      linePath.moveTo(points[0].dx, points[0].dy);
      for (var i = 1; i < points.length; i++) {
        linePath.lineTo(points[i].dx, points[i].dy);
      }

      final linePaint = Paint()
        ..color = const Color(0xFF3B82F6)
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;

      canvas.drawPath(linePath, linePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _LiveChartPainter oldDelegate) => true;
}

// =============================================================================
// 5. DOMAIN PROTECTOR WIDGET - TLS Certificate Management
// =============================================================================

class _DomainProtectorWidget extends StatefulWidget {
  const _DomainProtectorWidget();

  @override
  State<_DomainProtectorWidget> createState() => _DomainProtectorWidgetState();
}

class _DomainProtectorWidgetState extends State<_DomainProtectorWidget>
    with TickerProviderStateMixin {
  final List<String> _domains = ['api.acme.com', 'app.acme.com'];
  int _expiryDays = 89;
  Timer? _expiryTimer;
  late AnimationController _renewController;
  final Map<String, AnimationController> _lockAnimations = {};

  static const _availableDomains = [
    'www.acme.com',
    'admin.acme.com',
    'cdn.acme.com',
    'mail.acme.com',
  ];

  @override
  void initState() {
    super.initState();
    _renewController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );

    // Initialize lock animations for existing domains
    for (final domain in _domains) {
      _lockAnimations[domain] = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 400),
      )..value = 1.0;
    }

    // Countdown timer (accelerated for demo)
    _expiryTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (_expiryDays > 1) {
        setState(() => _expiryDays--);
      }
    });
  }

  void _addDomain(String domain) {
    if (_domains.contains(domain)) return;

    final controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _lockAnimations[domain] = controller;

    setState(() {
      _domains.add(domain);
    });

    controller.forward();
  }

  void _renewCertificate() {
    _renewController.forward(from: 0).then((_) {
      setState(() => _expiryDays = 90);
    });
  }

  @override
  void dispose() {
    _expiryTimer?.cancel();
    _renewController.dispose();
    for (final c in _lockAnimations.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const tlsGold = Color(0xFFF59E0B);
    const tlsGreen = Color(0xFF10B981);

    return Container(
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
          color: isDark
              ? Colors.white.withAlpha(10)
              : Colors.black.withAlpha(8),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              // Certificate card
              Expanded(
                flex: 5,
                child: AnimatedBuilder(
                  animation: _renewController,
                  builder: (context, child) {
                    final rotation = _renewController.value * math.pi * 2;
                    return Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isDark
                            ? Colors.white.withAlpha(8)
                            : Colors.white.withAlpha(200),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: tlsGold.withAlpha(60)),
                        boxShadow: [
                          BoxShadow(
                            color: tlsGold.withAlpha(isDark ? 20 : 10),
                            blurRadius: 15,
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Transform.rotate(
                            angle: rotation,
                            child: Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [tlsGold, tlsGold.withAlpha(180)],
                                ),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.verified_rounded,
                                color: Colors.white,
                                size: 24,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'TLS Certificate',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                              color: isDark ? tlsGold : const Color(0xFFD97706),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: _expiryDays > 30
                                  ? tlsGreen.withAlpha(isDark ? 30 : 20)
                                  : tlsGold.withAlpha(isDark ? 30 : 20),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '$_expiryDays days left',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: _expiryDays > 30 ? tlsGreen : tlsGold,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: GestureDetector(
                              onTap: _renewCertificate,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(
                                    0xFF3B82F6,
                                  ).withAlpha(isDark ? 30 : 20),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: const Color(
                                      0xFF3B82F6,
                                    ).withAlpha(50),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.autorenew_rounded,
                                      size: 12,
                                      color: const Color(0xFF3B82F6),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Renew',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        color: const Color(0xFF3B82F6),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 16),
              // Protected domains
              Expanded(
                flex: 5,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'PROTECTED',
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        color: tlsGreen.withAlpha(isDark ? 200 : 180),
                        letterSpacing: 1,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: ListView(
                        children: [
                          ..._domains.map(
                            (d) => _buildDomainTile(d, tlsGreen, isDark),
                          ),
                          if (_domains.length < 6) _buildAddDomainTile(isDark),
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
    );
  }

  Widget _buildDomainTile(String domain, Color color, bool isDark) {
    final controller = _lockAnimations[domain];

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: AnimatedBuilder(
        animation: controller!,
        builder: (context, child) {
          return Transform.scale(
            scale: 0.8 + controller.value * 0.2,
            child: Opacity(
              opacity: controller.value,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: color.withAlpha(isDark ? 15 : 10),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: color.withAlpha(30)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.lock_rounded, size: 12, color: color),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        domain,
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w500,
                          color: isDark ? Colors.white70 : Colors.black54,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildAddDomainTile(bool isDark) {
    final remaining = _availableDomains
        .where((d) => !_domains.contains(d))
        .toList();
    if (remaining.isEmpty) return const SizedBox.shrink();

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => _addDomain(remaining.first),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: (isDark ? Colors.white : Colors.black).withAlpha(
              isDark ? 8 : 5,
            ),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: (isDark ? Colors.white : Colors.black).withAlpha(
                isDark ? 20 : 10,
              ),
              style: BorderStyle.solid,
            ),
          ),
          child: Row(
            children: [
              Icon(
                Icons.add_rounded,
                size: 12,
                color: isDark ? Colors.white38 : Colors.black26,
              ),
              const SizedBox(width: 6),
              Text(
                'Add domain',
                style: TextStyle(
                  fontSize: 9,
                  color: isDark ? Colors.white38 : Colors.black26,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// 6. SHIELD DEFENSE WIDGET - DoS & Bot Protection
// =============================================================================

class _ShieldDefenseWidget extends StatefulWidget {
  const _ShieldDefenseWidget();

  @override
  State<_ShieldDefenseWidget> createState() => _ShieldDefenseWidgetState();
}

// Simple particle for DoS attack visualization
class _DosParticle {
  double x; // 0-1 normalized position
  double y;
  double vx; // velocity toward center
  double vy;
  double alpha; // 1.0 = visible, fades on explosion
  bool exploding;

  _DosParticle({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
  })  : alpha = 1.0,
        exploding = false;
}

class _ShieldDefenseWidgetState extends State<_ShieldDefenseWidget>
    with SingleTickerProviderStateMixin {
  final List<_DosParticle> _particles = [];
  int _blockedCount = 0;
  Timer? _updateTimer;
  late AnimationController _pulseController;
  final math.Random _random = math.Random();

  // Logo collision bounds (normalized, center is 0.5, 0.5)
  // Logo is 60x60 px, widget height is 300px, width ~500px
  static const _logoHalfWidth = 0.055;
  static const _logoHalfHeight = 0.11;
  static const _maxParticles = 200;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);

    // Pre-spawn some particles
    for (var i = 0; i < 50; i++) {
      _spawnParticle();
    }

    // Update at 60fps
    _updateTimer = Timer.periodic(const Duration(milliseconds: 16), (_) {
      _updateParticles();
    });
  }

  void _spawnParticle() {
    if (_particles.length >= _maxParticles) return;

    // Spawn from random edge
    double x, y, vx, vy;
    final edge = _random.nextInt(4);
    const speed = 0.008; // Base speed toward center

    switch (edge) {
      case 0: // Top
        x = _random.nextDouble();
        y = -0.05;
        vx = (0.5 - x) * speed * 2;
        vy = speed + _random.nextDouble() * speed * 0.5;
        break;
      case 1: // Bottom
        x = _random.nextDouble();
        y = 1.05;
        vx = (0.5 - x) * speed * 2;
        vy = -speed - _random.nextDouble() * speed * 0.5;
        break;
      case 2: // Left
        x = -0.05;
        y = _random.nextDouble();
        vx = speed + _random.nextDouble() * speed * 0.5;
        vy = (0.5 - y) * speed * 2;
        break;
      default: // Right
        x = 1.05;
        y = _random.nextDouble();
        vx = -speed - _random.nextDouble() * speed * 0.5;
        vy = (0.5 - y) * speed * 2;
    }

    _particles.add(_DosParticle(x: x, y: y, vx: vx, vy: vy));
  }

  void _updateParticles() {
    setState(() {
      // Spawn new particles to keep the count up
      final toSpawn = (_maxParticles - _particles.length).clamp(0, 8);
      for (var i = 0; i < toSpawn; i++) {
        _spawnParticle();
      }

      // Update particles
      for (final p in _particles) {
        if (p.exploding) {
          // Fade out quickly
          p.alpha -= 0.15;
        } else {
          // Move toward center
          p.x += p.vx;
          p.y += p.vy;

          // Check collision with logo rectangle (at edges)
          final dx = (p.x - 0.5).abs();
          final dy = (p.y - 0.5).abs();

          if (dx < _logoHalfWidth && dy < _logoHalfHeight) {
            p.exploding = true;
            _blockedCount++;
          }
        }
      }

      // Remove dead particles
      _particles.removeWhere((p) => p.alpha <= 0);
    });
  }

  @override
  void dispose() {
    _updateTimer?.cancel();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const attackRed = Color(0xFFEF4444);

    return Container(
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
          color: isDark
              ? Colors.white.withAlpha(10)
              : Colors.black.withAlpha(8),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          children: [
            // Particle layer - use CustomPaint for efficiency
            Positioned.fill(
              child: CustomPaint(
                painter: _DosParticlePainter(
                  particles: _particles,
                  color: attackRed,
                ),
              ),
            ),

            // Yaimbo logo in center
            Center(
              child: AnimatedBuilder(
                animation: _pulseController,
                builder: (context, child) {
                  return Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF8B5CF6), Color(0xFF7C3AED)],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF8B5CF6).withAlpha(
                            80 + (_pulseController.value * 60).toInt(),
                          ),
                          blurRadius: 20 + _pulseController.value * 15,
                          spreadRadius: 3,
                        ),
                      ],
                    ),
                    child: const Center(
                      child: Text(
                        'Y',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 32,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),

            // Blocked counter
            Positioned(
              bottom: 12,
              left: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: attackRed.withAlpha(isDark ? 25 : 15),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: attackRed.withAlpha(40)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.block_rounded, size: 14, color: attackRed),
                    const SizedBox(width: 6),
                    Text(
                      '$_blockedCount blocked',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: attackRed,
                      ),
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
}

// Efficient CustomPainter for rendering many dots
class _DosParticlePainter extends CustomPainter {
  final List<_DosParticle> particles;
  final Color color;

  _DosParticlePainter({required this.particles, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    for (final p in particles) {
      final paint = Paint()
        ..color = color.withAlpha((p.alpha * 255).toInt())
        ..style = PaintingStyle.fill;

      // Scale radius up when exploding for simple explosion effect
      final radius = p.exploding ? 2.5 + (1.0 - p.alpha) * 4.0 : 2.0;

      canvas.drawCircle(
        Offset(p.x * size.width, p.y * size.height),
        radius,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DosParticlePainter oldDelegate) => true;
}

// =============================================================================
// 7. AI ASSISTANT WIDGET - AI Security Assistant
// =============================================================================

class _AiAssistantWidget extends StatefulWidget {
  const _AiAssistantWidget();

  @override
  State<_AiAssistantWidget> createState() => _AiAssistantWidgetState();
}

class _AiAssistantWidgetState extends State<_AiAssistantWidget>
    with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;
  Timer? _messageTimer;
  int _currentMessageIndex = 0;
  bool _isAnalyzing = true;
  double _healthScore = 87;

  static const _messages = [
    'Analyzing WAF configuration...',
    'Checking for false positives...',
    'Reviewing threat patterns...',
    'Optimizing rule exclusions...',
    'Generating recommendations...',
  ];

  static const _recommendations = [
    (icon: Icons.lightbulb, text: 'Consider excluding rule 942100 for /api/search', severity: 'info'),
    (icon: Icons.warning_amber, text: 'High block rate on XSS rules - review paths', severity: 'warning'),
    (icon: Icons.check_circle, text: 'DoS protection optimally configured', severity: 'success'),
    (icon: Icons.trending_up, text: 'Traffic patterns stable - no anomalies', severity: 'success'),
  ];

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);

    _startMessageCycle();
  }

  void _startMessageCycle() {
    _messageTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      setState(() {
        _currentMessageIndex = (_currentMessageIndex + 1) % _messages.length;
        if (_currentMessageIndex == 0) {
          _isAnalyzing = !_isAnalyzing;
          if (!_isAnalyzing) {
            _healthScore = 85 + (DateTime.now().millisecond % 10);
          }
        }
      });
    });
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _messageTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final aiPurple = const Color(0xFF8B5CF6);

    return Container(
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
          color: isDark
              ? Colors.white.withAlpha(10)
              : Colors.black.withAlpha(8),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          children: [
            // Background pattern
            Positioned.fill(
              child: CustomPaint(
                painter: _AiBackgroundPainter(isDark: isDark),
              ),
            ),

            // Main content
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header with AI brain icon
                  Row(
                    children: [
                      AnimatedBuilder(
                        animation: _pulseController,
                        builder: (context, child) {
                          final glow = _pulseController.value;
                          return Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: aiPurple.withAlpha(isDark ? 40 : 25),
                              borderRadius: BorderRadius.circular(10),
                              boxShadow: [
                                BoxShadow(
                                  color: aiPurple.withAlpha((20 + glow * 30).toInt()),
                                  blurRadius: 8 + glow * 4,
                                  spreadRadius: 1,
                                ),
                              ],
                            ),
                            child: Icon(
                              Icons.psychology,
                              color: aiPurple,
                              size: 24,
                            ),
                          );
                        },
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'AI Security Assistant',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: isDark ? Colors.white : Colors.black87,
                              ),
                            ),
                            const SizedBox(height: 2),
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 300),
                              child: Text(
                                _isAnalyzing
                                    ? _messages[_currentMessageIndex]
                                    : 'Analysis complete',
                                key: ValueKey(_isAnalyzing ? _currentMessageIndex : -1),
                                style: TextStyle(
                                  fontSize: 11,
                                  color: isDark
                                      ? Colors.white.withAlpha(150)
                                      : Colors.black54,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Health score badge
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981).withAlpha(isDark ? 30 : 20),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: const Color(0xFF10B981).withAlpha(50),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.favorite,
                              size: 12,
                              color: const Color(0xFF10B981),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '${_healthScore.toInt()}%',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF10B981),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 16),

                  // Recommendations list
                  Expanded(
                    child: AnimatedOpacity(
                      opacity: _isAnalyzing ? 0.5 : 1.0,
                      duration: const Duration(milliseconds: 300),
                      child: ListView.separated(
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: _recommendations.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final rec = _recommendations[index];
                          final color = switch (rec.severity) {
                            'warning' => const Color(0xFFF59E0B),
                            'success' => const Color(0xFF10B981),
                            _ => const Color(0xFF3B82F6),
                          };

                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: color.withAlpha(isDark ? 20 : 12),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: color.withAlpha(30)),
                            ),
                            child: Row(
                              children: [
                                Icon(rec.icon, size: 16, color: color),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    rec.text,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: isDark
                                          ? Colors.white.withAlpha(200)
                                          : Colors.black87,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ),

                  // Professional+ badge
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: aiPurple.withAlpha(isDark ? 30 : 20),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'Professional+ tier',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: aiPurple,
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
}

class _AiBackgroundPainter extends CustomPainter {
  final bool isDark;

  _AiBackgroundPainter({required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = (isDark ? Colors.white : Colors.black).withAlpha(5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    // Draw subtle grid pattern
    const spacing = 30.0;
    for (double x = 0; x < size.width; x += spacing) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        paint,
      );
    }
    for (double y = 0; y < size.height; y += spacing) {
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        paint,
      );
    }

    // Draw a few "neural network" connection dots
    final dotPaint = Paint()
      ..color = const Color(0xFF8B5CF6).withAlpha(isDark ? 30 : 20)
      ..style = PaintingStyle.fill;

    final random = math.Random(42); // Fixed seed for consistency
    for (int i = 0; i < 8; i++) {
      final x = random.nextDouble() * size.width;
      final y = random.nextDouble() * size.height;
      canvas.drawCircle(Offset(x, y), 3, dotPaint);
    }
  }

  @override
  bool shouldRepaint(_AiBackgroundPainter oldDelegate) => false;
}
