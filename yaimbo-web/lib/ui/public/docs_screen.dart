import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:google_fonts/google_fonts.dart';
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
                    'Architecture, configuration, and technical reference',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: Colors.white.withAlpha(230),
                    ),
                  ),
                ],
              ),
            ),

            // Architecture Overview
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
                    'Architecture',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: 'Traffic Flow',
                    content: '''
```
┌──────────┐   HTTPS    ┌─────────────┐   HTTP    ┌─────────────┐   HTTP/S   ┌──────────┐
│  Users   │ ─────────► │ Cloudflare  │ ────────► │  fh-client  │ ─────────► │ Backends │
└──────────┘            │ HAProxy     │           │   (Rust)    │            └──────────┘
                        │ ELB / ALB   │           └──────┬──────┘
                        └─────────────┘                  │
                                        ┌────────────────┼────────────────┐
                                        │ read config    │   write metrics│
                                        ▼                ▼                ▼
                                       ┌───────────────────────────────────┐
                                       │              Redis                │
                                       │  • Routes & Config                │
                                       │  • Domain registry                │
                                       │  • Metrics                        │
                                       └───────────────────────────────────┘
                                        ▲                ▲                ▲
                                        │ write config   │   read metrics │
                                        └────────────────┼────────────────┘
                                                         │
                                                  ┌──────┴──────┐
                                                  │  fh-admin   │
                                                  │ (Dashboard) │
                                                  └─────────────┘
```
''',
                  ),
                  _buildDocSection(
                    context,
                    title: 'Request Flow',
                    content: '''
1. Request arrives at fh-client with Host header (e.g., `api.acme.com`)
2. Domain registry lookup maps domain to tenant ID
3. Tenant routes loaded from cache (or lazy-loaded from Redis)
4. Best matching route selected by host pattern + path prefix + priority
5. Request proxied to healthy upstream via weighted round-robin
6. Metrics recorded to Redis (fire-and-forget)
''',
                  ),
                ],
              ),
            ),

            // Components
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
                    'Components',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (isWide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _buildComponentCard(context,
                          title: 'fh-client (Proxy)',
                          subtitle: 'Rust / Tokio / Hyper',
                          features: [
                            'Transparent proxy mode',
                            'HTTPS upstream support',
                            'Weighted round-robin load balancing',
                            'Circuit breaker pattern',
                            'WebSocket proxying',
                            'Real-time metrics',
                          ],
                        )),
                        const SizedBox(width: 24),
                        Expanded(child: _buildComponentCard(context,
                          title: 'fh-admin (Dashboard)',
                          subtitle: 'Flutter Web / Dart / Shelf',
                          features: [
                            'Tenant management',
                            'Domain registry with DNS verification',
                            'Route editor with upstream management',
                            'Real-time metrics dashboard',
                            'API key management',
                            'Raw Redis browser',
                          ],
                        )),
                      ],
                    )
                  else
                    Column(
                      children: [
                        _buildComponentCard(context,
                          title: 'fh-client (Proxy)',
                          subtitle: 'Rust / Tokio / Hyper',
                          features: [
                            'Transparent proxy mode',
                            'HTTPS upstream support',
                            'Weighted round-robin load balancing',
                            'Circuit breaker pattern',
                            'WebSocket proxying',
                            'Real-time metrics',
                          ],
                        ),
                        const SizedBox(height: 24),
                        _buildComponentCard(context,
                          title: 'fh-admin (Dashboard)',
                          subtitle: 'Flutter Web / Dart / Shelf',
                          features: [
                            'Tenant management',
                            'Domain registry with DNS verification',
                            'Route editor with upstream management',
                            'Real-time metrics dashboard',
                            'API key management',
                            'Raw Redis browser',
                          ],
                        ),
                      ],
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
                    'Configuration',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: 'Configuration Precedence',
                    content: '''
```
Redis tenant config  >  fh-client.config file  >  Built-in defaults
```

| Setting | Config File | Redis Override |
|---------|-------------|----------------|
| Server address, Redis URL | `[server]`, `[redis]` | No |
| Tenant ID | `[tenant]` | No |
| Load balancer settings | `[loadbalancer]` | `fh:tenant:{id}:config` |
| Routes | `[[routes]]` | `fh:tenant:{id}:routes` |
''',
                  ),
                  _buildDocSection(
                    context,
                    title: 'fh-client.config',
                    content: '''
```toml
[server]
listen_address = "0.0.0.0:8080"

[redis]
connection_string = "redis://127.0.0.1:6379"
routes_enabled = true
routes_channel = "fh:routes:updates"

[tenant]
id = "default"

[loadbalancer]
dead_upstream_cooldown = 30
failures_until_dead = 3
health_check_timeout = 5
default_health_check_interval = 10
max_retries = 1
max_body_size = 10485760

[[routes]]
host = "*"
path_prefix = "/"
upstream = "http://localhost:8081"
priority = 0
```
''',
                  ),
                  _buildDocSection(
                    context,
                    title: 'Hot Reload',
                    content: '''
**Config file watching:**
- Watches `fh-client.config` for changes
- Applies new settings on file save
- 100ms debounce to ensure write completion

**Redis pub/sub:**
- Subscribes to `fh:routes:updates` channel
- When fh-admin saves changes, it publishes update notifications
- fh-client invalidates cached tenant data and reloads on next request

```bash
# Manual reload trigger
redis-cli PUBLISH fh:routes:updates '{"action":"tenant_updated","tenant_id":"acme"}'
```
''',
                  ),
                ],
              ),
            ),

            // Redis Data Model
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
                    'Redis Data Model',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: 'Key Patterns',
                    content: '''
All keys use the `fh:` prefix.

| Pattern | Type | Description |
|---------|------|-------------|
| `fh:tenants` | SET | All tenant IDs |
| `fh:tenant:{id}:enabled` | STRING | "true" or "false" |
| `fh:tenant:{id}:routes` | HASH | Route definitions (JSON) |
| `fh:tenant:{id}:config` | HASH | Config overrides |
| `fh:tenant:{id}:domains` | SET | Owned domains |
| `fh:domain:{domain}` | STRING | Domain → tenant mapping |
| `fh:tenant:{id}:metrics:*` | Various | Request metrics |
''',
                  ),
                ],
              ),
            ),

            // Security Features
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
                    'Security Features',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Wrap(
                    spacing: 16,
                    runSpacing: 16,
                    children: [
                      _buildFeatureChip(context, Icons.security, 'OWASP CRS'),
                      _buildFeatureChip(context, Icons.smart_toy, 'Bot Protection'),
                      _buildFeatureChip(context, Icons.shield, 'DoS Protection'),
                      _buildFeatureChip(context, Icons.block, 'IP Whitelist/Blocklist'),
                      _buildFeatureChip(context, Icons.lock, 'TLS Management'),
                      _buildFeatureChip(context, Icons.vpn_key, 'API Key Auth'),
                    ],
                  ),
                ],
              ),
            ),

            // More Resources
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
                    'More Resources',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 32),
                  Wrap(
                    spacing: 24,
                    runSpacing: 24,
                    alignment: WrapAlignment.center,
                    children: [
                      _buildResourceCard(
                        context,
                        icon: Icons.code,
                        title: 'GitHub',
                        description: 'Source code and issues',
                        onTap: () => launchUrl(Uri.parse('https://github.com/rob-linton/yaimbo-release')),
                      ),
                      _buildResourceCard(
                        context,
                        icon: Icons.api,
                        title: 'API Reference',
                        description: 'Complete REST API documentation',
                        onTap: () => launchUrl(Uri.parse('https://github.com/rob-linton/yaimbo-release/blob/main/public/docs/API.md')),
                      ),
                      _buildResourceCard(
                        context,
                        icon: Icons.storage,
                        title: 'Redis Schema',
                        description: 'Data model and key reference',
                        onTap: () => launchUrl(Uri.parse('https://github.com/rob-linton/yaimbo-release/blob/main/public/docs/REDIS.md')),
                      ),
                      _buildResourceCard(
                        context,
                        icon: Icons.settings,
                        title: 'Configuration',
                        description: 'Advanced configuration guide',
                        onTap: () => launchUrl(Uri.parse('https://github.com/rob-linton/yaimbo-release/blob/main/public/docs/CONFIGURATION.md')),
                      ),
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

  Widget _buildDocSection(
    BuildContext context, {
    required String title,
    required String content,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 16),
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

  Widget _buildComponentCard(
    BuildContext context, {
    required String title,
    required String subtitle,
    required List<String> features,
  }) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: 16),
          ...features.map((f) => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Icon(Icons.check, size: 16, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(child: Text(f, style: theme.textTheme.bodyMedium)),
              ],
            ),
          )),
        ],
      ),
    );
  }

  Widget _buildFeatureChip(BuildContext context, IconData icon, String label) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withAlpha(25),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: theme.colorScheme.primary.withAlpha(50)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResourceCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String description,
    VoidCallback? onTap,
  }) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 800;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: isWide ? 220 : double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
        ),
        child: Column(
          children: [
            Icon(icon, size: 48, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Text(
              title,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              description,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurface.withAlpha(180),
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
