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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Compare Plans',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 16),
        Container(
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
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
              _buildTableHeader(context),
              _buildTableRow(context, 'Domains', ['1', '3', '10', '50', 'Unlimited']),
              _buildTableRow(context, 'Tenants', ['1', '1', '2', '5', 'Unlimited']),
              _buildTableRow(context, 'REST API', ['No', 'No', 'Yes', 'Yes', 'Yes']),
              _buildTableRow(context, 'Support', ['Community', 'Email', 'Priority', 'Priority', 'Priority']),
            ],
          ),
        ),
      ],
    );
  }

  TableRow _buildTableHeader(BuildContext context) {
    final theme = Theme.of(context);
    return TableRow(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(12),
          topRight: Radius.circular(12),
        ),
      ),
      children: [
        _buildTableCell(context, 'Feature', isHeader: true),
        _buildTableCell(context, 'Free', isHeader: true),
        _buildTableCell(context, 'Personal', isHeader: true),
        _buildTableCell(context, 'Professional', isHeader: true),
        _buildTableCell(context, 'Business', isHeader: true),
        _buildTableCell(context, 'Agency', isHeader: true),
      ],
    );
  }

  TableRow _buildTableRow(BuildContext context, String feature, List<String> values) {
    return TableRow(
      children: [
        _buildTableCell(context, feature, isFeature: true),
        ...values.map((v) => _buildTableCell(context, v)),
      ],
    );
  }

  Widget _buildTableCell(BuildContext context, String text, {bool isHeader = false, bool isFeature = false}) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Text(
        text,
        style: TextStyle(
          fontWeight: isHeader || isFeature ? FontWeight.bold : FontWeight.normal,
          color: isHeader
              ? theme.colorScheme.onSurface
              : theme.colorScheme.onSurface.withAlpha(200),
        ),
        textAlign: isFeature ? TextAlign.left : TextAlign.center,
      ),
    );
  }
}
