import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/developer_provider.dart';
import '../widgets/charts/analytics_bar_chart.dart';
import '../widgets/charts/analytics_line_chart.dart';
import 'dev_layout.dart';

/// Developer analytics screen with usage charts and data
class DevAnalyticsScreen extends ConsumerStatefulWidget {
  const DevAnalyticsScreen({super.key});

  @override
  ConsumerState<DevAnalyticsScreen> createState() => _DevAnalyticsScreenState();
}

class _DevAnalyticsScreenState extends ConsumerState<DevAnalyticsScreen> {
  String _selectedPeriod = '7d';
  bool _showDailyTable = false;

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

    return DevLayout(
      title: 'Analytics',
      currentPath: '/dev/analytics',
      actions: [
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: 'Refresh',
          onPressed: () {
            ref.read(developerStateProvider.notifier).loadAnalytics(period: _selectedPeriod);
          },
        ),
      ],
      child: Column(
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

  Widget _buildAnalyticsContent(BuildContext context, Map<String, dynamic> analytics) {
    final licenses = analytics['licenses'] as Map<String, dynamic>? ?? {};
    final usage = analytics['usage'] as Map<String, dynamic>? ?? {};
    final timeSeries = analytics['time_series'] as List<dynamic>? ?? [];

    // Extract data for charts
    final labels = _getDateLabels(timeSeries);
    final requestsData = _toSpots(timeSeries, 'requests');
    final bytesInData = _toSpots(timeSeries, 'bytes_in');
    final bytesOutData = _toSpots(timeSeries, 'bytes_out');
    final instancesData = _toDoubleList(timeSeries, 'instances');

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
              _buildMetricCard('Total Requests', _formatNumber(_parseInt(usage['total_requests'])), Colors.cyan),
              _buildMetricCard('Data Transfer', _formatBytes(_parseInt(usage['total_bytes_in']) + _parseInt(usage['total_bytes_out'])), Colors.indigo),
            ],
          ),
          const SizedBox(height: 32),

          // Requests Over Time Chart (Full Width)
          Text('Requests Over Time', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                height: 250,
                child: AnalyticsLineChart(
                  data: requestsData,
                  labels: labels,
                  lineColor: Colors.cyan,
                  tooltipSuffix: 'requests',
                  showArea: true,
                ),
              ),
            ),
          ),
          const SizedBox(height: 24),

          // Side-by-side charts
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth > 800;

              if (isWide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Bandwidth Chart
                    Expanded(
                      child: _buildBandwidthChart(
                        context,
                        bytesInData,
                        bytesOutData,
                        labels,
                      ),
                    ),
                    const SizedBox(width: 16),
                    // Instances Chart
                    Expanded(
                      child: _buildInstancesChart(context, instancesData, labels),
                    ),
                  ],
                );
              } else {
                return Column(
                  children: [
                    _buildBandwidthChart(
                      context,
                      bytesInData,
                      bytesOutData,
                      labels,
                    ),
                    const SizedBox(height: 24),
                    _buildInstancesChart(context, instancesData, labels),
                  ],
                );
              }
            },
          ),
          const SizedBox(height: 24),

          // Collapsible Daily Activity Table
          if (timeSeries.isNotEmpty) ...[
            InkWell(
              onTap: () => setState(() => _showDailyTable = !_showDailyTable),
              child: Row(
                children: [
                  Icon(
                    _showDailyTable ? Icons.expand_less : Icons.expand_more,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Daily Activity Details',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ],
              ),
            ),
            if (_showDailyTable) ...[
              const SizedBox(height: 12),
              _buildDailyActivityTable(timeSeries),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildBandwidthChart(
    BuildContext context,
    List<FlSpot> bytesInData,
    List<FlSpot> bytesOutData,
    List<String> labels,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Bandwidth', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              height: 220,
              child: AnalyticsStackedAreaChart(
                data1: bytesInData,
                data2: bytesOutData,
                labels: labels,
                color1: Colors.teal,
                color2: Colors.indigo,
                legend1: 'Data In',
                legend2: 'Data Out',
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildInstancesChart(
    BuildContext context,
    List<double> instancesData,
    List<String> labels,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Active Instances', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              height: 220,
              child: AnalyticsBarChart(
                values: instancesData,
                labels: labels,
                barColor: Colors.orange,
                tooltipSuffix: 'instances',
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDailyActivityTable(List<dynamic> timeSeries) {
    return Card(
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
            ...timeSeries.map((day) {
              final data = day as Map<String, dynamic>;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Expanded(flex: 2, child: Text(data['date'] as String? ?? '')),
                    Expanded(child: Text(_formatNumber(_parseInt(data['requests'])), textAlign: TextAlign.right)),
                    Expanded(child: Text(_formatBytes(_parseInt(data['bytes_in'])), textAlign: TextAlign.right)),
                    Expanded(child: Text(_formatBytes(_parseInt(data['bytes_out'])), textAlign: TextAlign.right)),
                    Expanded(child: Text('${data['instances'] ?? 0}', textAlign: TextAlign.right)),
                  ],
                ),
              );
            }),
          ],
        ),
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

  // Data transformation helpers
  List<FlSpot> _toSpots(List<dynamic> timeSeries, String field) {
    return timeSeries.asMap().entries.map((e) {
      final value = _parseInt((e.value as Map)[field]);
      return FlSpot(e.key.toDouble(), value.toDouble());
    }).toList();
  }

  List<double> _toDoubleList(List<dynamic> timeSeries, String field) {
    return timeSeries.map((d) {
      return _parseInt((d as Map)[field]).toDouble();
    }).toList();
  }

  List<String> _getDateLabels(List<dynamic> timeSeries) {
    return timeSeries.map((d) {
      final date = (d as Map)['date'] as String? ?? '';
      // Return MM-DD format
      return date.length > 5 ? date.substring(5) : date;
    }).toList();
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

  /// Safely parse an int from either int or String
  int _parseInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }
}
