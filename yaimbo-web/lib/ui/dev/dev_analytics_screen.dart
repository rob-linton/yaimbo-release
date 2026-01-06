import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../providers/developer_provider.dart';

/// Developer analytics screen with usage charts and data
class DevAnalyticsScreen extends ConsumerStatefulWidget {
  const DevAnalyticsScreen({super.key});

  @override
  ConsumerState<DevAnalyticsScreen> createState() => _DevAnalyticsScreenState();
}

class _DevAnalyticsScreenState extends ConsumerState<DevAnalyticsScreen> {
  String _selectedPeriod = '7d';

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      ref.read(developerStateProvider.notifier).loadAnalytics(period: _selectedPeriod);
    });
  }

  void _changePeriod(String period) {
    setState(() => _selectedPeriod = period);
    ref.read(developerStateProvider.notifier).loadAnalytics(period: period);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(developerStateProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Analytics'),
        leading: IconButton(
          icon: const Icon(Icons.menu),
          onPressed: () => Scaffold.of(context).openDrawer(),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () {
              ref.read(developerStateProvider.notifier).loadAnalytics(period: _selectedPeriod);
            },
          ),
        ],
      ),
      drawer: _buildDrawer(context),
      body: Column(
        children: [
          // Period selector
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                const Text('Period: '),
                const SizedBox(width: 8),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: '7d', label: Text('7 Days')),
                    ButtonSegment(value: '14d', label: Text('14 Days')),
                    ButtonSegment(value: '30d', label: Text('30 Days')),
                    ButtonSegment(value: '90d', label: Text('90 Days')),
                  ],
                  selected: {_selectedPeriod},
                  onSelectionChanged: (selection) {
                    _changePeriod(selection.first);
                  },
                ),
              ],
            ),
          ),

          // Content
          Expanded(
            child: state.isLoading
                ? const Center(child: CircularProgressIndicator())
                : state.error != null
                    ? Center(child: Text(state.error!, style: const TextStyle(color: Colors.red)))
                    : state.analytics == null
                        ? const Center(child: Text('No analytics data available'))
                        : _buildAnalyticsContent(context, state.analytics!),
          ),
        ],
      ),
    );
  }

  Widget _buildDrawer(BuildContext context) {
    return Drawer(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          DrawerHeader(
            decoration: BoxDecoration(color: Theme.of(context).primaryColor),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Icon(Icons.admin_panel_settings, size: 48, color: Colors.white),
                SizedBox(height: 8),
                Text('Developer Dashboard', style: TextStyle(color: Colors.white, fontSize: 20)),
              ],
            ),
          ),
          ListTile(
            leading: const Icon(Icons.dashboard),
            title: const Text('Overview'),
            onTap: () {
              Navigator.pop(context);
              context.go('/dev');
            },
          ),
          ListTile(
            leading: const Icon(Icons.vpn_key),
            title: const Text('Licenses'),
            onTap: () {
              Navigator.pop(context);
              context.go('/dev/licenses');
            },
          ),
          ListTile(
            leading: const Icon(Icons.people),
            title: const Text('Customers'),
            onTap: () {
              Navigator.pop(context);
              context.go('/dev/customers');
            },
          ),
          ListTile(
            leading: const Icon(Icons.analytics),
            title: const Text('Analytics'),
            selected: true,
            onTap: () => Navigator.pop(context),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.arrow_back),
            title: const Text('Back to Portal'),
            onTap: () {
              Navigator.pop(context);
              context.go('/portal');
            },
          ),
        ],
      ),
    );
  }

  Widget _buildAnalyticsContent(BuildContext context, Map<String, dynamic> analytics) {
    final licenses = analytics['licenses'] as Map<String, dynamic>? ?? {};
    final usage = analytics['usage'] as Map<String, dynamic>? ?? {};
    final timeSeries = analytics['time_series'] as List<dynamic>? ?? [];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // License summary
          Text('License Summary', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              _buildMetricCard('Active', '${licenses['active_licenses'] ?? 0}', Colors.green),
              _buildMetricCard('Expired', '${licenses['expired_licenses'] ?? 0}', Colors.red),
              _buildMetricCard('Trial', '${licenses['trial_licenses'] ?? 0}', Colors.blue),
              _buildMetricCard('Customers', '${licenses['total_customers'] ?? 0}', Colors.purple),
            ],
          ),
          const SizedBox(height: 24),

          // Usage summary
          Text('Usage Summary (Period)', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              _buildMetricCard('Active Instances', '${usage['active_instances'] ?? 0}', Colors.orange),
              _buildMetricCard('Domains In Use', '${usage['domains_in_use'] ?? 0}', Colors.teal),
              _buildMetricCard('Total Requests', _formatNumber(usage['total_requests'] as int? ?? 0), Colors.cyan),
              _buildMetricCard('Data Transfer', _formatBytes((usage['total_bytes_in'] as int? ?? 0) + (usage['total_bytes_out'] as int? ?? 0)), Colors.indigo),
            ],
          ),
          const SizedBox(height: 24),

          // Time series data
          if (timeSeries.isNotEmpty) ...[
            Text('Daily Activity', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    // Header
                    Row(
                      children: [
                        Expanded(flex: 2, child: Text('Date', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.grey[600]))),
                        Expanded(child: Text('Requests', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.grey[600]), textAlign: TextAlign.right)),
                        Expanded(child: Text('Data In', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.grey[600]), textAlign: TextAlign.right)),
                        Expanded(child: Text('Data Out', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.grey[600]), textAlign: TextAlign.right)),
                        Expanded(child: Text('Instances', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.grey[600]), textAlign: TextAlign.right)),
                      ],
                    ),
                    const Divider(),
                    // Data rows
                    ...timeSeries.take(14).map((day) {
                      final data = day as Map<String, dynamic>;
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          children: [
                            Expanded(flex: 2, child: Text(data['date'] as String? ?? '')),
                            Expanded(child: Text(_formatNumber(data['requests'] as int? ?? 0), textAlign: TextAlign.right)),
                            Expanded(child: Text(_formatBytes(data['bytes_in'] as int? ?? 0), textAlign: TextAlign.right)),
                            Expanded(child: Text(_formatBytes(data['bytes_out'] as int? ?? 0), textAlign: TextAlign.right)),
                            Expanded(child: Text('${data['instances'] ?? 0}', textAlign: TextAlign.right)),
                          ],
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ),
          ],

          // Simple bar chart visualization
          if (timeSeries.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text('Request Trend', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: SizedBox(
                  height: 200,
                  child: _buildSimpleBarChart(timeSeries),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMetricCard(String label, String value, Color color) {
    return SizedBox(
      width: 150,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(height: 8),
              Text(
                value,
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
              ),
              Text(label, style: TextStyle(color: Colors.grey[600])),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSimpleBarChart(List<dynamic> timeSeries) {
    if (timeSeries.isEmpty) return const SizedBox();

    final data = timeSeries.take(14).toList();
    final maxRequests = data.map((d) => (d as Map)['requests'] as int? ?? 0).reduce((a, b) => a > b ? a : b);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: data.map((day) {
        final dayData = day as Map<String, dynamic>;
        final requests = dayData['requests'] as int? ?? 0;
        final height = maxRequests > 0 ? (requests / maxRequests * 160) : 0.0;
        final date = dayData['date'] as String? ?? '';

        return Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Tooltip(
                  message: '$date\n${_formatNumber(requests)} requests',
                  child: Container(
                    height: height,
                    decoration: BoxDecoration(
                      color: Colors.blue,
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  date.length > 5 ? date.substring(5) : date,
                  style: const TextStyle(fontSize: 9),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  String _formatNumber(int number) {
    if (number >= 1000000) {
      return '${(number / 1000000).toStringAsFixed(1)}M';
    } else if (number >= 1000) {
      return '${(number / 1000).toStringAsFixed(1)}K';
    }
    return number.toString();
  }

  String _formatBytes(int bytes) {
    if (bytes >= 1073741824) {
      return '${(bytes / 1073741824).toStringAsFixed(1)} GB';
    } else if (bytes >= 1048576) {
      return '${(bytes / 1048576).toStringAsFixed(1)} MB';
    } else if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '$bytes B';
  }
}
