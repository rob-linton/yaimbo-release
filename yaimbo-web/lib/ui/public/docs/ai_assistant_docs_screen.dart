import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:go_router/go_router.dart';

import '../../widgets/public_layout.dart';

class AiAssistantDocsScreen extends StatelessWidget {
  const AiAssistantDocsScreen({super.key});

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
                        'AI Assistant',
                        style: TextStyle(color: Colors.white.withAlpha(200)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'AI Security Assistant',
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Intelligent security recommendations powered by Claude',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: Colors.white.withAlpha(230),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.white.withAlpha(40),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text(
                      'Professional+ Tier',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Key Features Overview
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
                    'Intelligent WAF Configuration',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'The AI Security Assistant uses Claude to analyze your security configuration and traffic patterns, '
                    'providing intelligent recommendations to improve protection while reducing false positives.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  if (isWide)
                    Row(
                      children: [
                        Expanded(child: _buildStatCard(context, '10+', 'Tools', 'WAF configuration')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildStatCard(context, '24/7', 'Monitoring', 'Proactive analysis')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildStatCard(context, 'Undo', 'Support', 'Reversible changes')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildStatCard(context, 'Pro+', 'Tier', 'Professional and above')),
                      ],
                    )
                  else
                    Column(
                      children: [
                        Row(
                          children: [
                            Expanded(child: _buildStatCard(context, '10+', 'Tools', 'WAF config')),
                            const SizedBox(width: 16),
                            Expanded(child: _buildStatCard(context, '24/7', 'Monitoring', 'Proactive')),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(child: _buildStatCard(context, 'Undo', 'Support', 'Reversible')),
                            const SizedBox(width: 16),
                            Expanded(child: _buildStatCard(context, 'Pro+', 'Tier', 'Required')),
                          ],
                        ),
                      ],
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
                    'How It Works',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'The AI Assistant analyzes your security configuration and proposes changes. '
                    'You always have full control — every action requires your approval before being applied.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildHowItWorksStep(
                    context,
                    number: '1',
                    title: 'Ask a Question',
                    description: 'Describe what you need help with. The AI understands natural language requests '
                        'like "reduce false positives" or "optimize for WordPress".',
                    icon: Icons.chat_bubble_outline,
                  ),
                  _buildHowItWorksStep(
                    context,
                    number: '2',
                    title: 'AI Analyzes',
                    description: 'The AI reviews your WAF metrics, recent blocks, current rules, and configuration '
                        'to understand your security posture.',
                    icon: Icons.analytics_outlined,
                  ),
                  _buildHowItWorksStep(
                    context,
                    number: '3',
                    title: 'Review Recommendations',
                    description: 'The AI proposes specific actions with explanations. Each recommendation shows '
                        'what will change and why.',
                    icon: Icons.fact_check_outlined,
                  ),
                  _buildHowItWorksStep(
                    context,
                    number: '4',
                    title: 'Apply or Reject',
                    description: 'Choose which recommendations to apply. All changes are logged to the audit trail '
                        'and can be undone if needed.',
                    icon: Icons.check_circle_outline,
                  ),
                ],
              ),
            ),

            // What AI Can Do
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
                    'What the AI Can Do',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'The AI Assistant has access to a comprehensive set of tools for configuring your security settings.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  if (isWide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _buildCapabilitySection(
                            context,
                            title: 'WAF Configuration',
                            icon: Icons.shield,
                            items: [
                              'Apply application presets (WordPress, Node.js, etc.)',
                              'Exclude rules causing false positives',
                              'Include rules for additional protection',
                              'Adjust anomaly thresholds',
                              'Configure performance tiers',
                              'Set paranoia levels',
                            ],
                          ),
                        ),
                        const SizedBox(width: 24),
                        Expanded(
                          child: _buildCapabilitySection(
                            context,
                            title: 'Path & IP Management',
                            icon: Icons.route,
                            items: [
                              'Add paths to WAF whitelist',
                              'Configure bot protection whitelists',
                              'Manage IP blocklists',
                              'Set up global whitelists',
                            ],
                          ),
                        ),
                        const SizedBox(width: 24),
                        Expanded(
                          child: _buildCapabilitySection(
                            context,
                            title: 'Advanced Security',
                            icon: Icons.security,
                            items: [
                              'Tune trust system thresholds',
                              'Configure DoS protection limits',
                              'Adjust auto-block settings',
                              'Analyze traffic patterns',
                              'Identify attack signatures',
                            ],
                          ),
                        ),
                      ],
                    )
                  else
                    Column(
                      children: [
                        _buildCapabilitySection(
                          context,
                          title: 'WAF Configuration',
                          icon: Icons.shield,
                          items: [
                            'Apply application presets',
                            'Exclude/include rules',
                            'Adjust thresholds',
                            'Configure performance tiers',
                          ],
                        ),
                        const SizedBox(height: 16),
                        _buildCapabilitySection(
                          context,
                          title: 'Path & IP Management',
                          icon: Icons.route,
                          items: [
                            'Whitelist paths',
                            'Configure bot protection',
                            'Manage IP blocklists',
                          ],
                        ),
                        const SizedBox(height: 16),
                        _buildCapabilitySection(
                          context,
                          title: 'Advanced Security',
                          icon: Icons.security,
                          items: [
                            'Tune trust system',
                            'Configure DoS protection',
                            'Analyze traffic patterns',
                          ],
                        ),
                      ],
                    ),
                ],
              ),
            ),

            // Proactive Monitoring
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
                    'Proactive Monitoring',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'The AI doesn\'t just wait for you to ask — it continuously monitors your security configuration '
                    'and proactively identifies potential issues.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildProactiveFeature(
                    context,
                    icon: Icons.schedule,
                    title: 'Scheduled Health Checks',
                    description: 'Choose how often the AI analyzes your configuration: hourly, daily, or weekly. '
                        'Each check produces a health score and identifies potential improvements.',
                  ),
                  const SizedBox(height: 16),
                  _buildProactiveFeature(
                    context,
                    icon: Icons.email_outlined,
                    title: 'Email Alerts',
                    description: 'Receive email notifications when the AI detects security concerns, unusual traffic patterns, '
                        'or configuration issues that need attention.',
                  ),
                  const SizedBox(height: 16),
                  _buildProactiveFeature(
                    context,
                    icon: Icons.notifications_active,
                    title: 'Dashboard Notifications',
                    description: 'Pending AI recommendations appear in your dashboard with a badge indicator, '
                        'so you never miss important security suggestions.',
                  ),
                  const SizedBox(height: 16),
                  _buildProactiveFeature(
                    context,
                    icon: Icons.trending_up,
                    title: 'Pattern Analysis',
                    description: 'The AI learns your traffic patterns and identifies anomalies that might indicate '
                        'attacks, misconfigurations, or opportunities for optimization.',
                  ),
                ],
              ),
            ),

            // Example Conversation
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
                    'Example: Reducing False Positives',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Here\'s how a typical conversation with the AI Assistant might look:',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildConversationBubble(
                    context,
                    isUser: true,
                    message: 'My WordPress site has too many false positives. Can you help?',
                  ),
                  const SizedBox(height: 16),
                  _buildConversationBubble(
                    context,
                    isUser: false,
                    message: 'I\'ve analyzed your WAF metrics and found several issues. '
                        'Here\'s my recommended plan:\n\n'
                        '**1. Apply WordPress Preset**\n'
                        'This will exclude 12 rules known to conflict with WordPress features.\n\n'
                        '**2. Exclude Rule 942100**\n'
                        'Triggered 847 times in 24h — 92% on /wp-admin/admin-ajax.php\n\n'
                        '**3. Whitelist /wp-json/***\n'
                        'REST API causing 34% of your blocks\n\n'
                        '**4. Raise Anomaly Threshold to 8**\n'
                        'Current value (5) is too aggressive for WordPress admin',
                  ),
                  const SizedBox(height: 16),
                  _buildConversationBubble(
                    context,
                    isUser: true,
                    message: 'Apply all except the threshold change — I want to keep that strict.',
                  ),
                  const SizedBox(height: 16),
                  _buildConversationBubble(
                    context,
                    isUser: false,
                    message: '✅ Applied 3 changes:\n'
                        '• WordPress preset enabled\n'
                        '• Rule 942100 excluded\n'
                        '• /wp-json/* added to whitelist\n\n'
                        'Anomaly threshold unchanged at 5. All changes logged to audit trail.',
                  ),
                ],
              ),
            ),

            // Getting Started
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
                    'Getting Started',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Follow these steps to start using the AI Assistant:',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildSetupStep(
                    context,
                    number: '1',
                    title: 'Verify Your License',
                    description: 'AI Assistant requires Professional, Business, or Agency tier. '
                        'Check your license status in the dashboard.',
                  ),
                  _buildSetupStep(
                    context,
                    number: '2',
                    title: 'Configure API Key',
                    description: 'Your admin configures the Claude API key in Settings → AI Assistant. '
                        'This is a one-time setup.',
                  ),
                  _buildSetupStep(
                    context,
                    number: '3',
                    title: 'Navigate to AI Assistant',
                    description: 'Open the AI Assistant from the sidebar in your tenant dashboard.',
                  ),
                  _buildSetupStep(
                    context,
                    number: '4',
                    title: 'Start a Conversation',
                    description: 'Try: "Analyze my security configuration" or '
                        '"Help me reduce false positives"',
                  ),
                ],
              ),
            ),

            // Tier Information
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
                    'Tier Requirements',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'AI Assistant is a premium feature available on higher tiers.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildDocSection(
                    context,
                    title: '',
                    content: '''
| Tier | AI Assistant |
|------|--------------|
| Free | ✗ Not available |
| Personal | ✗ Not available |
| **Professional** | ✓ Full access |
| **Business** | ✓ Full access |
| **Agency** | ✓ Full access |

All tiers with AI Assistant access get the complete feature set including:
- Proactive monitoring and alerts
- Full tool access for WAF, DoS, and bot configuration
- Conversation history and session management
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
                    onPressed: () => context.go('/docs'),
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('Back to Documentation'),
                  ),
                  TextButton.icon(
                    onPressed: () => context.go('/docs/waf'),
                    icon: const Text('WAF Documentation'),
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

  Widget _buildHowItWorksStep(
    BuildContext context, {
    required String number,
    required String title,
    required String description,
    required IconData icon,
  }) {
    final theme = Theme.of(context);

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withAlpha(25),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Center(
              child: Icon(icon, color: theme.colorScheme.primary, size: 24),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        number,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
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
          ),
        ],
      ),
    );
  }

  Widget _buildCapabilitySection(
    BuildContext context, {
    required String title,
    required IconData icon,
    required List<String> items,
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
          Row(
            children: [
              Icon(icon, color: theme.colorScheme.primary, size: 24),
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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.check_circle,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    item,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          )),
        ],
      ),
    );
  }

  Widget _buildProactiveFeature(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String description,
  }) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withAlpha(25),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: theme.colorScheme.primary, size: 24),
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
                const SizedBox(height: 4),
                Text(
                  description,
                  style: theme.textTheme.bodyMedium?.copyWith(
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

  Widget _buildConversationBubble(
    BuildContext context, {
    required bool isUser,
    required String message,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Row(
      mainAxisAlignment: isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!isUser) ...[
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary,
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Icon(Icons.psychology, color: Colors.white, size: 20),
          ),
          const SizedBox(width: 12),
        ],
        Flexible(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 600),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isUser
                  ? theme.colorScheme.primary
                  : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9)),
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(16),
                topRight: const Radius.circular(16),
                bottomLeft: Radius.circular(isUser ? 16 : 4),
                bottomRight: Radius.circular(isUser ? 4 : 16),
              ),
            ),
            child: isUser
                ? Text(
                    message,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: Colors.white,
                    ),
                  )
                : MarkdownBody(
                    data: message,
                    styleSheet: MarkdownStyleSheet(
                      p: theme.textTheme.bodyMedium,
                      strong: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                      listBullet: theme.textTheme.bodyMedium,
                    ),
                  ),
          ),
        ),
        if (isUser) ...[
          const SizedBox(width: 12),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Icon(Icons.person, color: theme.colorScheme.onSurface, size: 20),
          ),
        ],
      ],
    );
  }

  Widget _buildSetupStep(
    BuildContext context, {
    required String number,
    required String title,
    required String description,
  }) {
    final theme = Theme.of(context);

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(20),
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
                const SizedBox(height: 4),
                Text(
                  description,
                  style: theme.textTheme.bodyMedium?.copyWith(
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
