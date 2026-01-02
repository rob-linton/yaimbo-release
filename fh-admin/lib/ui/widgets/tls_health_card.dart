import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/tls_provider.dart';
import '../theme/app_theme.dart';

/// A compact TLS health summary card for dashboard display
class TlsHealthCard extends ConsumerStatefulWidget {
  /// Height of the card (matches dashboard metric cards)
  final double? height;

  /// Whether to use dark theme styling (for dashboard)
  final bool darkMode;

  const TlsHealthCard({
    super.key,
    this.height,
    this.darkMode = false,
  });

  @override
  ConsumerState<TlsHealthCard> createState() => _TlsHealthCardState();
}

class _TlsHealthCardState extends ConsumerState<TlsHealthCard> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(tlsSummaryProvider.notifier).loadSummary();
    });
  }

  @override
  Widget build(BuildContext context) {
    final tlsSummary = ref.watch(tlsSummaryProvider);
    final isDark = widget.darkMode || Theme.of(context).brightness == Brightness.dark;

    return Container(
      height: widget.height,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161B22) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF30363D) : AppTheme.lightBorder,
        ),
      ),
      child: tlsSummary.isLoading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header
                Row(
                  children: [
                    Icon(
                      Icons.security,
                      color: _getStatusColor(tlsSummary),
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'TLS Certificates',
                      style: TextStyle(
                        color: isDark ? Colors.white70 : AppTheme.lightTextSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      onTap: () => context.go('/domains'),
                      borderRadius: BorderRadius.circular(4),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Manage',
                              style: TextStyle(
                                color: AppTheme.primary,
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              Icons.arrow_forward,
                              color: AppTheme.primary,
                              size: 12,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Stats
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _buildStatColumn(
                        value: tlsSummary.activeCount.toString(),
                        label: 'Active',
                        color: AppTheme.success,
                        isDark: isDark,
                      ),
                      _buildStatColumn(
                        value: tlsSummary.expiringSoonCount.toString(),
                        label: 'Expiring',
                        color: tlsSummary.expiringSoonCount > 0 ? AppTheme.warning : Colors.grey,
                        isDark: isDark,
                      ),
                      _buildStatColumn(
                        value: tlsSummary.errorCount.toString(),
                        label: 'Failed',
                        color: tlsSummary.errorCount > 0 ? AppTheme.error : Colors.grey,
                        isDark: isDark,
                      ),
                    ],
                  ),
                ),

                // Expiring domains preview
                if (tlsSummary.expiringDomains.isNotEmpty) ...[
                  const Divider(height: 16),
                  Text(
                    tlsSummary.expiringDomains.length == 1
                        ? '${tlsSummary.expiringDomains.first['domain']} expires in ${tlsSummary.expiringDomains.first['days_until_expiry']}d'
                        : '${tlsSummary.expiringDomains.length} domains expiring soon',
                    style: TextStyle(
                      color: AppTheme.warning,
                      fontSize: 11,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
    );
  }

  Color _getStatusColor(TlsSummaryState summary) {
    if (summary.errorCount > 0) return AppTheme.error;
    if (summary.expiringSoonCount > 0) return AppTheme.warning;
    if (summary.activeCount > 0) return AppTheme.success;
    return Colors.grey;
  }

  Widget _buildStatColumn({
    required String value,
    required String label,
    required Color color,
    required bool isDark,
  }) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: 24,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            color: isDark ? Colors.white54 : AppTheme.lightTextSecondary,
            fontSize: 11,
          ),
        ),
      ],
    );
  }
}

/// A full TLS health summary card with more details
class TlsHealthSummaryCard extends ConsumerStatefulWidget {
  const TlsHealthSummaryCard({super.key});

  @override
  ConsumerState<TlsHealthSummaryCard> createState() => _TlsHealthSummaryCardState();
}

class _TlsHealthSummaryCardState extends ConsumerState<TlsHealthSummaryCard> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(tlsSummaryProvider.notifier).loadSummary();
    });
  }

  @override
  Widget build(BuildContext context) {
    final tlsSummary = ref.watch(tlsSummaryProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                Icon(
                  Icons.security,
                  color: AppTheme.primary,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Text(
                  'TLS Certificates',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: () => context.go('/domains'),
                  icon: const Icon(Icons.settings, size: 16),
                  label: const Text('Manage'),
                ),
              ],
            ),
            const SizedBox(height: 16),

            if (tlsSummary.isLoading)
              const Center(child: CircularProgressIndicator())
            else ...[
              // Stats row
              Row(
                children: [
                  _buildStatusTile(
                    icon: Icons.check_circle,
                    color: AppTheme.success,
                    count: tlsSummary.activeCount,
                    label: 'Active',
                    isDark: isDark,
                  ),
                  const SizedBox(width: 16),
                  _buildStatusTile(
                    icon: Icons.warning,
                    color: AppTheme.warning,
                    count: tlsSummary.expiringSoonCount,
                    label: 'Expiring Soon',
                    isDark: isDark,
                  ),
                  const SizedBox(width: 16),
                  _buildStatusTile(
                    icon: Icons.error,
                    color: AppTheme.error,
                    count: tlsSummary.errorCount,
                    label: 'Failed',
                    isDark: isDark,
                  ),
                ],
              ),

              // Expiring domains list
              if (tlsSummary.expiringDomains.isNotEmpty) ...[
                const SizedBox(height: 16),
                const Divider(),
                const SizedBox(height: 12),
                Text(
                  'Domains expiring within 30 days:',
                  style: TextStyle(
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 8),
                ...tlsSummary.expiringDomains.take(5).map((domain) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Icon(Icons.schedule, color: AppTheme.warning, size: 16),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              domain['domain'] as String,
                              style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                            ),
                          ),
                          Text(
                            '${domain['days_until_expiry']} days',
                            style: TextStyle(
                              color: AppTheme.warning,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(width: 8),
                          TextButton(
                            onPressed: () {},
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text('Renew', style: TextStyle(fontSize: 12)),
                          ),
                        ],
                      ),
                    )),
                if (tlsSummary.expiringDomains.length > 5) ...[
                  const SizedBox(height: 8),
                  Text(
                    '+ ${tlsSummary.expiringDomains.length - 5} more',
                    style: TextStyle(
                      color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],

              // No TLS configured message
              if (tlsSummary.totalConfigured == 0) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.info.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppTheme.info.withAlpha(50)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.info_outline, color: AppTheme.info, size: 20),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'No TLS certificates configured. Using self-signed certificate for HTTPS.',
                          style: TextStyle(
                            color: isDark ? AppTheme.darkText : AppTheme.lightText,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStatusTile({
    required IconData icon,
    required Color color,
    required int count,
    required String label,
    required bool isDark,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withAlpha(15),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withAlpha(30)),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 24),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  count.toString(),
                  style: TextStyle(
                    color: color,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  label,
                  style: TextStyle(
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
