import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:go_router/go_router.dart';

import '../../widgets/public_layout.dart';

class WafDocsScreen extends StatelessWidget {
  const WafDocsScreen({super.key});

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
                        'WAF / OWASP CRS',
                        style: TextStyle(color: Colors.white.withAlpha(200)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Web Application Firewall',
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'High-performance OWASP CRS engine built in Rust',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: Colors.white.withAlpha(230),
                    ),
                  ),
                ],
              ),
            ),

            // Performance Overview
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
                    'Performance at Scale',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Yaimbo\'s WAF engine is designed from the ground up for high-throughput environments, '
                    'delivering enterprise-grade OWASP CRS protection without sacrificing performance.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  if (isWide)
                    Row(
                      children: [
                        Expanded(child: _buildStatCard(context, '50K+', 'RPS', 'Essential tier')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildStatCard(context, '25K+', 'RPS', 'Balanced tier')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildStatCard(context, '10K+', 'RPS', 'Comprehensive tier')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildStatCard(context, '<1ms', 'Latency', 'Per-request overhead')),
                      ],
                    )
                  else
                    Column(
                      children: [
                        Row(
                          children: [
                            Expanded(child: _buildStatCard(context, '50K+', 'RPS', 'Essential')),
                            const SizedBox(width: 16),
                            Expanded(child: _buildStatCard(context, '25K+', 'RPS', 'Balanced')),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(child: _buildStatCard(context, '10K+', 'RPS', 'Comprehensive')),
                            const SizedBox(width: 16),
                            Expanded(child: _buildStatCard(context, '<1ms', 'Latency', 'Overhead')),
                          ],
                        ),
                      ],
                    ),
                ],
              ),
            ),

            // 4-Layer Optimization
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
                    '4-Layer Optimization Architecture',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Our WAF engine uses a sophisticated 4-layer optimization strategy to minimize latency '
                    'while maintaining comprehensive protection.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildOptimizationLayer(
                    context,
                    number: '1',
                    title: 'Aho-Corasick Category Prefiltering',
                    description: 'Before evaluating individual rules, the engine uses Aho-Corasick multi-pattern '
                        'matching to quickly identify which rule categories might match. This achieves 80-90% '
                        'speedup for clean traffic by skipping irrelevant rule categories entirely.',
                    metrics: '80-90% speedup for clean requests',
                  ),
                  _buildOptimizationLayer(
                    context,
                    number: '2',
                    title: 'Cost-Based Rule Ordering',
                    description: 'Within each category, rules are sorted by computational cost. Fast operations '
                        '(string contains, prefix matching) run before expensive ones (regex evaluation). '
                        'This allows early exits when anomaly thresholds are reached.',
                    metrics: 'Cheap rules evaluated first',
                  ),
                  _buildOptimizationLayer(
                    context,
                    number: '3',
                    title: 'Transformation Memoization',
                    description: 'OWASP CRS rules often apply the same transformations (lowercase, URL decode, '
                        'HTML entity decode) to the same input. Results are cached using XxHash3 for O(1) '
                        'lookups, eliminating redundant computation.',
                    metrics: 'XxHash3 cached transformations',
                  ),
                  _buildOptimizationLayer(
                    context,
                    number: '4',
                    title: 'Request Signature Caching',
                    description: 'Identical requests (same path, headers, body hash) reuse previous WAF decisions. '
                        'The cache holds 10,000 entries with 60-second TTL, dramatically improving performance '
                        'for repeated patterns like health checks and API calls.',
                    metrics: '10K entries, 60s TTL',
                  ),
                ],
              ),
            ),

            // Performance Tiers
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
                    'Performance Tiers',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Choose the right balance between protection depth and throughput for your workload.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildDocSection(
                    context,
                    title: '',
                    content: '''
| Tier | Rules | RPS Target | Use Case |
|------|-------|------------|----------|
| **Essential** | ~200 rules | 50K+ RPS | High-traffic APIs, CDN origins |
| **Balanced** | ~400 rules | 25K+ RPS | Production web applications |
| **Comprehensive** | ~800+ rules | 10K+ RPS | High-security environments |

Each tier includes:
- **Essential**: Critical SQL injection, XSS, and RCE protection
- **Balanced**: Essential + common attack patterns, scanner detection
- **Comprehensive**: Full OWASP CRS coverage including edge cases
''',
                  ),
                ],
              ),
            ),

            // OWASP CRS Coverage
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
                    'OWASP CRS Coverage',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Full support for OWASP Core Rule Set categories with intelligent rule management.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildDocSection(
                    context,
                    title: 'Supported Categories',
                    content: '''
| Category | ID Range | Description |
|----------|----------|-------------|
| **SQL Injection** | 942xxx | Detects SQL injection attempts across all dialects |
| **Cross-Site Scripting** | 941xxx | XSS detection including DOM-based attacks |
| **Remote Code Execution** | 932xxx | Command injection and code execution |
| **Local File Inclusion** | 930xxx | Path traversal and file access attacks |
| **Remote File Inclusion** | 931xxx | Remote file inclusion attempts |
| **PHP Injection** | 933xxx | PHP-specific attack patterns |
| **Java Injection** | 944xxx | Java/Spring framework attacks |
| **Session Fixation** | 943xxx | Session hijacking attempts |
| **Scanner Detection** | 913xxx | Vulnerability scanner fingerprints |
| **Protocol Enforcement** | 920xxx | HTTP protocol compliance |
''',
                  ),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: 'Paranoia Levels',
                    content: '''
OWASP CRS uses paranoia levels (1-4) to control rule sensitivity:

- **Level 1** (Default): Minimal false positives, blocks obvious attacks
- **Level 2**: More rules enabled, may require tuning
- **Level 3**: Aggressive detection, requires application-specific tuning
- **Level 4**: Maximum paranoia, significant tuning required

Higher levels enable additional rules within each category, trading false positive risk for detection coverage.
''',
                  ),
                ],
              ),
            ),

            // Application Presets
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
                    'Application Presets',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Pre-configured rule exclusions for popular frameworks to reduce false positives.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  Wrap(
                    spacing: 16,
                    runSpacing: 16,
                    children: [
                      _buildPresetChip(context, 'WordPress'),
                      _buildPresetChip(context, 'Drupal'),
                      _buildPresetChip(context, 'Node.js'),
                      _buildPresetChip(context, 'Next.js'),
                      _buildPresetChip(context, 'Laravel'),
                      _buildPresetChip(context, 'Django'),
                      _buildPresetChip(context, 'Rails'),
                      _buildPresetChip(context, 'Spring Boot'),
                    ],
                  ),
                  const SizedBox(height: 32),
                  _buildDocSection(
                    context,
                    title: '',
                    content: '''
Presets automatically:
- Exclude rules known to conflict with framework features
- Whitelist framework-specific paths (admin panels, API endpoints)
- Adjust thresholds for typical traffic patterns
- Can be applied with one click in the dashboard
''',
                  ),
                ],
              ),
            ),

            // Anomaly Scoring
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
                    'Anomaly Scoring',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Instead of blocking on single rule matches, Yaimbo uses cumulative anomaly scoring.',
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
┌───────────────────┐
│  Evaluate Rules   │
│  - Each match     │
│    adds to score  │
│  - Critical: +5   │
│  - Warning: +3    │
│  - Notice: +2     │
└─────────┬─────────┘
          │
          ▼
