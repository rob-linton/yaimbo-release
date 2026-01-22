import 'dart:async';
import 'dart:convert';
// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../providers/auth_provider.dart';
import '../../../providers/billing_provider.dart';
import '../../../providers/config_provider.dart';
import '../../../providers/license_provider.dart';
import '../../theme/app_theme.dart';
import 'invoice_dialog.dart';

class BillingScreen extends ConsumerStatefulWidget {
  const BillingScreen({super.key});

  @override
  ConsumerState<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends ConsumerState<BillingScreen>
    with SingleTickerProviderStateMixin {
  TabController? _tabController;

  // Search and filter state for Tenants tab
  String? _selectedTenantId; // null = all tenants
  String? _presetFilter; // null = all presets
  bool _showOveragesOnly = false;

  // Sort state for Tenants tab
  String _sortColumn = 'tenantId';
  bool _sortAscending = true;

  // Auto-refresh state
  bool _autoRefreshEnabled = false;
  Timer? _refreshTimer;

  // Expanded rows state for Tenants tab
  final Set<String> _expandedTenants = {};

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
    _refreshTimer?.cancel();
    super.dispose();
  }

  void _toggleAutoRefresh(bool enabled) {
    setState(() {
      _autoRefreshEnabled = enabled;
      if (enabled) {
        // Refresh immediately, then every 60 seconds
        ref.read(billingProvider.notifier).loadAll();
        _refreshTimer = Timer.periodic(const Duration(seconds: 60), (_) {
          if (mounted) {
            ref.read(billingProvider.notifier).loadAll();
          }
        });
      } else {
        _refreshTimer?.cancel();
        _refreshTimer = null;
      }
    });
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
    // Calculate month-over-month deltas from history
    double? revenueDelta;
    double? tenantDelta;
    double? avgBillDelta;
    if (state.history.isNotEmpty) {
      // Get most recent archived month
      final sortedHistory = List<ArchivedMonth>.from(state.history)
        ..sort((a, b) {
          final aDate = DateTime(a.year, a.month);
          final bDate = DateTime(b.year, b.month);
          return bDate.compareTo(aDate); // Descending (most recent first)
        });
      final prevMonth = sortedHistory.first;

      // Calculate revenue delta
      if (prevMonth.totalRevenue > 0) {
        revenueDelta = ((state.totalRevenue - prevMonth.totalRevenue) /
            prevMonth.totalRevenue * 100);
      }

      // Calculate tenant count delta
      if (prevMonth.tenantCount > 0) {
        tenantDelta = ((state.tenantCount - prevMonth.tenantCount) /
            prevMonth.tenantCount * 100);
      }

      // Calculate average bill delta
      final prevAvgBill = prevMonth.tenantCount > 0
          ? prevMonth.totalRevenue / prevMonth.tenantCount
          : 0.0;
      final currAvgBill = state.tenantCount > 0
          ? state.totalRevenue / state.tenantCount
          : 0.0;
      if (prevAvgBill > 0) {
        avgBillDelta = ((currAvgBill - prevAvgBill) / prevAvgBill * 100);
      }
    }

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
              // Auto-refresh toggle
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _autoRefreshEnabled ? Icons.sync : Icons.sync_disabled,
                    size: 18,
                    color: _autoRefreshEnabled
                        ? AppTheme.success
                        : (isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Auto-refresh',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: isDark
                              ? AppTheme.darkTextSecondary
                              : AppTheme.lightTextSecondary,
                        ),
                  ),
                  Switch(
                    value: _autoRefreshEnabled,
                    onChanged: _toggleAutoRefresh,
                    activeTrackColor: AppTheme.success.withValues(alpha: 0.5),
                    activeThumbColor: AppTheme.success,
                  ),
                ],
              ),
              const SizedBox(width: 8),
              // Refresh button
              IconButton(
                onPressed: () => _recalculateBilling(),
                icon: const Icon(Icons.refresh),
                tooltip: 'Recalculate Bills',
              ),
              const SizedBox(width: 8),
              // Export button with date range dialog
              OutlinedButton.icon(
                onPressed: () => _showExportDialog(isDark),
                icon: const Icon(Icons.download),
                label: const Text('Export'),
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
                  deltaPercent: revenueDelta,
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
                  deltaPercent: tenantDelta,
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
                  deltaPercent: avgBillDelta,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Revenue trend chart (full width)
          if (state.history.isNotEmpty) ...[
            _buildRevenueTrendChart(state, isDark),
            const SizedBox(height: 24),
          ],

          // Charts row
          if (state.tenants.isNotEmpty) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _buildRevenueBreakdownChart(state, isDark),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _buildTenantDistributionChart(state, isDark),
                ),
              ],
            ),
            const SizedBox(height: 24),

            // Fixed-height cards row (Top 5 Tenants + Usage Summary)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _buildTopTenantsCard(state, isDark),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _buildUsageSummaryCard(state, isDark),
                ),
              ],
            ),
            const SizedBox(height: 24),
          ],

          // Growing cards row (Overage Alerts + Billing History)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _buildOverageAlertsCard(state, isDark),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildHistoryCard(state, isDark),
              ),
            ],
          ),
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
    double? deltaPercent, // Optional month-over-month change
    bool deltaPositiveIsGood = true, // Green for positive, red for negative
  }) {
    // Determine delta display
    Widget? deltaWidget;
    if (deltaPercent != null) {
      final isPositive = deltaPercent >= 0;
      final deltaColor = (isPositive == deltaPositiveIsGood)
          ? AppTheme.success
          : AppTheme.error;
      final deltaIcon = isPositive ? Icons.arrow_upward : Icons.arrow_downward;
      final deltaText = '${isPositive ? '+' : ''}${deltaPercent.toStringAsFixed(0)}%';

      deltaWidget = Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: deltaColor.withAlpha(20),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(deltaIcon, size: 12, color: deltaColor),
            const SizedBox(width: 2),
            Text(
              deltaText,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: deltaColor,
              ),
            ),
          ],
        ),
      );
    }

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
              if (deltaWidget != null) deltaWidget,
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

  /// Revenue breakdown pie chart: Base vs BW Overage vs RPS Overage
  Widget _buildRevenueBreakdownChart(BillingState state, bool isDark) {
    // Calculate totals
    int totalBase = 0;
    int totalBwOverage = 0;
    int totalRpsOverage = 0;

    for (final tenant in state.tenants) {
      totalBase += tenant.presetPrice;
      totalBwOverage += tenant.bandwidthOverageCharge;
      totalRpsOverage += tenant.rpsOverageCharge;
    }

    final total = totalBase + totalBwOverage + totalRpsOverage;
    if (total == 0) {
      return _buildEmptyChartCard('Revenue Breakdown', 'No revenue data', isDark);
    }

    final basePercent = (totalBase / total * 100).round();
    final bwPercent = (totalBwOverage / total * 100).round();
    final rpsPercent = (totalRpsOverage / total * 100).round();

    final sections = <PieChartSectionData>[];
    final legendItems = <_LegendItem>[];

    if (totalBase > 0) {
      sections.add(PieChartSectionData(
        value: totalBase.toDouble(),
        title: '$basePercent%',
        color: AppTheme.primary,
        radius: 60,
        titleStyle: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: Colors.white,
        ),
      ));
      legendItems.add(_LegendItem(
        color: AppTheme.primary,
        label: 'Base Price',
        value: '\$${(totalBase / 100).toStringAsFixed(0)}',
      ));
    }

    if (totalBwOverage > 0) {
      sections.add(PieChartSectionData(
        value: totalBwOverage.toDouble(),
        title: '$bwPercent%',
        color: Colors.orange,
        radius: 60,
        titleStyle: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: Colors.white,
        ),
      ));
      legendItems.add(_LegendItem(
        color: Colors.orange,
        label: 'BW Overage',
        value: '\$${(totalBwOverage / 100).toStringAsFixed(0)}',
      ));
    }

    if (totalRpsOverage > 0) {
      sections.add(PieChartSectionData(
        value: totalRpsOverage.toDouble(),
        title: '$rpsPercent%',
        color: Colors.red,
        radius: 60,
        titleStyle: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: Colors.white,
        ),
      ));
      legendItems.add(_LegendItem(
        color: Colors.red,
        label: 'RPS Overage',
        value: '\$${(totalRpsOverage / 100).toStringAsFixed(0)}',
      ));
    }

    return _buildChartCard(
      title: 'Revenue Breakdown',
      isDark: isDark,
      chart: PieChart(
        PieChartData(
          sections: sections,
          centerSpaceRadius: 40,
          sectionsSpace: 2,
        ),
      ),
      legend: legendItems,
    );
  }

  /// Tenant distribution pie chart by preset level
  Widget _buildTenantDistributionChart(BillingState state, bool isDark) {
    // Count tenants per preset
    final presetCounts = <String, int>{};
    for (final tenant in state.tenants) {
      presetCounts[tenant.presetName] = (presetCounts[tenant.presetName] ?? 0) + 1;
    }

    if (presetCounts.isEmpty) {
      return _buildEmptyChartCard('Tenant Distribution', 'No tenant data', isDark);
    }

    // Preset colors
    final presetColors = {
      'Starter': Colors.grey,
      'Growth': Colors.blue,
      'Business': Colors.purple,
      'Unlimited': Colors.green,
    };

    final sections = <PieChartSectionData>[];
    final legendItems = <_LegendItem>[];
    final total = state.tenants.length;

    var colorIndex = 0;
    final defaultColors = [
      Colors.teal,
      Colors.indigo,
      Colors.pink,
      Colors.amber,
    ];

    for (final entry in presetCounts.entries) {
      final percent = (entry.value / total * 100).round();
      final color = presetColors[entry.key] ?? defaultColors[colorIndex++ % defaultColors.length];

      sections.add(PieChartSectionData(
        value: entry.value.toDouble(),
        title: '$percent%',
        color: color,
        radius: 60,
        titleStyle: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: Colors.white,
        ),
      ));

      legendItems.add(_LegendItem(
        color: color,
        label: entry.key,
        value: '${entry.value} tenant${entry.value == 1 ? '' : 's'}',
      ));
    }

    return _buildChartCard(
      title: 'Tenant Distribution',
      isDark: isDark,
      chart: PieChart(
        PieChartData(
          sections: sections,
          centerSpaceRadius: 40,
          sectionsSpace: 2,
        ),
      ),
      legend: legendItems,
    );
  }

  Widget _buildChartCard({
    required String title,
    required bool isDark,
    required Widget chart,
    required List<_LegendItem> legend,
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
          Text(
            title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 180,
            child: Row(
              children: [
                Expanded(child: chart),
                const SizedBox(width: 16),
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: legend.map((item) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: item.color,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          item.label,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          item.value,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                        ),
                      ],
                    ),
                  )).toList(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyChartCard(String title, String message, bool isDark) {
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
          Text(
            title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 180,
            child: Center(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                    ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Revenue trend line chart showing monthly revenue over time
  Widget _buildRevenueTrendChart(BillingState state, bool isDark) {
    // Combine history with current month data
    final dataPoints = <_RevenueTrendPoint>[];

    // Add historical months (sorted by date ascending)
    final sortedHistory = List<ArchivedMonth>.from(state.history)
      ..sort((a, b) {
        final aDate = DateTime(a.year, a.month);
        final bDate = DateTime(b.year, b.month);
        return aDate.compareTo(bDate);
      });

    // Take last 12 months of history
    final recentHistory = sortedHistory.length > 12
        ? sortedHistory.sublist(sortedHistory.length - 12)
        : sortedHistory;

    for (final month in recentHistory) {
      dataPoints.add(_RevenueTrendPoint(
        year: month.year,
        month: month.month,
        revenue: month.totalRevenue,
        tenantCount: month.tenantCount,
      ));
    }

    // Add current month if we have tenant data
    if (state.tenants.isNotEmpty) {
      final now = DateTime.now();
      // Check if current month isn't already in history
      final hasCurrentMonth = dataPoints.any(
        (p) => p.year == now.year && p.month == now.month,
      );
      if (!hasCurrentMonth) {
        dataPoints.add(_RevenueTrendPoint(
          year: now.year,
          month: now.month,
          revenue: state.totalRevenue,
          tenantCount: state.tenantCount,
          isCurrent: true,
        ));
      }
    }

    if (dataPoints.isEmpty) {
      return _buildEmptyChartCard('Revenue Trend', 'No historical data', isDark);
    }

    // Calculate min/max for Y axis
    final revenues = dataPoints.map((p) => p.revenue).toList();
    final maxRevenue = revenues.reduce((a, b) => a > b ? a : b);
    final minRevenue = revenues.reduce((a, b) => a < b ? a : b);

    // Add padding to Y axis
    final yMax = maxRevenue * 1.1;
    final yMin = minRevenue > 0 ? minRevenue * 0.9 : 0;

    // Ensure interval is never zero (when all values are the same)
    final yInterval = (yMax - yMin) > 0 ? (yMax - yMin) / 4 : (yMax > 0 ? yMax / 4 : 1.0);

    // Build line chart spots
    final spots = <FlSpot>[];
    for (var i = 0; i < dataPoints.length; i++) {
      spots.add(FlSpot(i.toDouble(), dataPoints[i].revenue.toDouble()));
    }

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
              Text(
                'Revenue Trend',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const Spacer(),
              Text(
                'Last ${dataPoints.length} months',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          SizedBox(
            height: 200,
            child: LineChart(
              LineChartData(
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  horizontalInterval: yInterval,
                  getDrawingHorizontalLine: (value) => FlLine(
                    color: isDark
                        ? AppTheme.darkBorder.withAlpha(100)
                        : AppTheme.lightBorder.withAlpha(100),
                    strokeWidth: 1,
                  ),
                ),
                titlesData: FlTitlesData(
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 60,
                      interval: yInterval,
                      getTitlesWidget: (value, meta) {
                        return Text(
                          '\$${(value / 100).toStringAsFixed(0)}',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: isDark
                                    ? AppTheme.darkTextSecondary
                                    : AppTheme.lightTextSecondary,
                              ),
                        );
                      },
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 30,
                      interval: 1,
                      getTitlesWidget: (value, meta) {
                        final index = value.toInt();
                        if (index < 0 || index >= dataPoints.length) {
                          return const SizedBox.shrink();
                        }
                        final point = dataPoints[index];
                        final monthNames = [
                          'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
                          'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
                        ];
                        return Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            monthNames[point.month - 1],
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: isDark
                                      ? AppTheme.darkTextSecondary
                                      : AppTheme.lightTextSecondary,
                                ),
                          ),
                        );
                      },
                    ),
                  ),
                  topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                ),
                borderData: FlBorderData(show: false),
                minX: 0,
                maxX: (dataPoints.length - 1).toDouble(),
                minY: yMin.toDouble(),
                maxY: yMax.toDouble(),
                lineBarsData: [
                  LineChartBarData(
                    spots: spots,
                    isCurved: true,
                    curveSmoothness: 0.3,
                    color: AppTheme.success,
                    barWidth: 3,
                    isStrokeCapRound: true,
                    dotData: FlDotData(
                      show: true,
                      getDotPainter: (spot, percent, bar, index) {
                        final isCurrent = index == dataPoints.length - 1 &&
                            dataPoints[index].isCurrent;
                        return FlDotCirclePainter(
                          radius: isCurrent ? 6 : 4,
                          color: isCurrent ? AppTheme.primary : AppTheme.success,
                          strokeWidth: 2,
                          strokeColor: Colors.white,
                        );
                      },
                    ),
                    belowBarData: BarAreaData(
                      show: true,
                      color: AppTheme.success.withAlpha(30),
                    ),
                  ),
                ],
                lineTouchData: LineTouchData(
                  touchTooltipData: LineTouchTooltipData(
                    getTooltipColor: (_) => isDark
                        ? AppTheme.darkSurface
                        : AppTheme.lightSurface,
                    tooltipBorder: BorderSide(
                      color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
                    ),
                    getTooltipItems: (touchedSpots) {
                      return touchedSpots.map((spot) {
                        final index = spot.spotIndex;
                        if (index < 0 || index >= dataPoints.length) {
                          return null;
                        }
                        final point = dataPoints[index];
                        final monthNames = [
                          'January', 'February', 'March', 'April', 'May', 'June',
                          'July', 'August', 'September', 'October', 'November', 'December'
                        ];
                        return LineTooltipItem(
                          '${monthNames[point.month - 1]} ${point.year}\n'
                          '\$${(point.revenue / 100).toStringAsFixed(2)}\n'
                          '${point.tenantCount} tenant${point.tenantCount == 1 ? '' : 's'}'
                          '${point.isCurrent ? ' (current)' : ''}',
                          TextStyle(
                            color: isDark ? Colors.white : Colors.black87,
                            fontWeight: FontWeight.w500,
                          ),
                        );
                      }).toList();
                    },
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Top 5 highest-billing tenants card
  Widget _buildTopTenantsCard(BillingState state, bool isDark) {
    // Sort tenants by total charge descending and take top 5
    final sortedTenants = List<TenantBilling>.from(state.tenants)
      ..sort((a, b) => b.totalCharge.compareTo(a.totalCharge));
    final topTenants = sortedTenants.take(5).toList();

    return Container(
      height: 340,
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
                  color: AppTheme.success.withAlpha(25),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.emoji_events, color: AppTheme.success, size: 20),
              ),
              const SizedBox(width: 12),
              Text(
                'Top 5 Tenants',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          // Always show 5 rows (with placeholders if needed)
          ...List.generate(5, (index) {
            final hasTenant = index < topTenants.length;
            final tenant = hasTenant ? topTenants[index] : null;
            final isFirst = index == 0 && hasTenant;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: isFirst
                          ? Colors.amber
                          : (hasTenant ? Colors.grey.withAlpha(50) : Colors.grey.withAlpha(20)),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: Text(
                        '${index + 1}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: isFirst
                              ? Colors.white
                              : (hasTenant ? null : Colors.grey.withAlpha(100)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          hasTenant ? tenant!.tenantId : '—',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w500,
                                color: hasTenant
                                    ? null
                                    : (isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary),
                              ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          hasTenant ? tenant!.presetName : '',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                              ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    hasTenant ? tenant!.formattedTotal : '',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: AppTheme.success,
                        ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  /// Usage summary card - aggregate stats across all tenants
  Widget _buildUsageSummaryCard(BillingState state, bool isDark) {
    // Calculate aggregate stats
    int totalBandwidthUsed = 0;
    int peakRps = 0;

    for (final tenant in state.tenants) {
      totalBandwidthUsed += tenant.bandwidthUsedGb;
      if (tenant.peakRps > peakRps) peakRps = tenant.peakRps;
    }

    return Container(
      height: 340,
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
          // Header
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withAlpha(25),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.analytics, color: AppTheme.primary, size: 20),
              ),
              const SizedBox(width: 12),
              Text(
                'Usage Summary',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          // Bandwidth section - running total
          _buildStatSection(
            icon: Icons.cloud_download,
            iconColor: AppTheme.info,
            label: 'BANDWIDTH THIS MONTH',
            value: _formatBandwidth(totalBandwidthUsed),
            subtitle: 'total used across all tenants',
            isDark: isDark,
          ),
          const SizedBox(height: 24),
          // RPS section - peak value
          _buildStatSection(
            icon: Icons.speed,
            iconColor: AppTheme.warning,
            label: 'PEAK RPS THIS MONTH',
            value: _formatNumber(peakRps),
            subtitle: 'highest requests per second',
            isDark: isDark,
          ),
          const Spacer(),
          // Footer
          Text(
            state.tenants.isEmpty
                ? 'No tenant data'
                : '${state.tenants.length} tenant${state.tenants.length == 1 ? '' : 's'} tracked',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
          ),
        ],
      ),
    );
  }

  /// Build a stat section with icon, label, large value, and subtitle
  Widget _buildStatSection({
    required IconData icon,
    required Color iconColor,
    required String label,
    required String value,
    required String subtitle,
    required bool isDark,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: iconColor.withAlpha(20),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, color: iconColor, size: 24),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0.5,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                value,
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : Colors.black87,
                    ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                    ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Format bandwidth value with appropriate unit
  String _formatBandwidth(int gb) {
    if (gb >= 1000) {
      return '${(gb / 1000).toStringAsFixed(1)} TB';
    }
    return '$gb GB';
  }

  /// Format number with K/M suffix for large values
  String _formatNumber(int value) {
    if (value >= 1000000) {
      return '${(value / 1000000).toStringAsFixed(1)}M';
    } else if (value >= 1000) {
      return '${(value / 1000).toStringAsFixed(1)}K';
    }
    return value.toString();
  }

  /// Overage alerts card - tenants approaching or exceeding limits
  Widget _buildOverageAlertsCard(BillingState state, bool isDark) {
    // Find tenants with overages or approaching limits (>80%)
    final alerts = <_OverageAlert>[];

    for (final tenant in state.tenants) {
      // Check bandwidth
      if (tenant.bandwidthLimitGb > 0) {
        final bwPercent = tenant.bandwidthUsedGb / tenant.bandwidthLimitGb * 100;
        if (bwPercent >= 80) {
          alerts.add(_OverageAlert(
            tenantId: tenant.tenantId,
            resource: 'Bandwidth',
            percent: bwPercent,
            isOverage: tenant.bandwidthOverageGb > 0,
          ));
        }
      }

      // Check RPS
      if (tenant.rpsLimit > 0) {
        final rpsPercent = tenant.peakRps / tenant.rpsLimit * 100;
        if (rpsPercent >= 80) {
          alerts.add(_OverageAlert(
            tenantId: tenant.tenantId,
            resource: 'RPS',
            percent: rpsPercent,
            isOverage: tenant.rpsOverage > 0,
          ));
        }
      }
    }

    // Sort by percent descending (highest usage first)
    alerts.sort((a, b) => b.percent.compareTo(a.percent));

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
                  color: (alerts.any((a) => a.isOverage) ? Colors.red : Colors.orange).withAlpha(25),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  alerts.any((a) => a.isOverage) ? Icons.warning : Icons.warning_amber,
                  color: alerts.any((a) => a.isOverage) ? Colors.red : Colors.orange,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                'Overage Alerts',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const Spacer(),
              if (alerts.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: (alerts.any((a) => a.isOverage) ? Colors.red : Colors.orange).withAlpha(25),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${alerts.length}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: alerts.any((a) => a.isOverage) ? Colors.red : Colors.orange,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (alerts.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Icon(
                      Icons.check_circle_outline,
                      size: 32,
                      color: AppTheme.success,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'All tenants within limits',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                          ),
                    ),
                  ],
                ),
              ),
            )
          else
            ...alerts.take(5).map((alert) {
              final color = alert.isOverage ? Colors.red : Colors.orange;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Icon(
                      alert.isOverage ? Icons.error : Icons.warning_amber,
                      size: 18,
                      color: color,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        alert.tenantId,
                        style: Theme.of(context).textTheme.bodyMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: color.withAlpha(25),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        alert.resource,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w500,
                          color: color,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${alert.percent.toStringAsFixed(0)}%',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: color,
                          ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  /// Billing history card with header (for side-by-side layout)
  Widget _buildHistoryCard(BillingState state, bool isDark) {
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
                  color: AppTheme.primary.withAlpha(25),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.history, color: AppTheme.primary, size: 20),
              ),
              const SizedBox(width: 12),
              Text(
                'Billing History',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const Spacer(),
              if (state.history.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withAlpha(25),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${state.history.length}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.primary,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (state.history.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  'No billing history yet',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                      ),
                ),
              ),
            )
          else
            ...state.history.map((month) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: Text(
                        month.period,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w500,
                            ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        '${month.tenantCount} tenant${month.tenantCount == 1 ? '' : 's'}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                            ),
                      ),
                    ),
                    Text(
                      month.formattedRevenue,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: AppTheme.success,
                          ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(Icons.visibility, size: 18),
                      onPressed: () => _showHistoricalDrillDown(month, isDark),
                      tooltip: 'View Details',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    ),
                    IconButton(
                      icon: const Icon(Icons.download, size: 18),
                      onPressed: () => _exportBilling('csv', period: month.period),
                      tooltip: 'Export',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  // ============================================================
  // TENANTS TAB
  // ============================================================

  Widget _buildTenantsTab(BillingState state, bool isDark) {
    // Get unique preset names for filter dropdown
    final presetNames = state.tenants.map((t) => t.presetName).toSet().toList()
      ..sort();

    // Apply filters
    var filteredTenants = state.tenants.where((tenant) {
      // Tenant filter (exact match)
      if (_selectedTenantId != null && tenant.tenantId != _selectedTenantId) {
        return false;
      }
      // Preset filter
      if (_presetFilter != null && tenant.presetName != _presetFilter) {
        return false;
      }
      // Overage filter
      if (_showOveragesOnly &&
          tenant.bandwidthOverageCharge == 0 &&
          tenant.rpsOverageCharge == 0) {
        return false;
      }
      return true;
    }).toList();

    // Apply sorting
    filteredTenants.sort((a, b) {
      int compare;
      switch (_sortColumn) {
        case 'tenantId':
          compare = a.tenantId.compareTo(b.tenantId);
          break;
        case 'preset':
          compare = a.presetName.compareTo(b.presetName);
          break;
        case 'base':
          compare = a.presetPrice.compareTo(b.presetPrice);
          break;
        case 'bwOverage':
          compare = a.bandwidthOverageCharge.compareTo(b.bandwidthOverageCharge);
          break;
        case 'rpsOverage':
          compare = a.rpsOverageCharge.compareTo(b.rpsOverageCharge);
          break;
        case 'total':
          compare = a.totalCharge.compareTo(b.totalCharge);
          break;
        default:
          compare = 0;
      }
      return _sortAscending ? compare : -compare;
    });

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
          // Search and filter bar
          _buildSearchFilterBar(isDark, presetNames, state.tenants.map((t) => t.tenantId).toList(), filteredTenants.length, state.tenants.length),
          const SizedBox(height: 16),
          if (state.tenants.isEmpty)
            _buildEmptyTenants(isDark)
          else if (filteredTenants.isEmpty)
            _buildNoResults(isDark)
          else
            _buildTenantsTable(filteredTenants, isDark),
        ],
      ),
    );
  }

  Widget _buildSearchFilterBar(
    bool isDark,
    List<String> presetNames,
    List<String> tenantIds,
    int filteredCount,
    int totalCount,
  ) {
    final sortedTenantIds = List<String>.from(tenantIds)..sort();
    return Container(
      padding: const EdgeInsets.all(16),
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
              // Tenant filter dropdown
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<String?>(
                  value: _selectedTenantId,
                  decoration: const InputDecoration(
                    labelText: 'Tenant',
                    prefixIcon: Icon(Icons.business),
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('All Tenants'),
                    ),
                    ...sortedTenantIds.map((id) => DropdownMenuItem<String?>(
                          value: id,
                          child: Text(id),
                        )),
                  ],
                  onChanged: (value) => setState(() => _selectedTenantId = value),
                ),
              ),
              const SizedBox(width: 16),
              // Preset filter dropdown
              Expanded(
                child: DropdownButtonFormField<String?>(
                  value: _presetFilter,
                  decoration: const InputDecoration(
                    labelText: 'Preset',
                    prefixIcon: Icon(Icons.filter_list),
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('All Presets'),
                    ),
                    ...presetNames.map((name) => DropdownMenuItem<String?>(
                          value: name,
                          child: Text(name),
                        )),
                  ],
                  onChanged: (value) => setState(() => _presetFilter = value),
                ),
              ),
              const SizedBox(width: 16),
              // Overage filter checkbox
              Row(
                children: [
                  Checkbox(
                    value: _showOveragesOnly,
                    onChanged: (value) =>
                        setState(() => _showOveragesOnly = value ?? false),
                  ),
                  Text(
                    'Overages only',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Results count
          Text(
            filteredCount == totalCount
                ? '$totalCount tenant${totalCount == 1 ? '' : 's'}'
                : '$filteredCount of $totalCount tenant${totalCount == 1 ? '' : 's'}',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
          ),
        ],
      ),
    );
  }

  Widget _buildNoResults(bool isDark) {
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
              Icons.search_off,
              size: 48,
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
            const SizedBox(height: 16),
            Text(
              'No matching tenants',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'Try adjusting your search or filter criteria.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  ),
            ),
            const SizedBox(height: 16),
            TextButton.icon(
              onPressed: () => setState(() {
                _selectedTenantId = null;
                _presetFilter = null;
                _showOveragesOnly = false;
              }),
              icon: const Icon(Icons.clear_all),
              label: const Text('Clear filters'),
            ),
          ],
        ),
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

  void _onSort(String column) {
    setState(() {
      if (_sortColumn == column) {
        _sortAscending = !_sortAscending;
      } else {
        _sortColumn = column;
        _sortAscending = true;
      }
    });
  }

  Widget _buildSortableHeader(String label, String column, {bool numeric = false}) {
    final isActive = _sortColumn == column;
    return InkWell(
      onTap: () => _onSort(column),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: numeric ? MainAxisAlignment.end : MainAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
            ),
          ),
          if (isActive) ...[
            const SizedBox(width: 4),
            Icon(
              _sortAscending ? Icons.arrow_upward : Icons.arrow_downward,
              size: 16,
            ),
          ],
        ],
      ),
    );
  }

  /// Build tenant ID cell with warning/overage badge
  Widget _buildTenantIdWithBadge(TenantBilling tenant) {
    // Calculate usage percentages (0 limit means unlimited)
    final bwPercent = tenant.bandwidthLimitGb > 0
        ? (tenant.bandwidthUsedGb / tenant.bandwidthLimitGb * 100)
        : 0.0;
    final rpsPercent = tenant.rpsLimit > 0
        ? (tenant.peakRps / tenant.rpsLimit * 100)
        : 0.0;

    // Determine status
    final hasBwOverage = tenant.bandwidthOverageGb > 0;
    final hasRpsOverage = tenant.rpsOverage > 0;
    final hasBwWarning = !hasBwOverage && bwPercent >= 80;
    final hasRpsWarning = !hasRpsOverage && rpsPercent >= 80;

    // Build tooltip text
    final tooltipParts = <String>[];
    if (hasBwOverage) {
      tooltipParts.add('Bandwidth: ${bwPercent.toStringAsFixed(0)}% (${tenant.bandwidthOverageGb} GB over)');
    } else if (hasBwWarning) {
      tooltipParts.add('Bandwidth: ${bwPercent.toStringAsFixed(0)}%');
    }
    if (hasRpsOverage) {
      tooltipParts.add('RPS: ${rpsPercent.toStringAsFixed(0)}% (${tenant.rpsOverage} over limit)');
    } else if (hasRpsWarning) {
      tooltipParts.add('RPS: ${rpsPercent.toStringAsFixed(0)}%');
    }

    // Determine badge
    Widget? badge;
    if (hasBwOverage || hasRpsOverage) {
      badge = Tooltip(
        message: tooltipParts.join('\n'),
        child: Container(
          margin: const EdgeInsets.only(left: 8),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.red.withAlpha(25),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: Colors.red.withAlpha(100)),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.warning, size: 14, color: Colors.red),
              SizedBox(width: 4),
              Text(
                'OVERAGE',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: Colors.red,
                ),
              ),
            ],
          ),
        ),
      );
    } else if (hasBwWarning || hasRpsWarning) {
      badge = Tooltip(
        message: tooltipParts.join('\n'),
        child: Container(
          margin: const EdgeInsets.only(left: 8),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.orange.withAlpha(25),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: Colors.orange.withAlpha(100)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.warning_amber, size: 14, color: Colors.orange.shade700),
              const SizedBox(width: 4),
              Text(
                '${(hasBwWarning ? bwPercent : rpsPercent).toStringAsFixed(0)}%',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: Colors.orange.shade700,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(tenant.tenantId),
        if (badge != null) badge,
      ],
    );
  }

  Widget _buildTenantsTable(List<TenantBilling> tenants, bool isDark) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
        ),
      ),
      child: Column(
        children: [
          // Header row with sortable columns
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: isDark
                  ? AppTheme.darkBorder.withAlpha(50)
                  : AppTheme.lightBorder.withAlpha(50),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(11)),
            ),
            child: Row(
              children: [
                Expanded(flex: 3, child: _buildSortableHeader('Tenant', 'tenantId')),
                Expanded(flex: 2, child: _buildSortableHeader('Preset', 'preset')),
                Expanded(flex: 2, child: _buildSortableHeader('Base', 'base', numeric: true)),
                Expanded(flex: 2, child: _buildSortableHeader('BW Overage', 'bwOverage', numeric: true)),
                Expanded(flex: 2, child: _buildSortableHeader('RPS Overage', 'rpsOverage', numeric: true)),
                Expanded(flex: 2, child: _buildSortableHeader('Total', 'total', numeric: true)),
                const SizedBox(width: 48), // Space for expand icon
              ],
            ),
          ),
          // Expandable tenant rows
          ...tenants.map((tenant) => _buildExpandableTenantRow(tenant, isDark)),
        ],
      ),
    );
  }

  Widget _buildExpandableTenantRow(TenantBilling tenant, bool isDark) {
    final isExpanded = _expandedTenants.contains(tenant.tenantId);

    return Column(
      children: [
        // Main row (clickable to expand)
        InkWell(
          onTap: () {
            setState(() {
              if (isExpanded) {
                _expandedTenants.remove(tenant.tenantId);
              } else {
                _expandedTenants.add(tenant.tenantId);
              }
            });
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
                  width: 0.5,
                ),
              ),
            ),
            child: Row(
              children: [
                Expanded(flex: 3, child: _buildTenantIdWithBadge(tenant)),
                Expanded(
                  flex: 2,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withAlpha(25),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      tenant.presetName,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
                    ),
                  ),
                ),
                Expanded(flex: 2, child: Text(tenant.formattedPresetPrice, textAlign: TextAlign.right)),
                Expanded(
                  flex: 2,
                  child: Text(
                    tenant.bandwidthOverageCharge > 0 ? tenant.formattedBandwidthOverage : '-',
                    textAlign: TextAlign.right,
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    tenant.rpsOverageCharge > 0 ? tenant.formattedRpsOverage : '-',
                    textAlign: TextAlign.right,
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    tenant.formattedTotal,
                    textAlign: TextAlign.right,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                SizedBox(
                  width: 48,
                  child: Icon(
                    isExpanded ? Icons.expand_less : Icons.expand_more,
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
        // Expanded content with separator
        if (isExpanded) ...[
          _buildExpandedContent(tenant, isDark),
          Container(
            height: 8,
            color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
          ),
        ],
      ],
    );
  }

  Widget _buildExpandedContent(TenantBilling tenant, bool isDark) {
    // Calculate usage percentages
    final bwPercent = tenant.bandwidthLimitGb > 0
        ? (tenant.bandwidthUsedGb / tenant.bandwidthLimitGb).clamp(0.0, 1.5)
        : 0.0;
    final rpsPercent = tenant.rpsLimit > 0
        ? (tenant.peakRps / tenant.rpsLimit).clamp(0.0, 1.5)
        : 0.0;

    return Container(
      padding: const EdgeInsets.all(16),
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.black.withAlpha(40)
            : Colors.grey.withAlpha(25),
        border: Border(
          left: BorderSide(
            color: AppTheme.primary,
            width: 3,
          ),
          bottom: BorderSide(
            color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
            width: 2,
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Usage progress bars
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Usage',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 12),
                // Bandwidth usage
                _buildUsageProgressBar(
                  label: 'Bandwidth',
                  used: '${tenant.bandwidthUsedGb} GB',
                  limit: tenant.bandwidthLimitGb > 0 ? '${tenant.bandwidthLimitGb} GB' : 'Unlimited',
                  percent: bwPercent,
                  isDark: isDark,
                ),
                const SizedBox(height: 12),
                // RPS usage
                _buildUsageProgressBar(
                  label: 'Peak RPS',
                  used: '${tenant.peakRps}',
                  limit: tenant.rpsLimit > 0 ? '${tenant.rpsLimit}' : 'Unlimited',
                  percent: rpsPercent,
                  isDark: isDark,
                ),
              ],
            ),
          ),
          const SizedBox(width: 24),
          // Billing breakdown
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Billing Breakdown',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 12),
                _buildBreakdownRow('Base Price', tenant.formattedPresetPrice, isDark),
                if (tenant.bandwidthOverageCharge > 0)
                  _buildBreakdownRow(
                    'BW Overage (${tenant.bandwidthOverageGb} GB)',
                    tenant.formattedBandwidthOverage,
                    isDark,
                    isOverage: true,
                  ),
                if (tenant.rpsOverageCharge > 0)
                  _buildBreakdownRow(
                    'RPS Overage (${tenant.rpsOverage})',
                    tenant.formattedRpsOverage,
                    isDark,
                    isOverage: true,
                  ),
                const Divider(height: 16),
                _buildBreakdownRow('Total', tenant.formattedTotal, isDark, isBold: true),
              ],
            ),
          ),
          const SizedBox(width: 24),
          // Quick actions
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Actions',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => context.go('/tenants/${tenant.tenantId}'),
                      icon: const Icon(Icons.visibility, size: 16),
                      label: const Text('View Tenant'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        textStyle: const TextStyle(fontSize: 12),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => context.go('/metrics/wall/${tenant.tenantId}'),
                      icon: const Icon(Icons.show_chart, size: 16),
                      label: const Text('View Metrics'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        textStyle: const TextStyle(fontSize: 12),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _showInvoice(tenant),
                      icon: const Icon(Icons.receipt_long, size: 16),
                      label: const Text('View Invoice'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        textStyle: const TextStyle(fontSize: 12),
                      ),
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

  void _showInvoice(TenantBilling tenant, {String period = 'current'}) {
    final billingState = ref.read(billingProvider);
    showInvoiceDialog(
      context: context,
      tenantBilling: tenant,
      invoiceConfig: billingState.invoiceConfig,
      period: period,
      onSendEmail: () async {
        // Show sending indicator
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Row(
              children: [
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                ),
                SizedBox(width: 12),
                Text('Sending invoice...'),
              ],
            ),
            duration: Duration(seconds: 10),
          ),
        );

        // Send the invoice
        final result = await ref
            .read(billingProvider.notifier)
            .sendInvoice(tenant.tenantId, period: period);

        // Clear the sending indicator and show result
        if (mounted) {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                result['success'] == true
                    ? 'Invoice sent to ${tenant.tenantId}'
                    : 'Failed to send invoice: ${result['error']}',
              ),
              backgroundColor:
                  result['success'] == true ? Colors.green : Colors.red,
            ),
          );
        }
      },
    );
  }

  Widget _buildUsageProgressBar({
    required String label,
    required String used,
    required String limit,
    required double percent,
    required bool isDark,
  }) {
    // Color gradient based on usage (orange for overage, not red - less alarming)
    Color progressColor;
    if (percent >= 1.0) {
      progressColor = Colors.orange;
    } else if (percent >= 0.8) {
      progressColor = AppTheme.warning;
    } else if (percent >= 0.6) {
      progressColor = AppTheme.warning.withAlpha(180);
    } else {
      progressColor = AppTheme.success;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            Text(
              '$used / $limit',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: percent.clamp(0.0, 1.0),
            backgroundColor: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
            valueColor: AlwaysStoppedAnimation(progressColor),
            minHeight: 8,
          ),
        ),
        if (percent > 1.0)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '${((percent - 1) * 100).toStringAsFixed(0)}% over limit',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Colors.orange,
                    fontWeight: FontWeight.w500,
                  ),
            ),
          ),
      ],
    );
  }

  Widget _buildBreakdownRow(String label, String value, bool isDark, {bool isOverage = false, bool isBold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: isOverage ? Colors.orange : null,
                  fontWeight: isBold ? FontWeight.bold : null,
                ),
          ),
          Text(
            value,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: isOverage ? Colors.orange : null,
                  fontWeight: isBold ? FontWeight.bold : null,
                ),
          ),
        ],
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

          // Quota presets card (full editing)
          _QuotaPresetsCard(isDark: isDark),
          const SizedBox(height: 24),

          // Overage settings card
          _buildOverageSettingsCard(state, isDark),
          const SizedBox(height: 24),

          // Bill Simulator card
          _buildBillSimulatorCard(state, isDark),
          const SizedBox(height: 24),

          // Invoice Configuration card
          _InvoiceConfigCard(
            config: state.invoiceConfig,
            isDirty: state.invoiceConfigDirty,
            isDark: isDark,
          ),
        ],
      ),
    );
  }

  Widget _buildBillSimulatorCard(BillingState state, bool isDark) {
    final quotaPresetsState = ref.watch(quotaPresetsProvider);
    return _BillSimulatorCard(
      billingConfig: state.config,
      quotaPresets: quotaPresetsState.presets,
      isDark: isDark,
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

  void _showExportDialog(bool isDark) {
    String selectedOption = 'current'; // Radio selection: current, lastMonth, last3, custom
    String selectedCustomPeriod = ''; // For custom dropdown selection
    String selectedFormat = 'csv';

    // Generate period options based on billing history
    final billingState = ref.read(billingProvider);
    final history = billingState.history;

    // Initialize custom period to first history item if available
    if (history.isNotEmpty) {
      selectedCustomPeriod = history.first.period;
    }

    showDialog(
      context: context,
      useRootNavigator: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Export Billing Data'),
          content: SizedBox(
            width: 350,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Period selection
                const Text(
                  'Date Range',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                // Current month
                RadioListTile<String>(
                  title: const Text('Current Month'),
                  value: 'current',
                  groupValue: selectedOption,
                  onChanged: (value) {
                    setDialogState(() => selectedOption = value!);
                  },
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                ),
                // Last month (if history exists)
                if (history.isNotEmpty)
                  RadioListTile<String>(
                    title: Text('Last Month (${history.first.period})'),
                    value: 'lastMonth',
                    groupValue: selectedOption,
                    onChanged: (value) {
                      setDialogState(() => selectedOption = value!);
                    },
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                  ),
                // Last 3 months (if enough history)
                if (history.length >= 3)
                  RadioListTile<String>(
                    title: const Text('Last 3 Months'),
                    value: 'last3',
                    groupValue: selectedOption,
                    onChanged: (value) {
                      setDialogState(() => selectedOption = value!);
                    },
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                  ),
                // Custom period from history
                if (history.length > 1) ...[
                  RadioListTile<String>(
                    title: const Text('Select from history...'),
                    value: 'custom',
                    groupValue: selectedOption,
                    onChanged: (value) {
                      setDialogState(() => selectedOption = value!);
                    },
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                  ),
                  if (selectedOption == 'custom')
                    Padding(
                      padding: const EdgeInsets.only(left: 16),
                      child: DropdownButton<String>(
                        value: selectedCustomPeriod.isNotEmpty ? selectedCustomPeriod : null,
                        hint: const Text('Select month'),
                        isExpanded: true,
                        items: history.map((m) => DropdownMenuItem(
                          value: m.period,
                          child: Text('${m.period} (${m.tenantCount} tenants)'),
                        )).toList(),
                        onChanged: (value) {
                          if (value != null) {
                            setDialogState(() => selectedCustomPeriod = value);
                          }
                        },
                      ),
                    ),
                ],
                const SizedBox(height: 16),
                // Format selection
                const Text(
                  'Format',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: RadioListTile<String>(
                        title: const Text('CSV'),
                        value: 'csv',
                        groupValue: selectedFormat,
                        onChanged: (value) {
                          setDialogState(() => selectedFormat = value!);
                        },
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                      ),
                    ),
                    Expanded(
                      child: RadioListTile<String>(
                        title: const Text('JSON'),
                        value: 'json',
                        groupValue: selectedFormat,
                        onChanged: (value) {
                          setDialogState(() => selectedFormat = value!);
                        },
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.of(context).pop();
                switch (selectedOption) {
                  case 'current':
                    _exportBilling(selectedFormat, period: 'current');
                    break;
                  case 'lastMonth':
                    if (history.isNotEmpty) {
                      _exportBilling(selectedFormat, period: history.first.period);
                    }
                    break;
                  case 'last3':
                    if (history.length >= 3) {
                      for (int i = 0; i < 3; i++) {
                        _exportBilling(selectedFormat, period: history[i].period);
                      }
                    }
                    break;
                  case 'custom':
                    if (selectedCustomPeriod.isNotEmpty) {
                      _exportBilling(selectedFormat, period: selectedCustomPeriod);
                    }
                    break;
                }
              },
              icon: const Icon(Icons.download),
              label: const Text('Export'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _exportBilling(String format, {String period = 'current'}) async {
    try {
      final filename = 'billing-$period.${format == 'csv' ? 'csv' : 'json'}';
      final mimeType = format == 'csv' ? 'text/csv' : 'application/json';

      String content;
      if (format == 'csv') {
        content = await ref.read(billingProvider.notifier).exportCsv(period: period);
      } else {
        final json = await ref.read(billingProvider.notifier).exportJson(period: period);
        content = const JsonEncoder.withIndent('  ').convert(json);
      }

      // Trigger file download
      _downloadFile(content, filename, mimeType);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Downloaded $filename')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: $e')),
        );
      }
    }
  }

  void _downloadFile(String content, String filename, String mimeType) {
    final bytes = utf8.encode(content);
    final blob = html.Blob([bytes], mimeType);
    final url = html.Url.createObjectUrlFromBlob(blob);
    html.AnchorElement(href: url)
      ..setAttribute('download', filename)
      ..click();
    html.Url.revokeObjectUrl(url);
  }

  Future<void> _recalculateBilling() async {
    await ref.read(billingProvider.notifier).recalculate();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Billing recalculated')),
      );
    }
  }

  Future<void> _showHistoricalDrillDown(ArchivedMonth month, bool isDark) async {
    // Show loading dialog on root navigator for go_router compatibility
    showDialog(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (context) => const Center(child: CircularProgressIndicator()),
    );

    Map<String, dynamic>? data;
    try {
      // Fetch detailed billing data for this period
      data = await ref.read(billingProvider.notifier).exportJson(period: month.period);
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop(); // Close loading dialog
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to load details: $e')),
      );
      return;
    }

    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop(); // Close loading dialog

    final tenants = (data['tenants'] as List<dynamic>? ?? [])
        .map((t) => TenantBilling.fromJson(t as Map<String, dynamic>))
        .toList();

    // Show drill-down dialog
    await showDialog(
      context: context,
      useRootNavigator: true,
      builder: (context) => _HistoricalDrillDownDialog(
        month: month,
        tenants: tenants,
        isDark: isDark,
        onExport: () => _exportBilling('csv', period: month.period),
      ),
    );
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

class _QuotaPresetsCard extends ConsumerStatefulWidget {
  final bool isDark;

  const _QuotaPresetsCard({required this.isDark});

  @override
  ConsumerState<_QuotaPresetsCard> createState() => _QuotaPresetsCardState();
}

class _QuotaPresetsCardState extends ConsumerState<_QuotaPresetsCard> {
  // Controllers for each preset level (1-4)
  final Map<String, _PresetControllers> _controllers = {};
  bool _hasLoadedOnce = false;

  @override
  void initState() {
    super.initState();
    // Initialize controllers for levels 1-4
    for (final level in ['1', '2', '3', '4']) {
      _controllers[level] = _PresetControllers();
    }
    // Load presets on first build
    Future.microtask(() {
      ref.read(quotaPresetsProvider.notifier).loadPresets();
    });
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _updateControllersFromState(QuotaPresetsState state) {
    for (final preset in state.presets.values) {
      final c = _controllers[preset.level];
      if (c != null) {
        c.nameController.text = preset.name;
        c.domainsController.text = preset.maxDomains.toString();
        c.rpsController.text = preset.maxRps.toString();
        c.bandwidthController.text = preset.maxBandwidthGb.toStringAsFixed(0);
        c.priceMonthlyController.text = preset.priceMonthlyDollars.toStringAsFixed(
          preset.priceMonthlyDollars == preset.priceMonthlyDollars.truncate() ? 0 : 2
        );
        c.priceYearlyController.text = preset.priceYearlyDollars.toStringAsFixed(
          preset.priceYearlyDollars == preset.priceYearlyDollars.truncate() ? 0 : 2
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(quotaPresetsProvider);
    final isDark = widget.isDark;

    // Update controllers when data loads
    if (!_hasLoadedOnce && state.presets.isNotEmpty) {
      _hasLoadedOnce = true;
      _updateControllersFromState(state);
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.tune, color: AppTheme.primary, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Quota Presets',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                      Text(
                        'Define quota levels and pricing for tenant billing',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (state.isDirty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.orange.withAlpha(25),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'Unsaved',
                      style: TextStyle(fontSize: 11, color: Colors.orange),
                    ),
                  ),
              ],
            ),
            const Divider(height: 32),

            // Error display
            if (state.error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.error.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline, color: AppTheme.error, size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text(state.error!)),
                    ],
                  ),
                ),
              ),

            // Loading state
            if (state.isLoading && state.presets.isEmpty)
              const Center(child: CircularProgressIndicator())
            else ...[
              // Header row
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    const SizedBox(width: 60), // Level column
                    Expanded(
                      flex: 2,
                      child: Text(
                        'Name',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                          color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Domains',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                          color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'RPS',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                          color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Bandwidth (GB)',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                          color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Monthly (\$)',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                          color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Yearly (\$)',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                          color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Preset rows
              for (final level in ['1', '2', '3', '4'])
                _buildPresetRow(context, level, state, isDark),

              const SizedBox(height: 8),
              Text(
                '0 = unlimited (no limit enforced)',
                style: TextStyle(
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
              ),

              const SizedBox(height: 16),

              // Save button
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  FilledButton.icon(
                    onPressed: state.isLoading || !state.isDirty
                        ? null
                        : () async {
                            final success = await ref
                                .read(quotaPresetsProvider.notifier)
                                .savePresets();
                            if (mounted && success) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Quota presets saved'),
                                  backgroundColor: AppTheme.success,
                                ),
                              );
                            }
                          },
                    icon: state.isLoading
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save, size: 18),
                    label: const Text('Save Presets'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPresetRow(
    BuildContext context,
    String level,
    QuotaPresetsState state,
    bool isDark,
  ) {
    final controllers = _controllers[level]!;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          // Level badge
          Container(
            width: 50,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: _getLevelColor(level).withAlpha(25),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: _getLevelColor(level).withAlpha(50)),
            ),
            child: Text(
              'L$level',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: _getLevelColor(level),
              ),
            ),
          ),
          const SizedBox(width: 8),
          // Name field
          Expanded(
            flex: 2,
            child: TextField(
              controller: controllers.nameController,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              ),
              style: const TextStyle(fontSize: 14),
              onChanged: (value) {
                ref.read(quotaPresetsProvider.notifier).updatePreset(level, name: value);
              },
            ),
          ),
          const SizedBox(width: 8),
          // Domains field
          Expanded(
            child: TextField(
              controller: controllers.domainsController,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              ),
              style: const TextStyle(fontSize: 14),
              keyboardType: TextInputType.number,
              onChanged: (value) {
                final intVal = int.tryParse(value) ?? 0;
                ref.read(quotaPresetsProvider.notifier).updatePreset(level, maxDomains: intVal);
              },
            ),
          ),
          const SizedBox(width: 8),
          // RPS field
          Expanded(
            child: TextField(
              controller: controllers.rpsController,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              ),
              style: const TextStyle(fontSize: 14),
              keyboardType: TextInputType.number,
              onChanged: (value) {
                final intVal = int.tryParse(value) ?? 0;
                ref.read(quotaPresetsProvider.notifier).updatePreset(level, maxRps: intVal);
              },
            ),
          ),
          const SizedBox(width: 8),
          // Bandwidth field (in GB)
          Expanded(
            child: TextField(
              controller: controllers.bandwidthController,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              ),
              style: const TextStyle(fontSize: 14),
              keyboardType: TextInputType.number,
              onChanged: (value) {
                final gbVal = double.tryParse(value) ?? 0;
                final bytesVal = (gbVal * 1024 * 1024 * 1024).round();
                ref.read(quotaPresetsProvider.notifier).updatePreset(level, maxBandwidth: bytesVal);
              },
            ),
          ),
          const SizedBox(width: 8),
          // Monthly price field (in dollars, stored as cents)
          Expanded(
            child: TextField(
              controller: controllers.priceMonthlyController,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                prefixText: '\$ ',
              ),
              style: const TextStyle(fontSize: 14),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (value) {
                final dollars = double.tryParse(value) ?? 0;
                final cents = (dollars * 100).round();
                ref.read(quotaPresetsProvider.notifier).updatePreset(level, priceMonthly: cents);
              },
            ),
          ),
          const SizedBox(width: 8),
          // Yearly price field (in dollars, stored as cents)
          Expanded(
            child: TextField(
              controller: controllers.priceYearlyController,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                prefixText: '\$ ',
              ),
              style: const TextStyle(fontSize: 14),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (value) {
                final dollars = double.tryParse(value) ?? 0;
                final cents = (dollars * 100).round();
                ref.read(quotaPresetsProvider.notifier).updatePreset(level, priceYearly: cents);
              },
            ),
          ),
        ],
      ),
    );
  }

  Color _getLevelColor(String level) {
    switch (level) {
      case '1':
        return Colors.grey;
      case '2':
        return Colors.blue;
      case '3':
        return Colors.purple;
      case '4':
        return AppTheme.success;
      default:
        return Colors.grey;
    }
  }
}

