import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../widgets/public_layout.dart';

class PricingScreen extends StatelessWidget {
  const PricingScreen({super.key});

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
                    'Simple, Transparent Pricing',
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Pay per domain. Scale as you grow.',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: Colors.white.withOpacity(0.9),
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
            // Pricing cards
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 80 : 24,
                vertical: 60,
              ),
              child: Wrap(
                spacing: 24,
                runSpacing: 24,
                alignment: WrapAlignment.center,
                children: [
                  _buildPricingCard(
                    context,
                    title: 'Starter',
                    price: '\$0',
                    period: '30-day trial',
                    description: 'Perfect for trying out Yaimbo',
                    domains: 'Up to 5 domains',
                    features: [
                      'All proxy features',
                      'Basic WAF protection',
                      'Real-time metrics',
                      'Email support',
                    ],
                    ctaText: 'Start Free Trial',
                    isPopular: false,
                    onPressed: () => context.go('/register'),
                  ),
                  _buildPricingCard(
                    context,
                    title: 'Professional',
                    price: '\$10',
                    period: 'per domain/month',
                    description: 'For growing businesses',
                    domains: 'Unlimited domains',
                    features: [
                      'Everything in Starter',
                      'Advanced WAF rules',
                      'Custom TLS certificates',
                      'Priority support',
                      'API access',
                    ],
                    ctaText: 'Get Started',
                    isPopular: true,
                    onPressed: () => context.go('/register'),
                  ),
                  _buildPricingCard(
                    context,
                    title: 'Enterprise',
                    price: 'Custom',
                    period: 'contact us',
                    description: 'For large organizations',
                    domains: 'Unlimited + MSP pools',
                    features: [
                      'Everything in Professional',
                      'MSP multi-tenant pools',
                      'White-label options',
                      'Dedicated support',
                      'SLA guarantee',
                      'Custom integrations',
                    ],
                    ctaText: 'Contact Sales',
                    isPopular: false,
                    onPressed: () {},
                  ),
                ],
              ),
            ),
            // FAQ Section
            _buildFaqSection(context),
          ],
        ),
      ),
    );
  }

  Widget _buildPricingCard(
    BuildContext context, {
    required String title,
    required String price,
    required String period,
    required String description,
    required String domains,
    required List<String> features,
    required String ctaText,
    required bool isPopular,
    required VoidCallback onPressed,
  }) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 800;

    return Container(
      width: isWide ? 320 : double.infinity,
      padding: const EdgeInsets.all(24),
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
          if (isPopular)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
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
            ),
          if (isPopular) const SizedBox(height: 16),
          Text(
            title,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                price,
                style: theme.textTheme.displaySmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(width: 4),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  period,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurface.withOpacity(0.6),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            description,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface.withOpacity(0.7),
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Icon(Icons.dns, size: 20, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text(domains, style: theme.textTheme.titleSmall),
              ],
            ),
          ),
          const SizedBox(height: 24),
          ...features.map(
            (f) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  Icon(
                    Icons.check,
                    size: 20,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(f)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: onPressed,
              style: ElevatedButton.styleFrom(
                backgroundColor:
                    isPopular ? theme.colorScheme.primary : null,
                foregroundColor: isPopular ? Colors.white : null,
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
              child: Text(ctaText),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFaqSection(BuildContext context) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 800;

    final faqs = [
      (
        'How does the free trial work?',
        'Your 30-day trial starts when you deploy Yaimbo. No credit card required. You get access to all features with up to 5 domains.'
      ),
      (
        'What happens after the trial ends?',
        'You can continue using Yaimbo by purchasing a license. If you don\'t, features are gradually restricted but your sites keep working.'
      ),
      (
        'Can I upgrade or downgrade my plan?',
        'Yes! You can change your domain count at any time. Upgrades are prorated, downgrades take effect at the next billing cycle.'
      ),
      (
        'What payment methods do you accept?',
        'We accept all major credit cards through Stripe. Enterprise customers can pay by invoice.'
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
              margin: const EdgeInsets.only(bottom: 16),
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
