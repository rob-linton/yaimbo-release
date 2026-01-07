import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:go_router/go_router.dart';

import '../../widgets/public_layout.dart';

class MetricsDocsScreen extends StatelessWidget {
  const MetricsDocsScreen({super.key});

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
                  // Breadcrumb
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      TextButton(
                        onPressed: () => context.go('/docs'),
                        child: Text(
                          'Documentation',
                          style: TextStyle(color: Colors.white.withAlpha(200)),
                        ),
                      ),
                      Icon(Icons.chevron_right, color: Colors.white.withAlpha(200)),
                      Text(
                        'Metrics & Monitoring',
                        style: TextStyle(color: Colors.white.withAlpha(200)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Metrics & Monitoring',
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Real-time metrics with multi-instance aggregation',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: Colors.white.withAlpha(230),
                    ),
                  ),
                ],
              ),
            ),

            // Overview
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 80 : 24,
                vertical: 60,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Metrics Architecture',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Yaimbo uses a summary-based metrics system designed for high-throughput environments '
                    'with multi-instance support.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildDocSection(
                    context,
                    title: 'Design Principles',
                    content: '''
**Fire-and-Forget Pattern**
- Metrics never block request processing
- Silently dropped if Redis unavailable
- Sub-microsecond overhead per request

**Constant Redis Commands**
- ~89 commands per flush (every 100ms)
- Independent of request volume
- Scales to 100K+ RPS

**Multi-Instance Safe**
- Counters use INCRBY (auto-aggregates)
- Gauges use per-instance keys with TTL
- Dashboard aggregates from all instances
''',
                  ),
                ],
              ),
            ),

            // How It Works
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
                  Text(
                    'How Metrics Collection Works',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Collection Flow',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 24),
                  _buildMetricsFlowDiagram(context),
                  const SizedBox(height: 16),
                  Text(
                    'All in-memory operations use atomic counters - no locks, no contention.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurface.withAlpha(180),
                    ),
                  ),
                ],
              ),
            ),

            // Available Metrics
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 80 : 24,
                vertical: 60,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Available Metrics',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: 'Per-Tenant Metrics',
                    content: '''
| Metric | Type | Description |
|--------|------|-------------|
| `requests` | Counter | Total request count |
| `status:1xx..5xx` | Counter | Requests by status bucket |
| `bytes:in` | Counter | Total bytes received |
| `bytes:out` | Counter | Total bytes sent |
| `latency:sum` | Counter | Sum of latencies (ms) |
| `latency:count` | Counter | Count for averaging |
| `errors:proxy` | Counter | Proxy error count |
| `errors:recent` | List | Last 10 errors (JSON) |
| `connections` | Gauge | Active HTTP connections |
| `websockets` | Gauge | Active WebSocket connections |
''',
                  ),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: 'Security Metrics',
                    content: '''
**Bot Protection:**
| Metric | Description |
|--------|-------------|
| `bot:total_blocked` | Total bot blocks |
| `bot:category:{id}` | Blocks per category |
| `bot:top_ips` | Most blocked IPs |

**WAF/CRS:**
| Metric | Description |
|--------|-------------|
| `crs:total_blocked` | Total WAF blocks |
| `crs:score:sum/count` | Anomaly score average |
| `crs:top_rules` | Most triggered rules |

**DoS Protection:**
| Metric | Description |
|--------|-------------|
| `dos:blocked_count` | Total DoS blocks |
| `dos:throttled_count` | Total throttled |
| `dos:top_offenders` | Most blocked IPs |
''',
                  ),
                ],
              ),
            ),

            // Multi-Instance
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
                  Text(
                    'Multi-Instance Support',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Run multiple Yaimbo instances behind a load balancer with automatic metric aggregation.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildDocSection(
                    context,
                    title: 'How Aggregation Works',
                    content: '''
**Counters (INCRBY - auto-aggregates):**
```
Instance A: INCRBY fh:metrics:total:requests 100
Instance B: INCRBY fh:metrics:total:requests 150
Instance C: INCRBY fh:metrics:total:requests 120
                                         ───
Result: fh:metrics:total:requests = 370
```

**Gauges (per-instance with TTL):**
```
Instance A: fh:metrics:instance:uuid-A:connections = 50
Instance B: fh:metrics:instance:uuid-B:connections = 30
Instance C: fh:metrics:instance:uuid-C:connections = 20

Dashboard aggregates: SCAN + MGET + SUM = 100
```

**Instance Discovery:**
- Each instance generates a UUID at startup
- Heartbeat key with 30s TTL
- Stale instances auto-expire
- Dashboard discovers via SCAN
''',
                  ),
                ],
              ),
            ),

            // Dashboard
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 80 : 24,
                vertical: 60,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Real-Time Dashboard',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'The admin dashboard provides real-time visualization of all metrics.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  if (isWide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _buildFeatureCard(context,
                          icon: Icons.show_chart,
                          title: 'Live Charts',
                          description: 'Streaming time-series charts with 1s resolution. '
                              'Configurable timeframes: 1m, 2m, 5m, 15m.',
                        )),
                        const SizedBox(width: 16),
                        Expanded(child: _buildFeatureCard(context,
                          icon: Icons.speed,
                          title: 'Rate Calculations',
                          description: 'RPS, errors per second, and bandwidth rates '
                              'calculated from counter deltas.',
                        )),
                        const SizedBox(width: 16),
                        Expanded(child: _buildFeatureCard(context,
                          icon: Icons.pie_chart,
                          title: 'Status Distribution',
                          description: 'Visual breakdown of response codes. '
                              'Quickly identify error spikes.',
                        )),
                      ],
                    )
                  else
                    Column(
                      children: [
                        _buildFeatureCard(context,
                          icon: Icons.show_chart,
                          title: 'Live Charts',
                          description: 'Streaming time-series charts with 1s resolution. '
                              'Configurable timeframes: 1m, 2m, 5m, 15m.',
                        ),
                        const SizedBox(height: 16),
                        _buildFeatureCard(context,
                          icon: Icons.speed,
                          title: 'Rate Calculations',
                          description: 'RPS, errors per second, and bandwidth rates '
                              'calculated from counter deltas.',
                        ),
                        const SizedBox(height: 16),
                        _buildFeatureCard(context,
                          icon: Icons.pie_chart,
                          title: 'Status Distribution',
                          description: 'Visual breakdown of response codes. '
                              'Quickly identify error spikes.',
                        ),
                      ],
                    ),
                ],
              ),
            ),

            // API Endpoints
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
                  Text(
                    'Metrics API',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: 'REST Endpoints',
                    content: '''
| Endpoint | Description |
|----------|-------------|
| `GET /api/tenants/:id/metrics/summary` | Totals, rates, averages |
| `GET /api/tenants/:id/metrics/timeseries` | Historical data points |
| `GET /api/tenants/:id/metrics/routes` | Per-route breakdown |
| `GET /api/tenants/:id/metrics/errors` | Recent error list |
| `GET /api/tenants/:id/metrics/connections` | Connection metrics |
| `GET /api/metrics/global` | System-wide metrics |

**WebSocket Endpoint:**
- `GET /api/ws/metrics` - Real-time streaming (1s updates)
''',
                  ),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: 'Example Response',
                    content: '''
```json
{
  "requests": 1250000,
  "rps": 2340.5,
  "errors": 125,
  "eps": 2.3,
  "avg_latency_ms": 45.2,
  "bytes_in": 15000000000,
  "bytes_out": 45000000000,
  "connections": 450,
  "websockets": 25,
  "status": {
    "2xx": 1200000,
    "3xx": 25000,
    "4xx": 20000,
    "5xx": 5000
  }
}
```
''',
                  ),
                ],
              ),
            ),

            // Audit Log
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 80 : 24,
                vertical: 60,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Audit Logging',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'All configuration changes are logged for compliance and debugging.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildDocSection(
                    context,
                    title: 'Logged Events',
                    content: '''
| Event Type | Examples |
|------------|----------|
| **Routes** | Created, updated, deleted, reordered |
| **Domains** | Registered, verified, transferred, deleted |
| **Security** | WAF mode changed, IP blocked/unblocked |
| **Users** | Created, role changed, deleted |
| **Config** | Settings updated, quotas changed |

**Audit Entry Format:**
```json
{
  "timestamp": 1704067200,
  "action": "route_created",
  "actor": "admin@acme.com",
  "actor_type": "user",
  "details": {
    "route_id": "api-v2",
    "host": "api.acme.com"
  },
  "ip": "203.0.113.50"
}
```

Last 100 entries retained per tenant.
''',
                  ),
                ],
              ),
            ),

            // Navigation
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 80 : 24,
                vertical: 40,
              ),
              color: theme.colorScheme.surfaceContainerHighest,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton.icon(
                    onPressed: () => context.go('/docs/domains'),
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('Domains & TLS'),
                  ),
                  TextButton.icon(
                    onPressed: () => context.go('/docs'),
                    icon: const Text('Back to Docs'),
                    label: const Icon(Icons.home),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeatureCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String description,
  }) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 40, color: theme.colorScheme.primary),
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

  Widget _buildDocSection(
    BuildContext context, {
    required String title,
    required String content,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title.isNotEmpty) ...[
            Text(
              title,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),
          ],
          MarkdownBody(
            data: content.trim(),
            selectable: true,
            styleSheet: MarkdownStyleSheet(
              p: theme.textTheme.bodyMedium,
              code: GoogleFonts.robotoMono(
                fontSize: 14,
                height: 1.5,
              ),
              codeblockDecoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(8),
              ),
              codeblockPadding: const EdgeInsets.all(16),
              listBullet: theme.textTheme.bodyMedium,
              strong: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
              tableHead: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
              tableBody: theme.textTheme.bodyMedium,
              tableBorder: TableBorder.all(
                color: theme.colorScheme.outline.withAlpha(50),
              ),
              tableCellsPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricsFlowDiagram(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final boxColor = isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);
    final borderColor = theme.colorScheme.outline.withAlpha(100);
    final primaryColor = theme.colorScheme.primary;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 550),
        child: Column(
          children: [
            // Step 1: Request arrives
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
              decoration: BoxDecoration(
                color: primaryColor,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.input, color: Colors.white, size: 24),
                  const SizedBox(width: 12),
                  Text(
                    'Request Arrives',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
            _buildFlowArrow(context),

            // Step 2: Hot Path
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: boxColor,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: borderColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.bolt, color: Colors.amber, size: 24),
                      const SizedBox(width: 12),
                      Text(
                        'Hot Path',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.green.withAlpha(25),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '< 1μs',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: Colors.green,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _buildMetricStep(context, Icons.add_circle_outline, 'Atomic increment: connections gauge'),
                  const SizedBox(height: 8),
                  _buildMetricStep(context, Icons.speed, 'Atomic increment: RPS counter'),
                  const SizedBox(height: 8),
                  _buildMetricStep(context, Icons.send, 'Proxy to upstream'),
                  const SizedBox(height: 8),
                  _buildMetricStep(context, Icons.analytics, 'Atomic record: status, latency, bytes'),
                  const SizedBox(height: 8),
                  _buildMetricStep(context, Icons.remove_circle_outline, 'Atomic decrement: connections gauge'),
                ],
              ),
            ),

            // No Redis note
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.green.withAlpha(25),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.green.withAlpha(100)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.check_circle, color: Colors.green, size: 18),
                    const SizedBox(width: 8),
                    Text(
                      'No Redis calls in hot path',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: Colors.green,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            _buildFlowArrow(context),

            // Step 3: Background Flush
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: boxColor,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: borderColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.schedule, color: primaryColor, size: 24),
                      const SizedBox(width: 12),
                      Text(
                        'Background Flush Task',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: primaryColor.withAlpha(25),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'every 100ms',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: primaryColor,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _buildMetricStep(context, Icons.calculate, 'Compute deltas since last flush'),
                  const SizedBox(height: 8),
                  _buildMetricStep(context, Icons.add, 'INCRBY counters to Redis (multi-instance)'),
                  const SizedBox(height: 8),
                  _buildMetricStep(context, Icons.timer, 'SET per-instance gauges with 30s TTL'),
                  const SizedBox(height: 8),
                  _buildMetricStep(context, Icons.storage, '~89 Redis commands per flush'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFlowArrow(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Icon(
        Icons.arrow_downward,
        color: theme.colorScheme.outline,
        size: 24,
      ),
    );
  }

  Widget _buildMetricStep(BuildContext context, IconData icon, String text) {
    final theme = Theme.of(context);

    return Row(
      children: [
        Icon(icon, size: 18, color: theme.colorScheme.primary.withAlpha(180)),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodyMedium,
          ),
        ),
      ],
    );
  }
}