/// Bill simulator card - "What would tenant X pay?" calculator
class _BillSimulatorCard extends StatefulWidget {
  final BillingConfig billingConfig;
  final Map<String, QuotaPreset> quotaPresets;
  final bool isDark;

  const _BillSimulatorCard({
    required this.billingConfig,
    required this.quotaPresets,
    required this.isDark,
  });

  @override
  State<_BillSimulatorCard> createState() => _BillSimulatorCardState();
}

class _BillSimulatorCardState extends State<_BillSimulatorCard> {
  String _selectedPreset = '1';
  final _bandwidthController = TextEditingController(text: '0');
  final _rpsController = TextEditingController(text: '0');

  @override
  void dispose() {
    _bandwidthController.dispose();
    _rpsController.dispose();
    super.dispose();
  }

  QuotaPreset? _getSelectedPreset() {
    return widget.quotaPresets[_selectedPreset];
  }

  int _bytesToGb(int bytes) => (bytes / (1024 * 1024 * 1024)).round();

  int _calculateBill() {
    final preset = _getSelectedPreset();
    if (preset == null) return 0;

    // Base price
    int total = preset.priceMonthly;

    // Bandwidth overage (preset.maxBandwidth is in bytes)
    final bandwidthUsedGb = int.tryParse(_bandwidthController.text) ?? 0;
    final bandwidthLimitGb = _bytesToGb(preset.maxBandwidth);
    if (widget.billingConfig.bandwidthOverageEnabled && bandwidthLimitGb > 0 && bandwidthUsedGb > bandwidthLimitGb) {
      final overageGb = bandwidthUsedGb - bandwidthLimitGb;
      total += overageGb * widget.billingConfig.bandwidthOveragePricePerGb;
    }

    // RPS overage
    final peakRps = int.tryParse(_rpsController.text) ?? 0;
    if (widget.billingConfig.rpsOverageEnabled && preset.maxRps > 0 && peakRps > preset.maxRps) {
      final overageRps = peakRps - preset.maxRps;
      final overage100s = (overageRps / 100).ceil();
      total += overage100s * widget.billingConfig.rpsOveragePricePer100Rps;
    }

    return total;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final calculatedBill = _calculateBill();
    final presetsList = widget.quotaPresets.values.toList()
      ..sort((a, b) => a.level.compareTo(b.level));

    if (presetsList.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
          ),
        ),
        child: Center(
          child: Text(
            'Loading presets...',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
          ),
        ),
      );
    }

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
                  color: AppTheme.primary.withAlpha(25),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.calculate, color: AppTheme.primary, size: 20),
              ),
              const SizedBox(width: 12),
              Text(
                'Bill Simulator',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Calculate estimated monthly bill based on usage',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
          ),
          const SizedBox(height: 24),

          // Input row
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Preset selector
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _selectedPreset,
                  decoration: const InputDecoration(
                    labelText: 'Quota Preset',
                    prefixIcon: Icon(Icons.layers),
                  ),
                  items: presetsList.map((preset) => DropdownMenuItem(
                    value: preset.level,
                    child: Text(preset.name),
                  )).toList(),
                  onChanged: (value) => setState(() => _selectedPreset = value ?? '1'),
                ),
              ),
              const SizedBox(width: 16),
              // Bandwidth input
              Expanded(
                child: TextField(
                  controller: _bandwidthController,
                  decoration: const InputDecoration(
                    labelText: 'Bandwidth Used (GB)',
                    prefixIcon: Icon(Icons.cloud_upload),
                  ),
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 16),
              // RPS input
              Expanded(
                child: TextField(
                  controller: _rpsController,
                  decoration: const InputDecoration(
                    labelText: 'Peak RPS',
                    prefixIcon: Icon(Icons.speed),
                  ),
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Result
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppTheme.success.withAlpha(15),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppTheme.success.withAlpha(50)),
            ),
            child: Row(
              children: [
                const Icon(Icons.receipt_long, color: AppTheme.success),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Estimated Monthly Bill',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                          ),
                    ),
                    Text(
                      '\$${(calculatedBill / 100).toStringAsFixed(2)}',
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: AppTheme.success,
                          ),
                    ),
                  ],
                ),
                const Spacer(),
                // Breakdown
                _buildBreakdownColumn(context, isDark),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBreakdownColumn(BuildContext context, bool isDark) {
    final preset = _getSelectedPreset();
    if (preset == null) return const SizedBox.shrink();

    final bandwidthUsedGb = int.tryParse(_bandwidthController.text) ?? 0;
    final bandwidthLimitGb = _bytesToGb(preset.maxBandwidth);
    final peakRps = int.tryParse(_rpsController.text) ?? 0;

    int bwOverageCharge = 0;
    int rpsOverageCharge = 0;

    if (widget.billingConfig.bandwidthOverageEnabled && bandwidthLimitGb > 0 && bandwidthUsedGb > bandwidthLimitGb) {
      final overageGb = bandwidthUsedGb - bandwidthLimitGb;
      bwOverageCharge = overageGb * widget.billingConfig.bandwidthOveragePricePerGb;
    }

    if (widget.billingConfig.rpsOverageEnabled && preset.maxRps > 0 && peakRps > preset.maxRps) {
      final overageRps = peakRps - preset.maxRps;
      final overage100s = (overageRps / 100).ceil();
      rpsOverageCharge = overage100s * widget.billingConfig.rpsOveragePricePer100Rps;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          'Base: \$${(preset.priceMonthly / 100).toStringAsFixed(2)}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (bwOverageCharge > 0)
          Text(
            'BW Overage: \$${(bwOverageCharge / 100).toStringAsFixed(2)}',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.orange),
          ),
        if (rpsOverageCharge > 0)
          Text(
            'RPS Overage: \$${(rpsOverageCharge / 100).toStringAsFixed(2)}',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.orange),
          ),
      ],
    );
  }
}

