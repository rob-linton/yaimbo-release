import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:go_router/go_router.dart';

import '../../widgets/public_layout.dart';

class MultitenancyDocsScreen extends StatelessWidget {
  const MultitenancyDocsScreen({super.key});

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
                        'Multi-Tenancy',
                        style: TextStyle(color: Colors.white.withAlpha(200)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Multi-Tenancy Architecture',
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Complete isolation with per-tenant configuration and metrics',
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
                    'How Multi-Tenancy Works',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Yaimbo is designed from the ground up as a multi-tenant reverse proxy. Each tenant '
                    'operates in complete isolation with their own domains, routes, security policies, '
                    'and metrics.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildDocSection(
                    context,
                    title: 'Request Routing',
                    content: '''
```
Request arrives with Host header
            │
            ▼
┌───────────────────────────────────┐
│     Domain Registry Lookup        │
│     fh:domain:{host} → tenant_id  │
└─────────────────┬─────────────────┘
                  │
                  ▼
┌───────────────────────────────────┐
│     Load Tenant Configuration     │
│     (lazy-loaded & cached)        │
│                                   │
│     • Routes                      │
│     • Security policies           │
│     • Rate limits                 │
│     • Config overrides            │
└─────────────────┬─────────────────┘
                  │
                  ▼
┌───────────────────────────────────┐
│     Apply Tenant Security         │
│                                   │
│     • Global whitelist check      │
│     • Bot protection              │
│     • DoS rate limiting           │
│     • WAF/CRS evaluation          │
│     • IP blocklist check          │
└─────────────────┬─────────────────┘
                  │
                  ▼
┌───────────────────────────────────┐
│     Route to Upstream             │
│     (per-tenant routes)           │
└─────────────────┬─────────────────┘
                  │
                  ▼
┌───────────────────────────────────┐
│     Record Metrics                │
│     (per-tenant isolation)        │
└───────────────────────────────────┘
```
''',
                  ),
                ],
              ),
            ),

            // What's Isolated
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
                    'Per-Tenant Isolation',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Each tenant has complete isolation of all configuration and runtime state.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  if (isWide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _buildIsolationCard(context,
                          icon: Icons.dns,
                          title: 'Domains',
                          items: [
                            'Unique domain ownership',
                            'DNS verification per tenant',
                            'TLS certificates per domain',
                            'Domain transfer between tenants',
                          ],
                        )),
                        const SizedBox(width: 16),
                        Expanded(child: _buildIsolationCard(context,
                          icon: Icons.route,
                          title: 'Routes',
                          items: [
                            'Independent route configurations',
                            'Per-route load balancing',
                            'Route priorities',
                            'Health check settings',
                          ],
                        )),
                        const SizedBox(width: 16),
                        Expanded(child: _buildIsolationCard(context,
                          icon: Icons.security,
                          title: 'Security',
                          items: [
                            'WAF categories & exclusions',
                            'Bot protection categories',
                            'DoS thresholds & penalties',
                            'IP whitelist/blocklist',
                          ],
                        )),
                      ],
                    )
                  else
                    Column(
                      children: [
                        _buildIsolationCard(context,
                          icon: Icons.dns,
                          title: 'Domains',
                          items: [
                            'Unique domain ownership',
                            'DNS verification per tenant',
                            'TLS certificates per domain',
                            'Domain transfer between tenants',
                          ],
                        ),
                        const SizedBox(height: 16),
                        _buildIsolationCard(context,
                          icon: Icons.route,
                          title: 'Routes',
                          items: [
                            'Independent route configurations',
                            'Per-route load balancing',
                            'Route priorities',
                            'Health check settings',
                          ],
                        ),
                        const SizedBox(height: 16),
                        _buildIsolationCard(context,
                          icon: Icons.security,
                          title: 'Security',
                          items: [
                            'WAF categories & exclusions',
                            'Bot protection categories',
                            'DoS thresholds & penalties',
                            'IP whitelist/blocklist',
                          ],
                        ),
                      ],
                    ),
                  const SizedBox(height: 24),
                  if (isWide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _buildIsolationCard(context,
                          icon: Icons.bar_chart,
                          title: 'Metrics',
                          items: [
                            'Request counts & rates',
                            'Status code distribution',
                            'Latency tracking',
                            'Error logging',
                          ],
                        )),
                        const SizedBox(width: 16),
                        Expanded(child: _buildIsolationCard(context,
                          icon: Icons.settings,
                          title: 'Configuration',
                          items: [
                            'Load balancer settings',
                            'Max body size',
                            'Retry policies',
                            'Health check intervals',
                          ],
                        )),
                        const SizedBox(width: 16),
                        Expanded(child: _buildIsolationCard(context,
                          icon: Icons.people,
                          title: 'Users & Access',
                          items: [
                            'Tenant-scoped users',
                            'Role-based access',
                            'API key management',
                            'Audit logging',
                          ],
                        )),
                      ],
                    )
                  else
                    Column(
                      children: [
                        _buildIsolationCard(context,
                          icon: Icons.bar_chart,
                          title: 'Metrics',
                          items: [
                            'Request counts & rates',
                            'Status code distribution',
                            'Latency tracking',
                            'Error logging',
                          ],
                        ),
                        const SizedBox(height: 16),
                        _buildIsolationCard(context,
                          icon: Icons.settings,
                          title: 'Configuration',
                          items: [
                            'Load balancer settings',
                            'Max body size',
                            'Retry policies',
                            'Health check intervals',
                          ],
                        ),
                        const SizedBox(height: 16),
                        _buildIsolationCard(context,
                          icon: Icons.people,
                          title: 'Users & Access',
                          items: [
                            'Tenant-scoped users',
                            'Role-based access',
                            'API key management',
                            'Audit logging',
                          ],
                        ),
                      ],
                    ),
                ],
              ),
            ),

            // Redis Key Structure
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
                    'Data Isolation',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'All tenant data is namespaced in Redis using a consistent key structure.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildDocSection(
                    context,
                    title: 'Key Namespacing',
                    content: '''
```
fh:tenant:{tenant_id}:
├── enabled              # Tenant active status
├── status               # active/suspended/pending
├── routes               # HASH of route configurations
├── config               # HASH of LB overrides
├── domains              # SET of owned domains
├── domains:verified     # SET of verified domains
├── users                # SET of user IDs
├── apikeys              # SET of API key IDs
├── whitelist            # SET of whitelisted IPs/CIDRs
├── blocklist            # SET of blocked IPs
├── bot_protection:      # Bot protection config
├── crs:                 # WAF/CRS config
├── dos:                 # DoS protection config
├── metrics:             # Tenant metrics namespace
│   ├── requests         # Total request counter
│   ├── status:*         # Status code counters
│   ├── bytes:*          # Byte counters
│   └── errors:*         # Error tracking
└── audit                # Audit log entries
```

This structure ensures complete data isolation between tenants.
''',
                  ),
                ],
              ),
            ),

            // User Management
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
                    'User Management',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Yaimbo supports two types of users with different access levels.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildDocSection(
                    context,
                    title: 'User Types',
                    content: '''
| User Type | Scope | Capabilities |
|-----------|-------|--------------|
| **Super-Admin** | Global | Full system access, all tenants, global settings |
| **Tenant User** | Single tenant | Access only to assigned tenant |

**Super-Admin Capabilities:**
- Create/manage tenants
- Access any tenant's configuration
- Modify global defaults
- Manage plans and quotas
- Download/configure CRS rules
- Raw Redis access

**Tenant User Capabilities:**
- View/edit tenant routes and domains
- Configure security policies
- View metrics and audit logs
- Manage tenant API keys
- Cannot access other tenants
''',
                  ),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: 'Role-Based Access',
                    content: '''
Tenant users can have different roles:

| Role | Permissions |
|------|-------------|
| **Admin** | Full tenant access, can manage users |
| **Operator** | Read/write routes, security, view metrics |
| **Viewer** | Read-only access to all tenant data |

Roles are enforced at the API level, ensuring users can only perform actions appropriate to their role.
''',
                  ),
                ],
              ),
            ),

            // Lazy Loading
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
                    'Lazy Loading & Caching',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Tenant configurations are loaded on-demand and cached for performance.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildDocSection(
                    context,
                    title: 'How It Works',
                    content: '''
```
First request to tenant domain
            │
            ▼
┌───────────────────────────────────┐
│     Check tenant cache            │
│     (in-memory)                   │
└─────────────────┬─────────────────┘
            ┌─────┴─────┐
            │           │
        Cache Hit    Cache Miss
            │           │
            │           ▼
            │   ┌───────────────────────────────────┐
            │   │     Load from Redis               │
            │   │     • Tenant enabled status       │
            │   │     • Config overrides            │
            │   │     • Routes                      │
            │   │     • Security policies           │
            │   └─────────────────┬─────────────────┘
            │                     │
            │                     ▼
            │   ┌───────────────────────────────────┐
            │   │     Build LoadBalancers           │
            │   │     for each route                │
            │   └─────────────────┬─────────────────┘
            │                     │
            │                     ▼
            │   ┌───────────────────────────────────┐
            │   │     Store in cache                │
            │   └─────────────────┬─────────────────┘
            │                     │
            └──────────┬──────────┘
                       │
                       ▼
              Process request
```
''',
                  ),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: 'Cache Invalidation',
                    content: '''
Tenant caches are invalidated via Redis pub/sub when changes occur:

```bash
# When admin updates tenant routes
PUBLISH fh:routes:updates '{"action":"tenant_updated","tenant_id":"acme"}'

# fh-client receives message and invalidates cache
# Next request triggers fresh load from Redis
```

This ensures configuration changes take effect immediately without requiring proxy restarts.
''',
                  ),
                ],
              ),
            ),

            // Plans & Quotas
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
                    'Plans & Quotas',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Resource limits can be enforced per-tenant through subscription plans.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildDocSection(
                    context,
                    title: 'Quota Enforcement',
                    content: '''
| Quota | Description | Enforcement |
|-------|-------------|-------------|
| **max_domains** | Maximum domains per tenant | Hard limit on domain registration |
| **max_routes** | Maximum routes per tenant | Hard limit on route creation |
| **max_rps** | Requests per second limit | Enforced by DoS protection |
| **max_bandwidth** | Monthly bandwidth limit | Soft limit with warnings |

Plans define quota bundles that can be assigned to tenants. When a tenant's plan changes, their quotas are updated automatically.
''',
                  ),
                ],
              ),
            ),

            // Default Tenant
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
                    'Default Tenant',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Traffic that doesn\'t match any registered domain is handled by the default tenant.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildDocSection(
                    context,
                    title: 'How It Works',
                    content: '''
```
Request arrives
      │
      ▼
Domain lookup: fh:domain:{host}
      │
      ├─── Found → Route to matched tenant
      │
      └─── Not Found → Use default tenant
              │
              ▼
      Apply default tenant's routes
      (typically returns 404 or redirect)
```

**Common Default Tenant Configurations:**

1. **Return 404** - Unknown hosts get "Not Found"
2. **Redirect** - Send to main website
3. **Catch-all** - Route to a generic backend

The default tenant is created during initial setup and can be configured like any other tenant.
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
                    onPressed: () => context.go('/docs/bot'),
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('Bot Protection'),
                  ),
                  TextButton.icon(
                    onPressed: () => context.go('/docs/routes'),
                    icon: const Text('Routes & Load Balancing'),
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

  Widget _buildIsolationCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required List<String> items,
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
          Row(
            children: [
              Icon(icon, color: theme.colorScheme.primary),
              const SizedBox(width: 12),
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ...items.map((item) => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Icon(Icons.check, size: 16, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(child: Text(item, style: theme.textTheme.bodyMedium)),
              ],
            ),
          )),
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
}
