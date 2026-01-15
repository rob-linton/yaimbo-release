import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../providers/billing_provider.dart';
import '../../theme/app_theme.dart';

/// Shows an invoice dialog for a tenant's billing data.
///
/// [tenantBilling] - The tenant's billing data
/// [invoiceConfig] - Agency invoice configuration
/// [period] - Billing period (e.g., "2026-01" or "current")
/// [onSendEmail] - Callback when "Email Invoice" is clicked (null to hide button)
void showInvoiceDialog({
  required BuildContext context,
  required TenantBilling tenantBilling,
  required InvoiceConfig invoiceConfig,
  required String period,
  VoidCallback? onSendEmail,
}) {
  showDialog(
    context: context,
    builder: (context) => InvoiceDialog(
      tenantBilling: tenantBilling,
      invoiceConfig: invoiceConfig,
      period: period,
      onSendEmail: onSendEmail,
    ),
  );
}

class InvoiceDialog extends ConsumerWidget {
  final TenantBilling tenantBilling;
  final InvoiceConfig invoiceConfig;
  final String period;
  final VoidCallback? onSendEmail;

  const InvoiceDialog({
    super.key,
    required this.tenantBilling,
    required this.invoiceConfig,
    required this.period,
    this.onSendEmail,
  });

  String get _invoiceNumber {
    final prefix = invoiceConfig.invoicePrefix.isNotEmpty
        ? invoiceConfig.invoicePrefix
        : 'INV-';
    return '$prefix$period-${tenantBilling.tenantId}';
  }

  String get _formattedPeriod {
    if (period == 'current') {
      final now = DateTime.now();
      return DateFormat('MMMM yyyy').format(now);
    }
    // Parse YYYY-MM format
    final parts = period.split('-');
    if (parts.length == 2) {
      final year = int.tryParse(parts[0]) ?? DateTime.now().year;
      final month = int.tryParse(parts[1]) ?? DateTime.now().month;
      return DateFormat('MMMM yyyy').format(DateTime(year, month));
    }
    return period;
  }

