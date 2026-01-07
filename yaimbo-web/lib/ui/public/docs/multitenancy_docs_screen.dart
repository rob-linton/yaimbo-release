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
                  Text(
                    'Request Routing',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _buildRequestRoutingDiagram(context),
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
                  Text(
                    'Key Namespacing',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _buildKeyNamespacingDiagram(context),
                  const SizedBox(height: 16),
                  Text(
                    'This structure ensures complete data isolation between tenants.',
                    style: theme.textTheme.bodyMedium,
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
                  Text(
                    'How It Works',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _buildLazyLoadingDiagram(context),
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
| **max_api_keys** | Maximum API keys per tenant | Hard limit on key creation |
| **max_bandwidth** | Monthly bandwidth limit | Soft limit with warnings |

Plans define quota bundles that can be assigned to tenants. When a tenant's plan changes, their quotas are updated automatically.
''',
                  ),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: 'Custom Plans for Agencies & MSPs',
                    content: '''
Agencies and managed service providers (MSPs) can define their own subscription plans in **Global Settings → Subscription Plans**. This allows you to:

- **Create custom tiers** - Define plans tailored to your client base (e.g., Starter, Pro, Enterprise)
- **Set resource limits** - Configure quotas for routes, domains, RPS, API keys, and bandwidth per plan
- **Control pricing** - Set monthly/yearly pricing for each plan tier
- **Manage visibility** - Mark plans as selectable or hidden (for custom enterprise deals)

When you assign a plan to a tenant, their quotas are automatically updated to match the plan's defined limits. This enables easy client onboarding and consistent resource management across your customer base.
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
                  Text(
                    'How It Works',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _buildDefaultTenantDiagram(context),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: 'Common Default Tenant Configurations',
                    content: '''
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

  Widget _buildRequestRoutingDiagram(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final boxColor = isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);
    final borderColor = theme.colorScheme.outline.withAlpha(50);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: boxColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        children: [
          _buildRoutingStep(
            context,
            icon: Icons.http,
            title: 'Request Arrives',
            subtitle: 'Host header extracted',
            color: Colors.blue,
          ),
          _buildFlowArrow(context),
          _buildRoutingStep(
            context,
            icon: Icons.search,
            title: 'Domain Registry Lookup',
            subtitle: 'fh:domain:{host} → tenant_id',
            color: Colors.orange,
          ),
          _buildFlowArrow(context),
          _buildRoutingStep(
            context,
            icon: Icons.download,
            title: 'Load Tenant Configuration',
            subtitle: 'Routes, security, rate limits, config',
            color: Colors.purple,
            badge: 'lazy-loaded',
          ),
          _buildFlowArrow(context),
          _buildRoutingStep(
            context,
            icon: Icons.security,
            title: 'Apply Tenant Security',
            subtitle: 'Whitelist, bot, DoS, WAF, blocklist',
            color: Colors.red,
          ),
          _buildFlowArrow(context),
          _buildRoutingStep(
            context,
            icon: Icons.route,
            title: 'Route to Upstream',
            subtitle: 'Per-tenant routes',
            color: Colors.teal,
          ),
          _buildFlowArrow(context),
          _buildRoutingStep(
            context,
            icon: Icons.bar_chart,
            title: 'Record Metrics',
            subtitle: 'Per-tenant isolation',
            color: Colors.green,
          ),
        ],
      ),
    );
  }

  Widget _buildRoutingStep(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
    String? badge,
  }) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withAlpha(100)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withAlpha(30),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, color: color, size: 24),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (badge != null) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: color.withAlpha(30),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          badge,
                          style: TextStyle(fontSize: 10, color: color),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurface.withAlpha(180),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKeyNamespacingDiagram(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final boxColor = isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);
    final borderColor = theme.colorScheme.outline.withAlpha(50);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: boxColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildKeyRow(context, 'fh:tenant:{tenant_id}:', isRoot: true),
          _buildKeyRow(context, 'enabled', description: 'Tenant active status', icon: Icons.toggle_on, color: Colors.green),
          _buildKeyRow(context, 'status', description: 'active/suspended/pending', icon: Icons.info, color: Colors.blue),
          _buildKeyRow(context, 'routes', description: 'Route configurations', icon: Icons.route, color: Colors.orange),
          _buildKeyRow(context, 'config', description: 'LB overrides', icon: Icons.settings, color: Colors.purple),
          _buildKeyRow(context, 'domains', description: 'Owned domains', icon: Icons.dns, color: Colors.teal),
          _buildKeyRow(context, 'users', description: 'User IDs', icon: Icons.people, color: Colors.indigo),
          _buildKeyRow(context, 'whitelist', description: 'Whitelisted IPs/CIDRs', icon: Icons.verified_user, color: Colors.green),
          _buildKeyRow(context, 'blocklist', description: 'Blocked IPs', icon: Icons.block, color: Colors.red),
          _buildKeyRow(context, 'bot_protection:', description: 'Bot protection config', icon: Icons.smart_toy, color: Colors.amber),
          _buildKeyRow(context, 'crs:', description: 'WAF/CRS config', icon: Icons.shield, color: Colors.red),
          _buildKeyRow(context, 'dos:', description: 'DoS protection config', icon: Icons.security, color: Colors.orange),
          _buildKeyRow(context, 'metrics:', description: 'Metrics namespace', icon: Icons.bar_chart, color: Colors.blue, isNested: true),
          _buildKeyRow(context, 'audit', description: 'Audit log entries', icon: Icons.history, color: Colors.grey, isLast: true),
        ],
      ),
    );
  }

  Widget _buildKeyRow(
    BuildContext context,
    String key, {
    String? description,
    IconData? icon,
    Color? color,
    bool isRoot = false,
    bool isNested = false,
    bool isLast = false,
  }) {
    final theme = Theme.of(context);

    if (isRoot) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          children: [
            Icon(Icons.folder, color: theme.colorScheme.primary, size: 20),
            const SizedBox(width: 8),
            Text(
              key,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
                fontFamily: 'monospace',
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.only(left: 28, bottom: isLast ? 0 : 8),
      child: Row(
        children: [
          Text(
            isLast ? '└── ' : (isNested ? '├── ' : '├── '),
            style: TextStyle(
              fontFamily: 'monospace',
              color: theme.colorScheme.outline,
            ),
          ),
          if (icon != null) ...[
            Icon(icon, size: 16, color: color ?? theme.colorScheme.primary),
            const SizedBox(width: 6),
          ],
          Text(
            key,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontFamily: 'monospace',
              fontWeight: FontWeight.w500,
            ),
          ),
          if (description != null) ...[
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                description,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurface.withAlpha(150),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLazyLoadingDiagram(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final boxColor = isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);
    final borderColor = theme.colorScheme.outline.withAlpha(50);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: boxColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        children: [
          _buildRoutingStep(
            context,
            icon: Icons.http,
            title: 'First Request to Tenant',
            subtitle: 'Domain lookup succeeds',
            color: Colors.blue,
          ),
          _buildFlowArrow(context),
          _buildRoutingStep(
            context,
            icon: Icons.memory,
            title: 'Check Tenant Cache',
            subtitle: 'In-memory lookup',
            color: Colors.purple,
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.green.withAlpha(30),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.green.withAlpha(100)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.check_circle, color: Colors.green.shade700, size: 16),
                          const SizedBox(width: 8),
                          Text('Cache Hit', style: TextStyle(color: Colors.green.shade700, fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Icon(Icons.arrow_downward, color: Colors.green.shade400, size: 20),
                    const SizedBox(height: 8),
                    Text('Process request', style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              Container(
                width: 1,
                height: 100,
                color: borderColor,
              ),
              Expanded(
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.orange.withAlpha(30),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.orange.withAlpha(100)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.refresh, color: Colors.orange.shade700, size: 16),
                          const SizedBox(width: 8),
                          Text('Cache Miss', style: TextStyle(color: Colors.orange.shade700, fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Icon(Icons.arrow_downward, color: Colors.orange.shade400, size: 20),
                    const SizedBox(height: 8),
                    Text('Load from Redis', style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildRoutingStep(
            context,
            icon: Icons.build,
            title: 'Build LoadBalancers',
            subtitle: 'For each route',
            color: Colors.teal,
            badge: 'cache miss only',
          ),
          _buildFlowArrow(context),
          _buildRoutingStep(
            context,
            icon: Icons.save,
            title: 'Store in Cache',
            subtitle: 'Ready for next request',
            color: Colors.green,
          ),
        ],
      ),
    );
  }

  Widget _buildDefaultTenantDiagram(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final boxColor = isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);
    final borderColor = theme.colorScheme.outline.withAlpha(50);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: boxColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        children: [
          _buildRoutingStep(
            context,
            icon: Icons.http,
            title: 'Request Arrives',
            subtitle: 'Unknown host header',
            color: Colors.blue,
          ),
          _buildFlowArrow(context),
          _buildRoutingStep(
            context,
            icon: Icons.search,
            title: 'Domain Lookup',
            subtitle: 'fh:domain:{host}',
            color: Colors.orange,
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.green.withAlpha(30),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.green.withAlpha(100)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.check_circle, color: Colors.green.shade700, size: 16),
                          const SizedBox(width: 8),
                          Text('Found', style: TextStyle(color: Colors.green.shade700, fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Icon(Icons.arrow_downward, color: Colors.green.shade400, size: 20),
                    const SizedBox(height: 8),
                    Text('Route to matched tenant', style: theme.textTheme.bodySmall, textAlign: TextAlign.center),
                  ],
                ),
              ),
              Container(
                width: 1,
                height: 80,
                color: borderColor,
              ),
              Expanded(
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.amber.withAlpha(30),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.amber.withAlpha(100)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.help_outline, color: Colors.amber.shade700, size: 16),
                          const SizedBox(width: 8),
                          Text('Not Found', style: TextStyle(color: Colors.amber.shade700, fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Icon(Icons.arrow_downward, color: Colors.amber.shade400, size: 20),
                    const SizedBox(height: 8),
                    Text('Use default tenant', style: theme.textTheme.bodySmall, textAlign: TextAlign.center),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildRoutingStep(
            context,
            icon: Icons.route,
            title: 'Apply Default Routes',
            subtitle: 'Typically 404 or redirect',
            color: Colors.purple,
          ),
        ],
      ),
    );
  }

  Widget _buildFlowArrow(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Icon(
        Icons.arrow_downward,
        color: Theme.of(context).colorScheme.outline.withAlpha(150),
        size: 20,
      ),
    );
  }
}
