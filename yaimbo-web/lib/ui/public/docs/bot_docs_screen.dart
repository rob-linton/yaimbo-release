import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:go_router/go_router.dart';

import '../../widgets/public_layout.dart';

class BotDocsScreen extends StatelessWidget {
  const BotDocsScreen({super.key});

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
                        'Bot Protection',
                        style: TextStyle(color: Colors.white.withAlpha(200)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Bot Protection',
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Signature-based bot detection with category management',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: Colors.white.withAlpha(230),
                    ),
                  ),
                ],
              ),
            ),

            // Performance Stats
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
                    'Lightning-Fast Detection',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Yaimbo\'s bot protection uses a 4-tier path matching optimization and '
                    'signature-based detection to identify malicious bots in under a microsecond.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  if (isWide)
                    Row(
                      children: [
                        Expanded(child: _buildStatCard(context, '<1\u03BCs', 'Detection', 'Low-tier patterns')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildStatCard(context, '<10\u03BCs', 'Detection', 'Regex patterns')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildStatCard(context, '15+', 'Categories', 'Bot signatures')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildStatCard(context, '500+', 'Signatures', 'Known bots')),
                      ],
                    )
                  else
                    Column(
                      children: [
                        Row(
                          children: [
                            Expanded(child: _buildStatCard(context, '<1\u03BCs', 'Detection', 'Low-tier')),
                            const SizedBox(width: 16),
                            Expanded(child: _buildStatCard(context, '<10\u03BCs', 'Detection', 'Regex')),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(child: _buildStatCard(context, '15+', 'Categories', 'Signatures')),
                            const SizedBox(width: 16),
                            Expanded(child: _buildStatCard(context, '500+', 'Signatures', 'Known bots')),
                          ],
                        ),
                      ],
                    ),
                ],
              ),
            ),

            // Why It's Better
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
                    'Why Yaimbo\'s Bot Protection Is Better',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 32),
                  _buildComparisonSection(
                    context,
                    title: '4-Tier Path Matching',
                    yaimboApproach: 'Patterns are classified into 4 performance tiers: Exact (O(1) hash lookup), '
                        'Prefix (trie-based), Contains (Aho-Corasick), and Regex (last resort). Most checks '
                        'complete in the fast tiers without touching regex.',
                    traditionalApproach: 'Evaluate all patterns sequentially, often starting with complex regex. '
                        'Performance degrades linearly with pattern count.',
                    benefit: 'Sub-microsecond detection for 90%+ of requests',
                  ),
                  _buildComparisonSection(
                    context,
                    title: 'Category-Based Management',
                    yaimboApproach: 'Signatures organized into logical categories (scrapers, SEO tools, security scanners). '
                        'Enable/disable entire categories with one click. Per-tenant customization without modifying global rules.',
                    traditionalApproach: 'Flat rule lists that must be managed individually. Enabling scanner detection '
                        'means manually enabling dozens of rules.',
                    benefit: 'Easy management, instant category toggles, per-tenant customization',
                  ),
                  _buildComparisonSection(
                    context,
                    title: 'Multi-Signal Detection',
                    yaimboApproach: 'Checks User-Agent, request path, headers, and HTTP method simultaneously. '
                        'Detects bots even when they spoof user agents by analyzing behavioral patterns.',
                    traditionalApproach: 'User-Agent string matching only. Trivially bypassed by setting a browser '
                        'User-Agent string.',
                    benefit: 'Robust detection that catches spoofing attempts',
                  ),
                  _buildComparisonSection(
                    context,
                    title: 'Auto-Block Escalation',
                    yaimboApproach: 'IPs that trigger multiple bot detections are automatically added to blocklist. '
                        'Configurable threshold (e.g., 25 blocks → 24-hour ban). Prevents persistent automated attacks.',
                    traditionalApproach: 'Block individual requests but allow bots to keep trying. No memory of '
                        'past offenses.',
                    benefit: 'Stops persistent bots, reduces repeated processing',
                  ),
                ],
              ),
            ),

            // 4-Tier Matching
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
                    '4-Tier Path Matching Architecture',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Path patterns are automatically classified and routed to the optimal matching algorithm.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildTierCard(
                    context,
                    tier: '1',
                    name: 'Exact Match',
                    complexity: 'O(1)',
                    example: '/wp-admin, /phpmyadmin, /.env',
                    description: 'Hash table lookup for fixed paths. Instant detection of known vulnerability probes.',
                  ),
                  _buildTierCard(
                    context,
                    tier: '2',
                    name: 'Prefix Match',
                    complexity: 'O(k)',
                    example: '/api/v*, /admin/*, /wp-*',
                    description: 'Trie-based prefix matching. Efficiently handles hierarchical path patterns.',
                  ),
                  _buildTierCard(
                    context,
                    tier: '3',
                    name: 'Contains Match',
                    complexity: 'O(n)',
                    example: '*backup*, *config*, *passwd*',
                    description: 'Aho-Corasick multi-pattern search. Finds substrings anywhere in path.',
                  ),
                  _buildTierCard(
                    context,
                    tier: '4',
                    name: 'Regex Match',
                    complexity: 'O(n×m)',
                    example: r'/api/v\d+/users/\d+',
                    description: 'Full regex for complex patterns. Used only when simpler tiers cannot match.',
                  ),
                ],
              ),
            ),

            // Bot Categories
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
                    'Bot Categories',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Signatures are organized into categories for easy management. Enable or disable entire categories per-tenant.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildDocSection(
                    context,
                    title: '',
                    content: '''
| Category | Description | Examples |
|----------|-------------|----------|
| **ai_crawlers** | AI training data collectors | GPTBot, CCBot, anthropic-ai |
| **seo_crawlers** | SEO analysis tools | AhrefsBot, SemrushBot, MJ12bot |
| **scrapers** | Content scrapers | HTTrack, wget, curl |
| **vulnerability_scanners** | Security scanners | Nessus, Nikto, sqlmap |
| **ddos_tools** | Known DDoS tools | LOIC signatures, stress testing |
| **spam_bots** | Comment/form spam | Known spam bot signatures |
| **archive_bots** | Web archivers | archive.org, Wayback |
| **social_bots** | Social media crawlers | Facebook, Twitter bots |
| **feed_readers** | RSS/Atom readers | Feedly, NewsBlur |
| **monitoring** | Uptime monitors | Pingdom, UptimeRobot |
| **good_bots** | Allowlisted (disabled by default) | Googlebot, Bingbot |

Each category can be independently enabled/disabled per tenant, allowing fine-grained control over which bots are blocked.
''',
                  ),
                ],
              ),
            ),

            // Signature Format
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
                    'Signature Format',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Bot signatures support multiple detection methods that can be combined.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildDocSection(
                    context,
                    title: 'Detection Methods',
                    content: '''
Each signature can include any combination of:

**User-Agent Patterns**
- Glob patterns matched against User-Agent header
- Example: `*GPTBot*`, `AhrefsBot/*`

**Path Patterns**
- Matched against request path
- Supports exact, prefix, contains, and regex matching
- Example: `/wp-login.php`, `*.php.bak`

**Header Rules**
- Check for presence/absence of specific headers
- Match header values against patterns
- Example: Missing `Accept-Language` header

**Method Restrictions**
- Block specific HTTP methods
- Example: Block `TRACE`, `TRACK`, `OPTIONS`

**Performance Classification**
- Signatures marked as low/medium/high cost
- Low-cost signatures checked first
''',
                  ),
                ],
              ),
            ),

            // Whitelist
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
                    'Whitelisting',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Exempt specific paths, User-Agents, or IPs from bot detection.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildDocSection(
                    context,
                    title: 'Whitelist Types',
                    content: '''
**Path Whitelist**
- Bypass bot protection for specific paths
- Useful for webhooks, health checks, API endpoints
- Example: `/api/webhook/*`, `/health`

**User-Agent Whitelist**
- Allow specific bot User-Agents
- Useful for monitoring tools, legitimate crawlers
- Example: `UptimeRobot/*`, `internal-monitor`

**Global IP Whitelist**
- IPs/CIDRs that bypass ALL protection (bot, DoS, WAF)
- Use for trusted partners, monitoring services
- Example: `203.0.113.0/24` (monitoring provider)

All whitelist entries are checked **before** bot detection, ensuring whitelisted traffic is never blocked.
''',
                  ),
                ],
              ),
            ),

            // Auto-Block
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
                    'Auto-Block Escalation',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'How It Works',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _buildAutoBlockDiagram(context),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: 'Configuration Options',
                    content: '''
| Setting | Default | Description |
|---------|---------|-------------|
| **Mode** | Off | off, warn (log only), or block |
| **Threshold** | 25 | Blocks before auto-ban |
| **Duration** | 24 hours | How long IP is banned |
| **Reset Mode** | Daily | When block counts reset |

**Reset Modes:**
- **Daily**: Counts reset at midnight UTC
- **Rolling**: Counts reset 24h after first block

The auto-block feature prevents persistent automated attacks while allowing occasional false positives without permanent bans.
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
                    onPressed: () => context.go('/docs/dos'),
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('DoS Protection'),
                  ),
                  TextButton.icon(
                    onPressed: () => context.go('/docs/multi-tenancy'),
                    icon: const Text('Multi-Tenancy'),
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

  Widget _buildStatCard(BuildContext context, String value, String unit, String label) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withAlpha(25),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.primary.withAlpha(50)),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: theme.textTheme.headlineLarge?.copyWith(
              fontWeight: FontWeight.bold,
              color: theme.colorScheme.primary,
            ),
          ),
          Text(
            unit,
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurface.withAlpha(180),
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildComparisonSection(
    BuildContext context, {
    required String title,
    required String yaimboApproach,
    required String traditionalApproach,
    required String benefit,
  }) {
    final theme = Theme.of(context);

    return Container(
      margin: const EdgeInsets.only(bottom: 32),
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
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.check_circle, color: Colors.green.shade600, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Yaimbo',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: Colors.green.shade700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(yaimboApproach, style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.cancel, color: Colors.red.shade400, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Traditional Approach',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: Colors.red.shade700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(traditionalApproach, style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withAlpha(25),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Icon(Icons.lightbulb, color: theme.colorScheme.primary, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    benefit,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w500,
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

  Widget _buildTierCard(
    BuildContext context, {
    required String tier,
    required String name,
    required String complexity,
    required String example,
    required String description,
  }) {
    final theme = Theme.of(context);

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Center(
              child: Text(
                tier,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                ),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      name,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withAlpha(25),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        complexity,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  'Example: $example',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurface.withAlpha(150),
                    fontFamily: 'monospace',
                  ),
                ),
              ],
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

  Widget _buildAutoBlockDiagram(BuildContext context) {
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
          _buildAutoBlockStep(
            context,
            icon: Icons.smart_toy,
            title: 'Bot Detected',
            subtitle: 'Signature match triggered',
            color: Colors.red,
          ),
          _buildFlowArrow(context),
          _buildAutoBlockStep(
            context,
            icon: Icons.add_circle,
            title: 'Increment Block Count',
            subtitle: 'Per source IP counter',
            color: Colors.orange,
          ),
          _buildFlowArrow(context),
          _buildAutoBlockStep(
            context,
            icon: Icons.analytics,
            title: 'Check Threshold',
            subtitle: 'Default: 25 blocks',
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
                        color: Colors.amber.withAlpha(30),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.amber.withAlpha(100)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.trending_down, color: Colors.amber.shade700, size: 16),
                          const SizedBox(width: 8),
                          Text('Below', style: TextStyle(color: Colors.amber.shade700, fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Icon(Icons.arrow_downward, color: Colors.amber.shade400, size: 20),
                    const SizedBox(height: 8),
                    Text(
                      'Block request\nContinue counting',
                      style: theme.textTheme.bodySmall,
                      textAlign: TextAlign.center,
                    ),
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
                        color: Colors.red.withAlpha(30),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.red.withAlpha(100)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.trending_up, color: Colors.red.shade700, size: 16),
                          const SizedBox(width: 8),
                          Text('At/Above', style: TextStyle(color: Colors.red.shade700, fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Icon(Icons.arrow_downward, color: Colors.red.shade400, size: 20),
                    const SizedBox(height: 8),
                    Text(
                      'Add to blocklist\n(24 hours)',
                      style: theme.textTheme.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAutoBlockStep(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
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
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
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
