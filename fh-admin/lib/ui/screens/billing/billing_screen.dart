import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../providers/auth_provider.dart';
import '../../../providers/billing_provider.dart';
import '../../../providers/license_provider.dart';
import '../../theme/app_theme.dart';

class BillingScreen extends ConsumerStatefulWidget {
  const BillingScreen({super.key});

  @override
  ConsumerState<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends ConsumerState<BillingScreen>
    with SingleTickerProviderStateMixin {
  TabController? _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final authState = ref.read(authProvider);
      final licenseState = ref.read(licenseProvider);
      if (authState.isSuperAdmin && licenseState.isAgencyTier) {
        ref.read(billingProvider.notifier).loadAll();
      }
    });
  }

  @override
  void dispose() {
    _tabController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final licenseState = ref.watch(licenseProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Check if user is super-admin
    if (!authState.isSuperAdmin) {
      return _buildAccessDenied(
        isDark,
        'Access Denied',
        'Billing features are only available to super-admins.',
      );
    }

    // Check if Agency tier
    if (!licenseState.isAgencyTier) {
      return _buildUpgradePrompt(isDark);
    }

    return _buildBillingView(isDark);
  }

  Widget _buildAccessDenied(bool isDark, String title, String message) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.lock_outline,
              size: 64,
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUpgradePrompt(bool isDark) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: AppTheme.primary.withAlpha(25),
                borderRadius: BorderRadius.circular(40),
              ),
              child: const Icon(
                Icons.receipt_long,
                size: 40,
                color: AppTheme.primary,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'Billing Features',
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 12),
            Text(
              'Billing features require Agency license tier.\n'
              'Upgrade to manage tenant billing and generate invoices.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  ),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: () {
                // Navigate to settings to upgrade license
                context.go('/settings');
              },
              icon: const Icon(Icons.upgrade),
              label: const Text('Upgrade to Agency'),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBillingView(bool isDark) {
    final billingState = ref.watch(billingProvider);

    return Column(
      children: [
        // Tab bar header
        Container(
          color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
          child: TabBar(
            controller: _tabController,
            tabs: const [
              Tab(text: 'Overview', icon: Icon(Icons.dashboard)),
              Tab(text: 'Tenants', icon: Icon(Icons.business)),
              Tab(text: 'Settings', icon: Icon(Icons.settings)),
            ],
            labelColor: AppTheme.primary,
            unselectedLabelColor:
                isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            indicatorColor: AppTheme.primary,
          ),
        ),
        // Tab content
        Expanded(
          child: billingState.isLoading
              ? const Center(child: CircularProgressIndicator())
              : billingState.error != null
                  ? _buildError(billingState.error!, isDark)
                  : TabBarView(
                      controller: _tabController,
                      children: [
                        _buildOverviewTab(billingState, isDark),
                        _buildTenantsTab(billingState, isDark),
                        _buildSettingsTab(billingState, isDark),
                      ],
                    ),
        ),
      ],
    );
  }

  Widget _buildError(String error, bool isDark) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.error_outline,
            size: 48,
            color: AppTheme.error,
          ),
          const SizedBox(height: 16),
          Text(
            'Error loading billing data',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            error,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: () => ref.read(billingProvider.notifier).loadAll(),
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // OVERVIEW TAB
  // ============================================================

  Widget _buildOverviewTab(BillingState state, bool isDark) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header with export buttons
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Billing Overview',
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Current billing period summary',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: isDark
                                ? AppTheme.darkTextSecondary
                                : AppTheme.lightTextSecondary,
                          ),
                    ),
                  ],
                ),
              ),
              // Export buttons
              PopupMenuButton<String>(
                onSelected: (format) => _exportBilling(format),
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: 'csv',
                    child: ListTile(
                      leading: Icon(Icons.table_chart),
                      title: Text('Export CSV'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'json',
                    child: ListTile(
                      leading: Icon(Icons.code),
                      title: Text('Export JSON'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ],
                child: OutlinedButton.icon(
                  onPressed: null,
                  icon: const Icon(Icons.download),
                  label: const Text('Export'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Summary cards
          Row(
            children: [
              Expanded(
                child: _buildSummaryCard(
                  title: 'Total Revenue',
                  value: state.formattedTotalRevenue,
                  subtitle: 'This billing period',
                  icon: Icons.attach_money,
                  color: AppTheme.success,
                  isDark: isDark,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildSummaryCard(
                  title: 'Active Tenants',
                  value: state.tenantCount.toString(),
                  subtitle: 'Billable tenants',
                  icon: Icons.business,
                  color: AppTheme.primary,
                  isDark: isDark,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildSummaryCard(
                  title: 'Average Bill',
                  value: state.formattedAverageBill,
                  subtitle: 'Per tenant',
                  icon: Icons.trending_up,
                  color: AppTheme.warning,
                  isDark: isDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Actions row
          Row(
            children: [
              ElevatedButton.icon(
                onPressed: () => _recalculateBilling(),
                icon: const Icon(Icons.calculate),
                label: const Text('Recalculate Bills'),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: () => _archiveMonth(),
                icon: const Icon(Icons.archive),
                label: const Text('Archive Month'),
              ),
            ],
          ),
          const SizedBox(height: 32),

          // Billing history
          Text(
            'Billing History',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 16),
          if (state.history.isEmpty)
            _buildEmptyHistory(isDark)
          else
            _buildHistoryTable(state, isDark),
        ],
      ),
    );
  }

  Widget _buildSummaryCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color color,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: color.withAlpha(25),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, color: color, size: 20),
              ),
              const Spacer(),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            value,
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 4),
          Text(
            title,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
          ),
          Text(
            subtitle,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyHistory(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
        ),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.history,
              size: 48,
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
            const SizedBox(height: 16),
            Text(
              'No billing history yet',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'Archive the current month to create billing history.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHistoryTable(BillingState state, bool isDark) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
        ),
      ),
      child: DataTable(
        columns: const [
          DataColumn(label: Text('Period')),
          DataColumn(label: Text('Tenants'), numeric: true),
          DataColumn(label: Text('Revenue'), numeric: true),
          DataColumn(label: Text('Actions')),
        ],
        rows: state.history.map((month) {
          return DataRow(
            cells: [
              DataCell(Text(month.period)),
              DataCell(Text(month.tenantCount.toString())),
              DataCell(Text(month.formattedRevenue)),
              DataCell(
                IconButton(
                  icon: const Icon(Icons.download, size: 20),
                  onPressed: () => _exportBilling('csv', period: month.period),
                  tooltip: 'Export',
                ),
              ),
            ],
          );
        }).toList(),
      ),
    );
  }

  // ============================================================
  // TENANTS TAB
  // ============================================================

  Widget _buildTenantsTab(BillingState state, bool isDark) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Tenant Bills',
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 4),
          Text(
            'Monthly billing breakdown for each tenant',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
          ),
          const SizedBox(height: 24),
          if (state.tenants.isEmpty)
            _buildEmptyTenants(isDark)
          else
            _buildTenantsTable(state, isDark),
        ],
      ),
    );
  }

  Widget _buildEmptyTenants(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
        ),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.people_outline,
              size: 48,
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
            const SizedBox(height: 16),
            Text(
              'No billable tenants',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'Create tenants and assign quota presets to start billing.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTenantsTable(BillingState state, bool isDark) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columns: const [
            DataColumn(label: Text('Tenant')),
            DataColumn(label: Text('Preset')),
            DataColumn(label: Text('Base'), numeric: true),
            DataColumn(label: Text('BW Overage'), numeric: true),
            DataColumn(label: Text('RPS Overage'), numeric: true),
            DataColumn(label: Text('Total'), numeric: true),
          ],
          rows: state.tenants.map((tenant) {
            return DataRow(
              cells: [
                DataCell(Text(tenant.tenantId)),
                DataCell(
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withAlpha(25),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      tenant.presetName,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
                DataCell(Text(tenant.formattedPresetPrice)),
                DataCell(Text(
                  tenant.bandwidthOverageCharge > 0
                      ? tenant.formattedBandwidthOverage
                      : '-',
                )),
                DataCell(Text(
                  tenant.rpsOverageCharge > 0 ? tenant.formattedRpsOverage : '-',
                )),
                DataCell(
                  Text(
                    tenant.formattedTotal,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }

  // ============================================================
  // SETTINGS TAB
  // ============================================================

  Widget _buildSettingsTab(BillingState state, bool isDark) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Billing Settings',
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 4),
          Text(
            'Configure pricing and billing options',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
          ),
          const SizedBox(height: 24),

          // Preset pricing card
          _buildPresetPricingCard(state, isDark),
          const SizedBox(height: 24),

          // Overage settings card
          _buildOverageSettingsCard(state, isDark),
        ],
      ),
    );
  }

  Widget _buildPresetPricingCard(BillingState state, bool isDark) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.attach_money, size: 24),
              const SizedBox(width: 12),
              Text(
                'Preset Pricing',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const Spacer(),
              if (state.presetsDirty)
                ElevatedButton(
                  onPressed: () => _savePresets(),
                  child: const Text('Save'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Set monthly pricing for each quota preset level',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
          ),
          const SizedBox(height: 20),
          // Preset price inputs
          ...['1', '2', '3', '4'].map((level) {
            final preset = state.presets[level];
            if (preset == null) return const SizedBox.shrink();
            return _buildPresetPriceRow(level, preset, isDark);
          }),
        ],
      ),
    );
  }

  Widget _buildPresetPriceRow(String level, BillingPreset preset, bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: 120,
            child: Text(
              'Level $level (${preset.name})',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          const SizedBox(width: 16),
          SizedBox(
            width: 120,
            child: TextFormField(
              initialValue: (preset.price / 100).toStringAsFixed(2),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                prefixText: '\$ ',
                hintText: '0.00',
              ),
              onChanged: (value) {
                final price = (double.tryParse(value) ?? 0) * 100;
                ref.read(billingProvider.notifier).updatePresetPrice(level, price.round());
              },
            ),
          ),
          const SizedBox(width: 12),
          Text(
            '/ month',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
          ),
        ],
      ),
    );
  }

  Widget _buildOverageSettingsCard(BillingState state, bool isDark) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.data_usage, size: 24),
              const SizedBox(width: 12),
              Text(
                'Overage Charges',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const Spacer(),
              if (state.configDirty)
                ElevatedButton(
                  onPressed: () => _saveConfig(),
                  child: const Text('Save'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Charge for usage exceeding quota limits',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
          ),
          const SizedBox(height: 20),

          // Bandwidth overage
          _buildOverageRow(
            title: 'Bandwidth overage',
            enabled: state.config.bandwidthOverageEnabled,
            pricePerUnit: state.config.bandwidthOveragePricePerGb,
            unit: 'per GB',
            onEnabledChanged: (enabled) {
              ref.read(billingProvider.notifier).updateConfig(
                    state.config.copyWith(bandwidthOverageEnabled: enabled),
                  );
            },
            onPriceChanged: (price) {
              ref.read(billingProvider.notifier).updateConfig(
                    state.config.copyWith(bandwidthOveragePricePerGb: price),
                  );
            },
            isDark: isDark,
          ),
          const SizedBox(height: 16),

          // RPS overage
          _buildOverageRow(
            title: 'RPS overage',
            enabled: state.config.rpsOverageEnabled,
            pricePerUnit: state.config.rpsOveragePricePer100Rps,
            unit: 'per 100 RPS',
            onEnabledChanged: (enabled) {
              ref.read(billingProvider.notifier).updateConfig(
                    state.config.copyWith(rpsOverageEnabled: enabled),
                  );
            },
            onPriceChanged: (price) {
              ref.read(billingProvider.notifier).updateConfig(
                    state.config.copyWith(rpsOveragePricePer100Rps: price),
                  );
            },
            isDark: isDark,
          ),
        ],
      ),
    );
  }

  Widget _buildOverageRow({
    required String title,
    required bool enabled,
    required int pricePerUnit,
    required String unit,
    required ValueChanged<bool> onEnabledChanged,
    required ValueChanged<int> onPriceChanged,
    required bool isDark,
  }) {
    return Row(
      children: [
        Checkbox(
          value: enabled,
          onChanged: (value) => onEnabledChanged(value ?? false),
        ),
        const SizedBox(width: 8),
        Text(title),
        const SizedBox(width: 16),
        SizedBox(
          width: 100,
          child: TextFormField(
            enabled: enabled,
            initialValue: (pricePerUnit / 100).toStringAsFixed(2),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              prefixText: '\$ ',
              hintText: '0.00',
            ),
            onChanged: (value) {
              final price = (double.tryParse(value) ?? 0) * 100;
              onPriceChanged(price.round());
            },
          ),
        ),
        const SizedBox(width: 8),
        Text(
          unit,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
        ),
      ],
    );
  }

  // ============================================================
  // ACTIONS
  // ============================================================

  Future<void> _exportBilling(String format, {String period = 'current'}) async {
    try {
      if (format == 'csv') {
        final csv = await ref.read(billingProvider.notifier).exportCsv(period: period);
        await Clipboard.setData(ClipboardData(text: csv));
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('CSV data copied to clipboard')),
          );
        }
      } else {
        final json = await ref.read(billingProvider.notifier).exportJson(period: period);
        await Clipboard.setData(ClipboardData(text: json.toString()));
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('JSON data copied to clipboard')),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: $e')),
        );
      }
    }
  }

  Future<void> _recalculateBilling() async {
    await ref.read(billingProvider.notifier).recalculate();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Billing recalculated')),
      );
    }
  }

  Future<void> _archiveMonth() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Archive Current Month'),
        content: const Text(
          'This will create a snapshot of the current billing period. '
          'Continue?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Archive'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await ref.read(billingProvider.notifier).archiveMonth();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Month archived')),
        );
      }
    }
  }

  Future<void> _savePresets() async {
    await ref.read(billingProvider.notifier).savePresets();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Preset pricing saved')),
      );
    }
  }

  Future<void> _saveConfig() async {
    await ref.read(billingProvider.notifier).saveConfig();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Billing settings saved')),
      );
    }
  }
}
