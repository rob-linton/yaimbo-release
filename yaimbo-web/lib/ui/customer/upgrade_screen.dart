import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../providers/auth_provider.dart';
import '../../providers/license_provider.dart';
import '../../services/api_service.dart';
import 'customer_layout.dart';

/// Pricing plan definition
class PricingPlan {
  final String id;
  final String name;
  final int monthlyPrice; // in cents
  final int yearlyPrice; // in cents
  final int maxDomains;
  final int maxTenants;
  final bool apiAccess;
  final List<String> features;
  final bool isRecommended;
  final bool isMetered; // For usage-based billing (Agency)
  final String? priceLabel; // Custom price label for metered plans

  const PricingPlan({
    required this.id,
    required this.name,
    required this.monthlyPrice,
    required this.yearlyPrice,
    required this.maxDomains,
    required this.maxTenants,
    required this.apiAccess,
    required this.features,
    this.isRecommended = false,
    this.isMetered = false,
    this.priceLabel,
  });

  String get monthlyPriceFormatted => '\$${(monthlyPrice / 100).toStringAsFixed(0)}';
  String get yearlyPriceFormatted => '\$${(yearlyPrice / 100).toStringAsFixed(0)}';
  String get yearlySavings {
    final monthlyTotal = monthlyPrice * 12;
    final savings = monthlyTotal - yearlyPrice;
    final percent = ((savings / monthlyTotal) * 100).round();
    return 'Save $percent%';
  }
}

/// Available pricing plans
const List<PricingPlan> _plans = [
  PricingPlan(
    id: 'free',
    name: 'Free',
    monthlyPrice: 0,
    yearlyPrice: 0,
    maxDomains: 1,
    maxTenants: 1,
    apiAccess: false,
    features: [
      '1 domain',
      '1 tenant',
      'Dashboard access',
      'Community support',
    ],
  ),
  PricingPlan(
    id: 'personal',
    name: 'Personal',
    monthlyPrice: 1000,
    yearlyPrice: 9900,
    maxDomains: 3,
    maxTenants: 1,
    apiAccess: false,
    features: [
      '3 domains',
      '1 tenant',
      'Dashboard access',
      'Email support',
    ],
  ),
  PricingPlan(
    id: 'professional',
    name: 'Professional',
    monthlyPrice: 5000,
    yearlyPrice: 49900,
    maxDomains: 10,
    maxTenants: 2,
    apiAccess: true,
    isRecommended: true,
    features: [
      '10 domains',
      '2 tenants',
      'Full REST API access',
      'AI-powered security assistant',
      'Priority support',
    ],
  ),
  PricingPlan(
    id: 'business',
    name: 'Business',
    monthlyPrice: 15000,
    yearlyPrice: 149900,
    maxDomains: 50,
    maxTenants: 5,
    apiAccess: true,
    features: [
      '50 domains',
      '5 tenants',
      'Full REST API access',
      'AI-powered security assistant',
      'Priority support',
      'Custom integrations',
    ],
  ),
  PricingPlan(
    id: 'agency',
    name: 'Agency',
    monthlyPrice: 10000, // $100 per tenant/month
    yearlyPrice: 100000, // $1000 per tenant/year
    maxDomains: 0, // 0 = unlimited
    maxTenants: 0, // 0 = unlimited
    apiAccess: true,
    isMetered: true,
    priceLabel: 'per tenant',
    features: [
      'Unlimited domains',
      'Unlimited tenants',
      'Full REST API access',
      'AI-powered security assistant',
      'Priority support',
      'White-label reselling',
      'Usage-based billing',
    ],
  ),
];

class UpgradeScreen extends ConsumerStatefulWidget {
  const UpgradeScreen({super.key});

  @override
  ConsumerState<UpgradeScreen> createState() => _UpgradeScreenState();
}

