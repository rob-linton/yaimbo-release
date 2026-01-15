import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../widgets/public_layout.dart';

class AgenciesScreen extends StatefulWidget {
  const AgenciesScreen({super.key});

  @override
  State<AgenciesScreen> createState() => _AgenciesScreenState();
}

class _AgenciesScreenState extends State<AgenciesScreen> {
  // Profit calculator state
  int _clientCount = 25;
  int _pricePerClient = 100;

  // Computed values
  int get _annualRevenue => _clientCount * _pricePerClient * 12;
  int get _annualCost => _clientCount * 1000; // $1,000/year per tenant
  int get _annualProfit => _annualRevenue - _annualCost;
  double get _profitMargin =>
      _annualRevenue > 0 ? (_annualProfit / _annualRevenue) * 100 : 0;

  @override
  Widget build(BuildContext context) {
    return PublicLayout(
      child: SingleChildScrollView(
        child: Column(
          children: [
            _buildHeroSection(context),
            _buildRevenueModelSection(context),
            _buildFeaturesSection(context),
            _buildHowItWorksSection(context),
            _buildPricingTiersSection(context),
            _buildProfitCalculatorSection(context),
            _buildRoiSection(context),
            _buildCtaSection(context),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroSection(BuildContext context) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 800;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: isWide ? 80 : 24,
        vertical: isWide ? 100 : 60,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            theme.colorScheme.primary,
            theme.colorScheme.primary.withAlpha(204),
          ],
        ),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withAlpha(30),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              'FOR AGENCIES & MSPs',
              style: theme.textTheme.labelLarge?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.5,
              ),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            'Turn Security Into Revenue',
            style: theme.textTheme.displaySmall?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Container(
            constraints: const BoxConstraints(maxWidth: 700),
            child: Text(
              'Offer enterprise-grade WAF protection to your clients and build a recurring revenue stream. Unlimited tenants, per-client billing, and professional invoicing included.',
              style: theme.textTheme.titleLarge?.copyWith(
                color: Colors.white.withAlpha(230),
                height: 1.5,
              ),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 40),
          Wrap(
            spacing: 16,
            runSpacing: 16,
            alignment: WrapAlignment.center,
            children: [
              ElevatedButton(
                onPressed: () => context.go('/pricing'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: theme.colorScheme.primary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 32,
                    vertical: 20,
                  ),
                ),
                child: const Text(
                  'Get Started',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
              OutlinedButton(
                onPressed: () => context.go('/contact'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white, width: 2),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 32,
                    vertical: 20,
                  ),
                ),
                child: const Text(
                  'Contact Sales',
                  style: TextStyle(fontSize: 18),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRevenueModelSection(BuildContext context) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 800;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: isWide ? 80 : 24,
        vertical: 80,
      ),
      color: theme.colorScheme.surface,
      child: Column(
        children: [
          Text(
            'Your Revenue, Your Rules',
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Container(
            constraints: const BoxConstraints(maxWidth: 700),
            child: Text(
              'Pay just \$100/month per tenant to Yaimbo. Charge your clients whatever the market will bear.',
              style: theme.textTheme.titleMedium?.copyWith(
                color: theme.colorScheme.onSurface.withAlpha(180),
              ),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 48),
          if (isWide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _buildRevenueCard(context, 'Your Cost', '\$100', '/tenant/month', 'Or \$1,000/year per tenant', Icons.receipt_long)),
                const SizedBox(width: 24),
                Expanded(child: _buildRevenueCard(context, 'You Charge', '\$200-500', '/client/month', 'Set your own pricing tiers', Icons.attach_money)),
                const SizedBox(width: 24),
                Expanded(child: _buildRevenueCard(context, 'Your Margin', '2-5x', 'markup', 'Pure profit on every client', Icons.trending_up)),
              ],
            )
          else
            Column(
              children: [
                _buildRevenueCard(context, 'Your Cost', '\$100', '/tenant/month', 'Or \$1,000/year per tenant', Icons.receipt_long),
                const SizedBox(height: 16),
                _buildRevenueCard(context, 'You Charge', '\$200-500', '/client/month', 'Set your own pricing tiers', Icons.attach_money),
                const SizedBox(height: 16),
                _buildRevenueCard(context, 'Your Margin', '2-5x', 'markup', 'Pure profit on every client', Icons.trending_up),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildRevenueCard(BuildContext context, String title, String value, String unit, String subtitle, IconData icon) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withAlpha(15),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: theme.colorScheme.primary.withAlpha(30),
        ),
      ),
      child: Column(
        children: [
          Icon(icon, size: 40, color: theme.colorScheme.primary),
          const SizedBox(height: 16),
          Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.onSurface.withAlpha(180),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                value,
                style: theme.textTheme.headlineLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(width: 4),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  unit,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: theme.colorScheme.onSurface.withAlpha(150),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface.withAlpha(150),
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildFeaturesSection(BuildContext context) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 800;

    final features = [
      ('Unlimited Tenants', 'Add as many clients as you want. No caps, no limits.', Icons.all_inclusive),
      ('Unlimited Domains', 'Each tenant gets unlimited domains included.', Icons.dns),
      ('Per-Tenant Quotas', 'Set RPS and bandwidth limits per client.', Icons.tune),
      ('Usage-Based Billing', 'Charge overages when clients exceed limits.', Icons.data_usage),
      ('Invoice Generation', 'Professional invoices with your company branding.', Icons.receipt),
      ('Email Automation', 'Auto-send invoices and quota alerts.', Icons.email),
    ];

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: isWide ? 80 : 24,
        vertical: 80,
      ),
      child: Column(
        children: [
          Text(
            'Everything You Need to Resell',
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Text(
            'Agency-tier features built for managed service providers',
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.onSurface.withAlpha(180),
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 48),
          Wrap(
            spacing: 24,
            runSpacing: 24,
            alignment: WrapAlignment.center,
            children: features.map((f) => _buildFeatureCard(context, f.$1, f.$2, f.$3, isWide)).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildFeatureCard(BuildContext context, String title, String description, IconData icon, bool isWide) {
    final theme = Theme.of(context);

    return Container(
      width: isWide ? 340 : double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: theme.colorScheme.outline.withAlpha(50),
        ),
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

  Widget _buildHowItWorksSection(BuildContext context) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 800;

    final steps = [
      ('1', 'Get Your License', 'Purchase an Agency license and install Yaimbo on your infrastructure.'),
      ('2', 'Configure Tiers', 'Set up 4 pricing tiers with your own names and monthly rates.'),
      ('3', 'Onboard Clients', 'Create a tenant for each client and assign them a tier.'),
      ('4', 'Collect Revenue', 'Invoices generate automatically. You keep the profit.'),
    ];

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: isWide ? 80 : 24,
        vertical: 80,
      ),
      color: theme.colorScheme.primary.withAlpha(10),
      child: Column(
        children: [
          Text(
            'How It Works',
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 48),
          if (isWide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: steps.map((s) => Expanded(child: _buildStepCard(context, s.$1, s.$2, s.$3))).toList(),
            )
          else
            Column(
              children: steps.map((s) => Padding(
                padding: const EdgeInsets.only(bottom: 24),
                child: _buildStepCard(context, s.$1, s.$2, s.$3),
              )).toList(),
            ),
        ],
      ),
    );
  }

  Widget _buildStepCard(BuildContext context, String number, String title, String description) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Text(
                number,
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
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

  Widget _buildPricingTiersSection(BuildContext context) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 800;

    final tiers = [
      ('Starter', '1 domain', '100 RPS', '10 GB/mo'),
      ('Growth', '5 domains', '500 RPS', '100 GB/mo'),
      ('Business', '25 domains', '2,000 RPS', '500 GB/mo'),
      ('Unlimited', 'Unlimited', 'Unlimited', 'Unlimited'),
    ];

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: isWide ? 80 : 24,
        vertical: 80,
      ),
      child: Column(
        children: [
          Text(
            'Customizable Client Tiers',
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Container(
            constraints: const BoxConstraints(maxWidth: 700),
            child: Text(
              'Four preset tiers you can customize with your own names and pricing. Assign each client to a tier that fits their needs.',
              style: theme.textTheme.titleMedium?.copyWith(
                color: theme.colorScheme.onSurface.withAlpha(180),
              ),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 48),
          Container(
            constraints: const BoxConstraints(maxWidth: 900),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: theme.colorScheme.outline.withAlpha(50),
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Table(
                columnWidths: const {
                  0: FlexColumnWidth(1.5),
                  1: FlexColumnWidth(1),
                  2: FlexColumnWidth(1),
                  3: FlexColumnWidth(1),
                },
                children: [
                  TableRow(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withAlpha(20),
                    ),
                    children: [
                      _buildTableHeader(context, 'Tier Name'),
                      _buildTableHeader(context, 'Domains'),
                      _buildTableHeader(context, 'RPS Limit'),
                      _buildTableHeader(context, 'Bandwidth'),
                    ],
                  ),
                  ...tiers.asMap().entries.map((entry) {
                    final tier = entry.value;
                    final isLast = entry.key == tiers.length - 1;
                    return TableRow(
                      decoration: BoxDecoration(
                        color: isLast ? theme.colorScheme.primary.withAlpha(10) : null,
                        border: Border(
                          bottom: BorderSide(
                            color: theme.colorScheme.outline.withAlpha(30),
                          ),
                        ),
                      ),
                      children: [
                        _buildTableCell(context, tier.$1, isHeader: true),
                        _buildTableCell(context, tier.$2),
                        _buildTableCell(context, tier.$3),
                        _buildTableCell(context, tier.$4),
                      ],
                    );
                  }),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
              color: theme.colorScheme.tertiary.withAlpha(20),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lightbulb_outline, size: 20, color: theme.colorScheme.tertiary),
                const SizedBox(width: 12),
                Text(
                  'You set the price for each tier. Charge \$50, \$100, \$200, \$500 - whatever works for your market.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurface.withAlpha(200),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTableHeader(BuildContext context, String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _buildTableCell(BuildContext context, String text, {bool isHeader = false}) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Text(
        text,
        style: isHeader
            ? theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600)
            : theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurface.withAlpha(200),
              ),
      ),
    );
  }

  Widget _buildProfitCalculatorSection(BuildContext context) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 800;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: isWide ? 80 : 24,
        vertical: 80,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            theme.colorScheme.primary.withAlpha(20),
            theme.colorScheme.secondary.withAlpha(15),
          ],
        ),
      ),
      child: Column(
        children: [
          Text(
            'Calculate Your Profit',
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Text(
            'See your potential earnings based on your pricing',
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.onSurface.withAlpha(180),
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 48),
          Container(
            constraints: const BoxConstraints(maxWidth: 900),
            padding: const EdgeInsets.all(32),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withAlpha(15),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: isWide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: _buildCalculatorInputs(context)),
                      const SizedBox(width: 48),
                      Expanded(child: _buildCalculatorResults(context)),
                    ],
                  )
                : Column(
                    children: [
                      _buildCalculatorInputs(context),
                      const SizedBox(height: 32),
                      _buildCalculatorResults(context),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildCalculatorInputs(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Your Inputs',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 24),
        // Number of clients slider
        Text(
          'Number of Clients',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Slider(
                value: _clientCount.toDouble(),
                min: 1,
                max: 200,
                divisions: 199,
                onChanged: (value) {
                  setState(() => _clientCount = value.round());
                },
              ),
            ),
            Container(
              width: 60,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: theme.colorScheme.primary.withAlpha(20),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '$_clientCount',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.primary,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        // Price per client slider
        Text(
          'Your Price per Client (monthly)',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Slider(
                value: _pricePerClient.toDouble(),
                min: 25,
                max: 500,
                divisions: 19,
                onChanged: (value) {
                  setState(() => _pricePerClient = value.round());
                },
              ),
            ),
            Container(
              width: 80,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: theme.colorScheme.primary.withAlpha(20),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '\$$_pricePerClient',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.primary,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        // Quick select buttons
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _buildQuickSelectButton(context, '\$50', 50),
            _buildQuickSelectButton(context, '\$100', 100),
            _buildQuickSelectButton(context, '\$200', 200),
            _buildQuickSelectButton(context, '\$300', 300),
          ],
        ),
      ],
    );
  }

  Widget _buildQuickSelectButton(BuildContext context, String label, int price) {
    final theme = Theme.of(context);
    final isSelected = _pricePerClient == price;

    return InkWell(
      onTap: () => setState(() => _pricePerClient = price),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected
              ? theme.colorScheme.primary
              : theme.colorScheme.primary.withAlpha(15),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected
                ? theme.colorScheme.primary
                : theme.colorScheme.primary.withAlpha(50),
          ),
        ),
        child: Text(
          label,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: isSelected ? Colors.white : theme.colorScheme.primary,
          ),
        ),
      ),
    );
  }

  Widget _buildCalculatorResults(BuildContext context) {
    final theme = Theme.of(context);
    final formatter = _CurrencyFormatter();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Your Annual Profit',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 16),
        // Big profit number
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Colors.green.shade50,
                Colors.green.shade100.withAlpha(50),
              ],
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.green.shade200),
          ),
          child: Column(
            children: [
              Text(
                formatter.format(_annualProfit),
                style: theme.textTheme.displaySmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Colors.green.shade700,
                ),
              ),
              Text(
                'per year',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: Colors.green.shade600,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.green.shade100,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${_profitMargin.toStringAsFixed(0)}% margin',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: Colors.green.shade700,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        // Breakdown
        _buildBreakdownRow(
          context,
          'Revenue',
          formatter.format(_annualRevenue),
          '$_clientCount clients × \$$_pricePerClient × 12 months',
          theme.colorScheme.primary,
        ),
        const SizedBox(height: 12),
        _buildBreakdownRow(
          context,
          'Your Cost',
          formatter.format(_annualCost),
          '$_clientCount tenants × \$1,000/year',
          theme.colorScheme.error,
        ),
        const SizedBox(height: 16),
        Divider(color: theme.colorScheme.outline.withAlpha(50)),
        const SizedBox(height: 16),
        _buildBreakdownRow(
          context,
          'Net Profit',
          formatter.format(_annualProfit),
          'Keep ${_profitMargin.toStringAsFixed(0)}% of every dollar',
          Colors.green.shade600,
          isBold: true,
        ),
      ],
    );
  }

  Widget _buildBreakdownRow(
    BuildContext context,
    String label,
    String value,
    String subtitle,
    Color valueColor, {
    bool isBold = false,
  }) {
    final theme = Theme.of(context);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: isBold
                    ? theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)
                    : theme.textTheme.bodyLarge,
              ),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurface.withAlpha(150),
                ),
              ),
            ],
          ),
        ),
        Text(
          value,
          style: (isBold ? theme.textTheme.titleLarge : theme.textTheme.titleMedium)?.copyWith(
            fontWeight: FontWeight.bold,
            color: valueColor,
          ),
        ),
      ],
    );
  }

  Widget _buildRoiSection(BuildContext context) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 800;

    final examples = [
      ('Small Agency', '10 clients', '\$3,500', 'Average \$50/client/mo = \$6,000/yr revenue\nYour cost: \$1,000/yr per 10 tenants\nNet profit: \$3,500/year'),
      ('Growing Agency', '50 clients', '\$19,000', 'Average \$50/client/mo = \$30,000/yr revenue\nYour cost: \$5,000/yr for 50 tenants\nNet profit: \$19,000/year'),
      ('Large Agency', '200 clients', '\$100,000+', 'Average \$75/client/mo = \$180,000/yr revenue\nYour cost: \$20,000/yr for 200 tenants\nNet profit: \$100,000+/year'),
    ];

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: isWide ? 80 : 24,
        vertical: 80,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            theme.colorScheme.primary.withAlpha(15),
            theme.colorScheme.tertiary.withAlpha(15),
          ],
        ),
      ),
      child: Column(
        children: [
          Text(
            'Revenue Potential',
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Text(
            'Real numbers based on typical agency pricing',
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.onSurface.withAlpha(180),
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 48),
          if (isWide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: examples.map((e) => Expanded(child: _buildRoiCard(context, e.$1, e.$2, e.$3, e.$4))).toList(),
            )
          else
            Column(
              children: examples.map((e) => Padding(
                padding: const EdgeInsets.only(bottom: 24),
                child: _buildRoiCard(context, e.$1, e.$2, e.$3, e.$4),
              )).toList(),
            ),
        ],
      ),
    );
  }

  Widget _buildRoiCard(BuildContext context, String title, String clients, String profit, String breakdown) {
    final theme = Theme.of(context);

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: theme.colorScheme.outline.withAlpha(50),
        ),
      ),
      child: Column(
        children: [
          Text(
            title,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            clients,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface.withAlpha(150),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            profit,
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: Colors.green.shade600,
            ),
          ),
          Text(
            'annual profit',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurface.withAlpha(150),
            ),
          ),
          const SizedBox(height: 16),
          const Divider(),
          const SizedBox(height: 12),
          Text(
            breakdown,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurface.withAlpha(180),
              height: 1.6,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildCtaSection(BuildContext context) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 800;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: isWide ? 80 : 24,
        vertical: 80,
      ),
      color: theme.colorScheme.primary,
      child: Column(
        children: [
          Text(
            'Ready to Grow Your Business?',
            style: theme.textTheme.headlineMedium?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Container(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Text(
              'Start offering enterprise WAF protection to your clients today. No minimums, no commitments.',
              style: theme.textTheme.titleMedium?.copyWith(
                color: Colors.white.withAlpha(230),
              ),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 32),
          Wrap(
            spacing: 16,
            runSpacing: 16,
            alignment: WrapAlignment.center,
            children: [
              ElevatedButton(
                onPressed: () => context.go('/pricing'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: theme.colorScheme.primary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 32,
                    vertical: 20,
                  ),
                ),
                child: const Text(
                  'View Pricing',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
              OutlinedButton(
                onPressed: () => context.go('/contact'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white, width: 2),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 32,
                    vertical: 20,
                  ),
                ),
                child: const Text(
                  'Contact Sales',
                  style: TextStyle(fontSize: 18),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Simple currency formatter for profit calculator
class _CurrencyFormatter {
  String format(int cents) {
    final dollars = cents;
    if (dollars >= 1000000) {
      return '\$${(dollars / 1000000).toStringAsFixed(1)}M';
    } else if (dollars >= 1000) {
      return '\$${(dollars / 1000).toStringAsFixed(0)}K';
    }
    return '\$$dollars';
  }
}
