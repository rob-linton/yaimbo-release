import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:go_router/go_router.dart';

import '../../widgets/public_layout.dart';

class AuditDocsScreen extends StatelessWidget {
  const AuditDocsScreen({super.key});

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
                        'Audit Logging',
                        style: TextStyle(color: Colors.white.withAlpha(200)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Audit Logging',
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Track security events, configuration changes, and administrative actions',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: Colors.white.withAlpha(230),
                    ),
                    textAlign: TextAlign.center,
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
                    'Comprehensive Activity Tracking',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Yaimbo automatically logs security events and configuration changes for each tenant. '
                    'Audit logs are essential for compliance, troubleshooting, and security incident investigation.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  if (isWide)
                    Row(
                      children: [
                        Expanded(child: _buildStatCard(context, '100', 'Events', 'Per tenant')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildStatCard(context, 'Real-Time', 'Logging', 'Instant capture')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildStatCard(context, 'LIFO', 'Order', 'Newest first')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildStatCard(context, 'JSON', 'Format', 'Structured data')),
                      ],
                    )
                  else
                    Column(
                      children: [
                        Row(
                          children: [
                            Expanded(child: _buildStatCard(context, '100', 'Events', 'Per tenant')),
                            const SizedBox(width: 16),
                            Expanded(child: _buildStatCard(context, 'Real-Time', 'Logging', 'Instant')),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(child: _buildStatCard(context, 'LIFO', 'Order', 'Newest first')),
                            const SizedBox(width: 16),
                            Expanded(child: _buildStatCard(context, 'JSON', 'Format', 'Structured')),
                          ],
                        ),
                      ],
                    ),
                ],
              ),
            ),

            // Event Categories Section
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
                    'Logged Event Categories',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Every significant action across security and configuration systems is automatically recorded.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildEventCategoriesGrid(context, isWide),
                ],
              ),
            ),

            // Security Events Section
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 80 : 24,
                vertical: 60,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.red.withAlpha(25),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.security, color: Colors.red, size: 28),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Security Events',
                              style: theme.textTheme.headlineMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              'Track blocks, attacks, and security enforcement actions',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurface.withAlpha(180),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 32),
                  _buildSecurityEventsTable(context),
                ],
              ),
            ),

            // Configuration Events Section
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
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.blue.withAlpha(25),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.settings, color: Colors.blue, size: 28),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Configuration Changes',
                              style: theme.textTheme.headlineMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              'Track WAF, DoS, bot protection, and routing configuration updates',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurface.withAlpha(180),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 32),
                  _buildConfigEventsTable(context),
                ],
              ),
            ),

            // Event Entry Format Section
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
                    'Audit Entry Format',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Each audit entry is a JSON object with consistent fields for easy parsing and analysis.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildEntryFormatCard(context, isWide),
                ],
              ),
            ),

            // Retention & Access Section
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
                    'Retention & Access',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 32),
                  if (isWide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _buildRetentionCard(context)),
                        const SizedBox(width: 24),
                        Expanded(child: _buildAccessCard(context)),
                      ],
                    )
                  else
                    Column(
                      children: [
                        _buildRetentionCard(context),
                        const SizedBox(height: 24),
                        _buildAccessCard(context),
                      ],
                    ),
                ],
              ),
            ),

            // Viewing Audit Logs Section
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
                    'Viewing Audit Logs',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Access audit logs through the admin dashboard or REST API.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  if (isWide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 2, child: _buildDashboardAccessCard(context)),
                        const SizedBox(width: 24),
                        Expanded(child: _buildApiAccessCard(context)),
                      ],
                    )
                  else
                    Column(
                      children: [
                        _buildDashboardAccessCard(context),
                        const SizedBox(height: 24),
                        _buildApiAccessCard(context),
                      ],
                    ),
                ],
              ),
            ),

            // Redis Keys Section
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
                    'Redis Storage',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Audit logs are stored per-tenant in Redis for fast access and automatic retention.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildRedisKeysTable(context),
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
                        Expanded(child: _buildRelatedDocCard(context, 'WAF Protection', '/docs/waf',
                          'OWASP CRS rule management and blocking')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildRelatedDocCard(context, 'DoS Protection', '/docs/dos',
                          'Rate limiting and attack mitigation')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildRelatedDocCard(context, 'IP Blocklists', '/docs/blocklists',
                          'IP, CIDR, country, and pattern blocking')),
                      ],
                    )
                  else
                    Column(
                      children: [
                        _buildRelatedDocCard(context, 'WAF Protection', '/docs/waf',
                          'OWASP CRS rule management and blocking'),
                        const SizedBox(height: 16),
                        _buildRelatedDocCard(context, 'DoS Protection', '/docs/dos',
                          'Rate limiting and attack mitigation'),
                        const SizedBox(height: 16),
                        _buildRelatedDocCard(context, 'IP Blocklists', '/docs/blocklists',
                          'IP, CIDR, country, and pattern blocking'),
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

  Widget _buildEventCategoriesGrid(BuildContext context, bool isWide) {
    final categories = [
      _EventCategoryInfo('Security', Icons.security, Colors.red,
        'IP blocks, WAF triggers, DoS attacks, bot detection'),
      _EventCategoryInfo('Configuration', Icons.settings, Colors.blue,
        'WAF rules, DoS thresholds, route changes, domain updates'),
      _EventCategoryInfo('Authentication', Icons.login, Colors.green,
        'Login attempts, password changes, API key usage'),
      _EventCategoryInfo('Quota', Icons.data_usage, Colors.orange,
        'Quota warnings, breaches, and auto-upgrades'),
      _EventCategoryInfo('Whitelist', Icons.verified_user, Colors.teal,
        'IP whitelist additions and removals'),
      _EventCategoryInfo('Admin', Icons.admin_panel_settings, Colors.purple,
        'Tenant creation, status changes, user management'),
    ];

    if (isWide) {
      return Wrap(
        spacing: 16,
        runSpacing: 16,
        children: categories.map((c) => SizedBox(
          width: (MediaQuery.of(context).size.width - 160 - 32) / 3,
          child: _buildEventCategoryCard(context, c),
        )).toList(),
      );
    }

    return Column(
      children: categories.map((c) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: _buildEventCategoryCard(context, c),
      )).toList(),
    );
  }

  Widget _buildEventCategoryCard(BuildContext context, _EventCategoryInfo info) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: info.color.withAlpha(100)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: info.color.withAlpha(25),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(info.icon, color: info.color, size: 20),
              ),
              const SizedBox(width: 12),
              Text(info.name, style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              )),
            ],
          ),
          const SizedBox(height: 12),
          Text(info.description, style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurface.withAlpha(180),
          )),
        ],
      ),
    );
  }

  Widget _buildSecurityEventsTable(BuildContext context) {
    final theme = Theme.of(context);
    final events = [
      ('ip_blocked', 'IP address blocked (manual or auto)', 'DoS / Bot'),
      ('ip_unblocked', 'IP address unblocked', 'DoS / Bot'),
      ('waf_block', 'Request blocked by WAF rule', 'WAF'),
      ('dos_attack_detected', 'DoS attack pattern detected', 'DoS'),
      ('bot_blocked', 'Request blocked by bot signature', 'Bot'),
      ('quota_warning', 'Quota threshold exceeded (90%)', 'Quota'),
      ('quota_breach', 'Quota limit reached (100%)', 'Quota'),
    ];

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.red.withAlpha(20),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(11)),
            ),
            child: Row(
              children: [
                Expanded(flex: 2, child: Text('Action', style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ))),
                Expanded(flex: 3, child: Text('Description', style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ))),
                Expanded(child: Text('Source', style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ))),
              ],
            ),
          ),
          ...events.map((e) => Container(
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
                  child: Text(e.$1, style: GoogleFonts.robotoMono(fontSize: 12)),
                ),
                Expanded(flex: 3, child: Text(e.$2)),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.red.withAlpha(20),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(e.$3, style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: Colors.red.shade700,
                    )),
                  ),
                ),
              ],
            ),
          )),
        ],
      ),
    );
  }

  Widget _buildConfigEventsTable(BuildContext context) {
    final theme = Theme.of(context);
    final events = [
      ('config_updated', 'Security settings changed', 'DoS / WAF'),
      ('category_toggled', 'WAF category enabled/disabled', 'WAF'),
      ('rule_excluded', 'WAF rule excluded from processing', 'WAF'),
      ('rule_included', 'WAF rule force-included', 'WAF'),
      ('preset_applied', 'Application preset applied', 'WAF'),
      ('whitelist_added', 'Path added to whitelist', 'WAF / Bot'),
      ('whitelist_removed', 'Path removed from whitelist', 'WAF / Bot'),
      ('threshold_updated', 'Rate limit threshold changed', 'DoS'),
      ('counters_reset', 'Rate limit counters cleared', 'DoS'),
      ('route_created', 'New route added', 'Routes'),
      ('route_updated', 'Route configuration changed', 'Routes'),
      ('route_deleted', 'Route removed', 'Routes'),
      ('domain_added', 'Domain registered to tenant', 'Domains'),
      ('domain_removed', 'Domain unregistered', 'Domains'),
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
              color: Colors.blue.withAlpha(20),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(11)),
            ),
            child: Row(
              children: [
                Expanded(flex: 2, child: Text('Action', style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ))),
                Expanded(flex: 3, child: Text('Description', style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ))),
                Expanded(child: Text('Source', style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ))),
              ],
            ),
          ),
          ...events.map((e) => Container(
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
                  child: Text(e.$1, style: GoogleFonts.robotoMono(fontSize: 12)),
                ),
                Expanded(flex: 3, child: Text(e.$2)),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.blue.withAlpha(20),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(e.$3, style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: Colors.blue.shade700,
                    )),
                  ),
                ),
              ],
            ),
          )),
        ],
      ),
    );
  }

  Widget _buildEntryFormatCard(BuildContext context, bool isWide) {
    final theme = Theme.of(context);
    const exampleJson = '''{
  "action": "ip_blocked",
  "timestamp": "2024-01-15T10:30:00Z",
  "details": {
    "ip": "192.168.1.100",
    "reason": "burst_limit",
    "duration_hours": 24
  },
  "actor": "system",
  "source": "dos_protection"
}''';

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Example Audit Entry', style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          )),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: theme.colorScheme.outline.withAlpha(30)),
            ),
            child: SelectableText(
              exampleJson,
              style: GoogleFonts.robotoMono(
                fontSize: 12,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
          const SizedBox(height: 24),
          Text('Entry Fields', style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.bold,
          )),
          const SizedBox(height: 12),
          _buildFieldDescription(context, 'action', 'The type of event that occurred'),
          _buildFieldDescription(context, 'timestamp', 'ISO 8601 timestamp of when the event occurred'),
          _buildFieldDescription(context, 'details', 'Event-specific data (varies by action type)'),
          _buildFieldDescription(context, 'actor', 'Who performed the action (user email, "system", or "api")'),
          _buildFieldDescription(context, 'source', 'The subsystem that generated the event'),
        ],
      ),
    );
  }

  Widget _buildFieldDescription(BuildContext context, String field, String description) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(field, style: GoogleFonts.robotoMono(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: theme.colorScheme.primary,
            )),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(description)),
        ],
      ),
    );
  }

  Widget _buildRetentionCard(BuildContext context) {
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
              Icon(Icons.history, color: theme.colorScheme.primary),
              const SizedBox(width: 12),
              Text('Retention Policy', style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              )),
            ],
          ),
          const SizedBox(height: 16),
          _buildRetentionItem(context, '100 entries', 'Maximum entries per tenant'),
          _buildRetentionItem(context, 'LIFO order', 'Last in, first out (newest first)'),
          _buildRetentionItem(context, 'Auto-trim', 'Old entries automatically removed'),
          _buildRetentionItem(context, 'Persistent', 'Survives restarts via Redis'),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.blue.withAlpha(25),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.blue.withAlpha(100)),
            ),
            child: Row(
              children: [
                const Icon(Icons.info_outline, color: Colors.blue, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'For longer retention, export logs via API before they age out.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: Colors.blue.shade700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRetentionItem(BuildContext context, String value, String label) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(Icons.check_circle, size: 16, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Text(value, style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(width: 8),
          Expanded(child: Text(label, style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurface.withAlpha(180),
          ))),
        ],
      ),
    );
  }

  Widget _buildAccessCard(BuildContext context) {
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
              Icon(Icons.lock, color: theme.colorScheme.primary),
              const SizedBox(width: 12),
              Text('Access Control', style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              )),
            ],
          ),
          const SizedBox(height: 16),
          _buildAccessItem(context, 'Super Admin', 'Can view all tenant audit logs', Colors.purple),
          _buildAccessItem(context, 'Tenant Admin', 'Can view own tenant logs', Colors.blue),
          _buildAccessItem(context, 'Team Members', 'Can view own tenant logs', Colors.green),
          _buildAccessItem(context, 'API Keys', 'Read-only access via REST API', Colors.orange),
        ],
      ),
    );
  }

  Widget _buildAccessItem(BuildContext context, String role, String description, Color color) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(role, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(description, style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurface.withAlpha(180),
                )),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDashboardAccessCard(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.dashboard, color: theme.colorScheme.primary),
              const SizedBox(width: 12),
              Text('Admin Dashboard', style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              )),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'View audit logs directly in the Yaimbo admin dashboard:',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          _buildStep(context, '1', 'Navigate to Security in the sidebar'),
          _buildStep(context, '2', 'Select Audit Log from the submenu'),
          _buildStep(context, '3', 'View chronological event list'),
          _buildStep(context, '4', 'Click any entry to view full details'),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: theme.colorScheme.outline.withAlpha(30)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Dashboard Features', style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                )),
                const SizedBox(height: 12),
                _buildFeatureItem(context, 'Color-coded entries by severity'),
                _buildFeatureItem(context, 'Expandable detail view'),
                _buildFeatureItem(context, 'Timestamp in local timezone'),
                _buildFeatureItem(context, 'Actor identification'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStep(BuildContext context, String number, String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Center(
              child: Text(
                number,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }

  Widget _buildFeatureItem(BuildContext context, String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(Icons.check, size: 16, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Text(text),
        ],
      ),
    );
  }

  Widget _buildApiAccessCard(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.api, color: theme.colorScheme.primary),
              const SizedBox(width: 12),
              Text('REST API', style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              )),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Endpoint', style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurface.withAlpha(150),
                )),
                const SizedBox(height: 4),
                SelectableText(
                  'GET /api/tenants/{id}/audit',
                  style: GoogleFonts.robotoMono(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Returns JSON array of audit entries, newest first.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurface.withAlpha(180),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRedisKeysTable(BuildContext context) {
    final theme = Theme.of(context);
    final keys = [
      ('fh:tenant:{id}:audit', 'LIST', 'Audit log entries (max 100, LIFO)'),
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
                Expanded(flex: 3, child: Text('Key Pattern', style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ))),
                Expanded(child: Text('Type', style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ))),
                Expanded(flex: 2, child: Text('Description', style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ))),
              ],
            ),
          ),
          ...keys.map((k) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(
                color: theme.colorScheme.outline.withAlpha(30),
              )),
            ),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Text(k.$1, style: GoogleFonts.robotoMono(fontSize: 12)),
                ),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withAlpha(20),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(k.$2, style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.primary,
                    )),
                  ),
                ),
                Expanded(flex: 2, child: Text(k.$3, style: theme.textTheme.bodySmall)),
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
          color: theme.colorScheme.surfaceContainerHighest,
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

class _EventCategoryInfo {
  final String name;
  final IconData icon;
  final Color color;
  final String description;

  _EventCategoryInfo(this.name, this.icon, this.color, this.description);
}
