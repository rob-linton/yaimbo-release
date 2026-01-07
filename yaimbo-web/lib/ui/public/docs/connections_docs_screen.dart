import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:go_router/go_router.dart';

import '../../widgets/public_layout.dart';

class ConnectionsDocsScreen extends StatelessWidget {
  const ConnectionsDocsScreen({super.key});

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
                        'Connection Management',
                        style: TextStyle(color: Colors.white.withAlpha(200)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Connection Management',
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Real-time per-IP behavioral profiling and connection control',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: Colors.white.withAlpha(230),
                    ),
                  ),
                ],
              ),
            ),

            // Overview Stats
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
                    'Per-IP Intelligence',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Yaimbo tracks every IP address connecting to your infrastructure, building behavioral '
                    'profiles that help identify malicious actors before they cause damage.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  if (isWide)
                    Row(
                      children: [
                        Expanded(child: _buildStatCard(context, 'Real-time', 'Tracking', 'Per-IP profiles')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildStatCard(context, '7+', 'Filters', 'Quick isolation')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildStatCard(context, '8+', 'Metrics', 'Per connection')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildStatCard(context, '3-tier', 'Blocking', 'Session to permanent')),
                      ],
                    )
                  else
                    Column(
                      children: [
                        Row(
                          children: [
                            Expanded(child: _buildStatCard(context, 'Real-time', 'Tracking', 'Per-IP')),
                            const SizedBox(width: 16),
                            Expanded(child: _buildStatCard(context, '7+', 'Filters', 'Quick isolation')),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(child: _buildStatCard(context, '8+', 'Metrics', 'Per connection')),
                            const SizedBox(width: 16),
                            Expanded(child: _buildStatCard(context, '3-tier', 'Blocking', 'Escalation')),
                          ],
                        ),
                      ],
                    ),
                ],
              ),
            ),

            // Behavioral Profiling Section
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
                    'Behavioral Profiling',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Each IP address is tracked with a comprehensive behavioral profile that aggregates '
                    'data from multiple security systems.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  if (isWide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _buildProfileSection(
                            context,
                            icon: Icons.analytics,
                            title: 'Traffic Metrics',
                            items: [
                              'Total requests count',
                              'Requests per minute rate',
                              'Total errors encountered',
                              'Error rate percentage',
                              'User agent string',
                            ],
                          ),
                        ),
                        const SizedBox(width: 24),
                        Expanded(
                          child: _buildProfileSection(
                            context,
                            icon: Icons.smart_toy,
                            title: 'Bot Detection Status',
                            items: [
                              'Known bot identification',
                              'Likely bot classification',
                              'Suspicious behavior flags',
                              'Suspicious UA detection',
                              'Bot block count history',
                            ],
                          ),
                        ),
                        const SizedBox(width: 24),
                        Expanded(
                          child: _buildProfileSection(
                            context,
                            icon: Icons.security,
                            title: 'Security Status',
                            items: [
                              'WAF/CRS block count',
                              'CRS auto-block status',
                              'DoS block status',
                              'DoS throttle count',
                              'Auto-block threshold proximity',
                            ],
                          ),
                        ),
                      ],
                    )
                  else
                    Column(
                      children: [
                        _buildProfileSection(
                          context,
                          icon: Icons.analytics,
                          title: 'Traffic Metrics',
                          items: [
                            'Total requests count',
                            'Requests per minute rate',
                            'Total errors encountered',
                            'Error rate percentage',
                            'User agent string',
                          ],
                        ),
                        const SizedBox(height: 24),
                        _buildProfileSection(
                          context,
                          icon: Icons.smart_toy,
                          title: 'Bot Detection Status',
                          items: [
                            'Known bot identification',
                            'Likely bot classification',
                            'Suspicious behavior flags',
                            'Suspicious UA detection',
                            'Bot block count history',
                          ],
                        ),
                        const SizedBox(height: 24),
                        _buildProfileSection(
                          context,
                          icon: Icons.security,
                          title: 'Security Status',
                          items: [
                            'WAF/CRS block count',
                            'CRS auto-block status',
                            'DoS block status',
                            'DoS throttle count',
                            'Auto-block threshold proximity',
                          ],
                        ),
                      ],
                    ),
                ],
              ),
            ),

            // Filter System Section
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
                    'Smart Filtering',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Quickly isolate problematic connections using pre-built filter categories that span '
                    'all three security systems: Bot Protection, WAF/CRS, and DoS Protection.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildFilterGrid(context, isWide),
                ],
              ),
            ),

            // Sorting Section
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
                    'Sortable Columns',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'The connections table supports sorting by any column to help you identify patterns '
                    'and prioritize investigation.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildSortingTable(context, isWide),
                ],
              ),
            ),

            // Blocking Actions Section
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
                    'Blocking Actions',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Take immediate action against malicious IPs with a tiered blocking system.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  if (isWide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _buildBlockingCard(context, 'Session Block', Icons.pause_circle,
                          'Temporarily block an IP for the current session. Block expires when the proxy restarts.',
                          Colors.orange)),
                        const SizedBox(width: 24),
                        Expanded(child: _buildBlockingCard(context, 'Permanent Block', Icons.block,
                          'Add IP to the permanent blocklist. Persists across restarts and is stored in Redis.',
                          Colors.red)),
                        const SizedBox(width: 24),
                        Expanded(child: _buildBlockingCard(context, 'Global Whitelist', Icons.verified_user,
                          'Add trusted IPs to bypass ALL security checks including Bot, WAF, and DoS protection.',
                          Colors.green)),
                      ],
                    )
                  else
                    Column(
                      children: [
                        _buildBlockingCard(context, 'Session Block', Icons.pause_circle,
                          'Temporarily block an IP for the current session. Block expires when the proxy restarts.',
                          Colors.orange),
                        const SizedBox(height: 16),
                        _buildBlockingCard(context, 'Permanent Block', Icons.block,
                          'Add IP to the permanent blocklist. Persists across restarts and is stored in Redis.',
                          Colors.red),
                        const SizedBox(height: 16),
                        _buildBlockingCard(context, 'Global Whitelist', Icons.verified_user,
                          'Add trusted IPs to bypass ALL security checks including Bot, WAF, and DoS protection.',
                          Colors.green),
                      ],
                    ),
                ],
              ),
            ),

            // Multi-Instance Section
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
                    'Multi-Instance Aggregation',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'When running multiple proxy instances, connection data is automatically aggregated '
                    'across all instances for a unified view.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildArchitectureDiagram(context, isWide),
                  const SizedBox(height: 32),
                  if (isWide)
                    Row(
                      children: [
                        Expanded(
                          child: _buildFeatureCard(
                            context,
                            icon: Icons.sync,
                            title: 'Real-Time Sync',
                            description: 'Connection metrics are synced via Redis every 100ms with 30s TTL per instance.',
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: _buildFeatureCard(
                            context,
                            icon: Icons.functions,
                            title: 'Automatic Aggregation',
                            description: 'Admin dashboard scans and sums connection counts from all active instances.',
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: _buildFeatureCard(
                            context,
                            icon: Icons.timer_off,
                            title: 'Instance Cleanup',
                            description: 'Stale instance keys auto-expire after 30s, keeping aggregates accurate.',
                          ),
                        ),
                      ],
                    )
                  else
                    Column(
                      children: [
                        _buildFeatureCard(
                          context,
                          icon: Icons.sync,
                          title: 'Real-Time Sync',
                          description: 'Connection metrics are synced via Redis every 100ms with 30s TTL per instance.',
                        ),
                        const SizedBox(height: 16),
                        _buildFeatureCard(
                          context,
                          icon: Icons.functions,
                          title: 'Automatic Aggregation',
                          description: 'Admin dashboard scans and sums connection counts from all active instances.',
                        ),
                        const SizedBox(height: 16),
                        _buildFeatureCard(
                          context,
                          icon: Icons.timer_off,
                          title: 'Instance Cleanup',
                          description: 'Stale instance keys auto-expire after 30s, keeping aggregates accurate.',
                        ),
                      ],
                    ),
                ],
              ),
            ),

            // Integration Section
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
                    'Security System Integration',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Connection Management integrates with all three security layers, providing a unified '
                    'view of IP behavior across your entire security stack.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildIntegrationDiagram(context, isWide),
                ],
              ),
            ),

            // Related Docs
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
                    'Related Documentation',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 32),
                  if (isWide)
                    Row(
                      children: [
                        Expanded(child: _buildRelatedDocCard(context, 'Bot Protection', '/docs/bot',
                          'Signature-based bot detection with auto-blocking')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildRelatedDocCard(context, 'WAF/CRS', '/docs/waf',
                          'OWASP CRS integration with anomaly scoring')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildRelatedDocCard(context, 'DoS Protection', '/docs/dos',
                          'Rate limiting and attack mitigation')),
                      ],
                    )
                  else
                    Column(
                      children: [
                        _buildRelatedDocCard(context, 'Bot Protection', '/docs/bot',
                          'Signature-based bot detection with auto-blocking'),
                        const SizedBox(height: 16),
                        _buildRelatedDocCard(context, 'WAF/CRS', '/docs/waf',
                          'OWASP CRS integration with anomaly scoring'),
                        const SizedBox(height: 16),
                        _buildRelatedDocCard(context, 'DoS Protection', '/docs/dos',
                          'Rate limiting and attack mitigation'),
                      ],
                    ),
                ],
              ),
            ),

            const SizedBox(height: 60),
          ],
        ),
      ),
    );
  }

  Widget _buildStatCard(BuildContext context, String value, String label, String sublabel) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: 4),
          Text(label, style: theme.textTheme.titleMedium),
          Text(sublabel, style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurface.withAlpha(150),
          )),
        ],
      ),
    );
  }

  Widget _buildProfileSection(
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
              Text(title, style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              )),
            ],
          ),
          const SizedBox(height: 16),
          ...items.map((item) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Icon(Icons.check_circle, size: 16, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(child: Text(item)),
              ],
            ),
          )),
        ],
      ),
    );
  }

  Widget _buildFilterGrid(BuildContext context, bool isWide) {
    final filters = [
      _FilterInfo('Bot Auto-Blocked', Icons.smart_toy, Colors.red, 'IPs auto-blocked by bot protection'),
      _FilterInfo('Bot Near Threshold', Icons.warning, Colors.orange, 'IPs approaching bot auto-block limit'),
      _FilterInfo('High Bot Activity', Icons.trending_up, Colors.amber, 'IPs flagged as likely bots'),
      _FilterInfo('CRS Auto-Blocked', Icons.shield, Colors.red, 'IPs blocked by WAF auto-block'),
      _FilterInfo('CRS Near Threshold', Icons.security, Colors.orange, 'IPs approaching WAF threshold'),
      _FilterInfo('DoS Blocked', Icons.block, Colors.red, 'IPs blocked by DoS protection'),
      _FilterInfo('DoS Throttled', Icons.slow_motion_video, Colors.amber, 'IPs being rate-limited'),
    ];

    if (isWide) {
      return Wrap(
        spacing: 16,
        runSpacing: 16,
        children: filters.map((f) => _buildFilterChip(context, f)).toList(),
      );
    }

    return Column(
      children: filters.map((f) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: _buildFilterChip(context, f, expanded: true),
      )).toList(),
    );
  }

  Widget _buildFilterChip(BuildContext context, _FilterInfo filter, {bool expanded = false}) {
    final theme = Theme.of(context);
    final content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: filter.color.withAlpha(25),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: filter.color.withAlpha(100)),
      ),
      child: Row(
        mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
        children: [
          Icon(filter.icon, color: filter.color, size: 20),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(filter.name, style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                )),
                Text(filter.description, style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurface.withAlpha(180),
                )),
              ],
            ),
          ),
        ],
      ),
    );

    return expanded ? content : IntrinsicWidth(child: content);
  }

  Widget _buildSortingTable(BuildContext context, bool isWide) {
    final theme = Theme.of(context);
    final columns = [
      ('IP Address', 'Sort alphabetically by IP'),
      ('Requests', 'Sort by total request count'),
      ('Errors', 'Sort by error count'),
      ('Error Rate', 'Sort by error percentage'),
      ('User Agent', 'Sort alphabetically by UA'),
      ('Bot Status', 'Group by bot classification'),
      ('Rate/min', 'Sort by requests per minute'),
      ('Bot Blocks', 'Sort by bot block count'),
    ];

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withAlpha(20),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(11)),
            ),
            child: Row(
              children: [
                Expanded(flex: 2, child: Text('Column', style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ))),
                Expanded(flex: 3, child: Text('Sort Behavior', style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ))),
              ],
            ),
          ),
          ...columns.map((c) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(
                color: theme.colorScheme.outline.withAlpha(30),
              )),
            ),
            child: Row(
              children: [
                Expanded(
                  flex: 2,
                  child: Row(
                    children: [
                      Icon(Icons.sort, size: 16, color: theme.colorScheme.primary),
                      const SizedBox(width: 8),
                      Text(c.$1, style: GoogleFonts.robotoMono(fontSize: 13)),
                    ],
                  ),
                ),
                Expanded(flex: 3, child: Text(c.$2)),
              ],
            ),
          )),
        ],
      ),
    );
  }

  Widget _buildBlockingCard(BuildContext context, String title, IconData icon, String description, Color color) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withAlpha(100)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: color.withAlpha(30),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, color: color),
              ),
              const SizedBox(width: 12),
              Text(title, style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              )),
            ],
          ),
          const SizedBox(height: 16),
          Text(description, style: theme.textTheme.bodyMedium),
        ],
      ),
    );
  }

  Widget _buildArchitectureDiagram(BuildContext context, bool isWide) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Column(
        children: [
          if (isWide)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _buildDiagramBox(context, 'Instance A', 'Connections: 50'),
                const SizedBox(width: 24),
                _buildDiagramBox(context, 'Instance B', 'Connections: 30'),
                const SizedBox(width: 24),
                _buildDiagramBox(context, 'Instance C', 'Connections: 20'),
              ],
            )
          else
            Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Expanded(child: _buildDiagramBox(context, 'Instance A', '50')),
                    const SizedBox(width: 16),
                    Expanded(child: _buildDiagramBox(context, 'Instance B', '30')),
                  ],
                ),
                const SizedBox(height: 16),
                _buildDiagramBox(context, 'Instance C', '20'),
              ],
            ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 2,
                height: 24,
                color: theme.colorScheme.primary,
              ),
            ],
          ),
          Icon(Icons.arrow_downward, color: theme.colorScheme.primary),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withAlpha(20),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: theme.colorScheme.primary),
            ),
            child: Column(
              children: [
                Text('Redis', style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.primary,
                )),
                Text('fh:metrics:instance:*:connections', style: GoogleFonts.robotoMono(
                  fontSize: 11,
                  color: theme.colorScheme.onSurface.withAlpha(180),
                )),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Icon(Icons.arrow_downward, color: theme.colorScheme.primary),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
            decoration: BoxDecoration(
              color: theme.colorScheme.secondary.withAlpha(20),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: theme.colorScheme.secondary),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Admin Dashboard: ', style: theme.textTheme.titleMedium),
                Text('100 total', style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.secondary,
                )),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDiagramBox(BuildContext context, String title, String value) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Column(
        children: [
          Text(title, style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.bold,
          )),
          const SizedBox(height: 4),
          Text(value, style: GoogleFonts.robotoMono(fontSize: 12)),
        ],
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
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: theme.colorScheme.primary, size: 32),
          const SizedBox(height: 12),
          Text(title, style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          )),
          const SizedBox(height: 8),
          Text(description, style: theme.textTheme.bodyMedium),
        ],
      ),
    );
  }

  Widget _buildIntegrationDiagram(BuildContext context, bool isWide) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Column(
        children: [
          // Central connection management
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cable, color: Colors.white),
                const SizedBox(width: 12),
                Text('Connection Management', style: theme.textTheme.titleMedium?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                )),
              ],
            ),
          ),
          const SizedBox(height: 24),
          // Arrows and systems
          if (isWide)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _buildSystemCard(context, 'Bot Protection', Icons.smart_toy, Colors.orange,
                  ['Known bots', 'Likely bots', 'Suspicious UA', 'Auto-block status']),
                const SizedBox(width: 24),
                _buildSystemCard(context, 'WAF/CRS', Icons.shield, Colors.blue,
                  ['CRS blocks', 'Auto-block', 'Near threshold', 'Score tracking']),
                const SizedBox(width: 24),
                _buildSystemCard(context, 'DoS Protection', Icons.security, Colors.red,
                  ['Rate limiting', 'Block status', 'Throttle status', 'Penalty levels']),
              ],
            )
          else
            Column(
              children: [
                _buildSystemCard(context, 'Bot Protection', Icons.smart_toy, Colors.orange,
                  ['Known bots', 'Likely bots', 'Suspicious UA', 'Auto-block status']),
                const SizedBox(height: 16),
                _buildSystemCard(context, 'WAF/CRS', Icons.shield, Colors.blue,
                  ['CRS blocks', 'Auto-block', 'Near threshold', 'Score tracking']),
                const SizedBox(height: 16),
                _buildSystemCard(context, 'DoS Protection', Icons.security, Colors.red,
                  ['Rate limiting', 'Block status', 'Throttle status', 'Penalty levels']),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildSystemCard(BuildContext context, String title, IconData icon, Color color, List<String> items) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withAlpha(100)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 8),
              Text(title, style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              )),
            ],
          ),
          const SizedBox(height: 8),
          ...items.map((item) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.arrow_right, size: 14, color: color),
                const SizedBox(width: 4),
                Text(item, style: theme.textTheme.bodySmall),
              ],
            ),
          )),
        ],
      ),
    );
  }

  Widget _buildRelatedDocCard(BuildContext context, String title, String path, String description) {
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
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  )),
                  const SizedBox(height: 8),
                  Text(description, style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurface.withAlpha(180),
                  )),
                ],
              ),
            ),
            Icon(Icons.arrow_forward, color: theme.colorScheme.primary),
          ],
        ),
      ),
    );
  }
}

class _FilterInfo {
  final String name;
  final IconData icon;
  final Color color;
  final String description;

  _FilterInfo(this.name, this.icon, this.color, this.description);
}
