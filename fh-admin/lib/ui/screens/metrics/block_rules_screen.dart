import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/auth_provider.dart';
import '../../../providers/config_provider.dart';
import '../../../providers/metrics_provider.dart';
import '../../../providers/screen_context_provider.dart';
import '../../../providers/tenant_provider.dart';
import '../../../providers/whitelist_provider.dart';
import '../../theme/app_theme.dart';

// ===== BLOCK RULE TYPES =====

/// Types of block rules available
enum BlockRuleType {
  ip('IP Address', 'IP', Icons.pin_drop, Colors.red),
  cidr('CIDR Range', 'CIDR', Icons.lan, Colors.orange),
  country('Country', 'Country', Icons.public, Colors.blue),
  asn('ASN', 'ASN', Icons.cloud, Colors.purple),
  uaPattern('User-Agent Pattern', 'User-Agent', Icons.smart_toy, Colors.amber),
  header('Header Pattern', 'Header', Icons.code, Colors.cyan);

  final String label;
  final String prefix; // Used in reason field for fh-client to detect rule type
  final IconData icon;
  final Color color;
  const BlockRuleType(this.label, this.prefix, this.icon, this.color);
}

/// Common countries for blocking (ISO 3166-1 alpha-2)
const commonCountries = [
  ('CN', 'China'),
  ('RU', 'Russia'),
  ('KP', 'North Korea'),
  ('IR', 'Iran'),
  ('VN', 'Vietnam'),
  ('IN', 'India'),
  ('BR', 'Brazil'),
  ('ID', 'Indonesia'),
  ('PK', 'Pakistan'),
  ('NG', 'Nigeria'),
  ('BD', 'Bangladesh'),
  ('UA', 'Ukraine'),
  ('TH', 'Thailand'),
  ('PH', 'Philippines'),
  ('EG', 'Egypt'),
  ('TR', 'Turkey'),
  ('DE', 'Germany'),
  ('FR', 'France'),
  ('GB', 'United Kingdom'),
  ('US', 'United States'),
  ('CA', 'Canada'),
  ('AU', 'Australia'),
  ('JP', 'Japan'),
  ('KR', 'South Korea'),
  ('SG', 'Singapore'),
  ('NL', 'Netherlands'),
];

/// Common ASNs for blocking (cloud providers, hosting companies)
const commonAsns = [
  ('AS14061', 'DigitalOcean', 'Cloud hosting'),
  ('AS16509', 'Amazon AWS', 'Cloud computing'),
  ('AS15169', 'Google Cloud', 'Cloud computing'),
  ('AS8075', 'Microsoft Azure', 'Cloud computing'),
  ('AS13335', 'Cloudflare', 'CDN/Proxy'),
  ('AS20473', 'Vultr (Constant)', 'Cloud hosting'),
  ('AS63949', 'Linode (Akamai)', 'Cloud hosting'),
  ('AS14618', 'Amazon.com', 'E-commerce'),
  ('AS36351', 'IBM Cloud (SoftLayer)', 'Cloud computing'),
  ('AS45102', 'Alibaba Cloud', 'Cloud computing'),
  ('AS4134', 'China Telecom', 'ISP'),
  ('AS4837', 'China Unicom', 'ISP'),
  ('AS9009', 'M247 Ltd', 'Hosting/VPN'),
  ('AS60068', 'Datacamp Limited', 'Datacenter'),
  ('AS51167', 'Contabo', 'Hosting'),
  ('AS24940', 'Hetzner', 'Hosting'),
  ('AS16276', 'OVH', 'Hosting'),
  ('AS12876', 'Scaleway', 'Cloud hosting'),
];

/// Header conditions for header-based blocking
enum HeaderCondition {
  missing('Missing (header must not exist)'),
  present('Present (header must exist)'),
  equals('Equals (exact value match)'),
  contains('Contains (value contains text)'),
  regex('Regex (value matches pattern)');

  final String description;
  const HeaderCondition(this.description);
}

/// Model for a permanent block entry
class PermanentBlock {
  final String ip;
  final String reason;
  final int blockedAt;
  final String blockedBy;
  final int requestsBlocked;

  PermanentBlock({
    required this.ip,
    required this.reason,
    required this.blockedAt,
    required this.blockedBy,
    required this.requestsBlocked,
  });

  factory PermanentBlock.fromJson(Map<String, dynamic> json) {
    return PermanentBlock(
      ip: json['ip'] as String? ?? '',
      reason: json['reason'] as String? ?? 'Unknown',
      blockedAt: json['blocked_at'] as int? ?? 0,
      blockedBy: json['blocked_by'] as String? ?? 'unknown',
      requestsBlocked: json['requests_blocked'] as int? ?? 0,
    );
  }

  /// Detect rule type from reason prefix
  /// Reason format: "[Type] description" or plain text for IP blocks
  BlockRuleType get ruleType {
    if (reason.startsWith('[CIDR]')) return BlockRuleType.cidr;
    if (reason.startsWith('[Country]')) return BlockRuleType.country;
    if (reason.startsWith('[ASN]')) return BlockRuleType.asn;
    if (reason.startsWith('[User-Agent]')) return BlockRuleType.uaPattern;
    if (reason.startsWith('[Header]')) return BlockRuleType.header;
    return BlockRuleType.ip;
  }

  /// Get the reason text without the type prefix
  String get reasonText {
    // Strip the type prefix if present
    final prefixEnd = reason.indexOf('] ');
    if (prefixEnd > 0 && reason.startsWith('[')) {
      return reason.substring(prefixEnd + 2);
    }
    return reason;
  }
}

/// Provider for permanent blocks
final permanentBlocksProvider = FutureProvider.autoDispose
    .family<List<PermanentBlock>, String>((ref, tenantId) async {
  final apiClient = ref.watch(apiClientProvider);
  final response = await apiClient.getPermanentBlocks(tenantId);
  final blocks = response['blocks'] as List<dynamic>? ?? [];
  return blocks.map((b) => PermanentBlock.fromJson(b as Map<String, dynamic>)).toList();
});

/// Provider for global whitelist (uses new WhitelistNotifier)
final globalWhitelistProvider = StateNotifierProvider.family<WhitelistNotifier, WhitelistState, String>(
  (ref, tenantId) {
    final apiClient = ref.watch(apiClientProvider);
    final notifier = WhitelistNotifier(apiClient, tenantId);
    notifier.load(); // Auto-load on creation
    return notifier;
  },
);

class BlockRulesScreen extends ConsumerStatefulWidget {
  const BlockRulesScreen({super.key});

  @override
  ConsumerState<BlockRulesScreen> createState() => _BlockRulesScreenState();
}

class _BlockRulesScreenState extends ConsumerState<BlockRulesScreen> {
  BlockRuleType? _filterType;
  String? _selectedTenantId;