/// Helper class to hold controllers for each preset
class _PresetControllers {
  final nameController = TextEditingController();
  final domainsController = TextEditingController();
  final rpsController = TextEditingController();
  final bandwidthController = TextEditingController();
  final priceMonthlyController = TextEditingController();
  final priceYearlyController = TextEditingController();

  void dispose() {
    nameController.dispose();
    domainsController.dispose();
    rpsController.dispose();
    bandwidthController.dispose();
    priceMonthlyController.dispose();
    priceYearlyController.dispose();
  }
}

/// Helper class for chart legend items
class _LegendItem {
  final Color color;
  final String label;
  final String value;

  const _LegendItem({
    required this.color,
    required this.label,
    required this.value,
  });
}

/// Helper class for revenue trend chart data points
class _RevenueTrendPoint {
  final int year;
  final int month;
  final int revenue; // cents
  final int tenantCount;
  final bool isCurrent;

  const _RevenueTrendPoint({
    required this.year,
    required this.month,
    required this.revenue,
    required this.tenantCount,
    this.isCurrent = false,
  });
}

/// Helper class for overage alerts
class _OverageAlert {
  final String tenantId;
  final String resource;
  final double percent;
  final bool isOverage;

  const _OverageAlert({
    required this.tenantId,
    required this.resource,
    required this.percent,
    required this.isOverage,
  });
}