class _UpgradeScreenState extends ConsumerState<UpgradeScreen> {
  bool _isYearly = false; // Default to monthly
  String? _loadingPlanId;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      ref.read(licenseStateProvider.notifier).loadLicenses();
    });
  }

  @override
  Widget build(BuildContext context) {
    final licenseState = ref.watch(licenseStateProvider);

    // Get current license tier
    final activeLicenses = licenseState.activeLicenses;
    final primaryLicense = activeLicenses.isNotEmpty
        ? activeLicenses.first
        : (licenseState.licenses.isNotEmpty ? licenseState.licenses.first : null);
    final currentTier = primaryLicense?.tier ?? 'free';

    return CustomerLayout(
      title: 'Upgrade Plan',
      currentPath: '/portal/upgrade',
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header with current plan
            _buildCurrentPlanHeader(context, primaryLicense, currentTier),
            const SizedBox(height: 32),

            // Philosophy section
            _buildPhilosophySection(context),
            const SizedBox(height: 32),

            // Agency info section
            _buildAgencyInfoSection(context),
            const SizedBox(height: 32),

            // Billing toggle
            _buildBillingToggle(context),
            const SizedBox(height: 32),

            // Plan cards
            _buildPlanCards(context, currentTier),
            const SizedBox(height: 48),

            // Features comparison
            _buildFeaturesComparison(context),
          ],
        ),
      ),
    );
  }

  Widget _buildCurrentPlanHeader(BuildContext context, License? license, String currentTier) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            theme.colorScheme.primary.withAlpha(20),
            theme.colorScheme.primary.withAlpha(5),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.primary.withAlpha(30)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withAlpha(30),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              Icons.workspace_premium,
              color: theme.colorScheme.primary,
              size: 32,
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
                      'Current Plan',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurface.withAlpha(150),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        currentTier.toUpperCase(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                if (license != null)
                  Text(
                    '${license.maxDomains} domain${license.maxDomains != 1 ? 's' : ''} licensed',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  )
                else
                  Text(
                    'No active license',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBillingToggle(BuildContext context) {
    final theme = Theme.of(context);

    return Center(
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(30),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildToggleButton(
              context,
              label: 'Monthly',
              isSelected: !_isYearly,
              onTap: () => setState(() => _isYearly = false),
            ),
            _buildToggleButton(
              context,
              label: 'Yearly',
              isSelected: _isYearly,
              onTap: () => setState(() => _isYearly = true),
              badge: 'Save 17%',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildToggleButton(
    BuildContext context, {
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
    String? badge,
  }) {
    final theme = Theme.of(context);

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected ? theme.colorScheme.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(26),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                color: isSelected ? Colors.white : theme.colorScheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (badge != null) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: isSelected
                      ? Colors.white.withAlpha(50)
                      : Colors.green.withAlpha(30),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: isSelected ? Colors.white : Colors.green,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPlanCards(BuildContext context, String currentTier) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final int columns;
        if (width > 1400) {
          columns = 5;
        } else if (width > 1000) {
          columns = 3;
        } else if (width > 600) {
          columns = 2;
        } else {
          columns = 1;
        }

        const spacing = 16.0;

        // Build rows of cards with equal heights using IntrinsicHeight
        final List<Widget> rows = [];
        for (var i = 0; i < _plans.length; i += columns) {
          final rowPlans = _plans.skip(i).take(columns).toList();
          rows.add(
            Padding(
              padding: EdgeInsets.only(bottom: i + columns < _plans.length ? spacing : 0),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: rowPlans.asMap().entries.map((entry) {
                    final index = entry.key;
                    final plan = entry.value;
                    return Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(left: index > 0 ? spacing : 0),
                        child: _buildPlanCard(
                          context,
                          plan: plan,
                          isCurrent: plan.id == currentTier,
                          isUpgrade: _getPlanRank(plan.id) > _getPlanRank(currentTier),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
          );
        }

        return Column(children: rows);
      },
    );
  }

  Widget _buildAgencyInfoSection(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withAlpha(80),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(30)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withAlpha(20),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              Icons.rocket_launch,
              color: theme.colorScheme.primary,
              size: 32,
            ),
          ),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Built for Agencies & Resellers',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'The Agency tier is designed for agencies and MSPs who want to white-label Yaimbo and resell it to their clients with their own branding.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurface.withAlpha(180),
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 24,
                  runSpacing: 12,
                  children: [
                    _buildAgencyBenefit(
                      context,
                      icon: Icons.attach_money,
                      text: 'Usage-based: \$100/tenant/month',
                    ),
                    _buildAgencyBenefit(
                      context,
                      icon: Icons.trending_up,
                      text: 'Scale up or down as needed',
                    ),
                    _buildAgencyBenefit(
                      context,
                      icon: Icons.storefront,
                      text: 'White-label ready',
                    ),
                    _buildAgencyBenefit(
                      context,
                      icon: Icons.all_inclusive,
                      text: 'Unlimited domains & tenants',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAgencyBenefit(
    BuildContext context, {
    required IconData icon,
    required String text,
  }) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: theme.colorScheme.primary),
        const SizedBox(width: 6),
        Text(
          text,
          style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w500,
              ),
        ),
      ],
    );
  }

  Widget _buildPhilosophySection(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withAlpha(80),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(30)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withAlpha(20),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              Icons.favorite,
              color: theme.colorScheme.primary,
              size: 32,
            ),
          ),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Why We Built Yaimbo',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                _buildPhilosophyItem(
                  context,
                  icon: Icons.shield_outlined,
                  text: "We believe the web should be a safer place — and we're building the tools to make it happen.",
                ),
                const SizedBox(height: 12),
                _buildPhilosophyItem(
                  context,
                  icon: Icons.all_inclusive,
                  text: "Free forever for one domain. Whether you're a Fortune 500 or a solo developer shipping your first app — everyone deserves enterprise-grade protection.",
                ),
                const SizedBox(height: 12),
                _buildPhilosophyItem(
                  context,
                  icon: Icons.lock_outline,
                  text: "Security shouldn't be a premium feature. Every tier gets full WAF, DoS protection, and bot blocking — no compromises.",
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhilosophyItem(
    BuildContext context, {
    required IconData icon,
    required String text,
  }) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: theme.colorScheme.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface.withAlpha(180),
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }

  int _getPlanRank(String tier) {
    switch (tier) {
      case 'free':
        return 0;
      case 'personal':
        return 1;
      case 'professional':
        return 2;
      case 'business':
        return 3;
      case 'agency':
        return 4;
      default:
        return 0;
    }
  }

  Widget _buildPlanCard(
    BuildContext context, {
    required PricingPlan plan,
    required bool isCurrent,
    required bool isUpgrade,
  }) {
    final theme = Theme.of(context);
    final price = _isYearly ? plan.yearlyPriceFormatted : plan.monthlyPriceFormatted;
    final period = _isYearly ? '/year' : '/month';

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: plan.isRecommended
              ? theme.colorScheme.primary
              : isCurrent
                  ? Colors.green
                  : theme.colorScheme.outline.withAlpha(50),
          width: plan.isRecommended || isCurrent ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header with badges
          Row(
            children: [
              Expanded(
                child: Text(
                  plan.name,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (isCurrent)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.green.withAlpha(30),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'CURRENT',
                    style: TextStyle(
                      color: Colors.green,
                      fontWeight: FontWeight.bold,
                      fontSize: 10,
                    ),
                  ),
                )
              else if (plan.isRecommended)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withAlpha(30),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'RECOMMENDED',
                    style: TextStyle(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.bold,
                      fontSize: 10,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),

          // Price
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                price,
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (plan.monthlyPrice > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4, left: 4),
                  child: Text(
                    plan.isMetered
                        ? '${plan.priceLabel ?? ''}$period'
                        : period,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurface.withAlpha(150),
                    ),
                  ),
                ),
            ],
          ),
          if (plan.isMetered)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.purple.withAlpha(30),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'Usage-based',
                  style: TextStyle(
                    color: Colors.purple,
                    fontWeight: FontWeight.w600,
                    fontSize: 11,
                  ),
                ),
              ),
            )
          else if (_isYearly && plan.monthlyPrice > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                plan.yearlySavings,
                style: const TextStyle(
                  color: Colors.green,
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                ),
              ),
            ),
          const SizedBox(height: 20),

          // Features
          ...plan.features.map((feature) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Icon(
                      Icons.check_circle,
                      color: Colors.green,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        feature,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
              )),

          // Spacer pushes button to bottom for equal-height cards
          const Spacer(),
          const SizedBox(height: 20),

          // CTA Button
          SizedBox(
            width: double.infinity,
            child: isCurrent
                ? OutlinedButton(
                    onPressed: null,
                    child: const Text('Current Plan'),
                  )
                : isUpgrade
                    ? ElevatedButton(
                        onPressed: _loadingPlanId != null ? null : () => _handleUpgrade(plan),
                        child: _loadingPlanId == plan.id
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Text('Upgrade to ${plan.name}'),
                      )
                    : OutlinedButton(
                        onPressed: null,
                        child: const Text('Downgrade'),
                      ),
          ),
        ],
      ),
    );
  }

  Future<void> _handleUpgrade(PricingPlan plan) async {
    if (_loadingPlanId != null) return; // Prevent double-clicks

    setState(() => _loadingPlanId = plan.id);

    try {
      final apiService = ref.read(apiServiceProvider);
      final checkoutSession = await apiService.createCheckoutSession(
        tier: plan.id,
        yearly: _isYearly,
      );

      // Launch Stripe checkout URL
      final uri = Uri.parse(checkoutSession.url);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        throw Exception('Could not open checkout page');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to start checkout: ${e.toString()}'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _loadingPlanId = null);
      }
    }
  }

  Widget _buildFeaturesComparison(BuildContext context) {
    final theme = Theme.of(context);

    final features = [
      _ComparisonFeature(
        name: 'Domains',
        icon: Icons.language,
        values: ['1', '3', '10', '50', '∞'],
      ),
      _ComparisonFeature(
        name: 'Tenants',
        icon: Icons.business,
        values: ['1', '1', '2', '5', '∞'],
      ),
      _ComparisonFeature(
        name: 'REST API Access',
        icon: Icons.api,
        values: [false, false, true, true, true],
      ),
      _ComparisonFeature(
        name: 'AI Assistant',
        icon: Icons.psychology,
        values: [false, false, true, true, true],
      ),
      _ComparisonFeature(
        name: 'Priority Support',
        icon: Icons.support_agent,
        values: [false, false, true, true, true],
      ),
      _ComparisonFeature(
        name: 'Custom Integrations',
        icon: Icons.integration_instructions,
        values: [false, false, false, true, true],
      ),
      _ComparisonFeature(
        name: 'White-label Reselling',
        icon: Icons.storefront,
        values: [false, false, false, false, true],
      ),
    ];

    final plans = ['Free', 'Personal', 'Professional', 'Business', 'Agency'];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.compare_arrows, color: theme.colorScheme.primary),
            const SizedBox(width: 12),
            Text(
              'Compare Plans',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Container(
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withAlpha(10),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Column(
              children: [
                // Header row
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        theme.colorScheme.primary.withAlpha(20),
                        theme.colorScheme.primary.withAlpha(10),
                      ],
                    ),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Row(
                    children: [
                      const SizedBox(width: 200, child: SizedBox()), // Feature column spacer
                      ...plans.map((plan) {
                        final isRecommended = plan == 'Professional';
                        return Expanded(
                          child: Column(
                            children: [
                              Text(
                                plan,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                  color: isRecommended
                                      ? theme.colorScheme.primary
                                      : theme.colorScheme.onSurface,
                                ),
                              ),
                              if (isRecommended)
                                Container(
                                  margin: const EdgeInsets.only(top: 4),
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.primary,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Text(
                                    'BEST VALUE',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 9,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                ),
                // Feature rows
                ...features.asMap().entries.map((entry) {
                  final index = entry.key;
                  final feature = entry.value;
                  final isEven = index % 2 == 0;
                  return Container(
                    decoration: BoxDecoration(
                      color: isEven
                          ? Colors.transparent
                          : theme.colorScheme.surfaceContainerHighest.withAlpha(50),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 200,
                          child: Padding(
                            padding: const EdgeInsets.only(left: 16),
                            child: Row(
                              children: [
                                Icon(
                                  feature.icon,
                                  size: 18,
                                  color: theme.colorScheme.primary.withAlpha(180),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    feature.name,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w500,
                                      color: theme.colorScheme.onSurface.withAlpha(220),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        ...feature.values.map((value) {
                          return Expanded(
                            child: Center(
                              child: _buildComparisonValue(context, value),
                            ),
                          );
                        }),
                      ],
                    ),
                  );
                }),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildComparisonValue(BuildContext context, dynamic value) {
    final theme = Theme.of(context);

    if (value is bool) {
      return Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: value
              ? Colors.green.withAlpha(20)
              : Colors.red.withAlpha(10),
          shape: BoxShape.circle,
        ),
        child: Icon(
          value ? Icons.check : Icons.close,
          size: 18,
          color: value ? Colors.green : Colors.red.withAlpha(100),
        ),
      );
    } else {
      // String value (numbers or "∞")
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          color: theme.colorScheme.primary.withAlpha(15),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          value.toString(),
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: value == '∞' ? 18 : 14,
            color: theme.colorScheme.primary,
          ),
        ),
      );
    }
  }
}

class _ComparisonFeature {
  final String name;
  final IconData icon;
  final List<dynamic> values; // Can be String, int, or bool

  const _ComparisonFeature({
    required this.name,
    required this.icon,
    required this.values,
  });
}
