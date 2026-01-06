import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../providers/developer_provider.dart';

/// Developer dashboard overview screen
class DevOverviewScreen extends ConsumerStatefulWidget {
  const DevOverviewScreen({super.key});

  @override
  ConsumerState<DevOverviewScreen> createState() => _DevOverviewScreenState();
}

class _DevOverviewScreenState extends ConsumerState<DevOverviewScreen> {
  @override
  void initState() {
    super.initState();
    // Load overview data
    Future.microtask(() {
      ref.read(developerStateProvider.notifier).loadOverview();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(developerStateProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Developer Dashboard'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () {
              ref.read(developerStateProvider.notifier).loadOverview();
            },
          ),
        ],
      ),
      drawer: _buildDrawer(context),
      body: state.isLoading
          ? const Center(child: CircularProgressIndicator())
          : state.error != null
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.error_outline, size: 48, color: Colors.red[300]),
                      const SizedBox(height: 16),
                      Text(state.error!, style: const TextStyle(color: Colors.red)),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: () {
                          ref.read(developerStateProvider.notifier).loadOverview();
                        },
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                )
              : _buildContent(context, state),
    );
  }

  Widget _buildDrawer(BuildContext context) {
    return Drawer(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          DrawerHeader(
            decoration: BoxDecoration(
              color: Theme.of(context).primaryColor,
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Icon(Icons.admin_panel_settings, size: 48, color: Colors.white),
                SizedBox(height: 8),
                Text(
                  'Developer Dashboard',
                  style: TextStyle(color: Colors.white, fontSize: 20),
                ),
              ],
            ),
          ),
          ListTile(
            leading: const Icon(Icons.dashboard),
            title: const Text('Overview'),
            selected: true,
            onTap: () => Navigator.pop(context),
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
            onTap: () {
              Navigator.pop(context);
              context.go('/dev/analytics');
            },
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.add),
            title: const Text('Generate License'),
            onTap: () {
              Navigator.pop(context);
              context.go('/dev/generate');
            },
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

  Widget _buildContent(BuildContext context, DeveloperState state) {
    final overview = state.overview;
    if (overview == null) {
      return const Center(child: Text('No data available'));
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Stats cards
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              _buildStatCard(
                context,
                'Total Licenses',
                overview.totalLicenses.toString(),
                Icons.vpn_key,
                Colors.blue,
              ),
              _buildStatCard(
                context,
                'Active Licenses',
                overview.activeLicenses.toString(),
                Icons.check_circle,
                Colors.green,
              ),
              _buildStatCard(
                context,
                'Total Customers',
                overview.totalCustomers.toString(),
                Icons.people,
                Colors.purple,
              ),
              _buildStatCard(
                context,
                'Active Instances',
                overview.activeInstances.toString(),
                Icons.dns,
                Colors.orange,
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Domain stats
          Text(
            'Domain Usage',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              _buildStatCard(
                context,
                'Domains Licensed',
                overview.domainsLicensed.toString(),
                Icons.domain,
                Colors.teal,
              ),
              _buildStatCard(
                context,
                'Domains In Use',
                overview.domainsInUse.toString(),
                Icons.public,
                Colors.indigo,
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Usage stats
          Text(
            'Usage (Last 7 Days)',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              _buildStatCard(
                context,
                'Total Requests',
                _formatNumber(overview.totalRequests),
                Icons.http,
                Colors.cyan,
              ),
              _buildStatCard(
                context,
                'Data In',
                _formatBytes(overview.totalBytesIn),
                Icons.arrow_downward,
                Colors.green,
              ),
              _buildStatCard(
                context,
                'Data Out',
                _formatBytes(overview.totalBytesOut),
                Icons.arrow_upward,
                Colors.red,
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Expiring licenses
          if (overview.expiringSoon > 0) ...[
            Row(
              children: [
                Text(
                  'Expiring Soon',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.orange,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${overview.expiringSoon}',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Card(
              child: ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: overview.expiringLicenses.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final license = overview.expiringLicenses[index];
                  final expiresAt = DateTime.parse(license['expires_at'] as String);
                  final daysLeft = expiresAt.difference(DateTime.now()).inDays;

                  return ListTile(
                    leading: Icon(
                      Icons.warning,
                      color: daysLeft <= 3 ? Colors.red : Colors.orange,
                    ),
                    title: Text(license['customer_email'] as String? ?? 'Unknown'),
                    subtitle: Text('${license['max_domains']} domains - ${license['type']}'),
                    trailing: Text(
                      '$daysLeft days left',
                      style: TextStyle(
                        color: daysLeft <= 3 ? Colors.red : Colors.orange,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  );
                },
              ),
            ),
          ],

          // License breakdown
          const SizedBox(height: 24),
          Text(
            'License Breakdown',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  _buildBreakdownRow('Active', overview.activeLicenses, Colors.green),
                  const SizedBox(height: 8),
                  _buildBreakdownRow('Expired', overview.expiredLicenses, Colors.red),
                  const SizedBox(height: 8),
                  _buildBreakdownRow('Trial', overview.trialLicenses, Colors.blue),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatCard(
    BuildContext context,
    String label,
    String value,
    IconData icon,
    Color color,
  ) {
    return SizedBox(
      width: 180,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: color, size: 24),
                  const Spacer(),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                value,
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(color: Colors.grey[600]),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBreakdownRow(String label, int count, Color color) {
    return Row(
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 8),
        Text(label),
        const Spacer(),
        Text(
          count.toString(),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
      ],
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
