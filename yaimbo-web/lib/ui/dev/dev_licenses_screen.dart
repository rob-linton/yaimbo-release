import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../providers/developer_provider.dart';
import 'dev_layout.dart';
import 'edit_license_dialog.dart';

/// Developer licenses management screen
class DevLicensesScreen extends ConsumerStatefulWidget {
  final String? selectedLicenseId;

  const DevLicensesScreen({super.key, this.selectedLicenseId});

  @override
  ConsumerState<DevLicensesScreen> createState() => _DevLicensesScreenState();
}

class _DevLicensesScreenState extends ConsumerState<DevLicensesScreen> {
  final _searchController = TextEditingController();
  String? _selectedStatus;
  final Set<String> _expandedLicenses = {};

  @override
  void initState() {
    super.initState();
    // If a license ID is provided, add it to expanded set
    if (widget.selectedLicenseId != null) {
      _expandedLicenses.add(widget.selectedLicenseId!);
    }
    Future.microtask(() {
      ref.read(developerStateProvider.notifier).loadLicenses();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _search() {
    ref.read(developerStateProvider.notifier).loadLicenses(
      query: _searchController.text.isEmpty ? null : _searchController.text,
      status: _selectedStatus,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(developerStateProvider);

    return DevLayout(
      title: 'Licenses',
      currentPath: '/dev/licenses',
      actions: [
        IconButton(
          icon: const Icon(Icons.add),
          tooltip: 'Generate License',
          onPressed: () => context.go('/dev/generate'),
        ),
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: 'Refresh',
          onPressed: () => _search(),
        ),
      ],
      child: Column(
        children: [
          // Search and filter
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    decoration: const InputDecoration(
                      labelText: 'Search',
                      hintText: 'Search by email or license ID...',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onSubmitted: (_) => _search(),
                  ),
                ),
                const SizedBox(width: 16),
                DropdownButton<String?>(
                  value: _selectedStatus,
                  hint: const Text('Status'),
                  items: const [
                    DropdownMenuItem(value: null, child: Text('All')),
                    DropdownMenuItem(value: 'active', child: Text('Active')),
                    DropdownMenuItem(value: 'expired', child: Text('Expired')),
                    DropdownMenuItem(value: 'revoked', child: Text('Revoked')),
                  ],
                  onChanged: (value) {
                    setState(() => _selectedStatus = value);
                    _search();
                  },
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _search,
                  child: const Text('Search'),
                ),
              ],
            ),
          ),

          // Results count
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Text(
                  '${state.licenses.length} of ${state.totalLicenses} licenses',
                  style: TextStyle(color: Colors.grey[600]),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // License list
          Expanded(
            child: state.isLoading
                ? const Center(child: CircularProgressIndicator())
                : state.error != null
                    ? Center(child: Text(state.error!, style: const TextStyle(color: Colors.red)))
                    : state.licenses.isEmpty
                        ? const Center(child: Text('No licenses found'))
                        : ListView.separated(
                            padding: const EdgeInsets.all(16),
                            itemCount: state.licenses.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              final license = state.licenses[index];
                              return _buildLicenseCard(context, license);
                            },
                          ),
          ),
        ],
      ),
    );
  }

  Widget _buildLicenseCard(BuildContext context, Map<String, dynamic> license) {
    final status = license['status'] as String? ?? 'unknown';
    final expiresAt = DateTime.parse(license['expires_at'] as String);
    final isExpired = DateTime.now().isAfter(expiresAt);
    final isBound = license['bound_instance_id'] != null;

    // Tier and limits
    final tier = license['tier'] as String? ?? 'professional';
    final type = license['type'] as String? ?? 'monthly';
    final maxDomains = _parseInt(license['max_domains']);
    final maxTenants = _parseInt(license['max_tenants']);
    final domainsUsed = _parseIntOrNull(license['domains_used']);
    final tenantsUsed = _parseIntOrNull(license['tenants_used']);

    Color statusColor;
    switch (status) {
      case 'active':
        statusColor = isExpired ? Colors.orange : Colors.green;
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
    final isExpanded = _expandedLicenses.contains(licenseId);

    return Card(
      child: ExpansionTile(
        key: Key('license_$licenseId'),
        initiallyExpanded: isExpanded,
        onExpansionChanged: (expanded) {
          setState(() {
            if (expanded) {
              _expandedLicenses.add(licenseId);
            } else {
              _expandedLicenses.remove(licenseId);
            }
          });
        },
        leading: Icon(Icons.vpn_key, color: statusColor),
        title: Text(license['customer_email'] as String? ?? 'Unknown'),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            Row(
              children: [
                // Status badge
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: statusColor.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: statusColor),
                  ),
                  child: Text(
                    isExpired && status == 'active' ? 'expired' : status,
                    style: TextStyle(color: statusColor, fontSize: 12),
                  ),
                ),
                const SizedBox(width: 6),
                // Tier badge
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: tierColor.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: tierColor),
                  ),
                  child: Text(
                    tier[0].toUpperCase() + tier.substring(1),
                    style: TextStyle(color: tierColor, fontSize: 12, fontWeight: FontWeight.w500),
                  ),
                ),
                if (isBound) ...[
                  const SizedBox(width: 6),
                  const Icon(Icons.link, size: 16, color: Colors.blue),
                ],
              ],
            ),
            const SizedBox(height: 6),
            // Usage row
            Row(
              children: [
                // Domains
                Icon(Icons.domain, size: 14, color: Colors.grey[400]),
                const SizedBox(width: 4),
                Text(
                  domainsUsed != null
                      ? '$domainsUsed/${maxDomains == 0 ? "∞" : maxDomains}'
                      : maxDomains == 0 ? '∞' : '$maxDomains',
                  style: TextStyle(fontSize: 12, color: Colors.grey[300]),
                ),
                const SizedBox(width: 12),
                // Tenants
                Icon(Icons.business, size: 14, color: Colors.grey[400]),
                const SizedBox(width: 4),
                Text(
                  tenantsUsed != null
                      ? '$tenantsUsed/${maxTenants == 0 ? "∞" : maxTenants}'
                      : maxTenants == 0 ? '∞' : '$maxTenants',
                  style: TextStyle(fontSize: 12, color: Colors.grey[300]),
                ),
              ],
            ),
          ],
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              type == 'free' ? 'Free' : type == 'yearly' ? 'Yearly' : 'Monthly',
              style: TextStyle(
                color: Colors.grey[600],
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildDetailRow('License ID', license['id'] as String),
                _buildDetailRow('Customer ID', license['customer_id'] as String? ?? 'N/A'),
                _buildDetailRow('Issued', _formatDate(DateTime.parse(license['issued_at'] as String))),
                _buildDetailRow('Expires', _formatDate(expiresAt)),
                if (isBound) ...[
                  _buildDetailRow('Bound Instance', license['bound_instance_id'] as String),
                  if (license['bound_at'] != null)
                    _buildDetailRow('Bound At', _formatDate(DateTime.parse(license['bound_at'] as String))),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.copy, size: 16),
                      label: const Text('Copy Key'),
                      onPressed: () {
                        final key = license['license_key'] as String?;
                        if (key != null) {
                          Clipboard.setData(ClipboardData(text: key));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('License key copied to clipboard')),
                          );
                        }
                      },
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.edit, size: 16),
                      label: const Text('Edit'),
                      onPressed: () => _showEditDialog(context, license),
                    ),
                    const SizedBox(width: 8),
                    if (isBound)
                      OutlinedButton.icon(
                        icon: const Icon(Icons.link_off, size: 16),
                        label: const Text('Release'),
                        onPressed: () => _confirmRelease(context, license['id'] as String),
                      ),
                    const Spacer(),
                    if (status == 'active')
                      TextButton.icon(
                        icon: const Icon(Icons.block, size: 16, color: Colors.red),
                        label: const Text('Revoke', style: TextStyle(color: Colors.red)),
                        onPressed: () => _confirmRevoke(context, license['id'] as String),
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

  Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(label, style: TextStyle(color: Colors.grey[600])),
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

  /// Parse an optional int (returns null if value is null)
  int? _parseIntOrNull(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is String) return int.tryParse(value);
    return null;
  }

  void _confirmRevoke(BuildContext context, String licenseId) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Revoke License'),
        content: const Text('Are you sure you want to revoke this license? This action cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              Navigator.pop(context);
              final success = await ref.read(developerStateProvider.notifier).revokeLicense(licenseId);
              if (success && mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('License revoked')),
                );
              }
            },
            child: const Text('Revoke'),
          ),
        ],
      ),
    );
  }

  void _confirmRelease(BuildContext context, String licenseId) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Release License Binding'),
        content: const Text('This will allow the license to be activated on a different instance.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(context);
              final success = await ref.read(developerStateProvider.notifier).forceReleaseLicense(licenseId);
              if (success && mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('License binding released')),
                );
              }
            },
            child: const Text('Release'),
          ),
        ],
      ),
    );
  }

  void _showEditDialog(BuildContext context, Map<String, dynamic> license) {
    showDialog(
      context: context,
      builder: (context) => EditLicenseDialog(license: license),
    );
  }
}
