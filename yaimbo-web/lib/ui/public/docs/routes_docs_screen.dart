import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:go_router/go_router.dart';

import '../../widgets/public_layout.dart';

class RoutesDocsScreen extends StatelessWidget {
  const RoutesDocsScreen({super.key});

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
                        'Routes & Load Balancing',
                        style: TextStyle(color: Colors.white.withAlpha(200)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Routes & Load Balancing',
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Intelligent routing with weighted round-robin and health checking',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: Colors.white.withAlpha(230),
                    ),
                  ),
                ],
              ),
            ),

            // Route Matching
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
                    'Route Matching',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Yaimbo matches incoming requests to routes based on host pattern, path prefix, and priority.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildDocSection(
                    context,
                    title: 'Matching Order',
                    content: '''
```
Request: GET https://api.acme.com/v2/users/123

1. Domain Lookup
   fh:domain:api.acme.com → tenant: "acme"

2. Load Tenant Routes (sorted by priority, descending)
   Priority 100: host="api.acme.com", path="/v2/*"     ← MATCH
   Priority 50:  host="*.acme.com",   path="/"
   Priority 0:   host="*",            path="/"

3. Route to upstream(s) defined in matched route
```

**Matching Rules:**
- Routes are evaluated in priority order (highest first)
- First match wins
- Host pattern must match request Host header
- Path prefix must match request path
''',
                  ),
                ],
              ),
            ),

            // Host Patterns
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
                    'Host Patterns',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: '',
                    content: '''
| Pattern | Matches | Example |
|---------|---------|---------|
| `api.acme.com` | Exact domain | api.acme.com only |
| `*.acme.com` | Wildcard subdomain | www.acme.com, api.acme.com |
| `*` | Any host | All domains (default tenant only) |

**Important:** Routes can only use host patterns that match domains owned by the tenant:
- `api.acme.com` requires owning `api.acme.com` or `acme.com`
- `*.acme.com` requires owning `acme.com`
- `*` (any) is only available to the default tenant
''',
                  ),
                ],
              ),
            ),

            // Load Balancing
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
                    'Load Balancing',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Each route can have multiple upstreams with weighted round-robin distribution.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildDocSection(
                    context,
                    title: 'Weighted Round-Robin',
                    content: '''
```json
{
  "upstreams": [
    { "url": "http://backend-1:8080", "weight": 2 },
    { "url": "http://backend-2:8080", "weight": 1 },
    { "url": "http://backend-3:8080", "weight": 1 }
  ]
}
```

Traffic distribution with these weights:
- **backend-1**: 50% (weight 2 of 4)
- **backend-2**: 25% (weight 1 of 4)
- **backend-3**: 25% (weight 1 of 4)

**Notes:**
- Weight 0 is treated as weight 1
- Equal weights = simple round-robin (optimized path)
- Dead upstreams are skipped regardless of weight
''',
                  ),
                ],
              ),
            ),

            // Health States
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
                    'Health Checking',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Yaimbo uses active health checking with a circuit breaker pattern.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  Text(
                    'Health State Machine',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 24),
                  _buildHealthStateDiagram(context),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: 'Health Check Configuration',
                    content: '''
| Setting | Default | Description |
|---------|---------|-------------|
| `health_check_path` | (disabled) | Path to check (e.g., `/health`) |
| `health_check_interval` | 10s | Time between checks |
| `health_check_timeout` | 5s | Request timeout |
| `failures_until_dead` | 3 | Consecutive failures to mark dead |
| `dead_upstream_cooldown` | 30s | Time before retrying dead upstream |

Health checks are only performed if `health_check_path` is configured for the route.
''',
                  ),
                ],
              ),
            ),

            // Failover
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
                    'Failover & Retries',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Request Flow with Failover',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 24),
                  _buildFailoverDiagram(context),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: '',
                    content: '''
**Key Points:**
- Request bodies are buffered to enable retries
- `max_body_size` limits buffering (default 10MB)
- Bodies exceeding limit return 413
- `max_retries` configurable per-tenant
''',
                  ),
                ],
              ),
            ),

            // WebSocket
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
                    'WebSocket Support',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'WebSocket connections are handled differently from HTTP requests.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildDocSection(
                    context,
                    title: 'WebSocket vs HTTP',
                    content: '''
| Aspect | HTTP Requests | WebSocket Connections |
|--------|--------------|----------------------|
| Server selection | Round-robin per request | Selected once at upgrade |
| On upstream failure | Retry on next server | Send close frame, client reconnects |
| Failover | Transparent | Not possible (stateful) |
| Health preference | Uses available (incl. Suspected) | Prefers Healthy, never Dead |

**WebSocket Close Codes:**
- `1001 Going Away` - Upstream server disconnected

WebSocket connections are stateful and pinned to a single upstream. If that upstream fails, the client must reconnect.
''',
                  ),
                ],
              ),
            ),

            // Configuration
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
                    'Route Configuration',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: 'Route JSON Schema',
                    content: '''
```json
{
  "host": "api.acme.com",
  "path_prefix": "/v2",
  "upstreams": [
    { "url": "http://server1:3000", "weight": 2 },
    { "url": "http://server2:3000", "weight": 1 }
  ],
  "priority": 100,
  "enabled": true,
  "health_check_path": "/health",
  "health_check_interval": 30
}
```

| Field | Required | Description |
|-------|----------|-------------|
| `host` | Yes | Host pattern to match |
| `path_prefix` | Yes | Path prefix to match |
| `upstreams` | Yes | Array of upstream servers |
| `priority` | No | Matching priority (default: 0) |
| `enabled` | No | Enable/disable route (default: true) |
| `health_check_path` | No | Health check endpoint |
| `health_check_interval` | No | Override default interval |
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
                    onPressed: () => context.go('/docs/multi-tenancy'),
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('Multi-Tenancy'),
                  ),
                  TextButton.icon(
                    onPressed: () => context.go('/docs/domains'),
                    icon: const Text('Domains & TLS'),
                    label: const Icon(Icons.arrow_forward),
                  ),
                ],
              ),
            ),
          ],
        ),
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

  Widget _buildHealthStateDiagram(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final boxColor = isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: Column(
          children: [
            // HEALTHY state
            _buildStateBox(context, 'HEALTHY', Colors.green, Icons.check_circle),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      Icon(Icons.arrow_downward, color: Colors.red.withAlpha(180), size: 20),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        child: Text(
                          'Request fails +\nhealth check fails',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: Colors.red,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 40),
                Expanded(
                  child: Column(
                    children: [
                      Icon(Icons.arrow_upward, color: Colors.green.withAlpha(180), size: 20),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        child: Text(
                          'Health check\nsucceeds',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: Colors.green,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // SUSPECTED state
            _buildStateBox(context, 'SUSPECTED', Colors.orange, Icons.warning),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      Icon(Icons.arrow_downward, color: Colors.red.withAlpha(180), size: 20),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        child: Text(
                          'Consecutive\nfailures (3)',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: Colors.red,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 40),
                Expanded(
                  child: Column(
                    children: [
                      Icon(Icons.arrow_upward, color: Colors.green.withAlpha(180), size: 20),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        child: Text(
                          'Health check\nsucceeds',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: Colors.green,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // DEAD state
            _buildStateBox(context, 'DEAD', Colors.red, Icons.cancel),
            const SizedBox(height: 12),

            // Cooldown note
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: boxColor,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.timer, color: theme.colorScheme.primary, size: 18),
                  const SizedBox(width: 8),
                  Text(
                    'After 30s cooldown → retry health check → back to SUSPECTED',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStateBox(BuildContext context, String label, Color color, IconData icon) {
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
      decoration: BoxDecoration(
        color: color.withAlpha(25),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withAlpha(100)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: color, size: 24),
          const SizedBox(width: 12),
          Text(
            label,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFailoverDiagram(BuildContext context) {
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
            _buildFailoverStep(context, '1', 'Request arrives', Icons.input, primaryColor, boxColor, borderColor),
            _buildFlowArrow(context),
            _buildFailoverStep(context, '2', 'Select upstream (round-robin, skip DEAD)', Icons.shuffle, primaryColor, boxColor, borderColor),
            _buildFlowArrow(context),
            _buildFailoverStep(context, '3', 'Send request', Icons.send, primaryColor, boxColor, borderColor),

            // Branch
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.green.withAlpha(25),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.green.withAlpha(100)),
                    ),
                    child: Column(
                      children: [
                        Icon(Icons.check_circle, color: Colors.green, size: 20),
                        const SizedBox(height: 4),
                        Text('SUCCESS', style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.bold, color: Colors.green)),
                        Text('Mark healthy, return response', style: theme.textTheme.bodySmall, textAlign: TextAlign.center),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.red.withAlpha(25),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.red.withAlpha(100)),
                    ),
                    child: Column(
                      children: [
                        Icon(Icons.error, color: Colors.red, size: 20),
                        const SizedBox(height: 4),
                        Text('FAILURE', style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.bold, color: Colors.red)),
                        Text('Connection error', style: theme.textTheme.bodySmall, textAlign: TextAlign.center),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            _buildFlowArrow(context),

            _buildFailoverStep(context, '4', 'Immediate health check on failed upstream', Icons.health_and_safety, primaryColor, boxColor, borderColor),
            _buildFlowArrow(context),
            _buildFailoverStep(context, '5', 'Select next available upstream', Icons.swap_horiz, primaryColor, boxColor, borderColor),
            _buildFlowArrow(context),
            _buildFailoverStep(context, '6', 'Retry request (max 1 retry default)', Icons.refresh, primaryColor, boxColor, borderColor),

            // Final outcomes
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.green.withAlpha(25),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.green.withAlpha(100)),
                    ),
                    child: Column(
                      children: [
                        Icon(Icons.check_circle, color: Colors.green, size: 20),
                        const SizedBox(height: 4),
                        Text('SUCCESS', style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.bold, color: Colors.green)),
                        Text('Return response', style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.red.withAlpha(25),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.red.withAlpha(100)),
                    ),
                    child: Column(
                      children: [
                        Icon(Icons.error, color: Colors.red, size: 20),
                        const SizedBox(height: 4),
                        Text('FAILURE', style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.bold, color: Colors.red)),
                        Text('502 Bad Gateway', style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFailoverStep(BuildContext context, String number, String text, IconData icon, Color primaryColor, Color boxColor, Color borderColor) {
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: boxColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: primaryColor,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Center(
              child: Text(
                number,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Icon(icon, color: primaryColor, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFlowArrow(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Icon(
        Icons.arrow_downward,
        color: theme.colorScheme.outline,
        size: 20,
      ),
    );
  }
}