/// Dialog for viewing historical billing details
class _HistoricalDrillDownDialog extends ConsumerWidget {
  final ArchivedMonth month;
  final List<TenantBilling> tenants;
  final bool isDark;
  final VoidCallback onExport;

  const _HistoricalDrillDownDialog({
    required this.month,
    required this.tenants,
    required this.isDark,
    required this.onExport,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Sort tenants by total charge descending
    final sortedTenants = List<TenantBilling>.from(tenants)
      ..sort((a, b) => b.totalCharge.compareTo(a.totalCharge));

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1100, maxHeight: 700),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Billing Details - ${month.period}',
                          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${month.tenantCount} tenants • ${month.formattedRevenue} total revenue',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                color: isDark
                                    ? AppTheme.darkTextSecondary
                                    : AppTheme.lightTextSecondary,
                              ),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: onExport,
                    icon: const Icon(Icons.download, size: 18),
                    label: const Text('Export'),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Divider(),
              const SizedBox(height: 16),

              // Tenants table
              Expanded(
                child: sortedTenants.isEmpty
                    ? Center(
                        child: Text(
                          'No tenant data available',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                color: isDark
                                    ? AppTheme.darkTextSecondary
                                    : AppTheme.lightTextSecondary,
                              ),
                        ),
                      )
                    : SingleChildScrollView(
                        child: SizedBox(
                          width: double.infinity,
                          child: DataTable(
                          columnSpacing: 24,
                          columns: const [
                            DataColumn(label: Text('Tenant')),
                            DataColumn(label: Text('Preset')),
                            DataColumn(label: Text('Base'), numeric: true),
                            DataColumn(label: Text('BW Usage')),
                            DataColumn(label: Text('BW Overage'), numeric: true),
                            DataColumn(label: Text('RPS Peak')),
                            DataColumn(label: Text('RPS Overage'), numeric: true),
                            DataColumn(label: Text('Total'), numeric: true),
                            DataColumn(label: Text('Invoice')),
                          ],
                          rows: sortedTenants.map((tenant) {
                            return DataRow(
                              cells: [
                                DataCell(Text(
                                  tenant.tenantId,
                                  style: const TextStyle(fontWeight: FontWeight.w500),
                                )),
                                DataCell(Text(tenant.presetName)),
                                DataCell(Text(tenant.formattedPresetPrice)),
                                DataCell(Text(
                                  '${tenant.bandwidthUsedGb}/${tenant.bandwidthLimitGb} GB',
                                  style: TextStyle(
                                    color: tenant.bandwidthOverageGb > 0
                                        ? Colors.orange
                                        : null,
                                  ),
                                )),
                                DataCell(Text(
                                  tenant.formattedBandwidthOverage,
                                  style: TextStyle(
                                    color: tenant.bandwidthOverageCharge > 0
                                        ? Colors.orange
                                        : null,
                                  ),
                                )),
                                DataCell(Text(
                                  '${tenant.peakRps}/${tenant.rpsLimit}',
                                  style: TextStyle(
                                    color: tenant.rpsOverage > 0 ? Colors.orange : null,
                                  ),
                                )),
                                DataCell(Text(
                                  tenant.formattedRpsOverage,
                                  style: TextStyle(
                                    color: tenant.rpsOverageCharge > 0
                                        ? Colors.orange
                                        : null,
                                  ),
                                )),
                                DataCell(Text(
                                  tenant.formattedTotal,
                                  style: const TextStyle(fontWeight: FontWeight.bold),
                                )),
                                DataCell(
                                  IconButton(
                                    onPressed: () {
                                      final billingState = ref.read(billingProvider);
                                      showInvoiceDialog(
                                        context: context,
                                        tenantBilling: tenant,
                                        invoiceConfig: billingState.invoiceConfig,
                                        period: month.period,
                                        onSendEmail: () async {
                                          // Show sending indicator
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            const SnackBar(
                                              content: Row(
                                                children: [
                                                  SizedBox(
                                                    width: 16,
                                                    height: 16,
                                                    child: CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                      color: Colors.white,
                                                    ),
                                                  ),
                                                  SizedBox(width: 12),
                                                  Text('Sending invoice...'),
                                                ],
                                              ),
                                              duration: Duration(seconds: 10),
                                            ),
                                          );

                                          // Send the invoice
                                          final result = await ref
                                              .read(billingProvider.notifier)
                                              .sendInvoice(tenant.tenantId, period: month.period);

                                          // Clear the sending indicator and show result
                                          if (context.mounted) {
                                            ScaffoldMessenger.of(context).hideCurrentSnackBar();
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  result['success'] == true
                                                      ? 'Invoice sent to ${tenant.tenantId}'
                                                      : 'Failed to send invoice: ${result['error']}',
                                                ),
                                                backgroundColor:
                                                    result['success'] == true ? Colors.green : Colors.red,
                                              ),
                                            );
                                          }
                                        },
                                      );
                                    },
                                    icon: const Icon(Icons.receipt_long, size: 18),
                                    tooltip: 'View Invoice',
                                  ),
                                ),
                              ],
                            );
                          }).toList(),
                        ),
                      ),
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================
// INVOICE CONFIGURATION CARD
// ============================================================

