import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../providers/developer_provider.dart';

/// Developer customers management screen
class DevCustomersScreen extends ConsumerStatefulWidget {
  const DevCustomersScreen({super.key});

  @override
  ConsumerState<DevCustomersScreen> createState() => _DevCustomersScreenState();
}

class _DevCustomersScreenState extends ConsumerState<DevCustomersScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      ref.read(developerStateProvider.notifier).loadCustomers();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(developerStateProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Customers'),
        leading: IconButton(
          icon: const Icon(Icons.menu),
          onPressed: () => Scaffold.of(context).openDrawer(),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () {
              ref.read(developerStateProvider.notifier).loadCustomers();
            },
          ),
        ],
      ),
      drawer: _buildDrawer(context),
      body: Column(
        children: [
          // Results count
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Text(
                  '${state.customers.length} of ${state.totalCustomers} customers',
                  style: TextStyle(color: Colors.grey[600]),
                ),
              ],
            ),
          ),

          // Customer list
          Expanded(
            child: state.isLoading
                ? const Center(child: CircularProgressIndicator())
                : state.error != null
                    ? Center(child: Text(state.error!, style: const TextStyle(color: Colors.red)))
                    : state.customers.isEmpty
                        ? const Center(child: Text('No customers found'))
                        : ListView.separated(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            itemCount: state.customers.length,
                            separatorBuilder: (_, __) => const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final customer = state.customers[index];
                              return _buildCustomerTile(context, customer);
                            },
                          ),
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
            selected: true,
            onTap: () => Navigator.pop(context),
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

  Widget _buildCustomerTile(BuildContext context, Map<String, dynamic> customer) {
    final email = customer['email'] as String? ?? 'Unknown';
    final licenseCount = customer['license_count'] as int? ?? 0;
    final activeLicenseCount = customer['active_license_count'] as int? ?? 0;
    final createdAt = DateTime.parse(customer['created_at'] as String);
    final isDeveloper = customer['is_developer'] as bool? ?? false;

    return ListTile(
      leading: CircleAvatar(
        backgroundColor: isDeveloper ? Colors.purple : Colors.blue,
        child: Icon(
          isDeveloper ? Icons.admin_panel_settings : Icons.person,
          color: Colors.white,
        ),
      ),
      title: Row(
        children: [
          Text(email),
          if (isDeveloper) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.purple,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text(
                'DEV',
                style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ],
      ),
      subtitle: Text(
        'Joined ${_formatDate(createdAt)} - $activeLicenseCount active / $licenseCount total licenses',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _showCustomerDetails(context, customer),
    );
  }

  String _formatDate(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  void _showCustomerDetails(BuildContext context, Map<String, dynamic> customer) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.6,
        minChildSize: 0.4,
        maxChildSize: 0.9,
        expand: false,
        builder: (context, scrollController) => SingleChildScrollView(
          controller: scrollController,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 30,
                      backgroundColor: Colors.blue,
                      child: const Icon(Icons.person, size: 30, color: Colors.white),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            customer['email'] as String? ?? 'Unknown',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          Text(
                            'Customer ID: ${customer['id']}',
                            style: TextStyle(color: Colors.grey[600], fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                const Divider(),
                const SizedBox(height: 16),
                _buildInfoRow('Created', _formatDate(DateTime.parse(customer['created_at'] as String))),
                _buildInfoRow('Total Licenses', '${customer['license_count']}'),
                _buildInfoRow('Active Licenses', '${customer['active_license_count']}'),
                if (customer['stripe_customer_id'] != null)
                  _buildInfoRow('Stripe ID', customer['stripe_customer_id'] as String),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.add),
                    label: const Text('Generate License for Customer'),
                    onPressed: () {
                      Navigator.pop(context);
                      context.go('/dev/generate?email=${Uri.encodeComponent(customer['email'] as String)}');
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(label, style: TextStyle(color: Colors.grey[600])),
          ),
          Expanded(
            child: SelectableText(value),
          ),
        ],
      ),
    );
  }
}
