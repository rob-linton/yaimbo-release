import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../providers/developer_provider.dart';
import 'dev_layout.dart';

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

    return DevLayout(
      title: 'Customers',
      currentPath: '/dev/customers',
      actions: [
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: 'Refresh',
          onPressed: () {
            ref.read(developerStateProvider.notifier).loadCustomers();
          },
        ),
      ],
      child: Column(
        children: [
          // Results count
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Text(
                  '${state.customers.length} of ${state.totalCustomers} customers',
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurface.withAlpha(150)),
                ),
              ],
            ),
          ),

          // Customer list
          Expanded(
            child: state.isLoading
                ? const Center(child: CircularProgressIndicator())
                : state.error != null
                    ? Center(child: Text(state.error!, style: TextStyle(color: Theme.of(context).colorScheme.error)))
                    : state.customers.isEmpty
                        ? const Center(child: Text('No customers found'))
                        : ListView.separated(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            itemCount: state.customers.length,
                            separatorBuilder: (context, index) => const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              final customer = state.customers[index];
                              return _buildCustomerCard(context, customer);
                            },
                          ),
          ),
        ],
      ),
    );
  }

  Widget _buildCustomerCard(BuildContext context, Map<String, dynamic> customer) {
    final email = customer['email'] as String? ?? 'Unknown';
    final licenseCount = _parseInt(customer['license_count']);
    final activeLicenseCount = _parseInt(customer['active_license_count']);
    final createdAt = DateTime.parse(customer['created_at'] as String);
    final isDeveloper = customer['is_developer'] as bool? ?? false;
    final licenses = customer['licenses'] as List<dynamic>? ?? [];

    return Card(
      child: ExpansionTile(
        leading: CircleAvatar(
          backgroundColor: isDeveloper ? Colors.purple : Colors.blue,
          child: Icon(
            isDeveloper ? Icons.admin_panel_settings : Icons.person,
            color: Colors.white,
          ),
        ),
        title: Row(
          children: [
            Expanded(child: Text(email)),
            if (isDeveloper)
              Container(
                margin: const EdgeInsets.only(left: 8),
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
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            Text(
              'Joined ${_formatDate(createdAt)} • $activeLicenseCount active / $licenseCount total licenses',
            ),
          ],
        ),
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Customer details
                _buildDetailRow('Customer ID', customer['id'] as String),
                _buildDetailRow('Email', email),
                _buildDetailRow('Created', _formatDate(createdAt)),
                if (customer['stripe_customer_id'] != null)
                  _buildDetailRow('Stripe ID', customer['stripe_customer_id'] as String),

                const SizedBox(height: 16),
                const Divider(),
                const SizedBox(height: 8),

                // Licenses section header
                Row(
                  children: [
                    const Icon(Icons.vpn_key, size: 18),
                    const SizedBox(width: 8),
                    Text(
                      'Licenses ($licenseCount)',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // Licenses list
                if (licenses.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      'No licenses yet',
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurface.withAlpha(120), fontStyle: FontStyle.italic),
                    ),
                  )
                else
                  ...licenses.map((lic) => _buildLicenseRow(context, lic as Map<String, dynamic>)),

                const SizedBox(height: 16),

                // Actions
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.add),
                    label: const Text('Generate License for Customer'),
                    onPressed: () {
                      context.go('/dev/generate?email=${Uri.encodeComponent(email)}');
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLicenseRow(BuildContext context, Map<String, dynamic> license) {
    final tier = license['tier'] as String? ?? 'professional';
    final status = license['status'] as String? ?? 'active';
    final type = license['type'] as String? ?? 'monthly';
    final expiresAt = DateTime.parse(license['expires_at'] as String);
    final boundInstanceId = license['bound_instance_id'] as String?;
    final isBound = boundInstanceId != null;
    final isExpired = DateTime.now().isAfter(expiresAt);

    // Determine status color
    Color statusColor;
    String displayStatus = status;
    if (status == 'active' && isExpired) {
      statusColor = Colors.orange;
      displayStatus = 'expired';
    } else {
      switch (status) {
        case 'active':
          statusColor = Colors.green;
          break;
        case 'expired':
          statusColor = Colors.red;
          break;
        case 'revoked':
          statusColor = Colors.grey;
          break;
        default:
          statusColor = Colors.blue;
      }
    }

    // Tier color
    Color tierColor;
    switch (tier) {
      case 'free':
        tierColor = Colors.grey;
        break;
      case 'personal':
        tierColor = Colors.blue;
        break;
      case 'professional':
        tierColor = Colors.purple;
        break;
      case 'business':
        tierColor = Colors.orange;
        break;
      case 'agency':
        tierColor = Colors.teal;
        break;
      default:
        tierColor = Colors.grey;
    }

    final licenseId = license['id'] as String;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => context.go('/dev/licenses?license_id=$licenseId'),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Theme.of(context).dividerColor),
          ),
          child: Row(
            children: [
              Icon(Icons.vpn_key, color: statusColor, size: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Tier and status badges
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: tierColor.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: tierColor),
                          ),
                          child: Text(
                            tier[0].toUpperCase() + tier.substring(1),
                            style: TextStyle(color: tierColor, fontSize: 11, fontWeight: FontWeight.w500),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: statusColor),
                          ),
                          child: Text(
                            displayStatus,
                            style: TextStyle(color: statusColor, fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    // Expiry and billing type
                    Text(
                      '${type == 'free' ? 'Free (never expires)' : 'Expires: ${_formatDate(expiresAt)}'} • ${type == 'yearly' ? 'Yearly' : type == 'monthly' ? 'Monthly' : 'Free'}',
                      style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurface.withAlpha(150)),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // Bound/Unbound badge on right side
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: isBound
                      ? Colors.green.withValues(alpha: 0.15)
                      : Theme.of(context).colorScheme.onSurface.withAlpha(15),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: isBound
                        ? Colors.green.withValues(alpha: 0.5)
                        : Theme.of(context).colorScheme.onSurface.withAlpha(30),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isBound ? Icons.link : Icons.link_off,
                          size: 14,
                          color: isBound ? Colors.green : Theme.of(context).colorScheme.onSurface.withAlpha(150),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          isBound ? 'Bound' : 'Unbound',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: isBound ? Colors.green : Theme.of(context).colorScheme.onSurface.withAlpha(150),
                          ),
                        ),
                      ],
                    ),
                    if (boundInstanceId != null) ...[
                      const SizedBox(height: 4),
                      SelectableText(
                        boundInstanceId,
                        style: TextStyle(
                          fontSize: 10,
                          fontFamily: 'monospace',
                          color: Colors.green.withValues(alpha: 0.8),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right,
                size: 20,
                color: Theme.of(context).colorScheme.onSurface.withAlpha(100),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(label, style: TextStyle(color: Theme.of(context).colorScheme.onSurface.withAlpha(150))),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: const TextStyle(fontFamily: 'monospace'),
            ),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  /// Safely parse an int from either int or String (PostgreSQL may return strings)
  int _parseInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }
}