class _InvoiceConfigCard extends ConsumerStatefulWidget {
  final InvoiceConfig config;
  final bool isDirty;
  final bool isDark;

  const _InvoiceConfigCard({
    required this.config,
    required this.isDirty,
    required this.isDark,
  });

  @override
  ConsumerState<_InvoiceConfigCard> createState() => _InvoiceConfigCardState();
}

class _InvoiceConfigCardState extends ConsumerState<_InvoiceConfigCard> {
  late TextEditingController _companyNameController;
  late TextEditingController _companyAddressController;
  late TextEditingController _companyEmailController;
  late TextEditingController _companyPhoneController;
  late TextEditingController _taxIdController;
  late TextEditingController _invoicePrefixController;
  late TextEditingController _paymentTermsController;
  late TextEditingController _bankNameController;
  late TextEditingController _bankAccountController;
  late TextEditingController _bankRoutingController;
  late TextEditingController _paymentInstructionsController;
  late TextEditingController _footerNotesController;

  @override
  void initState() {
    super.initState();
    _initControllers();
  }

  void _initControllers() {
    _companyNameController = TextEditingController(text: widget.config.companyName);
    _companyAddressController = TextEditingController(text: widget.config.companyAddress);
    _companyEmailController = TextEditingController(text: widget.config.companyEmail);
    _companyPhoneController = TextEditingController(text: widget.config.companyPhone);
    _taxIdController = TextEditingController(text: widget.config.taxId);
    _invoicePrefixController = TextEditingController(text: widget.config.invoicePrefix);
    _paymentTermsController = TextEditingController(text: widget.config.paymentTerms);
    _bankNameController = TextEditingController(text: widget.config.bankName);
    _bankAccountController = TextEditingController(text: widget.config.bankAccount);
    _bankRoutingController = TextEditingController(text: widget.config.bankRouting);
    _paymentInstructionsController = TextEditingController(text: widget.config.paymentInstructions);
    _footerNotesController = TextEditingController(text: widget.config.footerNotes);
  }