  // Sorting state (client-side)
  String _sortColumn = 'created'; // Default sort column
  bool _sortAscending = false; // Default descending (newest first)

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final authState = ref.read(authProvider);
      if (authState.isSuperAdmin) {
        ref.read(tenantListProvider.notifier).loadTenants();
        // Load GeoIP status for super-admin
        ref.read(geoIpProvider.notifier).load();
      } else if (authState.tenantId != null) {
        setState(() => _selectedTenantId = authState.tenantId);
        // Also load GeoIP status for regular users
        ref.read(geoIpProvider.notifier).load();
        _updateScreenContext();
      }
    });
  }

  @override
  void dispose() {
    ref.read(screenContextProvider.notifier).clearContext();
    super.dispose();
  }

  void _updateScreenContext() {
    if (_selectedTenantId == null) return;
    ref.read(screenContextProvider.notifier).setContext(
      ScreenContext(
        screenType: ScreenType.blockRules,
        tenantId: _selectedTenantId!,
        focusData: {
          'filter_type': _filterType?.name,
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Watch blocks for selected tenant (if any)
    final blocksAsync = _selectedTenantId != null
        ? ref.watch(permanentBlocksProvider(_selectedTenantId!))
        : null;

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
                      'Block Rules',
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Manage blocking rules and permanently blocked addresses',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: isDark
                                ? AppTheme.darkTextSecondary
                                : AppTheme.lightTextSecondary,
                          ),
                    ),
                  ],
                ),
              ),
              // Only show Add Rule button when tenant is selected
              if (_selectedTenantId != null)
                FilledButton.icon(
                  onPressed: () => _showAddBlockDialog(context, _selectedTenantId!),
                  icon: const Icon(Icons.add),
                  label: const Text('Add Rule'),
                ),
            ],
          ),
          const SizedBox(height: 16),

          // Tenant selector for super admin
          if (authState.isSuperAdmin) ...[
            _buildTenantSelector(isDark),
            const SizedBox(height: 16),
          ],

          // Main content - only show when tenant is selected
          if (_selectedTenantId == null)
            Expanded(child: _buildSelectTenantMessage(isDark))
          else ...[
            // Filter Chips
            _buildFilterChips(isDark),
            const SizedBox(height: 16),

            // Main Content Area
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Permanent Blocks Section (Main)
                  Expanded(
                    flex: 3,
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: AppTheme.error.withAlpha(25),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Icon(Icons.block, color: AppTheme.error, size: 20),
                                ),
                                const SizedBox(width: 12),
                                Text(
                                  'Active Block Rules',
                                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                        fontWeight: FontWeight.bold,
                                      ),
                                ),
                                const SizedBox(width: 8),
                                blocksAsync!.when(
                                  data: (blocks) {
                                    final filteredCount = _filterBlocks(blocks).length;
                                    return Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: isDark ? Colors.white12 : Colors.black12,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Text(
                                        '$filteredCount',
                                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                                      ),
                                    );
                                  },
                                  loading: () => const SizedBox.shrink(),
                                  error: (_, __) => const SizedBox.shrink(),
                                ),
                                const Spacer(),
                                if (_filterType != null)
                                  TextButton.icon(
                                    onPressed: () => setState(() => _filterType = null),
                                    icon: const Icon(Icons.clear, size: 16),
                                    label: const Text('Clear filter'),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'These rules are permanent and will not auto-expire. '
                              'They remain active until manually removed.',
                              style: TextStyle(
                                fontSize: 13,
                                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                              ),
                            ),
                            const SizedBox(height: 16),
                            // Table Header
                            _buildTableHeader(isDark),
                            const SizedBox(height: 8),
                            const Divider(height: 1),
                            Expanded(
                              child: blocksAsync.when(
                                data: (blocks) {
                                  final filteredBlocks = _filterBlocks(blocks);
                                  final sortedBlocks = _getSortedBlocks(filteredBlocks);
                                  return sortedBlocks.isEmpty
                                      ? _buildEmptyState(isDark)
                                      : _buildBlocksList(sortedBlocks, _selectedTenantId!, isDark);
                                },
                                loading: () => const Center(child: CircularProgressIndicator()),
                                error: (error, _) => Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.error_outline, color: AppTheme.error, size: 48),
                                      const SizedBox(height: 16),
                                      Text('Failed to load blocks: $error'),
                                      const SizedBox(height: 16),
                                      FilledButton(
                                        onPressed: () => ref.invalidate(permanentBlocksProvider(_selectedTenantId!)),
                                        child: const Text('Retry'),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),

                  // Sidebar (Whitelist)
                  SizedBox(
                    width: 280,
                    child: _buildWhitelistCard(isDark),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFilterChips(bool isDark) {
    final geoIpState = ref.watch(geoIpProvider);
    final isGeoIpReady = geoIpState.status == GeoIpStatus.ready;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          // GeoIP status indicator
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: _buildGeoIpStatusChip(geoIpState, isDark),
          ),
          // Separator
          Container(
            width: 1,
            height: 24,
            color: isDark ? Colors.white24 : Colors.black12,
            margin: const EdgeInsets.only(right: 16),
          ),
          // All filter
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilterChip(
              label: const Text('All'),
              selected: _filterType == null,
              onSelected: (_) => setState(() => _filterType = null),
              selectedColor: AppTheme.primary.withAlpha(40),
              checkmarkColor: AppTheme.primary,
            ),
          ),
          // Type-specific filters
          ...BlockRuleType.values.map((type) {
            // Grey out Country/ASN if GeoIP not ready
            final isGeoType = type == BlockRuleType.country || type == BlockRuleType.asn;
            final isDisabled = isGeoType && !isGeoIpReady;

            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Tooltip(
                message: isDisabled ? 'Requires GeoIP database to be loaded' : '',
                child: FilterChip(
                  avatar: Icon(
                    type.icon,
                    size: 16,
                    color: isDisabled
                        ? Colors.grey
                        : (_filterType == type ? type.color : null),
                  ),
                  label: Text(
                    type.label,
                    style: TextStyle(
                      color: isDisabled ? Colors.grey : null,
                    ),
                  ),
                  selected: _filterType == type,
                  onSelected: isDisabled ? null : (_) => setState(() => _filterType = type),
                  selectedColor: type.color.withAlpha(40),
                  checkmarkColor: type.color,
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildGeoIpStatusChip(GeoIpState state, bool isDark) {
    Color color;
    String label;
    IconData icon;

    switch (state.status) {
      case GeoIpStatus.ready:
        color = AppTheme.success;
        label = 'GeoIP Ready';
        icon = Icons.check_circle;
        break;
      case GeoIpStatus.downloading:
      case GeoIpStatus.loading:
        color = Colors.blue;
        label = 'GeoIP Loading...';
        icon = Icons.sync;
        break;
      case GeoIpStatus.downloaded:
        color = Colors.orange;
        label = 'GeoIP Downloaded';
        icon = Icons.cloud_done;
        break;
      case GeoIpStatus.error:
        color = AppTheme.error;
        label = 'GeoIP Error';
        icon = Icons.error;
        break;
      case GeoIpStatus.notConfigured:
        color = Colors.grey;
        label = 'GeoIP Not Configured';
        icon = Icons.public_off;
        break;
    }

    return Tooltip(
      message: state.status == GeoIpStatus.ready
          ? 'Country: ${state.countryEntriesV4 + state.countryEntriesV6} entries, ASN: ${state.asnEntriesV4 + state.asnEntriesV6} entries'
          : (state.status == GeoIpStatus.notConfigured
              ? 'Configure GeoIP in Settings → Global Settings'
              : (state.error ?? '')),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: color.withAlpha(25),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withAlpha(100)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w500,
                fontSize: 12,
              ),
            ),
          ],
        ),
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
            Icon(
              Icons.business,
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
            const SizedBox(width: 12),
            Text(
              'Tenant:',
              style: TextStyle(
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: tenantsState.isLoading
                  ? const LinearProgressIndicator()
                  : DropdownButtonFormField<String>(
                      initialValue: _selectedTenantId,
                      decoration: const InputDecoration(
                        labelText: 'Tenant',
                        hintText: 'Select a tenant',
                      ),
                      items: tenantsState.tenantIds.map((tenantId) {
                        return DropdownMenuItem(
                          value: tenantId,
                          child: Row(
                            children: [
                              const Icon(Icons.apartment, size: 18, color: Colors.grey),
                              const SizedBox(width: 8),
                              Text(tenantId),
                            ],
                          ),
                        );
                      }).toList(),
                      onChanged: (value) {
                        setState(() => _selectedTenantId = value);
                        _updateScreenContext();
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectTenantMessage(bool isDark) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.block_outlined,
            size: 64,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
          const SizedBox(height: 16),
          Text(
            'Select a tenant to view block rules',
            style: TextStyle(
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTableHeader(bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          // Type (sortable)
          SizedBox(
            width: 50,
            child: _buildSortableHeader('Type', 'type', isDark),
          ),
          const SizedBox(width: 12),
          // Pattern (sortable)
          Expanded(
            flex: 2,
            child: _buildSortableHeader('Pattern', 'pattern', isDark),
          ),
          const SizedBox(width: 12),
          // Reason (sortable)
          Expanded(
            flex: 3,
            child: _buildSortableHeader('Reason', 'reason', isDark),
          ),
          const SizedBox(width: 12),
          // Created (sortable)
          SizedBox(
            width: 90,
            child: _buildSortableHeader('Created', 'created', isDark),
          ),
          const SizedBox(width: 12),
          // Hits (sortable)
          SizedBox(
            width: 70,
            child: _buildSortableHeader('Hits', 'hits', isDark),
          ),
          const SizedBox(width: 12),
          // Actions (not sortable)
          const SizedBox(width: 48),
        ],
      ),
    );
  }

  Widget _buildWhitelistCard(bool isDark) {
    if (_selectedTenantId == null) return const SizedBox.shrink();

    final whitelistState = ref.watch(globalWhitelistProvider(_selectedTenantId!));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.green.withAlpha(25),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Icon(Icons.verified_user, color: Colors.green, size: 16),
                ),
                const SizedBox(width: 10),
                Semantics(
                  header: true,
                  identifier: 'whitelist-card-title',
                  child: const Text(
                    'IP Whitelist',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                ),
                const Spacer(),
                // Add button - use IconButton wrapped in Semantics
                Semantics(
                  identifier: 'whitelist-add-entry-button',
                  child: IconButton(
                    icon: const Icon(Icons.add, size: 18),
                    tooltip: 'Add whitelist entry',
                    onPressed: () => _showAddWhitelistDialog(context),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Whitelisted IPs bypass ALL blocking rules',
              style: TextStyle(
                fontSize: 11,
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
            ),
            const SizedBox(height: 12),

            // Content
            Expanded(
              child: whitelistState.isLoading
                  ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                  : whitelistState.error != null
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Error: ${whitelistState.error}',
                                style: const TextStyle(color: Colors.red, fontSize: 11),
                              ),
                              const SizedBox(height: 8),
                              TextButton(
                                onPressed: () => ref.read(globalWhitelistProvider(_selectedTenantId!).notifier).load(),
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        )
                      : whitelistState.isEmpty
                          ? _buildEmptyWhitelist(isDark)
                          : _buildWhitelistContent(whitelistState, isDark),
            ),

            // Footer with count
            if (!whitelistState.isEmpty) ...[
              const Divider(height: 16),
              Row(
                children: [
                  Icon(Icons.info_outline, size: 12, color: isDark ? Colors.white38 : Colors.black38),
                  const SizedBox(width: 4),
                  Text(
                    '${whitelistState.ipCount} IP${whitelistState.ipCount != 1 ? 's' : ''}, '
                    '${whitelistState.cidrCount} CIDR${whitelistState.cidrCount != 1 ? 's' : ''}',
                    style: TextStyle(
                      fontSize: 10,
                      color: isDark ? Colors.white38 : Colors.black38,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyWhitelist(bool isDark) {
    return Semantics(
      identifier: 'whitelist-empty-state',
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.verified_user_outlined,
              size: 32,
              color: isDark ? Colors.white24 : Colors.black26,
            ),
            const SizedBox(height: 8),
            Text(
              'No whitelist entries',
              style: TextStyle(
                color: isDark ? Colors.white38 : Colors.black38,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Add IPs or CIDR ranges to bypass blocking',
              style: TextStyle(
                color: isDark ? Colors.white24 : Colors.black26,
                fontSize: 10,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWhitelistContent(WhitelistState state, bool isDark) {
    return ListView(
      children: [
        // Individual IPs section
        if (state.ipEntries.isNotEmpty) ...[
          _buildWhitelistSectionHeader('Individual IPs', Icons.pin_drop, Colors.green, state.ipCount, isDark),
          const SizedBox(height: 6),
          ...state.ipEntries.map((entry) => _buildWhitelistEntry(entry, isDark)),
          const SizedBox(height: 12),
        ],

        // CIDR ranges section
        if (state.cidrEntries.isNotEmpty) ...[
          _buildWhitelistSectionHeader('CIDR Ranges', Icons.lan, Colors.orange, state.cidrCount, isDark),
          const SizedBox(height: 6),
          ...state.cidrEntries.map((entry) => _buildWhitelistEntry(entry, isDark)),
        ],
      ],
    );
  }

  Widget _buildWhitelistSectionHeader(String title, IconData icon, Color color, int count, bool isDark) {
    return Row(
      children: [
        Icon(icon, size: 12, color: color),
        const SizedBox(width: 4),
        Text(
          title,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: isDark ? Colors.white54 : Colors.black54,
          ),
        ),
        const SizedBox(width: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
          decoration: BoxDecoration(
            color: color.withAlpha(30),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            '$count',
            style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: color),
          ),
        ),
      ],
    );
  }

  Widget _buildWhitelistEntry(WhitelistEntry entry, bool isDark) {
    final color = entry.type == 'cidr' ? Colors.orange : Colors.green;

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: isDark ? Colors.white.withAlpha(8) : Colors.black.withAlpha(8),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: color.withAlpha(30),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  entry.value,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Semantics(
                button: true,
                identifier: 'whitelist-remove-${entry.value}',
                excludeSemantics: true,
                child: InkWell(
                  onTap: () => _confirmRemoveGlobalWhitelist(entry),
                  borderRadius: BorderRadius.circular(4),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Icons.close,
                      size: 14,
                      color: isDark ? Colors.white38 : Colors.black38,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (entry.note != null && entry.note!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              entry.note!,
              style: TextStyle(
                fontSize: 11,
                color: isDark ? Colors.white60 : Colors.black54,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          if (entry.type == 'cidr' && entry.addressCount != null) ...[
            const SizedBox(height: 2),
            Text(
              entry.addressCountLabel,
              style: TextStyle(
                fontSize: 9,
                color: isDark ? Colors.white38 : Colors.black38,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _showAddWhitelistDialog(BuildContext context) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => _AddWhitelistDialog(),
    );

    if (result != null && _selectedTenantId != null) {
      final success = await ref.read(globalWhitelistProvider(_selectedTenantId!).notifier).addEntry(
            type: result['type'] as String,
            value: result['value'] as String,
            note: result['note'] as String?,
          );

      if (mounted) {
        if (success) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Added ${result['value']} to whitelist'),
              backgroundColor: AppTheme.success,
            ),
          );
          // Also refresh connections to update isWhitelisted status
          ref.invalidate(connectionsProvider(_selectedTenantId!));
        } else {
          final error = ref.read(globalWhitelistProvider(_selectedTenantId!)).error;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to add: ${error ?? 'Unknown error'}'),
              backgroundColor: AppTheme.error,
            ),
          );
        }
      }
    }
  }

  Future<void> _confirmRemoveGlobalWhitelist(WhitelistEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove Whitelist Entry'),
        content: Text(
          'Remove "${entry.value}" from the whitelist?\n\n'
          'This IP will no longer bypass blocking rules.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (confirmed == true && _selectedTenantId != null) {
      final success = await ref.read(globalWhitelistProvider(_selectedTenantId!).notifier).removeEntry(entry.entry);

      if (mounted) {
        if (success) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Whitelist entry removed')),
          );
          // Also refresh connections to update isWhitelisted status
          ref.invalidate(connectionsProvider(_selectedTenantId!));
        } else {
          final error = ref.read(globalWhitelistProvider(_selectedTenantId!)).error;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to remove: ${error ?? 'Unknown error'}'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    }
  }

  List<PermanentBlock> _filterBlocks(List<PermanentBlock> blocks) {
    if (_filterType == null) return blocks;

    // Use the computed ruleType property on the model
    return blocks.where((block) => block.ruleType == _filterType).toList();
  }

  List<PermanentBlock> _getSortedBlocks(List<PermanentBlock> blocks) {
    final sorted = List<PermanentBlock>.from(blocks);

    sorted.sort((a, b) {
      int compare;
      switch (_sortColumn) {
        case 'type':
          compare = a.ruleType.index.compareTo(b.ruleType.index);
        case 'pattern':
          compare = a.ip.toLowerCase().compareTo(b.ip.toLowerCase());
        case 'reason':
          compare = a.reasonText.toLowerCase().compareTo(b.reasonText.toLowerCase());
        case 'created':
          compare = a.blockedAt.compareTo(b.blockedAt);
        case 'hits':
          compare = a.requestsBlocked.compareTo(b.requestsBlocked);
        default:
          compare = 0;
      }
      return _sortAscending ? compare : -compare;
    });

    return sorted;
  }

  Widget _buildSortableHeader(
    String label,
    String column,
    bool isDark, {
    TextAlign align = TextAlign.left,
  }) {
    final isActive = _sortColumn == column;
    final headerColor = isDark ? Colors.white54 : Colors.black54;
    final activeColor = AppTheme.primary;

    return InkWell(
      onTap: () {
        setState(() {
          if (_sortColumn == column) {
            // Toggle direction if same column
            _sortAscending = !_sortAscending;
          } else {
            // New column: default to descending for numbers, ascending for text
            _sortColumn = column;
            _sortAscending = (column == 'pattern' || column == 'reason');
          }
        });
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: align == TextAlign.right
            ? MainAxisAlignment.end
            : align == TextAlign.center
                ? MainAxisAlignment.center
                : MainAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 12,
              color: isActive ? activeColor : headerColor,
            ),
          ),
          if (isActive) ...[
            const SizedBox(width: 4),
            Icon(
              _sortAscending ? Icons.arrow_upward : Icons.arrow_downward,
              size: 14,
              color: activeColor,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEmptyState(bool isDark) {
    final isFiltered = _filterType != null;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isFiltered ? Icons.filter_alt_off : Icons.verified_user_outlined,
            size: 64,
            color: isDark ? Colors.white24 : Colors.black26,
          ),
          const SizedBox(height: 16),
          Text(
            isFiltered ? 'No ${_filterType!.label} rules' : 'No block rules',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w500,
              color: isDark ? Colors.white54 : Colors.black54,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            isFiltered
                ? 'No rules of this type have been created yet'
                : 'Add block rules to protect your application',
            style: TextStyle(
              fontSize: 14,
              color: isDark ? Colors.white38 : Colors.black38,
            ),
          ),
          if (isFiltered) ...[
            const SizedBox(height: 16),
            TextButton.icon(
              onPressed: () => setState(() => _filterType = null),
              icon: const Icon(Icons.clear),
              label: const Text('Clear filter'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBlocksList(List<PermanentBlock> blocks, String tenantId, bool isDark) {
    return ListView.separated(
      itemCount: blocks.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final block = blocks[index];
        return _buildBlockRow(block, tenantId, isDark);
      },
    );
  }

  Widget _buildBlockRow(PermanentBlock block, String tenantId, bool isDark) {
    final blockedDate = DateTime.fromMillisecondsSinceEpoch(block.blockedAt * 1000);
    final timeAgo = _formatTimeAgo(blockedDate);
    final ruleType = block.ruleType;
    final displayReason = block.reasonText;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          // Type Icon
          SizedBox(
            width: 50,
            child: Tooltip(
              message: ruleType.label,
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: ruleType.color.withAlpha(isDark ? 40 : 25),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Icon(
                  ruleType.icon,
                  size: 16,
                  color: ruleType.color,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),

          // Pattern (IP/CIDR/Country code/etc)
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  block.ip,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontFamily: 'monospace',
                    fontSize: 13,
                    color: ruleType.color,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'by ${block.blockedBy}',
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),

          // Reason
          Expanded(
            flex: 3,
            child: Text(
              displayReason,
              style: TextStyle(
                fontSize: 13,
                color: isDark ? Colors.white70 : Colors.black87,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 12),

          // Time ago
          SizedBox(
            width: 90,
            child: Text(
              timeAgo,
              style: TextStyle(
                fontSize: 12,
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
            ),
          ),
          const SizedBox(width: 12),

          // Requests blocked (Hits)
          SizedBox(
            width: 70,
            child: Row(
              children: [
                Icon(
                  Icons.shield,
                  size: 14,
                  color: block.requestsBlocked > 0 ? AppTheme.success : Colors.grey,
                ),
                const SizedBox(width: 4),
                Text(
                  _formatHits(block.requestsBlocked),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: block.requestsBlocked > 0
                        ? (isDark ? Colors.white70 : Colors.black87)
                        : Colors.grey,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),

          // Actions
          IconButton(
            icon: const Icon(Icons.delete_outline, size: 20),
            color: AppTheme.error,
            tooltip: 'Remove block',
            onPressed: () => _confirmRemoveBlock(context, tenantId, block),
          ),
        ],
      ),
    );
  }

  String _formatHits(int hits) {
    if (hits >= 1000000) {
      return '${(hits / 1000000).toStringAsFixed(1)}M';
    } else if (hits >= 1000) {
      return '${(hits / 1000).toStringAsFixed(1)}K';
    }
    return '$hits';
  }

  String _formatTimeAgo(DateTime time) {
    final now = DateTime.now();
    final diff = now.difference(time);

    if (diff.inDays > 30) {
      return '${diff.inDays ~/ 30}mo ago';
    } else if (diff.inDays > 0) {
      return '${diff.inDays}d ago';
    } else if (diff.inHours > 0) {
      return '${diff.inHours}h ago';
    } else if (diff.inMinutes > 0) {
      return '${diff.inMinutes}m ago';
    } else {
      return 'just now';
    }
  }

  Future<void> _showAddBlockDialog(BuildContext context, String tenantId) async {
    final geoIpState = ref.read(geoIpProvider);
    final result = await showDialog<Map<String, dynamic>?>(
      context: context,
      builder: (context) => _AddBlockRuleDialog(
        tenantId: tenantId,
        isGeoIpReady: geoIpState.status == GeoIpStatus.ready,
      ),
    );

    if (result != null) {
      try {
        final apiClient = ref.read(apiClientProvider);
        final ruleType = result['type'] as BlockRuleType;
        final pattern = result['pattern'] as String;
        final reason = result['reason'] as String?;

        // All rule types are stored as permanent blocks with type prefix in reason
        // fh-client parses the prefix to determine matching logic
        if (ruleType == BlockRuleType.ip) {
          // Plain IP blocks don't need prefix
          await apiClient.addPermanentBlock(tenantId, pattern, reason: reason);
        } else {
          // Other types use prefix format: "[Type] reason text"
          // This is parsed by fh-client's blockrules module
          final fullReason = '[${ruleType.prefix}] ${reason ?? "Blocked by rule"}';
          await apiClient.addPermanentBlock(tenantId, pattern, reason: fullReason);
        }

        // Refresh the list
        ref.invalidate(permanentBlocksProvider(tenantId));

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Added ${ruleType.label} block: $pattern'),
              backgroundColor: AppTheme.success,
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to add block: $e'),
              backgroundColor: AppTheme.error,
            ),
          );
        }
      }
    }
  }

  Future<void> _confirmRemoveBlock(
    BuildContext context,
    String tenantId,
    PermanentBlock block,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove Block'),
        content: Text(
          'Are you sure you want to unblock ${block.ip}?\n\n'
          'This IP was blocked for: ${block.reason}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.success),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Unblock'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        final apiClient = ref.read(apiClientProvider);
        await apiClient.removePermanentBlock(tenantId, block.ip);

        // Refresh the list
        ref.invalidate(permanentBlocksProvider(tenantId));

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Unblocked ${block.ip}'),
              backgroundColor: AppTheme.success,
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to unblock: $e'),
              backgroundColor: AppTheme.error,
            ),
          );
        }
      }
    }
  }
}

// ===== ADD BLOCK RULE DIALOG =====

class _AddBlockRuleDialog extends StatefulWidget {
  final String tenantId;
  final bool isGeoIpReady;

  const _AddBlockRuleDialog({
    required this.tenantId,
    required this.isGeoIpReady,
  });

  @override
  State<_AddBlockRuleDialog> createState() => _AddBlockRuleDialogState();
}

class _AddBlockRuleDialogState extends State<_AddBlockRuleDialog> {
  BlockRuleType _selectedType = BlockRuleType.ip;
  final _formKey = GlobalKey<FormState>();

  // Common fields
  final _reasonController = TextEditingController();

  // IP/CIDR fields
  final _ipController = TextEditingController();

  // Country field
  String? _selectedCountry;
  final _countrySearchController = TextEditingController();

  // ASN field
  String? _selectedAsn;
  final _asnSearchController = TextEditingController();

  // User-Agent pattern field
  final _uaPatternController = TextEditingController();

  // Header pattern fields
  final _headerNameController = TextEditingController();
  final _headerValueController = TextEditingController();
  HeaderCondition _headerCondition = HeaderCondition.missing;

  @override
  void dispose() {
    _reasonController.dispose();
    _ipController.dispose();
    _countrySearchController.dispose();
    _asnSearchController.dispose();
    _uaPatternController.dispose();
    _headerNameController.dispose();
    _headerValueController.dispose();
    super.dispose();
  }

  String? _getPattern() {
    switch (_selectedType) {
      case BlockRuleType.ip:
      case BlockRuleType.cidr:
        return _ipController.text.trim();
      case BlockRuleType.country:
        return _selectedCountry;
      case BlockRuleType.asn:
        return _selectedAsn;
      case BlockRuleType.uaPattern:
        return _uaPatternController.text.trim();
      case BlockRuleType.header:
        final name = _headerNameController.text.trim();
        final value = _headerValueController.text.trim();
        if (name.isEmpty) return null;
        switch (_headerCondition) {
          case HeaderCondition.missing:
            return '!$name';
          case HeaderCondition.present:
            return '$name:*';
          case HeaderCondition.equals:
            return '$name:=$value';
          case HeaderCondition.contains:
            return '$name:~$value';
          case HeaderCondition.regex:
            return '$name:/$value/';
        }
    }
  }

  bool _isValid() {
    final pattern = _getPattern();
    return pattern != null && pattern.isNotEmpty;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Dialog(
      child: Container(
        width: 600,
        constraints: const BoxConstraints(maxHeight: 700),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: _selectedType.color.withAlpha(isDark ? 40 : 25),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(12),
                  topRight: Radius.circular(12),
                ),
              ),
              child: Row(
                children: [
                  Icon(_selectedType.icon, color: _selectedType.color, size: 28),
                  const SizedBox(width: 12),
                  Text(
                    'Add Block Rule',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),

            // Content
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Rule Type Selection
                      Text(
                        'Rule Type',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: isDark ? Colors.white : Colors.black87,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _buildRuleTypeSelector(isDark),
                      const SizedBox(height: 24),

                      // Warning for types not yet implemented in backend
                      if (_getNotImplementedMessage() != null) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          margin: const EdgeInsets.only(bottom: 16),
                          decoration: BoxDecoration(
                            color: Colors.orange.withAlpha(isDark ? 40 : 25),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.orange.withAlpha(100)),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(Icons.warning_amber, color: Colors.orange, size: 20),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Coming Soon',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: Colors.orange[800],
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      _getNotImplementedMessage()!,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: isDark ? Colors.white70 : Colors.black87,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],

                      // Dynamic form based on type
                      _buildTypeSpecificForm(isDark),
                      const SizedBox(height: 24),

                      // Reason field (common to all types)
                      Text(
                        'Reason (shown to blocked users)',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: isDark ? Colors.white : Colors.black87,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _reasonController,
                        decoration: InputDecoration(
                          labelText: 'Reason',
                          hintText: _getDefaultReason(),
                        ),
                        maxLines: 2,
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Actions
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: isDark ? Colors.white12 : Colors.black12,
                  ),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 12),
                  FilledButton.icon(
                    icon: const Icon(Icons.block),
                    label: const Text('Create Rule'),
                    style: FilledButton.styleFrom(
                      backgroundColor: _selectedType.color,
                    ),
                    onPressed: _isValid()
                        ? () {
                            Navigator.pop(context, {
                              'type': _selectedType,
                              'pattern': _getPattern(),
                              'reason': _reasonController.text.trim().isEmpty
                                  ? null
                                  : _reasonController.text.trim(),
                            });
                          }
                        : null,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String? _getNotImplementedMessage() {
    switch (_selectedType) {
      case BlockRuleType.ip:
      case BlockRuleType.cidr:
      case BlockRuleType.uaPattern:
      case BlockRuleType.header:
        return null; // All these are fully implemented in fh-client
      case BlockRuleType.country:
        // If GeoIP is ready, country blocking will work
        return widget.isGeoIpReady
            ? null
            : 'Country blocking requires GeoIP database to be configured. '
                'Go to Settings → Global Settings to set up GeoIP.';
      case BlockRuleType.asn:
        // If GeoIP is ready, ASN blocking will work
        return widget.isGeoIpReady
            ? null
            : 'ASN blocking requires GeoIP database to be configured. '
                'Go to Settings → Global Settings to set up GeoIP.';
    }
  }

  String _getDefaultReason() {
    switch (_selectedType) {
      case BlockRuleType.ip:
        return 'IP address blocked';
      case BlockRuleType.cidr:
        return 'IP range blocked';
      case BlockRuleType.country:
        return 'Access not permitted from your region';
      case BlockRuleType.asn:
        return 'Traffic from this network is not allowed';
      case BlockRuleType.uaPattern:
        return 'Bot traffic not allowed';
      case BlockRuleType.header:
        return 'Request blocked by header policy';
    }
  }

  Widget _buildRuleTypeSelector(bool isDark) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: BlockRuleType.values.map((type) {
        final isSelected = _selectedType == type;
        // Disable Country/ASN if GeoIP is not ready
        final isGeoType = type == BlockRuleType.country || type == BlockRuleType.asn;
        final isDisabled = isGeoType && !widget.isGeoIpReady;

        return Tooltip(
          message: isDisabled ? 'Requires GeoIP database to be loaded in Settings → Global Settings' : '',
          child: InkWell(
            onTap: isDisabled ? null : () => setState(() => _selectedType = type),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: isDisabled
                    ? (isDark ? Colors.white.withAlpha(5) : Colors.grey[100])
                    : (isSelected
                        ? type.color.withAlpha(isDark ? 60 : 40)
                        : (isDark ? Colors.white10 : Colors.grey[100])),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isDisabled
                      ? Colors.transparent
                      : (isSelected ? type.color : Colors.transparent),
                  width: 2,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    type.icon,
                    size: 18,
                    color: isDisabled
                        ? Colors.grey
                        : (isSelected
                            ? type.color
                            : (isDark ? Colors.white54 : Colors.black54)),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    type.label,
                    style: TextStyle(
                      fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                      color: isDisabled
                          ? Colors.grey
                          : (isSelected
                              ? type.color
                              : (isDark ? Colors.white70 : Colors.black87)),
                    ),
                  ),
                  if (isDisabled) ...[
                    const SizedBox(width: 4),
                    Icon(Icons.lock_outline, size: 14, color: Colors.grey),
                  ],
                ],
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildTypeSpecificForm(bool isDark) {
    switch (_selectedType) {
      case BlockRuleType.ip:
        return _buildIpForm(isDark);
      case BlockRuleType.cidr:
        return _buildCidrForm(isDark);
      case BlockRuleType.country:
        return _buildCountryForm(isDark);
      case BlockRuleType.asn:
        return _buildAsnForm(isDark);
      case BlockRuleType.uaPattern:
        return _buildUaPatternForm(isDark);
      case BlockRuleType.header:
        return _buildHeaderForm(isDark);
    }
  }

  Widget _buildIpForm(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'IP Address',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: isDark ? Colors.white : Colors.black87,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _ipController,
          decoration: const InputDecoration(
            labelText: 'IP Address',
            hintText: 'e.g., 192.168.1.100 or 2001:db8::1',
            prefixIcon: Icon(Icons.pin_drop),
          ),
          onChanged: (_) => setState(() {}),
          autofocus: true,
        ),
        const SizedBox(height: 8),
        Text(
          'Block a single IP address permanently.',
          style: TextStyle(
            fontSize: 12,
            color: isDark ? Colors.white54 : Colors.black54,
          ),
        ),
      ],
    );
  }

  Widget _buildCidrForm(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'CIDR Range',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: isDark ? Colors.white : Colors.black87,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _ipController,
          decoration: const InputDecoration(
            labelText: 'CIDR Range',
            hintText: 'e.g., 192.168.0.0/24 or 2001:db8::/32',
            prefixIcon: Icon(Icons.lan),
          ),
          onChanged: (_) => setState(() {}),
          autofocus: true,
        ),
        const SizedBox(height: 8),
        Text(
          'Block an entire IP range using CIDR notation.',
          style: TextStyle(
            fontSize: 12,
            color: isDark ? Colors.white54 : Colors.black54,
          ),
        ),
        const SizedBox(height: 8),
        _buildCidrExamples(isDark),
      ],
    );
  }

  Widget _buildCidrExamples(bool isDark) {
    final examples = [
      ('/8', '16.7M IPs', 'e.g., 10.0.0.0/8'),
      ('/16', '65K IPs', 'e.g., 192.168.0.0/16'),
      ('/24', '256 IPs', 'e.g., 192.168.1.0/24'),
      ('/32', '1 IP', 'Single host'),
    ];

    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: examples.map((e) {
        return Chip(
          label: Text(
            '${e.$1} = ${e.$2}',
            style: TextStyle(
              fontSize: 11,
              color: isDark ? Colors.white70 : Colors.black87,
            ),
          ),
          backgroundColor: isDark ? Colors.white10 : Colors.grey[200],
          padding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
        );
      }).toList(),
    );
  }

  Widget _buildCountryForm(bool isDark) {
    final filteredCountries = commonCountries.where((c) {
      final search = _countrySearchController.text.toLowerCase();
      return c.$1.toLowerCase().contains(search) ||
          c.$2.toLowerCase().contains(search);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Country',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: isDark ? Colors.white : Colors.black87,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _countrySearchController,
          decoration: InputDecoration(
            labelText: 'Country',
            hintText: 'Search countries...',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _selectedCountry != null
                ? Chip(
                    label: Text(_selectedCountry!),
                    onDeleted: () => setState(() => _selectedCountry = null),
                    backgroundColor: Colors.blue.withAlpha(40),
                  )
                : null,
          ),
          onChanged: (_) => setState(() {}),
          autofocus: true,
        ),
        const SizedBox(height: 12),
        Container(
          height: 200,
          decoration: BoxDecoration(
            border: Border.all(
              color: isDark ? Colors.white24 : Colors.black12,
            ),
            borderRadius: BorderRadius.circular(8),
          ),
          child: ListView.builder(
            itemCount: filteredCountries.length,
            itemBuilder: (context, index) {
              final country = filteredCountries[index];
              final isSelected = _selectedCountry == country.$1;
              return ListTile(
                leading: Text(
                  _getFlagEmoji(country.$1),
                  style: const TextStyle(fontSize: 24),
                ),
                title: Text(country.$2),
                subtitle: Text(country.$1),
                trailing: isSelected
                    ? Icon(Icons.check_circle, color: Colors.blue)
                    : null,
                selected: isSelected,
                selectedTileColor: Colors.blue.withAlpha(20),
                onTap: () => setState(() => _selectedCountry = country.$1),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Block all traffic from the selected country using GeoIP.',
          style: TextStyle(
            fontSize: 12,
            color: isDark ? Colors.white54 : Colors.black54,
          ),
        ),
      ],
    );
  }

  String _getFlagEmoji(String countryCode) {
    // Convert country code to flag emoji
    final codePoints = countryCode.toUpperCase().codeUnits.map((c) => c - 0x41 + 0x1F1E6);
    return String.fromCharCodes(codePoints);
  }

  Widget _buildAsnForm(bool isDark) {
    final filteredAsns = commonAsns.where((a) {
      final search = _asnSearchController.text.toLowerCase();
      return a.$1.toLowerCase().contains(search) ||
          a.$2.toLowerCase().contains(search) ||
          a.$3.toLowerCase().contains(search);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'ASN (Autonomous System Number)',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: isDark ? Colors.white : Colors.black87,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _asnSearchController,
          decoration: InputDecoration(
            labelText: 'ASN',
            hintText: 'Search cloud providers, hosting companies...',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _selectedAsn != null
                ? Chip(
                    label: Text(_selectedAsn!),
                    onDeleted: () => setState(() => _selectedAsn = null),
                    backgroundColor: Colors.purple.withAlpha(40),
                  )
                : null,
          ),
          onChanged: (_) => setState(() {}),
          autofocus: true,
        ),
        const SizedBox(height: 12),
        Container(
          height: 200,
          decoration: BoxDecoration(
            border: Border.all(
              color: isDark ? Colors.white24 : Colors.black12,
            ),
            borderRadius: BorderRadius.circular(8),
          ),
          child: ListView.builder(
            itemCount: filteredAsns.length,
            itemBuilder: (context, index) {
              final asn = filteredAsns[index];
              final isSelected = _selectedAsn == asn.$1;
              return ListTile(
                leading: Icon(
                  Icons.cloud,
                  color: isSelected ? Colors.purple : Colors.grey,
                ),
                title: Text(asn.$2),
                subtitle: Text('${asn.$1} • ${asn.$3}'),
                trailing: isSelected
                    ? Icon(Icons.check_circle, color: Colors.purple)
                    : null,
                selected: isSelected,
                selectedTileColor: Colors.purple.withAlpha(20),
                onTap: () => setState(() => _selectedAsn = asn.$1),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Block traffic from specific networks (cloud providers, datacenters, etc.).',
          style: TextStyle(
            fontSize: 12,
            color: isDark ? Colors.white54 : Colors.black54,
          ),
        ),
      ],
    );
  }

  Widget _buildUaPatternForm(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'User-Agent Pattern',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: isDark ? Colors.white : Colors.black87,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _uaPatternController,
          decoration: const InputDecoration(
            labelText: 'User-Agent Pattern',
            hintText: 'e.g., *bot*, curl/*, python-requests/*',
            prefixIcon: Icon(Icons.smart_toy),
          ),
          onChanged: (_) => setState(() {}),
          autofocus: true,
        ),
        const SizedBox(height: 8),
        Text(
          'Use * for wildcards. Examples:',
          style: TextStyle(
            fontSize: 12,
            color: isDark ? Colors.white54 : Colors.black54,
          ),
        ),
        const SizedBox(height: 8),
        _buildUaPatternExamples(isDark),
      ],
    );
  }

  Widget _buildUaPatternExamples(bool isDark) {
    final examples = [
      ('*bot*', 'Block any UA containing "bot"'),
      ('curl/*', 'Block curl requests'),
      ('python-requests/*', 'Block Python requests'),
      ('Mozilla/4.0*', 'Block old browsers'),
      ('Googlebot/*', 'Block Googlebot'),
    ];

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: examples.map((e) {
        return InkWell(
          onTap: () {
            _uaPatternController.text = e.$1;
            setState(() {});
          },
          borderRadius: BorderRadius.circular(4),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: isDark ? Colors.white10 : Colors.grey[200],
              borderRadius: BorderRadius.circular(4),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  e.$1,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors.amber[700],
                  ),
                ),
                Text(
                  e.$2,
                  style: TextStyle(
                    fontSize: 10,
                    color: isDark ? Colors.white54 : Colors.black54,
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildHeaderForm(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Header Name',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: isDark ? Colors.white : Colors.black87,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _headerNameController,
          decoration: const InputDecoration(
            labelText: 'Header Name',
            hintText: 'e.g., Accept-Language, X-Forwarded-For',
            prefixIcon: Icon(Icons.code),
          ),
          onChanged: (_) => setState(() {}),
          autofocus: true,
        ),
        const SizedBox(height: 16),
        Text(
          'Condition',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: isDark ? Colors.white : Colors.black87,
          ),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<HeaderCondition>(
          value: _headerCondition,
          decoration: const InputDecoration(
            labelText: 'Condition',
            hintText: 'Select condition',
          ),
          items: HeaderCondition.values.map((c) {
            return DropdownMenuItem(
              value: c,
              child: Text(c.description),
            );
          }).toList(),
          onChanged: (value) {
            if (value != null) {
              setState(() => _headerCondition = value);
            }
          },
        ),
        if (_headerCondition != HeaderCondition.missing &&
            _headerCondition != HeaderCondition.present) ...[
          const SizedBox(height: 16),
          Text(
            'Value',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white : Colors.black87,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _headerValueController,
            decoration: InputDecoration(
              labelText: 'Header Value',
              hintText: _headerCondition == HeaderCondition.regex
                  ? 'e.g., ^bot.*'
                  : 'e.g., suspicious-value',
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
        const SizedBox(height: 12),
        _buildHeaderExamples(isDark),
      ],
    );
  }

  Widget _buildHeaderExamples(bool isDark) {
    final examples = [
      ('!Accept-Language', 'Block if missing (bots often don\'t send this)'),
      ('X-Bot-Token:*', 'Block if present (custom bot headers)'),
      ('User-Agent:=', 'Block empty User-Agent'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Common patterns:',
          style: TextStyle(
            fontSize: 12,
            color: isDark ? Colors.white54 : Colors.black54,
          ),
        ),
        const SizedBox(height: 8),
        ...examples.map((e) => Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Icon(Icons.arrow_right, size: 16, color: Colors.cyan),
                  const SizedBox(width: 4),
                  Text(
                    e.$1,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      color: Colors.cyan[400],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      e.$2,
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark ? Colors.white54 : Colors.black54,
                      ),
                    ),
                  ),
                ],
              ),
            )),
      ],
    );
  }
}

// ===== ADD WHITELIST DIALOG =====

class _AddWhitelistDialog extends StatefulWidget {
  @override
  State<_AddWhitelistDialog> createState() => _AddWhitelistDialogState();
}

class _AddWhitelistDialogState extends State<_AddWhitelistDialog> {
  String _type = 'ip'; // 'ip' or 'cidr'
  final _valueController = TextEditingController();
  final _noteController = TextEditingController();
  String? _validationError;
  int? _addressCount;

  @override
  void dispose() {
    _valueController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _validate() {
    final value = _valueController.text.trim();
    if (value.isEmpty) {
      setState(() {
        _validationError = null;
        _addressCount = null;
      });
      return;
    }

    if (_type == 'ip') {
      // Validate IP address
      if (_isValidIPv4(value) || _isValidIPv6(value)) {
        setState(() {
          _validationError = null;
          _addressCount = null;
        });
      } else {
        setState(() {
          _validationError = 'Invalid IP address format';
          _addressCount = null;
        });
      }
    } else {
      // Validate CIDR
      final parts = value.split('/');
      if (parts.length != 2) {
        setState(() {
          _validationError = 'Invalid CIDR format. Use IP/prefix (e.g., 10.0.0.0/8)';
          _addressCount = null;
        });
        return;
      }

      final ip = parts[0];
      final prefix = int.tryParse(parts[1]);

      if (_isValidIPv4(ip)) {
        if (prefix == null || prefix < 0 || prefix > 32) {
          setState(() {
            _validationError = 'Prefix must be 0-32 for IPv4';
            _addressCount = null;
          });
        } else {
          // Check if it's a valid network address
          final ipParts = ip.split('.').map(int.parse).toList();
          final ipNum = (ipParts[0] << 24) | (ipParts[1] << 16) | (ipParts[2] << 8) | ipParts[3];
          final mask = prefix == 0 ? 0 : (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF;
          final networkNum = ipNum & mask;

          if (ipNum != networkNum) {
            final correctedParts = [
              (networkNum >> 24) & 0xFF,
              (networkNum >> 16) & 0xFF,
              (networkNum >> 8) & 0xFF,
              networkNum & 0xFF,
            ];
            final suggested = '${correctedParts.join('.')}/$prefix';
            setState(() {
              _validationError = 'Invalid network address. Did you mean $suggested?';
              _addressCount = null;
            });
          } else {
            setState(() {
              _validationError = null;
              _addressCount = _calculateAddressCount(prefix);
            });
          }
        }
      } else if (_isValidIPv6(ip)) {
        if (prefix == null || prefix < 0 || prefix > 128) {
          setState(() {
            _validationError = 'Prefix must be 0-128 for IPv6';
            _addressCount = null;
          });
        } else {
          setState(() {
            _validationError = null;
            _addressCount = prefix >= 64 ? _calculateAddressCount(128 - prefix) : -1;
          });
        }
      } else {
        setState(() {
          _validationError = 'Invalid IP address in CIDR';
          _addressCount = null;
        });
      }
    }
  }

  bool _isValidIPv4(String ip) {
    final parts = ip.split('.');
    if (parts.length != 4) return false;
    for (final part in parts) {
      final n = int.tryParse(part);
      if (n == null || n < 0 || n > 255) return false;
    }
    return true;
  }

  bool _isValidIPv6(String ip) {
    if (!ip.contains(':')) return false;
    final cleaned = ip.replaceAll('[', '').replaceAll(']', '');
    final parts = cleaned.split(':');
    if (parts.length < 2 || parts.length > 8) return false;
    for (final part in parts) {
      if (part.isEmpty) continue;
      if (part.length > 4) return false;
      if (!RegExp(r'^[0-9a-fA-F]+$').hasMatch(part)) return false;
    }
    return true;
  }

  int _calculateAddressCount(int hostBits) {
    if (hostBits <= 0) return 1;
    if (hostBits > 30) return -1; // Too large to display meaningfully
    return 1 << hostBits;
  }

  String _formatAddressCount(int count) {
    if (count < 0) return 'Very large range';
    if (count == 1) return '1 address';
    if (count < 1000) return '$count addresses';
    if (count < 1000000) return '${(count / 1000).toStringAsFixed(0)}K addresses';
    if (count < 1000000000) return '${(count / 1000000).toStringAsFixed(1)}M addresses';
    return '${(count / 1000000000).toStringAsFixed(1)}B addresses';
  }

  bool get _isValid {
    return _valueController.text.trim().isNotEmpty && _validationError == null;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Dialog(
      child: Container(
        width: 450,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.green.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.verified_user, color: Colors.green),
                ),
                const SizedBox(width: 12),
                Semantics(
                  header: true,
                  identifier: 'whitelist-dialog-title',
                  child: const Text(
                    'Add Whitelist Entry',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Type selection
            Text(
              'Type',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white : Colors.black87,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _buildTypeOption('ip', 'Single IP', Icons.pin_drop, Colors.green, isDark),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildTypeOption('cidr', 'CIDR Range', Icons.lan, Colors.orange, isDark),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Value input
            Text(
              _type == 'ip' ? 'IP Address' : 'CIDR Range',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white : Colors.black87,
              ),
            ),
            const SizedBox(height: 8),
            Semantics(
              identifier: 'whitelist-value-input',
              excludeSemantics: true,
              child: TextField(
                controller: _valueController,
                decoration: InputDecoration(
                  labelText: _type == 'ip' ? 'IP Address' : 'CIDR Range',
                  hintText: _type == 'ip'
                      ? 'e.g., 192.168.1.100 or 2001:db8::1'
                      : 'e.g., 10.0.0.0/8 or 192.168.0.0/16',
                  prefixIcon: Icon(
                    _type == 'ip' ? Icons.pin_drop : Icons.lan,
                    color: _type == 'ip' ? Colors.green : Colors.orange,
                  ),
                  errorText: _validationError,
                  suffixIcon: _validationError == null && _valueController.text.isNotEmpty
                      ? const Icon(Icons.check_circle, color: Colors.green, size: 20)
                      : null,
                ),
                onChanged: (_) => _validate(),
                autofocus: true,
              ),
            ),
            if (_addressCount != null && _validationError == null) ...[
              const SizedBox(height: 4),
              Text(
                'Covers ${_formatAddressCount(_addressCount!)}',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.orange[700],
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
            const SizedBox(height: 16),

            // Note input
            Text(
              'Note (optional)',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white : Colors.black87,
              ),
            ),
            const SizedBox(height: 8),
            Semantics(
              identifier: 'whitelist-note-input',
              excludeSemantics: true,
              child: TextField(
                controller: _noteController,
                decoration: const InputDecoration(
                  labelText: 'Note',
                  hintText: 'e.g., Office IP, Internal network',
                ),
              ),
            ),
            const SizedBox(height: 24),

            // Actions
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 12),
                Semantics(
                  button: true,
                  identifier: 'whitelist-add-button',
                  enabled: _isValid,
                  label: 'Add to Whitelist',
                  child: FilledButton.icon(
                    icon: const Icon(Icons.add),
                    label: const Text('Add to Whitelist'),
                    style: FilledButton.styleFrom(
                      backgroundColor: _type == 'ip' ? Colors.green : Colors.orange,
                    ),
                    onPressed: _isValid
                        ? () {
                            Navigator.pop(context, {
                              'type': _type,
                              'value': _valueController.text.trim(),
                              'note': _noteController.text.trim().isEmpty
                                  ? null
                                  : _noteController.text.trim(),
                            });
                          }
                        : null,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTypeOption(String type, String label, IconData icon, Color color, bool isDark) {
    final isSelected = _type == type;
    return InkWell(
      onTap: () {
        setState(() {
          _type = type;
          _validate();
        });
      },
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected ? color.withAlpha(isDark ? 60 : 40) : (isDark ? Colors.white10 : Colors.grey[100]),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? color : Colors.transparent,
            width: 2,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18, color: isSelected ? color : (isDark ? Colors.white54 : Colors.black54)),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                color: isSelected ? color : (isDark ? Colors.white70 : Colors.black87),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