┌───────────────────┐
│  Check Threshold  │
│  Default: 5       │
│  - Below: Allow   │
│  - Above: Action  │
└─────────┬─────────┘
          │
          ▼
    ┌─────┴─────┐
    │   Mode    │
    ├───────────┤
    │ Block     │ → 403 Forbidden
    │ Warn      │ → Log & Allow
    │ Off       │ → No Action
    └───────────┘
```

This approach:
- Reduces false positives from single rule matches
- Allows legitimate requests with minor anomalies
- Catches sophisticated attacks that trigger multiple rules
''',
                  ),
                ],
              ),
            ),

            // Rust Implementation Advantages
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
                    'Why Rust?',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Our WAF engine is built in Rust, providing significant advantages over traditional implementations.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  if (isWide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _buildAdvantageCard(
                            context,
                            icon: Icons.speed,
                            title: 'Zero-Copy Parsing',
                            description: 'Request data is analyzed in-place without memory allocation overhead.',
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: _buildAdvantageCard(
                            context,
                            icon: Icons.memory,
                            title: 'No GC Pauses',
                            description: 'Rust\'s ownership model eliminates garbage collection latency spikes.',
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: _buildAdvantageCard(
                            context,
                            icon: Icons.security,
                            title: 'Memory Safety',
                            description: 'Compile-time guarantees prevent buffer overflows and memory corruption.',
                          ),
                        ),
                      ],
                    )
                  else
                    Column(
                      children: [
                        _buildAdvantageCard(
                          context,
                          icon: Icons.speed,
                          title: 'Zero-Copy Parsing',
                          description: 'Request data is analyzed in-place without memory allocation overhead.',
                        ),
                        const SizedBox(height: 16),
                        _buildAdvantageCard(
                          context,
                          icon: Icons.memory,
                          title: 'No GC Pauses',
                          description: 'Rust\'s ownership model eliminates garbage collection latency spikes.',
                        ),
                        const SizedBox(height: 16),
                        _buildAdvantageCard(
                          context,
                          icon: Icons.security,
                          title: 'Memory Safety',
                          description: 'Compile-time guarantees prevent buffer overflows and memory corruption.',
                        ),
                      ],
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
                    onPressed: () => context.go('/docs'),
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('Back to Documentation'),
                  ),
                  TextButton.icon(
                    onPressed: () => context.go('/docs/dos'),
                    icon: const Text('DoS Protection'),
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

  Widget _buildOptimizationLayer(
    BuildContext context, {
    required String number,
    required String title,
    required String description,
    required String metrics,
  }) {
    final theme = Theme.of(context);

    return Container(
      margin: const EdgeInsets.only(bottom: 24),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Center(
              child: Text(
                number,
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
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  description,
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withAlpha(25),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    metrics,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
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

  Widget _buildPresetChip(BuildContext context, String label) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(100)),
      ),
      child: Text(
        label,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  Widget _buildAdvantageCard(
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
        children: [
          Icon(icon, size: 48, color: theme.colorScheme.primary),
          const SizedBox(height: 16),
          Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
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
    );
  }
}