  @override
  void didUpdateWidget(covariant _InvoiceConfigCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Only update if config changed from external source (e.g., reload)
    if (!widget.isDirty && oldWidget.config != widget.config) {
      _companyNameController.text = widget.config.companyName;
      _companyAddressController.text = widget.config.companyAddress;
      _companyEmailController.text = widget.config.companyEmail;
      _companyPhoneController.text = widget.config.companyPhone;
      _taxIdController.text = widget.config.taxId;
      _invoicePrefixController.text = widget.config.invoicePrefix;
      _paymentTermsController.text = widget.config.paymentTerms;
      _bankNameController.text = widget.config.bankName;
      _bankAccountController.text = widget.config.bankAccount;
      _bankRoutingController.text = widget.config.bankRouting;
      _paymentInstructionsController.text = widget.config.paymentInstructions;
      _footerNotesController.text = widget.config.footerNotes;
    }
  }

  @override
  void dispose() {
    _companyNameController.dispose();
    _companyAddressController.dispose();
    _companyEmailController.dispose();
    _companyPhoneController.dispose();
    _taxIdController.dispose();
    _invoicePrefixController.dispose();
    _paymentTermsController.dispose();
    _bankNameController.dispose();
    _bankAccountController.dispose();
    _bankRoutingController.dispose();
    _paymentInstructionsController.dispose();
    _footerNotesController.dispose();
    super.dispose();
  }