  String get _formattedDate {
    return DateFormat('MMMM d, yyyy').format(DateTime.now());
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Dialog(
      backgroundColor: isDark ? AppTheme.darkSurface : Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Container(
        width: 700,
        constraints: const BoxConstraints(maxHeight: 800),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildHeader(context, isDark),
                      const SizedBox(height: 32),
                      _buildParties(context, isDark),
                      const SizedBox(height: 32),
                      _buildLineItems(context, isDark),
                      const SizedBox(height: 24),
                      _buildUsageSummary(context, isDark),
                      const SizedBox(height: 24),
                      if (invoiceConfig.bankName.isNotEmpty ||
                          invoiceConfig.paymentInstructions.isNotEmpty)
                        _buildPaymentDetails(context, isDark),
                      if (invoiceConfig.footerNotes.isNotEmpty) ...[
                        const SizedBox(height: 24),
                        _buildFooter(context, isDark),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            _buildActions(context, isDark),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, bool isDark) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Logo placeholder or company name
        if (invoiceConfig.companyName.isNotEmpty)
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  invoiceConfig.companyName,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                if (invoiceConfig.companyAddress.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    invoiceConfig.companyAddress,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: isDark
                              ? AppTheme.darkTextSecondary
                              : AppTheme.lightTextSecondary,
                        ),
                  ),
                ],
              ],
            ),
          )
        else
          const Expanded(child: SizedBox()),
        // Invoice details
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              'INVOICE',
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: AppTheme.primary,
                  ),
            ),
            const SizedBox(height: 8),
            _buildHeaderDetail(context, isDark, 'Invoice #:', _invoiceNumber),
            _buildHeaderDetail(context, isDark, 'Date:', _formattedDate),
            _buildHeaderDetail(context, isDark, 'Period:', _formattedPeriod),
          ],
        ),
      ],
    );
  }

  Widget _buildHeaderDetail(
      BuildContext context, bool isDark, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
          ),
        ],
      ),
    );
  }

  Widget _buildParties(BuildContext context, bool isDark) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // FROM
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'FROM',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: isDark
                          ? AppTheme.darkTextSecondary
                          : AppTheme.lightTextSecondary,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.2,
                    ),
              ),
              const SizedBox(height: 8),
              if (invoiceConfig.companyName.isNotEmpty)
                Text(
                  invoiceConfig.companyName,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
              if (invoiceConfig.companyAddress.isNotEmpty)
                Text(
                  invoiceConfig.companyAddress,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              if (invoiceConfig.companyEmail.isNotEmpty)
                Text(
                  invoiceConfig.companyEmail,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              if (invoiceConfig.companyPhone.isNotEmpty)
                Text(
                  invoiceConfig.companyPhone,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              if (invoiceConfig.taxId.isNotEmpty)
                Text(
                  'Tax ID: ${invoiceConfig.taxId}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: isDark
                            ? AppTheme.darkTextSecondary
                            : AppTheme.lightTextSecondary,
                      ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 32),
        // BILL TO
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'BILL TO',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: isDark
                          ? AppTheme.darkTextSecondary
                          : AppTheme.lightTextSecondary,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.2,
                    ),
              ),
              const SizedBox(height: 8),
              Text(
                tenantBilling.tenantId,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
              Text(
                'Plan: ${tenantBilling.presetName}',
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
    );
  }

  Widget _buildLineItems(BuildContext context, bool isDark) {
    final lineItems = <_LineItem>[
      _LineItem(
        description: '${tenantBilling.presetName} Plan',
        quantity: '1',
        rate: tenantBilling.formattedPresetPrice,
        amount: tenantBilling.formattedPresetPrice,
      ),
    ];

    if (tenantBilling.bandwidthOverageGb > 0) {
      lineItems.add(_LineItem(
        description: 'Bandwidth Overage',
        quantity: '${tenantBilling.bandwidthOverageGb} GB',
        rate: 'per GB',
        amount: tenantBilling.formattedBandwidthOverage,
      ));
    }

    if (tenantBilling.rpsOverage > 0) {
      lineItems.add(_LineItem(
        description: 'RPS Overage',
        quantity: '${tenantBilling.rpsOverage}',
        rate: 'per 100 RPS',
        amount: tenantBilling.formattedRpsOverage,
      ));
    }

    return Column(
      children: [
        // Header
        Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
          decoration: BoxDecoration(
            color: isDark ? AppTheme.darkBg : Colors.grey[100],
            borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
          ),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: Text(
                  'DESCRIPTION',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.2,
                      ),
                ),
              ),
              Expanded(
                child: Text(
                  'QTY',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.2,
                      ),
                ),
              ),
              Expanded(
                child: Text(
                  'RATE',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.2,
                      ),
                ),
              ),
              Expanded(
                child: Text(
                  'AMOUNT',
                  textAlign: TextAlign.right,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.2,
                      ),
                ),
              ),
            ],
          ),
        ),
        // Line items
        ...lineItems.map((item) => Container(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: isDark ? AppTheme.darkBorder : Colors.grey[300]!,
                  ),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Text(item.description),
                  ),
                  Expanded(
                    child: Text(
                      item.quantity,
                      textAlign: TextAlign.center,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      item.rate,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: isDark
                                ? AppTheme.darkTextSecondary
                                : AppTheme.lightTextSecondary,
                          ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      item.amount,
                      textAlign: TextAlign.right,
                      style: const TextStyle(fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
              ),
            )),
        // Totals
        Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    'Subtotal:',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(width: 32),
                  SizedBox(
                    width: 100,
                    child: Text(
                      tenantBilling.formattedTotal,
                      textAlign: TextAlign.right,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    'Tax (0%):',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: isDark
                              ? AppTheme.darkTextSecondary
                              : AppTheme.lightTextSecondary,
                        ),
                  ),
                  const SizedBox(width: 32),
                  SizedBox(
                    width: 100,
                    child: Text(
                      '\$0.00',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: isDark
                            ? AppTheme.darkTextSecondary
                            : AppTheme.lightTextSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Divider(),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    'TOTAL:',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  const SizedBox(width: 32),
                  SizedBox(
                    width: 100,
                    child: Text(
                      tenantBilling.formattedTotal,
                      textAlign: TextAlign.right,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: AppTheme.primary,
                          ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildUsageSummary(BuildContext context, bool isDark) {
    final bandwidthPercent = tenantBilling.bandwidthLimitGb > 0
        ? (tenantBilling.bandwidthUsedGb / tenantBilling.bandwidthLimitGb)
            .clamp(0.0, 1.5)
        : 0.0;
    final rpsPercent = tenantBilling.rpsLimit > 0
        ? (tenantBilling.peakRps / tenantBilling.rpsLimit).clamp(0.0, 1.5)
        : 0.0;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkBg : Colors.grey[50],
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark ? AppTheme.darkBorder : Colors.grey[200]!,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'USAGE SUMMARY',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                ),
          ),
          const SizedBox(height: 16),
          _buildUsageBar(
            context,
            isDark,
            'Bandwidth',
            '${tenantBilling.bandwidthUsedGb} GB / ${tenantBilling.bandwidthLimitGb == 0 ? '∞' : '${tenantBilling.bandwidthLimitGb} GB'}',
            bandwidthPercent,
          ),
          const SizedBox(height: 12),
          _buildUsageBar(
            context,
            isDark,
            'Peak RPS',
            '${tenantBilling.peakRps} / ${tenantBilling.rpsLimit == 0 ? '∞' : tenantBilling.rpsLimit}',
            rpsPercent,
          ),
        ],
      ),
    );
  }

  Widget _buildUsageBar(
    BuildContext context,
    bool isDark,
    String label,
    String value,
    double percent,
  ) {
    // Use softer colors for invoice (historical data, not a live warning)
    // Primary color for normal usage, amber for overage
    Color barColor;
    if (percent <= 1.0) {
      barColor = AppTheme.primary;
    } else {
      barColor = Colors.amber;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: Theme.of(context).textTheme.bodyMedium),
            Text(
              value,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: isDark
                        ? AppTheme.darkTextSecondary
                        : AppTheme.lightTextSecondary,
                  ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: percent.clamp(0.0, 1.0),
            minHeight: 8,
            backgroundColor: isDark ? Colors.grey[800] : Colors.grey[300],
            valueColor: AlwaysStoppedAnimation(barColor),
          ),
        ),
      ],
    );
  }

  Widget _buildPaymentDetails(BuildContext context, bool isDark) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(
          color: isDark ? AppTheme.darkBorder : Colors.grey[300]!,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'PAYMENT DETAILS',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                ),
          ),
          const SizedBox(height: 12),
          if (invoiceConfig.bankName.isNotEmpty) ...[
            Text(
              invoiceConfig.bankName,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
            ),
            if (invoiceConfig.bankAccount.isNotEmpty)
              Text(
                'Account: ${invoiceConfig.bankAccount}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            if (invoiceConfig.bankRouting.isNotEmpty)
              Text(
                'Routing: ${invoiceConfig.bankRouting}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
          if (invoiceConfig.paymentInstructions.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              invoiceConfig.paymentInstructions,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontStyle: FontStyle.italic,
                  ),
            ),
          ],
          if (invoiceConfig.paymentTerms.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Terms: ${invoiceConfig.paymentTerms}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFooter(BuildContext context, bool isDark) {
    return Text(
      invoiceConfig.footerNotes,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: isDark
                ? AppTheme.darkTextSecondary
                : AppTheme.lightTextSecondary,
            fontStyle: FontStyle.italic,
          ),
      textAlign: TextAlign.center,
    );
  }

  Widget _buildActions(BuildContext context, bool isDark) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: isDark ? AppTheme.darkBorder : Colors.grey[300]!,
          ),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (onSendEmail != null) ...[
            ElevatedButton.icon(
              onPressed: () {
                Navigator.of(context).pop();
                onSendEmail!();
              },
              icon: const Icon(Icons.email, size: 18),
              label: const Text('Email Invoice'),
            ),
            const SizedBox(width: 12),
          ],
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

class _LineItem {
  final String description;
  final String quantity;
  final String rate;
  final String amount;

  const _LineItem({
    required this.description,
    required this.quantity,
    required this.rate,
    required this.amount,
  });
}
