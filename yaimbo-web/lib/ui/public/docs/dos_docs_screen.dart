import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:go_router/go_router.dart';

import '../../widgets/public_layout.dart';

class DosDocsScreen extends StatelessWidget {
  const DosDocsScreen({super.key});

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
                        'DoS Protection',
                        style: TextStyle(color: Colors.white.withAlpha(200)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'DoS Protection',
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Lock-free rate limiting with adaptive thresholds',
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
                    'Built for Performance',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Yaimbo\'s DoS protection uses lock-free data structures and atomic operations '
                    'to handle extreme traffic volumes without becoming a bottleneck.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  if (isWide)
                    Row(
                      children: [
                        Expanded(child: _buildStatCard(context, '<500ns', 'Latency', 'Per-request overhead')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildStatCard(context, '40K+', 'RPS', 'Sustained throughput')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildStatCard(context, '0', 'Locks', 'Lock-free architecture')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildStatCard(context, '<1MB', 'Memory', 'Per 10K tracked IPs')),
                      ],
                    )
                  else
                    Column(
                      children: [
                        Row(
                          children: [
                            Expanded(child: _buildStatCard(context, '<500ns', 'Latency', 'Overhead')),
                            const SizedBox(width: 16),
                            Expanded(child: _buildStatCard(context, '40K+', 'RPS', 'Throughput')),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(child: _buildStatCard(context, '0', 'Locks', 'Lock-free')),
                            const SizedBox(width: 16),
                            Expanded(child: _buildStatCard(context, '<1MB', 'Memory', 'Per 10K IPs')),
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
                    'Why Yaimbo\'s DoS Protection Is Better',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 32),
                  _buildComparisonSection(
                    context,
                    title: 'Lock-Free Sliding Window',
                    yaimboApproach: 'Uses atomic operations and lock-free data structures for rate limiting. '
                        'Multiple CPU cores can check and update limits simultaneously without blocking.',
                    traditionalApproach: 'Traditional rate limiters use mutexes or semaphores, creating contention '
                        'under high load. Some use Redis INCR which adds network latency to every request.',
                    benefit: 'No thread contention, consistent sub-microsecond latency regardless of load',
                  ),
                  _buildComparisonSection(
                    context,
                    title: 'Adaptive Thresholds',
                    yaimboApproach: 'Uses Exponential Moving Average (EMA) to learn normal traffic patterns. '
                        'Automatically adjusts limits based on observed baseline, detecting anomalies relative to normal.',
                    traditionalApproach: 'Static thresholds that must be manually tuned. Either too aggressive '
                        '(blocking legitimate traffic) or too permissive (allowing attacks through).',
                    benefit: 'Self-tuning protection that adapts to your traffic patterns',
                  ),
                  _buildComparisonSection(
                    context,
                    title: 'Progressive Penalties',
                    yaimboApproach: '5-level penalty system (0-4) with escalating block durations and rate limits. '
                        'Repeat offenders face increasingly harsh restrictions while first-time anomalies get warnings.',
                    traditionalApproach: 'Binary block/allow decisions. Either completely blocked or fully allowed, '
                        'with no middle ground for suspicious but not definitively malicious traffic.',
                    benefit: 'Nuanced response to threats, better user experience for edge cases',
                  ),
                  _buildComparisonSection(
                    context,
                    title: 'Distributed Attack Detection',
                    yaimboApproach: 'Request fingerprinting with path normalization identifies coordinated attacks '
                        'from different IPs. Detects botnets and distributed scanners by behavioral patterns.',
                    traditionalApproach: 'Per-IP rate limiting only. Distributed attacks easily bypass by using '
                        'many IPs, each staying under individual thresholds.',
                    benefit: 'Detects sophisticated attacks that evade traditional per-IP limits',
                  ),
                ],
              ),
            ),

            // Architecture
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
                  Text(
                    'Request Flow',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 24),
                  _buildRequestFlowDiagram(context),
                ],
              ),
            ),

            // Rate Limiting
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
                    'Rate Limiting',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: 'Default Limits',
                    content: '''
| Limit Type | Default | Scope | Purpose |
|------------|---------|-------|---------|
| **IP Burst** | 100/sec | Per IP | Prevents single-IP floods |
| **IP Sustained** | 1000/min | Per IP | Limits sustained scraping |
| **Tenant RPS** | 10,000/sec | Per tenant | Aggregate limit across all IPs |
| **Auto-block threshold** | 5 violations | Per IP | Triggers temporary ban |
| **Auto-block duration** | 1 hour | Per IP | Initial block length |

All limits are configurable per-tenant through the dashboard.
''',
                  ),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: 'Progressive Penalty System',
                    content: '''
Repeat offenders face escalating consequences:

| Level | Rate Multiplier | Block Duration | Triggered After |
|-------|-----------------|----------------|-----------------|
| 0 | 1.0x (normal) | - | Default state |
| 1 | 0.75x | 1 hour | 1st violation |
| 2 | 0.5x | 4 hours | 2nd violation |
| 3 | 0.25x | 24 hours | 3rd violation |
| 4 | 0.1x | 7 days | 4+ violations |

Penalty levels decay over time when no new violations occur.
''',
                  ),
                ],
              ),
            ),

            // Adaptive Learning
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
                    'Adaptive Learning',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Yaimbo learns your normal traffic patterns and automatically detects anomalies.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildDocSection(
                    context,
                    title: 'Exponential Moving Average (EMA)',
                    content: '''
The adaptive threshold system maintains a baseline using EMA:

```
new_baseline = α × current_rate + (1 - α) × old_baseline
```

Where α (alpha) controls how quickly the baseline adapts:
- **Higher α** → Faster adaptation, less stable baseline
- **Lower α** → Slower adaptation, more stable baseline

Default α = 0.1, meaning:
- Recent traffic influences 10% of baseline
- Historical patterns account for 90%
- Gradual growth (Black Friday) adapts smoothly
- Sudden spikes trigger anomaly detection
''',
                  ),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: 'Attack Mode Suspension',
                    content: '''
During active attacks, adaptive learning is **automatically suspended**:

1. Attack detected (threshold exceeded)
2. Baseline learning paused
3. Attack traffic excluded from calculations
4. When attack ends, learning resumes
5. Baseline reflects legitimate traffic only

This prevents attackers from "training" your baseline higher.
''',
                  ),
                ],
              ),
            ),

            // Slowloris & Advanced Attacks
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
                    'Advanced Attack Detection',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 32),
                  if (isWide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _buildAttackTypeCard(
                            context,
                            icon: Icons.hourglass_bottom,
                            title: 'Slowloris Detection',
                            description: 'Detects slow-read attacks that hold connections open with minimal data. '
                                'Tracks connection duration and data rate to identify resource exhaustion attempts.',
                          ),
                        ),
                        const SizedBox(width: 24),
                        Expanded(
                          child: _buildAttackTypeCard(
                            context,
                            icon: Icons.hub,
                            title: 'Distributed Attack Detection',
                            description: 'Request fingerprinting identifies coordinated attacks from multiple IPs. '
                                'Path normalization and behavioral clustering detect botnet patterns.',
                          ),
                        ),
                        const SizedBox(width: 24),
                        Expanded(
                          child: _buildAttackTypeCard(
                            context,
                            icon: Icons.repeat,
                            title: 'Application Layer',
                            description: 'Detects L7 attacks targeting specific endpoints. Monitors request '
                                'patterns to identify resource-intensive queries and login brute-forcing.',
                          ),
                        ),
                      ],
                    )
                  else
                    Column(
                      children: [
                        _buildAttackTypeCard(
                          context,
                          icon: Icons.hourglass_bottom,
                          title: 'Slowloris Detection',
                          description: 'Detects slow-read attacks that hold connections open with minimal data. '
                              'Tracks connection duration and data rate to identify resource exhaustion attempts.',
                        ),
                        const SizedBox(height: 16),
                        _buildAttackTypeCard(
                          context,
                          icon: Icons.hub,
                          title: 'Distributed Attack Detection',
                          description: 'Request fingerprinting identifies coordinated attacks from multiple IPs. '
                              'Path normalization and behavioral clustering detect botnet patterns.',
                        ),
                        const SizedBox(height: 16),
                        _buildAttackTypeCard(
                          context,
                          icon: Icons.repeat,
                          title: 'Application Layer',
                          description: 'Detects L7 attacks targeting specific endpoints. Monitors request '
                              'patterns to identify resource-intensive queries and login brute-forcing.',
                        ),
                      ],
                    ),
                ],
              ),
            ),

            // Modes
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
                    'Operating Modes',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: '',
                    content: '''
| Mode | Behavior | Use Case |
|------|----------|----------|
| **Off** | No protection | Testing, internal services |
| **Warn** | Log violations, allow traffic | Baseline establishment, monitoring |
| **Throttle** | Delay excess requests | Graceful degradation, soft limits |
| **Block** | Reject excess requests | Production protection |

**Recommended approach:**
1. Start in **Warn** mode to understand traffic patterns
2. Review logs to tune thresholds
3. Switch to **Throttle** for soft enforcement
4. Move to **Block** once thresholds are validated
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
                    onPressed: () => context.go('/docs/waf'),
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('WAF / OWASP CRS'),
                  ),
                  TextButton.icon(
                    onPressed: () => context.go('/docs/bot'),
                    icon: const Text('Bot Protection'),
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

  Widget _buildAttackTypeCard(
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

  Widget _buildRequestFlowDiagram(BuildContext context) {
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
            _buildFlowStepBox(
              context,
              icon: Icons.input,
              title: 'Request Arrives',
              color: primaryColor,
              isHeader: true,
            ),
            _buildFlowArrow(context),

            // Step 2: Global Whitelist Check
            _buildFlowStepBox(
              context,
              icon: Icons.verified_user,
              title: 'Global Whitelist Check',
              subtitle: 'If IP/CIDR whitelisted → bypass all',
              timing: '<10ns',
              boxColor: boxColor,
              borderColor: borderColor,
            ),
            _buildFlowArrow(context),

            // Step 3: Penalty Level Check
            _buildFlowStepBox(
              context,
              icon: Icons.gavel,
              title: 'Penalty Level Check',
              subtitle: 'Level 0-4 with multipliers (Level 4 = 90% rate reduction)',
              timing: '<50ns',
              boxColor: boxColor,
              borderColor: borderColor,
            ),
            _buildFlowArrow(context),

            // Step 4: Sliding Window Rate Check
            _buildFlowStepBox(
              context,
              icon: Icons.speed,
              title: 'Sliding Window Rate Check',
              subtitle: 'Lock-free atomic counters, per-IP burst + sustained limits',
              timing: '<200ns',
              boxColor: boxColor,
              borderColor: borderColor,
            ),
            _buildFlowArrow(context),

            // Step 5: Adaptive Threshold Check
            _buildFlowStepBox(
              context,
              icon: Icons.auto_graph,
              title: 'Adaptive Threshold Check',
              subtitle: 'Compare to EMA baseline, disabled during active attacks',
              timing: '<100ns',
              boxColor: boxColor,
              borderColor: borderColor,
            ),
            _buildFlowArrow(context),

            // Step 6: Request Fingerprinting
            _buildFlowStepBox(
              context,
              icon: Icons.fingerprint,
              title: 'Request Fingerprinting',
              subtitle: 'Path normalization, behavioral clustering',
              timing: '<100ns',
              boxColor: boxColor,
              borderColor: borderColor,
            ),
            _buildFlowArrow(context),

            // Step 7: Action
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: boxColor,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: borderColor),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _buildActionChip(context, 'Allow', Icons.check_circle, Colors.green),
                  _buildActionChip(context, 'Throttle', Icons.slow_motion_video, Colors.orange),
                  _buildActionChip(context, 'Block', Icons.block, Colors.red),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFlowStepBox(
    BuildContext context, {
    required IconData icon,
    required String title,
    String? subtitle,
    String? timing,
    Color? color,
    Color? boxColor,
    Color? borderColor,
    bool isHeader = false,
  }) {
    final theme = Theme.of(context);
    final primaryColor = theme.colorScheme.primary;

    if (isHeader) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
        decoration: BoxDecoration(
          color: color ?? primaryColor,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: Colors.white, size: 24),
            const SizedBox(width: 12),
            Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: boxColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor ?? theme.colorScheme.outline.withAlpha(100)),
      ),
      child: Row(
        children: [
          Icon(icon, color: primaryColor, size: 24),
          const SizedBox(width: 12),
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
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurface.withAlpha(180),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (timing != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: primaryColor.withAlpha(25),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                timing,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: primaryColor,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'monospace',
                ),
              ),
            ),
        ],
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

  Widget _buildActionChip(BuildContext context, String label, IconData icon, Color color) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: color.withAlpha(25),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withAlpha(100)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: color,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}
