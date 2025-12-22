import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/auth_provider.dart';
import '../../../providers/metrics_provider.dart';
import '../../../providers/tenant_provider.dart';
import '../../theme/app_theme.dart';

class ConnectionsScreen extends ConsumerStatefulWidget {
  const ConnectionsScreen({super.key});

  @override
  ConsumerState<ConnectionsScreen> createState() => _ConnectionsScreenState();
}

class _ConnectionsScreenState extends ConsumerState<ConnectionsScreen> {
  String? _selectedTenantId;
  int? _expandedIndex;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final authState = ref.read(authProvider);
      if (authState.isSuperAdmin) {
        ref.read(tenantListProvider.notifier).loadTenants();
      } else if (authState.tenantId != null) {
        setState(() => _selectedTenantId = authState.tenantId);
        _loadConnections();
      }
    });
  }

  void _loadConnections() {
    if (_selectedTenantId != null) {
      ref.read(connectionsProvider(_selectedTenantId!).notifier).loadConnections();
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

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
                      'Top Connections',
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Per-IP behavioral profiles for bot detection',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: isDark
                                ? AppTheme.darkTextSecondary
                                : AppTheme.lightTextSecondary,
                          ),
                    ),
                  ],
                ),
              ),
              if (_selectedTenantId != null) ...[
                _buildSortSelector(isDark),
                const SizedBox(width: 12),
                IconButton(
                  icon: const Icon(Icons.refresh),
                  onPressed: _loadConnections,
                  tooltip: 'Refresh',
                ),
              ],
            ],
          ),

          const SizedBox(height: 24),

          // Tenant selector for super admin
          if (authState.isSuperAdmin) ...[
            _buildTenantSelector(isDark),
            const SizedBox(height: 24),
          ],

          // Main content
          if (_selectedTenantId == null)
            _buildSelectTenantMessage(isDark)
          else
            Expanded(child: _buildConnectionsTable(isDark)),
        ],
      ),
    );
  }

  Widget _buildTenantSelector(bool isDark) {
    final tenantsState = ref.watch(tenantListProvider);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const Icon(Icons.business),
            const SizedBox(width: 12),
            const Text('Select Tenant:'),
            const SizedBox(width: 16),
            Expanded(
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: _selectedTenantId,
                  hint: const Text('Choose a tenant...'),
                  isExpanded: true,
                  items: tenantsState.tenantIds.map((tenantId) {
                    return DropdownMenuItem(
                      value: tenantId,
                      child: Text(tenantId),
                    );
                  }).toList(),
                  onChanged: (value) {
                    setState(() {
                      _selectedTenantId = value;
                      _expandedIndex = null;
                    });
                    if (value != null) {
                      _loadConnections();
                    }
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSortSelector(bool isDark) {
    final state = ref.watch(connectionsProvider(_selectedTenantId!));

    return SegmentedButton<String>(
      segments: const [
        ButtonSegment(
          value: 'requests',
          label: Text('By Requests'),
        ),
        ButtonSegment(
          value: 'errors',
          label: Text('By Errors'),
        ),
      ],
      selected: {state.sortBy},
      onSelectionChanged: (selected) {
        ref.read(connectionsProvider(_selectedTenantId!).notifier)
            .setSortBy(selected.first);
      },
    );
  }

  Widget _buildSelectTenantMessage(bool isDark) {
    return Expanded(
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.people_outline,
              size: 64,
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
            const SizedBox(height: 16),
            Text(
              'Select a tenant to view connection profiles',
              style: TextStyle(
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildConnectionsTable(bool isDark) {
    final state = ref.watch(connectionsProvider(_selectedTenantId!));

    if (state.isLoading && state.connections.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (state.error != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline, size: 48, color: Colors.red[400]),
            const SizedBox(height: 16),
            Text('Error: ${state.error}'),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _loadConnections,
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    if (state.connections.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.analytics_outlined,
              size: 64,
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
            const SizedBox(height: 16),
            Text(
              'No connection data yet',
              style: TextStyle(
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Connection profiles will appear after traffic is received',
              style: TextStyle(
                fontSize: 12,
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
            ),
          ],
        ),
      );
    }

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header with count
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Text(
                  'Showing ${state.connections.length} of ${state.totalTracked} tracked IPs',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: isDark
                            ? AppTheme.darkTextSecondary
                            : AppTheme.lightTextSecondary,
                      ),
                ),
                const Spacer(),
                if (state.isLoading)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          // Table
          Expanded(
            child: SingleChildScrollView(
              child: _buildDataTable(state, isDark),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDataTable(ConnectionsState state, bool isDark) {
    return DataTable(
      headingRowColor: WidgetStateProperty.resolveWith(
        (states) => isDark ? Colors.grey[850] : Colors.grey[100],
      ),
      columnSpacing: 24,
      columns: const [
        DataColumn(label: Text('#')),
        DataColumn(label: Text('IP Address')),
        DataColumn(label: Text('Requests'), numeric: true),
        DataColumn(label: Text('Errors'), numeric: true),
        DataColumn(label: Text('Error %'), numeric: true),
        DataColumn(label: Text('User-Agent')),
        DataColumn(label: Text('Bot?')),
        DataColumn(label: Text('Rate/min'), numeric: true),
        DataColumn(label: Text('Actions')),
      ],
      rows: List<DataRow>.generate(
        state.connections.length,
        (index) {
          final conn = state.connections[index];
          final isExpanded = _expandedIndex == index;

          return DataRow(
            color: WidgetStateProperty.resolveWith((states) {
              if (isExpanded) {
                return isDark ? Colors.blue.withAlpha(30) : Colors.blue.withAlpha(20);
              }
              if (conn.isLikelyBot) {
                return isDark ? Colors.red.withAlpha(20) : Colors.red.withAlpha(10);
              }
              return null;
            }),
            cells: [
              DataCell(Text('${index + 1}')),
              DataCell(
                SelectableText(
                  conn.ip,
                  style: const TextStyle(fontFamily: 'monospace'),
                ),
              ),
              DataCell(Text(formatNumber(conn.requests))),
              DataCell(Text(
                formatNumber(conn.totalErrors),
                style: TextStyle(
                  color: conn.totalErrors > 0 ? Colors.red[400] : null,
                ),
              )),
              DataCell(Text(
                '${conn.errorRate.toStringAsFixed(1)}%',
                style: TextStyle(
                  color: conn.errorRate > 10 ? Colors.red[400] : null,
                  fontWeight: conn.errorRate > 10 ? FontWeight.bold : null,
                ),
              )),
              DataCell(
                Tooltip(
                  message: conn.userAgent,
                  child: Text(
                    _truncateUA(conn.userAgent),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              DataCell(_buildBotIndicator(conn, isDark)),
              DataCell(Text(conn.requestsPerMinute.toStringAsFixed(1))),
              DataCell(
                IconButton(
                  icon: Icon(isExpanded ? Icons.expand_less : Icons.expand_more),
                  onPressed: () {
                    setState(() {
                      _expandedIndex = isExpanded ? null : index;
                    });
                  },
                  tooltip: isExpanded ? 'Collapse' : 'Expand details',
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  String _truncateUA(String ua) {
    if (ua.length <= 50) return ua;
    return '${ua.substring(0, 47)}...';
  }

  Widget _buildBotIndicator(ConnectionProfile conn, bool isDark) {
    if (conn.isKnownBot) {
      return Tooltip(
        message: 'Known bot (UA contains bot/crawler/spider)',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.red.withAlpha(50),
            borderRadius: BorderRadius.circular(4),
          ),
          child: const Text(
            'BOT',
            style: TextStyle(
              color: Colors.red,
              fontWeight: FontWeight.bold,
              fontSize: 11,
            ),
          ),
        ),
      );
    }

    if (conn.isLikelyBot) {
      return Tooltip(
        message: _getSuspicionReasons(conn),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.orange.withAlpha(50),
            borderRadius: BorderRadius.circular(4),
          ),
          child: const Text(
            'SUS',
            style: TextStyle(
              color: Colors.orange,
              fontWeight: FontWeight.bold,
              fontSize: 11,
            ),
          ),
        ),
      );
    }

    return const Icon(Icons.check_circle_outline, color: Colors.green, size: 18);
  }

  String _getSuspicionReasons(ConnectionProfile conn) {
    final reasons = <String>[];
    if (!conn.hasAcceptLanguage) reasons.add('No Accept-Language header');
    if (conn.burstDetected) reasons.add('Burst detected (>10 req/sec)');
    if (conn.errorRate > 10) reasons.add('High error rate (${conn.errorRate.toStringAsFixed(1)}%)');
    if (!conn.uaConsistent) reasons.add('User-Agent changed');
    if (conn.uniqueUaCount > 1) reasons.add('${conn.uniqueUaCount} different UAs');
    return reasons.isEmpty ? 'Suspicious behavior' : reasons.join('\n');
  }
}