  void _updateConfig() {
    ref.read(billingProvider.notifier).updateInvoiceConfig(
          widget.config.copyWith(
            companyName: _companyNameController.text,
            companyAddress: _companyAddressController.text,
            companyEmail: _companyEmailController.text,
            companyPhone: _companyPhoneController.text,
            taxId: _taxIdController.text,
            invoicePrefix: _invoicePrefixController.text,
            paymentTerms: _paymentTermsController.text,
            bankName: _bankNameController.text,
            bankAccount: _bankAccountController.text,
            bankRouting: _bankRoutingController.text,
            paymentInstructions: _paymentInstructionsController.text,
            footerNotes: _footerNotesController.text,
          ),
        );
  }

  Future<void> _saveConfig() async {
    await ref.read(billingProvider.notifier).saveInvoiceConfig();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invoice configuration saved')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;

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
          // Header
          Row(
            children: [
              const Icon(Icons.receipt_long, size: 24),
              const SizedBox(width: 12),
              Text(
                'Invoice Configuration',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const Spacer(),
              if (widget.isDirty)
                ElevatedButton(
                  onPressed: _saveConfig,
                  child: const Text('Save'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Configure your company details and payment information for invoices',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
          ),
          const SizedBox(height: 24),

          // Company Details Section
          Text(
            'COMPANY DETAILS',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _companyNameController,
                  decoration: const InputDecoration(
                    labelText: 'Company Name',
                    hintText: 'Your company name',
                    prefixIcon: Icon(Icons.business),
                  ),
                  onChanged: (_) => _updateConfig(),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: TextFormField(
                  controller: _taxIdController,
                  decoration: const InputDecoration(
                    labelText: 'Tax ID / VAT',
                    hintText: 'Tax identification number',
                    prefixIcon: Icon(Icons.tag),
                  ),
                  onChanged: (_) => _updateConfig(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _companyAddressController,
            decoration: const InputDecoration(
              labelText: 'Company Address',
              hintText: 'Full business address',
              prefixIcon: Icon(Icons.location_on),
            ),
            maxLines: 2,
            onChanged: (_) => _updateConfig(),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _companyEmailController,
                  decoration: const InputDecoration(
                    labelText: 'Contact Email',
                    hintText: 'billing@company.com',
                    prefixIcon: Icon(Icons.email),
                  ),
                  onChanged: (_) => _updateConfig(),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: TextFormField(
                  controller: _companyPhoneController,
                  decoration: const InputDecoration(
                    labelText: 'Contact Phone',
                    hintText: '+1 555 123 4567',
                    prefixIcon: Icon(Icons.phone),
                  ),
                  onChanged: (_) => _updateConfig(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 32),

          // Payment Details Section
          Text(
            'PAYMENT DETAILS',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _bankNameController,
                  decoration: const InputDecoration(
                    labelText: 'Bank Name',
                    hintText: 'Bank or payment provider',
                    prefixIcon: Icon(Icons.account_balance),
                  ),
                  onChanged: (_) => _updateConfig(),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: TextFormField(
                  controller: _paymentTermsController,
                  decoration: const InputDecoration(
                    labelText: 'Payment Terms',
                    hintText: 'Net 30, Due on receipt, etc.',
                    prefixIcon: Icon(Icons.schedule),
                  ),
                  onChanged: (_) => _updateConfig(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _bankAccountController,
                  decoration: const InputDecoration(
                    labelText: 'Account Number',
                    hintText: 'Bank account number',
                    prefixIcon: Icon(Icons.numbers),
                  ),
                  onChanged: (_) => _updateConfig(),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: TextFormField(
                  controller: _bankRoutingController,
                  decoration: const InputDecoration(
                    labelText: 'Routing / SWIFT',
                    hintText: 'Routing or SWIFT code',
                    prefixIcon: Icon(Icons.swap_horiz),
                  ),
                  onChanged: (_) => _updateConfig(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _paymentInstructionsController,
            decoration: const InputDecoration(
              labelText: 'Payment Instructions',
              hintText: 'Additional payment instructions or notes',
              prefixIcon: Icon(Icons.info_outline),
            ),
            maxLines: 2,
            onChanged: (_) => _updateConfig(),
          ),
          const SizedBox(height: 32),

          // Invoice Settings Section
          Text(
            'INVOICE SETTINGS',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              SizedBox(
                width: 200,
                child: TextFormField(
                  controller: _invoicePrefixController,
                  decoration: const InputDecoration(
                    labelText: 'Invoice # Prefix',
                    hintText: 'INV-',
                    prefixIcon: Icon(Icons.tag),
                  ),
                  onChanged: (_) => _updateConfig(),
                ),
              ),
              const SizedBox(width: 16),
              Text(
                'Example: ${_invoicePrefixController.text}2026-01-acme',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _footerNotesController,
            decoration: const InputDecoration(
              labelText: 'Footer Notes',
              hintText: 'Text that appears at the bottom of all invoices',
              prefixIcon: Icon(Icons.notes),
            ),
            maxLines: 2,
            onChanged: (_) => _updateConfig(),
          ),
          const SizedBox(height: 24),

          // Auto-send checkbox
          Container(
            decoration: BoxDecoration(
              color: isDark
                  ? AppTheme.darkBg
                  : AppTheme.lightBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
              ),
            ),
            child: CheckboxListTile(
              value: widget.config.autoSendEmails,
              onChanged: (value) {
                ref.read(billingProvider.notifier).updateInvoiceConfig(
                      widget.config.copyWith(autoSendEmails: value ?? false),
                    );
              },
              title: const Text('Auto-send invoices'),
              subtitle: Text(
                'Automatically email invoices to tenants when billing period ends',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: isDark
                          ? AppTheme.darkTextSecondary
                          : AppTheme.lightTextSecondary,
                    ),
              ),
              secondary: Icon(
                Icons.send,
                color: widget.config.autoSendEmails
                    ? AppTheme.primary
                    : (isDark
                        ? AppTheme.darkTextSecondary
                        : AppTheme.lightTextSecondary),
              ),
              controlAffinity: ListTileControlAffinity.leading,
            ),
          ),
        ],
      ),
    );
  }
}
