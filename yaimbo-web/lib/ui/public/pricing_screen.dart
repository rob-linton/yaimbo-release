import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/auth_provider.dart';
import '../widgets/public_layout.dart';

class PricingScreen extends ConsumerStatefulWidget {
  const PricingScreen({super.key});

  @override
  ConsumerState<PricingScreen> createState() => _PricingScreenState();
}

class _PricingScreenState extends ConsumerState<PricingScreen> {
  bool _isYearly = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 1200;
    final isMedium = screenWidth > 800;

    // Watch auth state so widget rebuilds when it changes, and pass to card builders
    final isLoggedIn = ref.watch(authStateProvider).isAuthenticated;

    return PublicLayout(
      child: SingleChildScrollView(
        child: Column(
          children: [
            // Header
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isMedium ? 80 : 24,
                vertical: 60,
              ),
              color: theme.colorScheme.primary,
              child: Column(
                children: [
                  Text(
                    'Simple, Transparent Pricing',
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Start free, upgrade when you need more.',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: Colors.white.withOpacity(0.9),
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 40),
                  // Values statement
                  Container(
                    constraints: const BoxConstraints(maxWidth: 800),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 24,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      children: [
                        _buildValueItem(
                          theme,
                          icon: Icons.shield_outlined,
                          text:
                              'We believe the web should be a safer place — and we\'re building the tools to make it happen.',
                        ),
                        const SizedBox(height: 16),
                        _buildValueItem(
                          theme,
                          icon: Icons.all_inclusive,
                          text:
                              'Free forever for one domain. Whether you\'re a Fortune 500 or a solo developer shipping your first app — everyone deserves enterprise-grade protection.',
                        ),
                        const SizedBox(height: 16),
                        _buildValueItem(
                          theme,
                          icon: Icons.lock_outlined,
                          text:
                              'Security shouldn\'t be a premium feature. Every tier gets full WAF, DoS protection, and bot blocking — no compromises.',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 40),
                  // Billing toggle
                  _buildBillingToggle(theme),
                ],
              ),
            ),
            // Pricing cards
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isMedium ? 40 : 16,
                vertical: 60,
              ),
              child: isWide
                  ? IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: _buildPricingCard(
                              context,
                              tier: 'free',
                              title: 'Free',
                              monthlyPrice: 0,
                              yearlyPrice: 0,
                              description: 'Every feature for everyone',
                              limits: '1 tenant, 1 domain',
                              features: [
                                'All security features (WAF, DoS, bot blocking)',
                                'Load balancing & health checks',
                                'WebSocket support',
                                'Full admin dashboard',
                              ],
                              excludedFeatures: [
                                'API access',
                                'AI Assistant',
                              ],
                              ctaText: 'Get Started Free',
                              isPopular: false,
                              isLoggedIn: isLoggedIn,
                              isFree: true,
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: _buildPricingCard(
                              context,
                              tier: 'personal',
                              title: 'Personal',
                              monthlyPrice: 10,
                              yearlyPrice: 99,
                              description: 'For individual developers',
                              limits: '1 tenant, 3 domains',
                              features: [
                                'Everything in Free',
                                '3 domains for multiple projects',
                              ],
                              excludedFeatures: [
                                'API access',
                                'AI Assistant',
                              ],
                              ctaText: 'Start Personal',
                              isPopular: false,
                              isLoggedIn: isLoggedIn,
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: _buildPricingCard(
                              context,
                              tier: 'professional',
                              title: 'Professional',
                              monthlyPrice: 50,
                              yearlyPrice: 499,
                              description: 'For small teams needing automation',
                              limits: '2 tenants, 10 domains',
                              features: [
                                'Everything in Personal',
                                'Full REST API access',
                                'Multi-tenant management',
                                'API-driven automation',
                                'AI-powered security assistant',
                              ],
                              ctaText: 'Start Professional',
                              isPopular: true,
                              isLoggedIn: isLoggedIn,
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: _buildPricingCard(
                              context,
                              tier: 'business',
                              title: 'Business',
                              monthlyPrice: 150,
                              yearlyPrice: 1499,
                              description: 'For growing agencies',
                              limits: '5 tenants, 50 domains',
                              features: [
                                'Everything in Professional',
                                '5 isolated tenants',
                                '50 domains total',
                                'Priority support',
                              ],
                              ctaText: 'Start Business',
                              isPopular: false,
                              isLoggedIn: isLoggedIn,
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: _buildPricingCard(
                              context,
                              tier: 'agency',
                              title: 'Agency',
                              monthlyPrice: 100,
                              yearlyPrice: 1000,
                              description: 'For MSPs and hosting companies',
                              limits: 'Unlimited tenants & domains',
                              features: [
                                'Everything in Business',
                                'Unlimited tenants (pay per tenant)',
                                'Unlimited domains per tenant',
                                'Per-tenant RPS management',
                                'Reseller-friendly licensing',
                              ],
                              ctaText: 'Contact Sales',
                              isPopular: false,
                              isLoggedIn: isLoggedIn,
                              isPerTenant: true,
                            ),
                          ),
                        ],
                      ),
                    )
                  : Wrap(
                      spacing: 16,
                      runSpacing: 16,
                      alignment: WrapAlignment.center,
                      children: [
                        _buildPricingCard(
                          context,
                          tier: 'free',
                          title: 'Free',
                          monthlyPrice: 0,
                          yearlyPrice: 0,
                          description: 'Every feature for everyone',
                          limits: '1 tenant, 1 domain',
                          features: [
                            'All security features (WAF, DoS, bot blocking)',
                            'Load balancing & health checks',
                            'WebSocket support',
                            'Full admin dashboard',
                          ],
                          excludedFeatures: [
                            'API access',
                            'AI Assistant',
                          ],
                          ctaText: 'Get Started Free',
                          isPopular: false,
                          isLoggedIn: isLoggedIn,
                          isFree: true,
                        ),
                        _buildPricingCard(
                          context,
                          tier: 'personal',
                          title: 'Personal',
                          monthlyPrice: 10,
                          yearlyPrice: 99,
                          description: 'For individual developers',
                          limits: '1 tenant, 3 domains',
                          features: [
                            'Everything in Free',
                            '3 domains for multiple projects',
                          ],
                          excludedFeatures: [
                            'API access',
                            'AI Assistant',
                          ],
                          ctaText: 'Start Personal',
                          isPopular: false,
                          isLoggedIn: isLoggedIn,
                        ),
                        _buildPricingCard(
                          context,
                          tier: 'professional',
                          title: 'Professional',
                          monthlyPrice: 50,
                          yearlyPrice: 499,
                          description: 'For small teams needing automation',
                          limits: '2 tenants, 10 domains',
                          features: [
                            'Everything in Personal',
                            'Full REST API access',
                            'Multi-tenant management',
                            'API-driven automation',
                            'AI-powered security assistant',
                          ],
                          ctaText: 'Start Professional',
                          isPopular: true,
                          isLoggedIn: isLoggedIn,
                        ),
                        _buildPricingCard(
                          context,
                          tier: 'business',
                          title: 'Business',
                          monthlyPrice: 150,
                          yearlyPrice: 1499,
                          description: 'For growing agencies',
                          limits: '5 tenants, 50 domains',
                          features: [
                            'Everything in Professional',
                            '5 isolated tenants',
                            '50 domains total',
                            'Priority support',
                          ],
                          ctaText: 'Start Business',
                          isPopular: false,
                          isLoggedIn: isLoggedIn,
                        ),
                        _buildPricingCard(
                          context,
                          tier: 'agency',
                          title: 'Agency',
                          monthlyPrice: 100,
                          yearlyPrice: 1000,
                          description: 'For MSPs and hosting companies',
                          limits: 'Unlimited tenants & domains',
                          features: [
                            'Everything in Business',
                            'Unlimited tenants (pay per tenant)',
                            'Unlimited domains per tenant',
                            'Per-tenant RPS management',
                            'Reseller-friendly licensing',
                          ],
                          ctaText: 'Contact Sales',
                          isPopular: false,
                          isLoggedIn: isLoggedIn,
                          isPerTenant: true,
                        ),
                      ],
                    ),
            ),
            // Comparison table
            if (isWide) _buildComparisonTable(context),
            // FAQ Section
            _buildFaqSection(context),
          ],
        ),
      ),
    );
  }

  Widget _buildValueItem(
    ThemeData theme, {
    required IconData icon,
    required String text,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          icon,
          color: Colors.white.withOpacity(0.9),
          size: 24,
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: Colors.white.withOpacity(0.9),
              height: 1.5,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBillingToggle(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.15),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildToggleButton(
            'Monthly',
            !_isYearly,
            () => setState(() => _isYearly = false),
            theme,
          ),
          _buildToggleButton(
            'Yearly (Save 17%)',
            _isYearly,
            () => setState(() => _isYearly = true),
            theme,
          ),
        ],
      ),
    );
  }

  Widget _buildToggleButton(
    String text,
    bool isSelected,
    VoidCallback onTap,
    ThemeData theme,
  ) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(26),
        ),
        child: Text(
          text,
          style: TextStyle(
            color: isSelected ? theme.colorScheme.primary : Colors.white,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _buildPricingCard(
    BuildContext context, {
    required String tier,
    required String title,
    required int monthlyPrice,
    required int yearlyPrice,
    required String description,
    required String limits,
    required List<String> features,
    List<String> excludedFeatures = const [],
    required String ctaText,
    required bool isPopular,
    required bool isLoggedIn,
    bool isFree = false,
    bool isPerTenant = false,
  }) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 1200;

    final displayPrice = isFree ? 0 : (_isYearly ? yearlyPrice : monthlyPrice);
    final period = isFree
        ? 'forever'
        : isPerTenant
            ? (_isYearly ? '/tenant/year' : '/tenant/month')
            : (_isYearly ? '/year' : '/month');

    // On wide screens, width is controlled by Expanded; otherwise use fixed widths
    final cardWidth = isWide ? null : (screenWidth > 600 ? 280.0 : double.infinity);

    return Container(
      width: cardWidth,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isPopular
              ? theme.colorScheme.primary
              : theme.colorScheme.outline.withOpacity(0.2),
          width: isPopular ? 2 : 1,
        ),
        boxShadow: isPopular
            ? [
                BoxShadow(
                  color: theme.colorScheme.primary.withOpacity(0.2),
                  blurRadius: 20,
                  offset: const Offset(0, 10),
                ),
              ]
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Reserve space for badge to align titles across cards
          if (isPopular)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: theme.colorScheme.primary,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'Most Popular',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            )
          else
            const SizedBox(height: 24), // Same height as badge
          const SizedBox(height: 12),
          Text(
            title,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '\$$displayPrice',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(width: 4),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  period,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurface.withOpacity(0.6),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            description,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurface.withOpacity(0.7),
            ),
          ),
          const SizedBox(height: 12),
          // Limits badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.dns, size: 14, color: theme.colorScheme.primary),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    limits,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // Features
          ...features.map(
            (f) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.check_circle,
                    size: 16,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      f,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Excluded features
          ...excludedFeatures.map(
            (f) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.remove_circle_outline,
                    size: 16,
                    color: theme.colorScheme.onSurface.withOpacity(0.3),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      f,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurface.withOpacity(0.5),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Spacer(),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () {
                if (tier == 'agency') {
                  // Contact sales for agency
                  context.go('/contact');
                } else if (isLoggedIn) {
                  // Logged-in users go to licenses page
                  // TODO: Implement proper checkout flow
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('License purchasing coming soon. Contact support for assistance.'),
                    ),
                  );
                  context.go('/portal/licenses');
                } else {
                  context.go('/register?tier=$tier&yearly=$_isYearly');
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor:
                    isPopular ? theme.colorScheme.primary : null,
                foregroundColor: isPopular ? Colors.white : null,
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
              child: Text(ctaText, style: const TextStyle(fontSize: 13)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildComparisonTable(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 80, vertical: 60),
      child: Column(
        children: [
          Text(
            'Compare Plans',
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 32),
          Container(
            decoration: BoxDecoration(
              border: Border.all(
                color: theme.colorScheme.outline.withOpacity(0.2),
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Table(
              columnWidths: const {
                0: FlexColumnWidth(2),
                1: FlexColumnWidth(1),
                2: FlexColumnWidth(1),
                3: FlexColumnWidth(1),
                4: FlexColumnWidth(1),
                5: FlexColumnWidth(1),
              },
              children: [
                _buildTableHeader(theme),
                _buildTableRow(theme, 'Max Tenants', ['1', '1', '2', '5', '∞']),
                _buildTableRow(theme, 'Max Domains', ['1', '3', '10', '50', '∞']),
                _buildTableRow(theme, 'WAF Protection', ['✓', '✓', '✓', '✓', '✓']),
                _buildTableRow(theme, 'DoS Protection', ['✓', '✓', '✓', '✓', '✓']),
                _buildTableRow(theme, 'Bot Blocking', ['✓', '✓', '✓', '✓', '✓']),
                _buildTableRow(theme, 'Load Balancing', ['✓', '✓', '✓', '✓', '✓']),
                _buildTableRow(theme, 'Custom TLS', ['✓', '✓', '✓', '✓', '✓']),
                _buildTableRow(theme, 'API Access', ['✗', '✗', '✓', '✓', '✓']),
                _buildTableRow(theme, 'AI Assistant', ['✗', '✗', '✓', '✓', '✓']),
                _buildTableRow(theme, 'RPS Management (Requests/sec)', ['✗', '✗', '✗', '✗', '✓']),
              ],
            ),
          ),
        ],
      ),
    );
  }

  TableRow _buildTableHeader(ThemeData theme) {
    return TableRow(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(11)),
      ),
      children: [
        _tableCell('Feature', theme, isHeader: true),
        _tableCell('Free', theme, isHeader: true),
        _tableCell('Personal', theme, isHeader: true),
        _tableCell('Professional', theme, isHeader: true, isHighlighted: true),
        _tableCell('Business', theme, isHeader: true),
        _tableCell('Agency', theme, isHeader: true),
      ],
    );
  }

  TableRow _buildTableRow(ThemeData theme, String feature, List<String> values) {
    return TableRow(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: theme.colorScheme.outline.withOpacity(0.1),
          ),
        ),
      ),
      children: [
        _tableCell(feature, theme, isFeatureColumn: true),
        ...values.asMap().entries.map((e) {
          final isHighlighted = e.key == 2; // Professional column
          return _tableCell(e.value, theme, isHighlighted: isHighlighted);
        }),
      ],
    );
  }

  Widget _tableCell(String text, ThemeData theme, {bool isHeader = false, bool isHighlighted = false, bool isFeatureColumn = false}) {
    final isCheck = text == '✓';
    final isCross = text == '✗';
    final isInfinity = text == '∞';

    Widget content;
    if (isCheck) {
      content = Icon(Icons.check, color: Colors.green, size: 18);
    } else if (isCross) {
      content = Icon(Icons.close, color: theme.colorScheme.onSurface.withOpacity(0.3), size: 18);
    } else if (isInfinity) {
      content = Text('∞', style: theme.textTheme.titleMedium?.copyWith(
        fontWeight: isHeader ? FontWeight.bold : null,
        color: theme.colorScheme.primary,
      ));
    } else {
      content = Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: isHeader ? FontWeight.bold : null,
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      color: isHighlighted ? theme.colorScheme.primary.withOpacity(0.05) : null,
      alignment: isFeatureColumn ? Alignment.centerLeft : Alignment.center,
      child: content,
    );
  }

  Widget _buildFaqSection(BuildContext context) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 800;

    final faqs = [
      (
        'What is the Free tier?',
        'The Free tier is fully functional forever - no trial period, no credit card required. You get 1 tenant with 1 domain, and all security features including WAF, DoS protection, and bot blocking. Perfect for personal projects or evaluation.'
      ),
      (
        'What\'s the difference between tenants and domains?',
        'Tenants are isolated environments with their own routes, settings, and users. Each tenant can have multiple domains pointing to it. For example, a Professional plan with 2 tenants and 10 domains could have 5 domains per tenant.'
      ),
      (
        'What is API access?',
        'API access lets you manage your Yaimbo configuration programmatically via REST API. This enables automation, scripting, and custom tooling. Free and Personal plans use the dashboard only.'
      ),
      (
        'How does the Agency tier billing work?',
        'Agency tier is usage-based: you pay per tenant. Add as many tenants as you need, and you\'re billed based on your peak usage each month. Perfect for MSPs who need to scale with their customers.'
      ),
      (
        'Can I upgrade or downgrade my plan?',
        'Yes! You can upgrade anytime and the change takes effect immediately. Downgrades take effect at the next billing cycle. Note: you must delete excess tenants/domains before downgrading.'
      ),
      (
        'What happens if my license expires?',
        'Your sites keep working - we never take down your traffic. After a 14-day grace period, you\'ll have read-only access to the dashboard and new domains can\'t be added. Renew anytime to restore full access.'
      ),
    ];

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: isWide ? 80 : 24,
        vertical: 60,
      ),
      color: theme.colorScheme.surfaceContainerHighest,
      child: Column(
        children: [
          Text(
            'Frequently Asked Questions',
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 32),
          ...faqs.map(
            (faq) => Container(
              width: isWide ? 700 : double.infinity,
              margin: const EdgeInsets.only(bottom: 8),
              child: ExpansionTile(
                title: Text(
                  faq.$1,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      faq.$2,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: theme.colorScheme.onSurface.withOpacity(0.7),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
