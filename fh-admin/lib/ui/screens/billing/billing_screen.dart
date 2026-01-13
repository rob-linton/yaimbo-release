import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;

import '../../../providers/billing_provider.dart';
import '../../../providers/auth_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/stat_card.dart';

class BillingScreen extends ConsumerStatefulWidget {
  const BillingScreen({super.key});

  @override
  ConsumerState<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends ConsumerState<BillingScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(billingProvider.notifier).loadAll();
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final billingState = ref.watch(billingProvider);

    return Padding(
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
                      'Billing Report',
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Tenant billing summary for agency invoicing (Super-Admin only)',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: isDark
                                ? AppTheme.darkTextSecondary
                                : AppTheme.lightTextSecondary,
                          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              OutlinedButton.icon(
                onPressed: _exportCsv,
                icon: const Icon(Icons.download, size: 18),
                label: const Text('Export CSV'),
              ),
              const SizedBox(width: 8),
              IconButton(
                icon: const Icon(Icons.refresh),
                onPressed: () => ref.read(billingProvider.notifier).loadAll(),
                tooltip: 'Refresh',
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Content
          Expanded(
            child: billingState.isLoading
                ? const Center(child: CircularProgressIndicator())
                : billingState.error != null
                    ? _buildError(billingState.error!, isDark)
                    : _buildContent(billingState, isDark),
          ),
        ],
      ),
    );
  }

  Widget _buildError(String error, bool isDark) {
    return Center(
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: AppTheme.error.withAlpha(25),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppTheme.error.withAlpha(50)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, color: AppTheme.error, size: 48),
            const SizedBox(height: 16),
            Text(error),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => ref.read(billingProvider.notifier).loadAll(),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(BillingState state, bool isDark) {
    final summary = state.summary;
    final report = state.report;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Summary stats
          if (summary != null) ...[
            _buildSummaryCards(summary, isDark),
            const SizedBox(height: 24),
            _buildPresetSummaryTable(summary, isDark),
            const SizedBox(height: 24),
          ],

          // Tenant details
          if (report != null) ...[
            _buildTenantDetailsTable(report, isDark),
          ],
        ],
      ),
    );
  }

  Widget _buildSummaryCards(BillingSummary summary, bool isDark) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: StatCard(
              title: 'Total Tenants',
              value: '${summary.totalTenants}',
              subtitle: 'Billable accounts',
              icon: Icons.business,
              color: AppTheme.primary,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: StatCard(
              title: 'Monthly Revenue',
              value: summary.totalMonthlyFormatted,
              subtitle: 'All tenants combined',
              icon: Icons.attach_money,
              color: AppTheme.success,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: StatCard(
              title: 'Yearly Revenue',
              value: summary.totalYearlyFormatted,
              subtitle: 'If billed annually',
              icon: Icons.calendar_today,
              color: AppTheme.info,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: StatCard(
              title: 'Report Generated',
              value: DateFormat('MMM d').format(summary.generatedAtDateTime),
              subtitle: DateFormat('h:mm a').format(summary.generatedAtDateTime),
              icon: Icons.schedule,
              color: AppTheme.warning,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPresetSummaryTable(BillingSummary summary, bool isDark) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Revenue by Preset Level',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              'Summary of tenants grouped by quota preset',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: isDark
                        ? AppTheme.darkTextSecondary
                        : AppTheme.lightTextSecondary,
                  ),
            ),
            const SizedBox(height: 16),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingTextStyle: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : Colors.black87,
                ),
                columns: const [
                  DataColumn(label: Text('Level')),
                  DataColumn(label: Text('Preset Name')),
                  DataColumn(label: Text('Unit Price'), numeric: true),
                  DataColumn(label: Text('Tenants'), numeric: true),
                  DataColumn(label: Text('Monthly Subtotal'), numeric: true),
                  DataColumn(label: Text('Yearly Subtotal'), numeric: true),
                ],
                rows: [
                  ...summary.byPreset.map((preset) {
                    return DataRow(
                      cells: [
                        DataCell(
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: _getPresetColor(preset.level).withAlpha(25),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'L${preset.level}',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: _getPresetColor(preset.level),
                              ),
                            ),
                          ),
                        ),
                        DataCell(Text(preset.name)),
                        DataCell(Text(preset.priceMonthlyFormatted)),
                        DataCell(
                          Text(
                            '${preset.tenantCount}',
                            style: const TextStyle(fontWeight: FontWeight.w500),
                          ),
                        ),
                        DataCell(
                          Text(
                            preset.subtotalMonthlyFormatted,
                            style: TextStyle(
                              color: AppTheme.success,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            preset.subtotalYearlyFormatted,
                            style: TextStyle(
                              color: AppTheme.info,
                            ),
                          ),
                        ),
                      ],
                    );
                  }),
                  // Total row
                  DataRow(
                    color: WidgetStateProperty.all(
                      isDark
                          ? Colors.white.withAlpha(10)
                          : Colors.black.withAlpha(10),
                    ),
                    cells: [
                      const DataCell(SizedBox()),
                      DataCell(
                        Text(
                          'TOTAL',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: isDark ? Colors.white : Colors.black87,
                          ),
                        ),
                      ),
                      const DataCell(SizedBox()),
                      DataCell(
                        Text(
                          '${summary.totalTenants}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      DataCell(
                        Text(
                          summary.totalMonthlyFormatted,
                          style: TextStyle(
                            color: AppTheme.success,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      DataCell(
                        Text(
                          summary.totalYearlyFormatted,
                          style: TextStyle(
                            color: AppTheme.info,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTenantDetailsTable(BillingReport report, bool isDark) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Tenant Details',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${report.tenants.length} tenants • Generated ${DateFormat('MMM d, y h:mm a').format(report.generatedAtDateTime)}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: isDark
                                  ? AppTheme.darkTextSecondary
                                  : AppTheme.lightTextSecondary,
                            ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingTextStyle: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : Colors.black87,
                ),
                columns: const [
                  DataColumn(label: Text('Tenant')),
                  DataColumn(label: Text('Name')),
                  DataColumn(label: Text('Email')),
                  DataColumn(label: Text('Preset')),
                  DataColumn(label: Text('Monthly'), numeric: true),
                  DataColumn(label: Text('Bandwidth'), numeric: true),
                  DataColumn(label: Text('Peak RPS'), numeric: true),
                  DataColumn(label: Text('Status')),
                ],
                rows: report.tenants.map((tenant) {
                  return DataRow(
                    cells: [
                      DataCell(
                        Text(
                          tenant.tenantId,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      DataCell(
                        Text(tenant.tenantName ?? '-'),
                      ),
                      DataCell(
                        Text(
                          tenant.email ?? '-',
                          style: TextStyle(
                            color: isDark
                                ? AppTheme.darkTextSecondary
                                : AppTheme.lightTextSecondary,
                          ),
                        ),
                      ),
                      DataCell(
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color:
                                _getPresetColor(tenant.presetLevel).withAlpha(25),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'L${tenant.presetLevel} ${tenant.presetName}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: _getPresetColor(tenant.presetLevel),
                            ),
                          ),
                        ),
                      ),
                      DataCell(
                        Text(
                          tenant.priceMonthlyFormatted,
                          style: TextStyle(
                            color: AppTheme.success,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      DataCell(
                        Text(tenant.bandwidthFormatted),
                      ),
                      DataCell(
                        Text('${tenant.peakRps}'),
                      ),
                      DataCell(
                        _buildStatusBadge(tenant.status, tenant.hasWarnings),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusBadge(String status, bool hasWarnings) {
    Color color;
    IconData? icon;
    String label = status;

    switch (status) {
      case 'active':
        color = AppTheme.success;
        icon = Icons.check_circle;
        label = 'Active';
        break;
      case 'warning':
        color = AppTheme.warning;
        icon = Icons.warning;
        label = 'Warning';
        break;
      case 'disabled':
        color = AppTheme.error;
        icon = Icons.cancel;
        label = 'Disabled';
        break;
      case 'suspended':
        color = AppTheme.error;
        icon = Icons.block;
        label = 'Suspended';
        break;
      default:
        color = AppTheme.darkTextSecondary;
        label = status;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withAlpha(25),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Color _getPresetColor(String level) {
    switch (level) {
      case '1':
        return AppTheme.darkTextSecondary;
      case '2':
        return AppTheme.info;
      case '3':
        return AppTheme.primary;
      case '4':
        return AppTheme.warning;
      default:
        return AppTheme.darkTextSecondary;
    }
  }

  void _exportCsv() async {
    final apiClient = ref.read(apiClientProvider);
    final token = apiClient.token;

    if (token == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Not authenticated'),
          backgroundColor: AppTheme.error,
        ),
      );
      return;
    }

    // Create download URL with auth
    final baseUrl = apiClient.baseUrl;
    final url = '$baseUrl/api/billing/export';

    // Use anchor element with auth header via fetch
    final anchor = html.AnchorElement();

    try {
      // Fetch the CSV with auth header
      final response = await html.HttpRequest.request(
        url,
        method: 'GET',
        requestHeaders: {'Authorization': 'Bearer $token'},
      );

      // Create blob and download
      final blob = html.Blob([response.responseText], 'text/csv');
      final downloadUrl = html.Url.createObjectUrlFromBlob(blob);

      anchor.href = downloadUrl;
      anchor.download = 'billing-report-${DateFormat('yyyy-MM-dd').format(DateTime.now())}.csv';
      anchor.click();

      html.Url.revokeObjectUrl(downloadUrl);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to export CSV: $e'),
            backgroundColor: AppTheme.error,
          ),
        );
      }
    }
  }
}
