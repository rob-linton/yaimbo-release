import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../providers/auth_provider.dart';
import '../../../providers/metrics_provider.dart';
import '../../../providers/screen_context_provider.dart';
import '../../../providers/tenant_provider.dart';
import '../../../providers/trust_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/trust/connection_trust_card.dart';
import 'block_rules_screen.dart' show permanentBlocksProvider, PermanentBlock, globalWhitelistProvider;

// Note: Bot block counts are now included directly in ConnectionProfile from
// the getConnections API, so we no longer need a separate provider lookup.

class ConnectionsScreen extends ConsumerStatefulWidget {
  const ConnectionsScreen({super.key});

  @override
  ConsumerState<ConnectionsScreen> createState() => _ConnectionsScreenState();
}

class _ConnectionsScreenState extends ConsumerState<ConnectionsScreen> {
  String? _selectedTenantId;
  int? _expandedIndex;

  // Sorting state (client-side)
  String _sortColumn = 'recent'; // Default sort column
  bool _sortAscending = false; // Default descending (highest first)

  // Scroll controller for infinite scroll
  final ScrollController _scrollController = ScrollController();

  // Filter state
  bool _filterAutoBlocked = false;
  bool _filterNearThreshold = false;
  bool _filterHighBotActivity = false;
  bool _filterCrsAutoBlocked = false;
  bool _filterCrsNearThreshold = false;
  bool _filterDosBlocked = false;
  bool _filterDosThrottled = false;

  // Trust lookup state
  String? _trustLookupIp;
  TrustLookupResult? _trustLookupResult;
  bool _trustLookupLoading = false;
  String? _trustLookupError;

  @override
  void initState() {
    super.initState();
    // Add scroll listener for infinite scroll
    _scrollController.addListener(_onScroll);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final authState = ref.read(authProvider);
      if (authState.isSuperAdmin) {
        ref.read(tenantListProvider.notifier).loadTenants();
      } else if (authState.tenantId != null) {
        setState(() => _selectedTenantId = authState.tenantId);
        _loadConnections();
        _startAutoRefresh();
        _updateScreenContext();
      }
    });
  }

  @override
  void dispose() {
    ref.read(screenContextProvider.notifier).clearContext();
    _stopAutoRefresh();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _updateScreenContext() {
    if (_selectedTenantId == null) return;
    final connectionsState = ref.read(connectionsProvider(_selectedTenantId!));
    ref.read(screenContextProvider.notifier).setContext(
      ScreenContext(
        screenType: ScreenType.connections,
        tenantId: _selectedTenantId!,
        focusData: {
          'connection_count': connectionsState.connections.length,
          'has_filters': _filterAutoBlocked || _filterNearThreshold || _filterHighBotActivity,
        },
      ),
    );
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      // Near bottom - load more
      if (_selectedTenantId != null) {
        ref.read(connectionsProvider(_selectedTenantId!).notifier).loadMore();
      }
    }
  }

  void _startAutoRefresh() {
    if (_selectedTenantId != null) {
      ref
          .read(connectionsProvider(_selectedTenantId!).notifier)
          .startAutoRefresh(interval: const Duration(seconds: 3));
    }
  }

  void _stopAutoRefresh() {
    if (_selectedTenantId != null) {
      ref.read(connectionsProvider(_selectedTenantId!).notifier).stopAutoRefresh();
    }
  }

  void _loadConnections() {
    if (_selectedTenantId != null) {
      ref.read(connectionsProvider(_selectedTenantId!).notifier).loadConnections();
    }
  }

  /// Load trust profile for an IP address
  Future<void> _loadTrustProfile(String ip) async {
    if (_selectedTenantId == null) return;

    setState(() {
      _trustLookupIp = ip;
      _trustLookupLoading = true;
      _trustLookupError = null;
      _trustLookupResult = null;
    });

    try {
      final encodedIp = Uri.encodeComponent(ip);
      final apiClient = ref.read(apiClientProvider);
      final data = await apiClient.get('/api/tenants/$_selectedTenantId/trust/lookup/$encodedIp');
      final result = TrustLookupResult.fromJson(data);

      if (mounted && _trustLookupIp == ip) {
        setState(() {
          _trustLookupResult = result;
          _trustLookupLoading = false;
        });
      }
    } catch (e) {
      if (mounted && _trustLookupIp == ip) {
        setState(() {
          _trustLookupError = e.toString();
          _trustLookupLoading = false;
        });
      }
    }
  }

  /// Clear trust lookup state
  void _clearTrustLookup() {
    setState(() {
      _trustLookupIp = null;
      _trustLookupResult = null;
      _trustLookupLoading = false;
      _trustLookupError = null;
    });
  }

  /// Reset IP trust profile to Unknown
  Future<void> _resetTrustProfile(String ip) async {
    if (_selectedTenantId == null) return;

    try {
      final encodedIp = Uri.encodeComponent(ip);
      final apiClient = ref.read(apiClientProvider);
      await apiClient.post('/api/tenants/$_selectedTenantId/trust/reset/$encodedIp', {});
      // Reload the trust profile
      await _loadTrustProfile(ip);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to reset trust profile: $e')),
        );
      }
    }
  }

  /// Set IP trust level
  Future<void> _setTrustLevel(String ip, int level) async {
    if (_selectedTenantId == null) return;

    try {
      final encodedIp = Uri.encodeComponent(ip);
      final apiClient = ref.read(apiClientProvider);
      await apiClient.post('/api/tenants/$_selectedTenantId/trust/set-level/$encodedIp', {
        'level': level,
      });
      // Reload the trust profile
      await _loadTrustProfile(ip);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to set trust level: $e')),
        );
      }
    }
  }

  /// Filter and sort connections based on current filter and sort state
  List<ConnectionProfile> _getSortedConnections(ConnectionsState state) {
    final threshold = state.autoBlockThreshold;
    final crsThreshold = state.crsAutoBlockThreshold;

    // Apply filters first
    var filtered = state.connections.where((conn) {
      // If any filter is active, connection must match at least one active filter
      if (_filterAutoBlocked || _filterNearThreshold || _filterHighBotActivity ||
          _filterCrsAutoBlocked || _filterCrsNearThreshold ||
          _filterDosBlocked || _filterDosThrottled) {
        bool matchesAnyFilter = false;

        if (_filterAutoBlocked && conn.autoBlocked) {
          matchesAnyFilter = true;
        }
        if (_filterNearThreshold &&
            threshold > 0 &&
            conn.botBlockCount >= threshold * 0.75 &&
            !conn.autoBlocked) {
          matchesAnyFilter = true;
        }
        if (_filterHighBotActivity && conn.botBlockCount > 10) {
          matchesAnyFilter = true;
        }
        if (_filterCrsAutoBlocked && conn.crsAutoBlocked) {
          matchesAnyFilter = true;
        }
        if (_filterCrsNearThreshold &&
            crsThreshold > 0 &&
            conn.crsBlockCount >= crsThreshold * 0.75 &&
            !conn.crsAutoBlocked) {
          matchesAnyFilter = true;
        }
        if (_filterDosBlocked && conn.isDosBlocked) {
          matchesAnyFilter = true;
        }
        if (_filterDosThrottled && conn.dosBlockCount > 0 && !conn.isDosBlocked) {
          matchesAnyFilter = true;
        }

        if (!matchesAnyFilter) return false;
      }
      return true;
    }).toList();

    // Then sort
    filtered.sort((a, b) {
      int compare;
      switch (_sortColumn) {
        case 'ip':
          compare = a.ip.compareTo(b.ip);
        case 'requests':
          compare = a.requests.compareTo(b.requests);
        case 'errors':
          compare = a.totalErrors.compareTo(b.totalErrors);
        case 'errorRate':
          compare = a.errorRate.compareTo(b.errorRate);
        case 'userAgent':
          compare =
              a.userAgent.toLowerCase().compareTo(b.userAgent.toLowerCase());
        case 'botStatus':
          compare = _botSortOrder(a).compareTo(_botSortOrder(b));
        case 'ratePerMin':
          compare = a.requestsPerMinute.compareTo(b.requestsPerMinute);
        case 'botBlocks':
          compare = a.botBlockCount.compareTo(b.botBlockCount);
        default:
          compare = 0;
      }
      return _sortAscending ? compare : -compare;
    });

    return filtered;
  }

  /// Returns sort priority for bot status: KNOWN BOT (3) > LIKELY BOT (2) > SUS (1) > OK (0)
  int _botSortOrder(ConnectionProfile conn) {
    if (conn.isKnownBot) return 3;
    if (conn.isLikelyBot) return 2;
    if (conn.isSuspiciousBehavior || conn.isSuspiciousUA) return 1;
    return 0;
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
                        // Stop old tenant's auto-refresh
                        _stopAutoRefresh();

                        setState(() {
                          _selectedTenantId = value;
                          _expandedIndex = null;
                          // Reset sort to default when tenant changes
                          _sortColumn = 'recent';
                          _sortAscending = false;
                        });
                        if (value != null) {
                          _loadConnections();
                          _startAutoRefresh();
                          _updateScreenContext();
                        }
                      },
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
          value: 'recent',
          label: Text('Recent'),
          icon: Icon(Icons.schedule, size: 16),
        ),
        ButtonSegment(
          value: 'requests',
          label: Text('Requests'),
        ),
        ButtonSegment(
          value: 'errors',
          label: Text('Errors'),
        ),
      ],
      selected: {state.sortBy},
      onSelectionChanged: (selected) {
        ref
            .read(connectionsProvider(_selectedTenantId!).notifier)
            .setSortBy(selected.first);
        // Sync client-side sort with server sort
        setState(() {
          _sortColumn = selected.first;
          _sortAscending = false; // Top N always descending
        });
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
          // Filter chips row
          _buildFilterChips(state, isDark),
          const Divider(height: 1),
          // Table with expansion support
          Expanded(
            child: _buildConnectionsList(state, isDark),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChips(ConnectionsState state, bool isDark) {
    final threshold = state.autoBlockThreshold;
    final crsThreshold = state.crsAutoBlockThreshold;
    final hasActiveFilters = _filterAutoBlocked || _filterNearThreshold || _filterHighBotActivity ||
        _filterCrsAutoBlocked || _filterCrsNearThreshold ||
        _filterDosBlocked || _filterDosThrottled;

    // Count matching IPs for each filter
    int autoBlockedCount = 0;
    int nearThresholdCount = 0;
    int highBotActivityCount = 0;
    int crsAutoBlockedCount = 0;
    int crsNearThresholdCount = 0;
    int dosBlockedCount = 0;
    int dosThrottledCount = 0;

    for (final conn in state.connections) {
      if (conn.autoBlocked) autoBlockedCount++;
      if (threshold > 0 && conn.botBlockCount >= threshold * 0.75 && !conn.autoBlocked) {
        nearThresholdCount++;
      }
      if (conn.botBlockCount > 10) highBotActivityCount++;
      if (conn.crsAutoBlocked) crsAutoBlockedCount++;
      if (crsThreshold > 0 && conn.crsBlockCount >= crsThreshold * 0.75 && !conn.crsAutoBlocked) {
        crsNearThresholdCount++;
      }
      if (conn.isDosBlocked) dosBlockedCount++;
      if (conn.dosBlockCount > 0 && !conn.isDosBlocked) dosThrottledCount++;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'Filter:',
            style: TextStyle(
              fontSize: 12,
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
          ),
          FilterChip(
            label: Text('Bot Auto-Blocked ($autoBlockedCount)'),
            selected: _filterAutoBlocked,
            onSelected: (value) => setState(() => _filterAutoBlocked = value),
            selectedColor: Colors.deepOrange.withAlpha(60),
            checkmarkColor: Colors.deepOrange,
            avatar: _filterAutoBlocked
                ? null
                : Icon(Icons.auto_fix_high, size: 16, color: Colors.deepOrange.withAlpha(150)),
          ),
          FilterChip(
            label: Text('Bot Near Threshold ($nearThresholdCount)'),
            selected: _filterNearThreshold,
            onSelected: (value) => setState(() => _filterNearThreshold = value),
            selectedColor: Colors.orange.withAlpha(60),
            checkmarkColor: Colors.orange,
            avatar: _filterNearThreshold
                ? null
                : Icon(Icons.warning_amber, size: 16, color: Colors.orange.withAlpha(150)),
          ),
          FilterChip(
            label: Text('High Bot Activity ($highBotActivityCount)'),
            selected: _filterHighBotActivity,
            onSelected: (value) => setState(() => _filterHighBotActivity = value),
            selectedColor: Colors.purple.withAlpha(60),
            checkmarkColor: Colors.purple,
            avatar: _filterHighBotActivity
                ? null
                : Icon(Icons.security, size: 16, color: Colors.purple.withAlpha(150)),
          ),
          FilterChip(
            label: Text('CRS Auto-Blocked ($crsAutoBlockedCount)'),
            selected: _filterCrsAutoBlocked,
            onSelected: (value) => setState(() => _filterCrsAutoBlocked = value),
            selectedColor: Colors.red.withAlpha(60),
            checkmarkColor: Colors.red,
            avatar: _filterCrsAutoBlocked
                ? null
                : Icon(Icons.shield, size: 16, color: Colors.red.withAlpha(150)),
          ),
          FilterChip(
            label: Text('CRS Near Threshold ($crsNearThresholdCount)'),
            selected: _filterCrsNearThreshold,
            onSelected: (value) => setState(() => _filterCrsNearThreshold = value),
            selectedColor: Colors.orange.withAlpha(60),
            checkmarkColor: Colors.orange,
            avatar: _filterCrsNearThreshold
                ? null
                : Icon(Icons.warning, size: 16, color: Colors.orange.withAlpha(150)),
          ),
          FilterChip(
            label: Text('DoS Blocked ($dosBlockedCount)'),
            selected: _filterDosBlocked,
            onSelected: (value) => setState(() => _filterDosBlocked = value),
            selectedColor: Colors.red.shade900.withAlpha(60),
            checkmarkColor: Colors.red.shade900,
            avatar: _filterDosBlocked
                ? null
                : Icon(Icons.flash_off, size: 16, color: Colors.red.shade900.withAlpha(150)),
          ),
          FilterChip(
            label: Text('DoS Throttled ($dosThrottledCount)'),
            selected: _filterDosThrottled,
            onSelected: (value) => setState(() => _filterDosThrottled = value),
            selectedColor: Colors.amber.withAlpha(60),
            checkmarkColor: Colors.amber.shade800,
            avatar: _filterDosThrottled
                ? null
                : Icon(Icons.speed, size: 16, color: Colors.amber.shade800.withAlpha(150)),
          ),
          if (hasActiveFilters)
            TextButton.icon(
              onPressed: () => setState(() {
                _filterAutoBlocked = false;
                _filterNearThreshold = false;
                _filterHighBotActivity = false;
                _filterCrsAutoBlocked = false;
                _filterCrsNearThreshold = false;
                _filterDosBlocked = false;
                _filterDosThrottled = false;
              }),
              icon: const Icon(Icons.clear, size: 16),
              label: const Text('Clear filters'),
              style: TextButton.styleFrom(
                foregroundColor: isDark ? Colors.white70 : Colors.black54,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildConnectionsList(ConnectionsState state, bool isDark) {
    // Watch permanent blocks provider for this tenant
    final permanentBlocksAsync =
        ref.watch(permanentBlocksProvider(_selectedTenantId!));

    // Build a Set of permanently blocked IPs for O(1) lookup
    final permanentlyBlockedIps = permanentBlocksAsync.when(
      data: (blocks) => blocks.map((b) => b.ip).toSet(),
      loading: () => <String>{},
      error: (_, __) => <String>{},
    );

    // Also get the full list for finding metadata when needed
    final permanentBlocks = permanentBlocksAsync.valueOrNull ?? [];

    // Note: Bot block counts are now included directly in ConnectionProfile
    // from the API, so we don't need a separate provider lookup

    // Apply client-side sorting
    final sortedConnections = _getSortedConnections(state);

    // Calculate itemCount: header + connections + optional loading indicator
    final hasLoadingIndicator = state.hasMore || state.isLoadingMore;
    final itemCount = sortedConnections.length + 1 + (hasLoadingIndicator ? 1 : 0);

    return ListView.builder(
      controller: _scrollController,
      itemCount: itemCount,
      itemBuilder: (context, index) {
        // Header row
        if (index == 0) {
          return _buildTableHeader(isDark);
        }

        // Loading indicator at the bottom
        if (index == sortedConnections.length + 1) {
          return _buildLoadingMore(state.isLoadingMore, isDark);
        }

        final connIndex = index - 1;
        final conn = sortedConnections[connIndex];
        final isExpanded = _expandedIndex == connIndex;
        final isPermanentlyBlocked = permanentlyBlockedIps.contains(conn.ip);
        // Use conn.botBlockCount directly - API now returns this for all IPs
        // including bot-blocked-only IPs that have no regular requests
        final botBlockCount = conn.botBlockCount;

        // Find the permanent block metadata if this IP is permanently blocked
        final permanentBlock = isPermanentlyBlocked
            ? permanentBlocks.firstWhere((b) => b.ip == conn.ip)
            : null;

        // Use ValueKey for stable widget identity during silent refresh
        return Column(
          key: ValueKey(conn.ip),
          children: [
            _buildTableRow(
                conn, connIndex, isExpanded, isDark, isPermanentlyBlocked, botBlockCount),
            if (isExpanded)
              _buildExpandedDetails(
                  conn, isDark, isPermanentlyBlocked, permanentBlock, botBlockCount),
          ],
        );
      },
    );
  }

  Widget _buildLoadingMore(bool isLoading, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16),
      alignment: Alignment.center,
      child: isLoading
          ? SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
            )
          : Text(
              'Scroll for more',
              style: TextStyle(
                fontSize: 12,
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
            ),
    );
  }

  Widget _buildSortableHeader(
    String label,
    String column,
    bool isDark, {
    TextAlign align = TextAlign.left,
  }) {
    final isActive = _sortColumn == column;
    final headerColor = isDark ? Colors.white70 : Colors.black87;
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
            _sortAscending = (column == 'ip' || column == 'userAgent');
          }
          // Collapse any expanded row when sort changes
          _expandedIndex = null;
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
              fontWeight: FontWeight.bold,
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

  Widget _buildTableHeader(bool isDark) {
    final headerStyle = TextStyle(
      fontWeight: FontWeight.bold,
      fontSize: 12,
      color: isDark ? Colors.white70 : Colors.black87,
    );

    return Container(
      color: isDark ? Colors.grey[850] : Colors.grey[100],
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          // # column (not sortable)
          SizedBox(width: 40, child: Text('#', style: headerStyle)),
          // IP Address (sortable)
          Expanded(
            flex: 2,
            child: _buildSortableHeader('IP Address', 'ip', isDark),
          ),
          const SizedBox(width: 12),
          // Requests (sortable)
          SizedBox(
            width: 90,
            child: _buildSortableHeader('Requests', 'requests', isDark,
                align: TextAlign.right),
          ),
          const SizedBox(width: 12),
          // Errors (sortable)
          SizedBox(
            width: 75,
            child: _buildSortableHeader('Errors', 'errors', isDark,
                align: TextAlign.right),
          ),
          const SizedBox(width: 12),
          // Error % (sortable)
          SizedBox(
            width: 80,
            child: _buildSortableHeader('Error %', 'errorRate', isDark,
                align: TextAlign.right),
          ),
          const SizedBox(width: 16),
          // User-Agent (sortable)
          Expanded(
            flex: 3,
            child: _buildSortableHeader('User-Agent', 'userAgent', isDark),
          ),
          const SizedBox(width: 12),
          // Bot? (sortable)
          SizedBox(
            width: 85,
            child: _buildSortableHeader('Bot?', 'botStatus', isDark,
                align: TextAlign.center),
          ),
          const SizedBox(width: 12),
          // Rate/min (sortable)
          SizedBox(
            width: 85,
            child: _buildSortableHeader('Rate/min', 'ratePerMin', isDark,
                align: TextAlign.right),
          ),
          const SizedBox(width: 12),
          // Bot Blocks (sortable)
          SizedBox(
            width: 80,
            child: _buildSortableHeader('Bot Blks', 'botBlocks', isDark,
                align: TextAlign.right),
          ),
          const SizedBox(width: 12),
          // Actions (not sortable)
          const SizedBox(width: 165),
        ],
      ),
    );
  }

  Widget _buildTableRow(ConnectionProfile conn, int index, bool isExpanded, bool isDark, bool isPermanentlyBlocked, int botBlockCount) {
    Color? rowColor;
    if (isPermanentlyBlocked) {
      // Permanent block takes priority - red tint
      rowColor = isDark ? Colors.red.withAlpha(50) : Colors.red.withAlpha(30);
    } else if (conn.isWhitelisted) {
      // Whitelisted IP - green tint
      rowColor = isDark ? Colors.green.withAlpha(40) : Colors.green.withAlpha(25);
    } else if (conn.autoBlocked) {
      // Auto-blocked by bot protection threshold - orange/red tint
      rowColor = isDark ? Colors.deepOrange.withAlpha(45) : Colors.deepOrange.withAlpha(25);
    } else if (conn.botBlockedOnly) {
      // Bot-blocked-only IP (no regular requests, only bot blocks) - deeper purple
      rowColor = isDark ? Colors.purple.withAlpha(55) : Colors.purple.withAlpha(35);
    } else if (botBlockCount > 0) {
      // Bot protection blocked (but also has regular requests) - purple tint
      rowColor = isDark ? Colors.purple.withAlpha(40) : Colors.purple.withAlpha(25);
    } else if (conn.isBlocked) {
      // Session block - orange tint
      rowColor = isDark ? Colors.orange.withAlpha(40) : Colors.orange.withAlpha(25);
    } else if (isExpanded) {
      rowColor = isDark ? Colors.blue.withAlpha(30) : Colors.blue.withAlpha(20);
    } else if (conn.isLikelyBot) {
      rowColor = isDark ? Colors.red.withAlpha(20) : Colors.red.withAlpha(10);
    }

    return Container(
      color: rowColor,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          SizedBox(width: 40, child: Text('${index + 1}')),
          Expanded(
            flex: 2,
            child: SelectableText(
              conn.ip,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 90,
            child: Text(formatNumber(conn.requests), textAlign: TextAlign.right),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 75,
            child: Text(
              formatNumber(conn.totalErrors),
              textAlign: TextAlign.right,
              style: TextStyle(color: conn.totalErrors > 0 ? Colors.red[400] : null),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 80,
            child: Text(
              '${conn.errorRate.toStringAsFixed(1)}%',
              textAlign: TextAlign.right,
              style: TextStyle(
                color: conn.errorRate > 10 ? Colors.red[400] : null,
                fontWeight: conn.errorRate > 10 ? FontWeight.bold : null,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            flex: 3,
            child: Tooltip(
              message: conn.userAgent,
              child: Text(
                _truncateUA(conn.userAgent),
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(width: 85, child: Center(child: _buildBotIndicator(conn, isDark))),
          const SizedBox(width: 12),
          SizedBox(
            width: 85,
            child: Text(conn.requestsPerMinute.toStringAsFixed(1), textAlign: TextAlign.right),
          ),
          const SizedBox(width: 12),
          // Bot Blocks column
          SizedBox(
            width: 80,
            child: _buildBotBlocksCell(conn, isDark),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 165,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                // Whitelist icon (shield check)
                IconButton(
                  icon: Icon(
                    conn.isWhitelisted ? Icons.verified_user : Icons.verified_user_outlined,
                    size: 18,
                    color: conn.isWhitelisted ? Colors.green : Colors.grey,
                  ),
                  onPressed: () => conn.isWhitelisted
                      ? _confirmRemoveWhitelist(conn)
                      : _confirmWhitelistIp(conn),
                  tooltip: conn.isWhitelisted ? 'Remove from Whitelist' : 'Add to Whitelist',
                ),
                // Session block icon (timer)
                IconButton(
                  icon: Icon(
                    conn.isBlocked ? Icons.timer_off : Icons.timer_outlined,
                    size: 18,
                    color: conn.isBlocked ? Colors.orange : Colors.grey,
                  ),
                  onPressed: () => conn.isBlocked
                      ? _confirmUnblock(conn)
                      : _confirmBlock(conn),
                  tooltip: conn.isBlocked ? 'Remove Session Block' : 'Session Block (1hr)',
                ),
                // Permanent block icon (lock)
                IconButton(
                  icon: Icon(
                    isPermanentlyBlocked ? Icons.lock : Icons.lock_outline,
                    size: 18,
                    color: isPermanentlyBlocked ? AppTheme.error : Colors.grey,
                  ),
                  onPressed: () => isPermanentlyBlocked
                      ? _confirmRemovePermanentBlock(conn)
                      : _confirmPermanentBlock(conn),
                  tooltip: isPermanentlyBlocked ? 'Remove Permanent Block' : 'Permanent Block',
                ),
                // Expand button
                IconButton(
                  icon: Icon(isExpanded ? Icons.expand_less : Icons.expand_more),
                  onPressed: () {
                    if (isExpanded) {
                      setState(() {
                        _expandedIndex = null;
                      });
                      _clearTrustLookup();
                    } else {
                      setState(() {
                        _expandedIndex = index;
                      });
                      // Trigger trust lookup when expanding (async, outside setState)
                      _loadTrustProfile(conn.ip);
                    }
                  },
                  tooltip: isExpanded ? 'Collapse' : 'Expand details',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _truncateUA(String ua) {
    if (ua.length <= 50) return ua;
    return '${ua.substring(0, 47)}...';
  }

  Future<void> _confirmBlock(ConnectionProfile conn) async {
    final suggestedReason = _computeSuggestedReason(conn);

    final result = await showDialog<String?>(
      context: context,
      builder: (context) => _BlockDialog(
        ip: conn.ip,
        suggestedReason: suggestedReason,
      ),
    );

    if (result != null && _selectedTenantId != null) {
      final success = await ref
          .read(connectionsProvider(_selectedTenantId!).notifier)
          .blockIp(conn.ip, reason: result);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(success ? 'IP blocked: ${conn.ip}' : 'Failed to block IP'),
            backgroundColor: success ? Colors.green : Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _confirmUnblock(ConnectionProfile conn) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.lock_open, color: Colors.green),
            SizedBox(width: 8),
            Text('Unblock IP'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Are you sure you want to unblock ${conn.ip}?'),
            if (conn.blockReason != null) ...[
              const SizedBox(height: 8),
              Text(
                'Block reason: ${conn.blockReason}',
                style: TextStyle(color: Colors.grey[600], fontSize: 12),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.green),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Unblock'),
          ),
        ],
      ),
    );

    if (confirmed == true && _selectedTenantId != null) {
      final success = await ref
          .read(connectionsProvider(_selectedTenantId!).notifier)
          .unblockIp(conn.ip);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(success ? 'IP unblocked: ${conn.ip}' : 'Failed to unblock IP'),
            backgroundColor: success ? Colors.green : Colors.red,
          ),
        );
      }
    }
  }

  String _computeSuggestedReason(ConnectionProfile conn) {
    if (conn.isKnownBot) {
      return 'Known bot User-Agent detected';
    } else if (!conn.hasAcceptLanguage) {
      return 'Missing Accept-Language header (bot indicator)';
    } else if (conn.burstDetected) {
      return 'Burst traffic detected (>10 req/sec)';
    } else if (conn.errorRate > 10) {
      return 'High error rate (${conn.errorRate.toStringAsFixed(1)}%)';
    }
    return 'Blocked from connections screen';
  }

  Future<void> _confirmPermanentBlock(ConnectionProfile conn) async {
    final suggestedReason = _computeSuggestedReason(conn);

    final result = await showDialog<String?>(
      context: context,
      builder: (context) => _PermanentBlockDialog(
        ip: conn.ip,
        suggestedReason: suggestedReason,
      ),
    );

    if (result != null && _selectedTenantId != null) {
      try {
        final apiClient = ref.read(apiClientProvider);
        await apiClient.addPermanentBlock(_selectedTenantId!, conn.ip, reason: result);
        ref.invalidate(permanentBlocksProvider(_selectedTenantId!));

        if (mounted) {
          ScaffoldMessenger.of(context)
            ..clearSnackBars()
            ..showSnackBar(
              SnackBar(
                content: Text('Permanently blocked: ${conn.ip}'),
                duration: const Duration(seconds: 4),
                action: SnackBarAction(
                  label: 'View Rules',
                  onPressed: () => context.go('/blocks'),
                ),
              ),
            );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to block IP: $e'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    }
  }

  Future<void> _confirmRemovePermanentBlock(ConnectionProfile conn) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.lock_open, color: Colors.green),
            SizedBox(width: 8),
            Text('Remove Permanent Block'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Are you sure you want to remove the permanent block for ${conn.ip}?'),
            const SizedBox(height: 8),
            Text(
              'This IP will be able to access your services again.',
              style: TextStyle(color: Colors.grey[600], fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.green),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove Block'),
          ),
        ],
      ),
    );

    if (confirmed == true && _selectedTenantId != null) {
      try {
        final apiClient = ref.read(apiClientProvider);
        await apiClient.removePermanentBlock(_selectedTenantId!, conn.ip);
        ref.invalidate(permanentBlocksProvider(_selectedTenantId!));

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Permanent block removed: ${conn.ip}'),
              backgroundColor: Colors.green,
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to remove block: $e'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    }
  }

  Widget _buildBotIndicator(ConnectionProfile conn, bool isDark) {
    // Whitelisted IP - takes priority over other indicators
    if (conn.isWhitelisted) {
      return Tooltip(
        message: 'IP is whitelisted (bypasses ALL blocking)',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.green,
            borderRadius: BorderRadius.circular(4),
          ),
          child: const Text(
            'TRUSTED',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 10,
            ),
          ),
        ),
      );
    }

    // DoS blocked IP - shows prominently
    if (conn.isDosBlocked) {
      return Tooltip(
        message: 'Blocked by DoS protection: ${conn.dosBlockReason ?? "Rate limit exceeded"}',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.red.shade900,
            borderRadius: BorderRadius.circular(4),
          ),
          child: const Text(
            'DoS',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 10,
            ),
          ),
        ),
      );
    }

    // DoS throttled IP (has DoS blocks but not currently blocked)
    if (conn.dosBlockCount > 0) {
      return Tooltip(
        message: 'Rate limited (${conn.dosBlockCount} blocks, penalty level ${conn.dosPenaltyLevel})',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.amber.shade800,
            borderRadius: BorderRadius.circular(4),
          ),
          child: const Text(
            'RATE',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 10,
            ),
          ),
        ),
      );
    }

    // Bot-blocked-only IP (no regular requests, all requests were blocked by bot protection)
    if (conn.botBlockedOnly) {
      return Tooltip(
        message: 'Bot-blocked only (${conn.botBlockCount} blocked, no successful requests)',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.deepPurple,
            borderRadius: BorderRadius.circular(4),
          ),
          child: const Text(
            'BLOCKED',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 10,
            ),
          ),
        ),
      );
    }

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

  Widget _buildBotBlocksCell(ConnectionProfile conn, bool isDark) {
    final state = ref.watch(connectionsProvider(_selectedTenantId!));
    final threshold = state.autoBlockThreshold;
    final count = conn.botBlockCount;
    final isWarnMode = state.isWarnMode;
    final wouldBeBlocked = isWarnMode && threshold > 0 && count >= threshold && !conn.autoBlocked;

    if (count == 0) {
      return Text(
        '-',
        textAlign: TextAlign.right,
        style: TextStyle(color: isDark ? Colors.white38 : Colors.black38),
      );
    }

    // Determine color based on threshold proximity and mode
    Color textColor;
    Color? bgColor;
    IconData? icon;

    if (conn.autoBlocked) {
      // Auto-blocked - red
      textColor = Colors.red;
      bgColor = Colors.red.withAlpha(isDark ? 40 : 25);
      icon = Icons.auto_fix_high;
    } else if (wouldBeBlocked) {
      // Would be blocked (warn mode) - amber/yellow
      textColor = Colors.amber;
      bgColor = Colors.amber.withAlpha(isDark ? 40 : 25);
      icon = Icons.warning_amber;
    } else if (threshold > 0 && count >= threshold) {
      // At or above threshold (but not blocked - maybe whitelist or mode changed)
      textColor = Colors.red;
      bgColor = Colors.red.withAlpha(isDark ? 30 : 20);
    } else if (threshold > 0 && count >= threshold * 0.75) {
      // Approaching threshold (75%+)
      textColor = Colors.orange;
      bgColor = Colors.orange.withAlpha(isDark ? 30 : 20);
    } else {
      textColor = Colors.purple;
    }

    return Container(
      padding: bgColor != null
          ? const EdgeInsets.symmetric(horizontal: 6, vertical: 2)
          : null,
      decoration: bgColor != null
          ? BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(4),
            )
          : null,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Icon(icon, size: 12, color: textColor),
            ),
          Text(
            formatNumber(count),
            textAlign: TextAlign.right,
            style: TextStyle(
              color: textColor,
              fontWeight: (conn.autoBlocked || wouldBeBlocked) ? FontWeight.bold : null,
            ),
          ),
        ],
      ),
    );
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

  // ===== EXPANDED DETAILS PANEL =====

  Widget _buildExpandedDetails(ConnectionProfile profile, bool isDark, bool isPermanentlyBlocked, PermanentBlock? permanentBlock, int botBlockCount) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? Colors.grey[900] : Colors.grey[50],
        border: Border(
          top: BorderSide(color: AppTheme.primary.withAlpha(100)),
          bottom: BorderSide(color: isDark ? Colors.grey[800]! : Colors.grey[300]!),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Trust Profile Card (at the top for visibility)
          _buildTrustProfileSection(profile, isDark),
          const SizedBox(height: 12),

          // Permanent Blocked Card (takes priority)
          if (isPermanentlyBlocked && permanentBlock != null) ...[
            _buildPermanentBlockedCard(profile, permanentBlock, isDark),
            const SizedBox(height: 12),
          ]
          // Session Blocked Card (if session blocked but not permanently)
          else if (profile.isBlocked) ...[
            _buildSessionBlockedCard(profile, isDark),
            const SizedBox(height: 12),
          ],
          // Auto-Block Card (if auto-blocked by threshold)
          if (profile.autoBlocked) ...[
            _buildAutoBlockedCard(profile, isDark),
            const SizedBox(height: 12),
          ]
          // Would-Be-Blocked Card (warn mode - exceeds threshold but not blocked)
          else if (_wouldBeBlocked(profile)) ...[
            _buildWouldBeBlockedCard(profile, isDark),
            const SizedBox(height: 12),
          ]
          // Bot Protection Block Card (if has bot protection blocks but not auto-blocked)
          else if (botBlockCount > 0) ...[
            _buildBotProtectionBlockCard(profile, botBlockCount, isDark),
            const SizedBox(height: 12),
          ],
          // CRS Auto-Block Card (if auto-blocked by CRS threshold)
          if (profile.crsAutoBlocked) ...[
            _buildCrsAutoBlockedCard(profile, isDark),
            const SizedBox(height: 12),
          ]
          // CRS Would-Be-Blocked Card (warn mode - exceeds CRS threshold but not blocked)
          else if (_crsWouldBeBlocked(profile)) ...[
            _buildCrsWouldBeBlockedCard(profile, isDark),
            const SizedBox(height: 12),
          ]
          // CRS/WAF Block Card (if has CRS blocks but not auto-blocked)
          else if (profile.crsBlockCount > 0) ...[
            _buildCrsBlockCard(profile, isDark),
            const SizedBox(height: 12),
          ],
          // DoS Blocked Card (if blocked by DoS protection)
          if (profile.isDosBlocked) ...[
            _buildDosBlockedCard(profile, isDark),
            const SizedBox(height: 12),
          ]
          // DoS Rate Limited Card (if has DoS blocks but not currently blocked)
          else if (profile.dosBlockCount > 0) ...[
            _buildDosRateLimitedCard(profile, isDark),
            const SizedBox(height: 12),
          ],
          // Bot Detection Summary (full width, prominent)
          _buildBotSummary(profile, isDark, isPermanentlyBlocked),
          const SizedBox(height: 16),

          // Row 1: Timeline, Request Patterns, Traffic Breakdown
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _buildTimelineCard(profile, isDark)),
                const SizedBox(width: 12),
                Expanded(child: _buildRequestPatternsCard(profile, isDark)),
                const SizedBox(width: 12),
                Expanded(child: _buildTrafficBreakdownCard(profile, isDark)),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Row 2: Header Fingerprint, User-Agent Analysis
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _buildHeaderFingerprintCard(profile, isDark)),
                const SizedBox(width: 12),
                Expanded(child: _buildUserAgentCard(profile, isDark)),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Row 3: Top Routes, Top Parameters
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _buildTopRoutesCard(profile, isDark)),
                const SizedBox(width: 12),
                Expanded(child: _buildTopParamsCard(profile, isDark)),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Row 4: Headers Seen, Crawler Signals
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 2, child: _buildHeadersSeenCard(profile, isDark)),
                const SizedBox(width: 12),
                Expanded(child: _buildCrawlerSignalsCard(profile, isDark)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTrustProfileSection(ConnectionProfile profile, bool isDark) {
    final authState = ref.watch(authProvider);
    final isSuperAdmin = authState.isSuperAdmin;

    return ConnectionTrustCard(
      ip: profile.ip,
      trustProfile: _trustLookupIp == profile.ip ? _trustLookupResult : null,
      isLoading: _trustLookupIp == profile.ip && _trustLookupLoading,
      isSuperAdmin: isSuperAdmin,
      error: _trustLookupIp == profile.ip ? _trustLookupError : null,
      onReset: isSuperAdmin ? () => _resetTrustProfile(profile.ip) : null,
      onPromote: isSuperAdmin ? () => _setTrustLevel(profile.ip, 2) : null, // Promote to Trusted
      onDemote: isSuperAdmin ? () => _setTrustLevel(profile.ip, 3) : null, // Demote to Suspect
      onBlock: () => _confirmPermanentBlock(profile),
      onSetLevel: isSuperAdmin ? (level) => _setTrustLevel(profile.ip, level) : null,
    );
  }

  Widget _buildSessionBlockedCard(ConnectionProfile profile, bool isDark) {
    return Card(
      color: Colors.orange.withAlpha(isDark ? 40 : 25),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const Icon(Icons.timer_off, color: Colors.orange, size: 32),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'SESSION BLOCKED',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.orange,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'This block expires after 1 hour of inactivity.',
                    style: TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 4),
                  Text('Reason: ${profile.blockReason ?? "Not specified"}'),
                  if (profile.blockedAt != null)
                    Text(
                      'Blocked: ${_formatDateTime(profile.blockedAt!)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.white60 : Colors.black54,
                      ),
                    ),
                ],
              ),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.timer),
              label: const Text('Unblock'),
              style: FilledButton.styleFrom(backgroundColor: Colors.green),
              onPressed: () => _confirmUnblock(profile),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPermanentBlockedCard(ConnectionProfile profile, PermanentBlock permanentBlock, bool isDark) {
    final blockedAt = DateTime.fromMillisecondsSinceEpoch(permanentBlock.blockedAt * 1000);

    return Card(
      color: Colors.red.withAlpha(isDark ? 50 : 30),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const Icon(Icons.lock, color: Colors.red, size: 32),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'PERMANENTLY BLOCKED',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.red,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text('Reason: ${permanentBlock.reasonText}'),
                  Text(
                    'Blocked: ${_formatDateTime(blockedAt)} by ${permanentBlock.blockedBy}',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? Colors.white60 : Colors.black54,
                    ),
                  ),
                  if (permanentBlock.requestsBlocked > 0)
                    Text(
                      'Requests blocked: ${formatNumber(permanentBlock.requestsBlocked)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.white60 : Colors.black54,
                      ),
                    ),
                ],
              ),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.lock_open),
              label: const Text('Unblock'),
              style: FilledButton.styleFrom(backgroundColor: Colors.green),
              onPressed: () => _confirmRemovePermanentBlock(profile),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBotProtectionBlockCard(ConnectionProfile profile, int blockCount, bool isDark) {
    return Card(
      color: Colors.purple.withAlpha(isDark ? 40 : 25),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const Icon(Icons.security, color: Colors.purple, size: 32),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'BOT PROTECTION BLOCKED',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.purple,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'This IP has been blocked by automated bot protection rules.',
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark ? Colors.white70 : Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Requests blocked: ${formatNumber(blockCount)}',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? Colors.white60 : Colors.black54,
                    ),
                  ),
                ],
              ),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.shield, size: 18),
              label: const Text('View Rules'),
              style: OutlinedButton.styleFrom(foregroundColor: Colors.purple),
              onPressed: () => context.go('/bot-protection'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCrsBlockCard(ConnectionProfile profile, bool isDark) {
    final categoryLabel = profile.lastCrsCategory != null
        ? _getCrsCategoryLabel(profile.lastCrsCategory!)
        : 'WAF Rule';

    return Card(
      color: Colors.orange.withAlpha(isDark ? 40 : 25),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const Icon(Icons.shield, color: Colors.orange, size: 32),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'WAF/CRS BLOCKED',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.orange,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'This IP has triggered OWASP Core Rule Set (WAF) detections.',
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark ? Colors.white70 : Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Text(
                        'Requests blocked: ${formatNumber(profile.crsBlockCount)}',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? Colors.white60 : Colors.black54,
                        ),
                      ),
                      if (profile.lastCrsRule != null) ...[
                        const SizedBox(width: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.orange.withAlpha(50),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            '$categoryLabel (${profile.lastCrsRule})',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Colors.orange,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.shield, size: 18),
              label: const Text('View Rules'),
              style: OutlinedButton.styleFrom(foregroundColor: Colors.orange),
              onPressed: () => context.go('/owasp-rules'),
            ),
          ],
        ),
      ),
    );
  }

  String _getCrsCategoryLabel(String category) {
    switch (category) {
      case 'sqli':
        return 'SQL Injection';
      case 'xss':
        return 'XSS';
      case 'rce':
        return 'RCE';
      case 'lfi':
        return 'LFI';
      case 'rfi':
        return 'RFI';
      case 'php':
        return 'PHP';
      case 'java':
        return 'Java';
      case 'protocol':
        return 'Protocol';
      case 'scanner':
        return 'Scanner';
      case 'session':
        return 'Session';
      default:
        return category.toUpperCase();
    }
  }

  Widget _buildDosBlockedCard(ConnectionProfile profile, bool isDark) {
    // Calculate time remaining if we have expiry info
    String expiryText = '';
    if (profile.dosExpiresAt != null) {
      final now = DateTime.now();
      final diff = profile.dosExpiresAt!.difference(now);
      if (diff.isNegative) {
        expiryText = 'Expired (pending cleanup)';
      } else if (diff.inHours > 0) {
        expiryText = '${diff.inHours}h ${diff.inMinutes % 60}m remaining';
      } else if (diff.inMinutes > 0) {
        expiryText = '${diff.inMinutes}m remaining';
      } else {
        expiryText = 'Less than 1 minute remaining';
      }
    }

    return Card(
      color: Colors.red.shade900.withAlpha(isDark ? 50 : 30),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.flash_off, color: Colors.red.shade300, size: 32),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'DoS BLOCKED',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.red.shade300,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'This IP is blocked by DoS protection for exceeding rate limits.',
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark ? Colors.white70 : Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      Text(
                        'Reason: ${profile.dosBlockReason ?? "Rate limit exceeded"}',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? Colors.white60 : Colors.black54,
                        ),
                      ),
                      if (profile.dosPenaltyLevel > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.red.shade900.withAlpha(100),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'Penalty Level ${profile.dosPenaltyLevel}',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.red.shade300,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      if (expiryText.isNotEmpty)
                        Text(
                          expiryText,
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark ? Colors.white60 : Colors.black54,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.speed, size: 18),
              label: const Text('View DoS'),
              style: OutlinedButton.styleFrom(foregroundColor: Colors.red.shade300),
              onPressed: () => context.go('/dos-protection'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDosRateLimitedCard(ConnectionProfile profile, bool isDark) {
    return Card(
      color: Colors.amber.withAlpha(isDark ? 40 : 25),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.speed, color: Colors.amber.shade800, size: 32),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'RATE LIMITED',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.amber.shade800,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'This IP has triggered DoS rate limits and may be throttled.',
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark ? Colors.white70 : Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      Text(
                        'Rate limit hits: ${formatNumber(profile.dosBlockCount)}',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? Colors.white60 : Colors.black54,
                        ),
                      ),
                      if (profile.dosPenaltyLevel > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.amber.withAlpha(80),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'Penalty Level ${profile.dosPenaltyLevel}',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.amber.shade800,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.speed, size: 18),
              label: const Text('View DoS'),
              style: OutlinedButton.styleFrom(foregroundColor: Colors.amber.shade800),
              onPressed: () => context.go('/dos-protection'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAutoBlockedCard(ConnectionProfile profile, bool isDark) {
    final state = ref.watch(connectionsProvider(_selectedTenantId!));
    final threshold = state.autoBlockThreshold;

    // Calculate time remaining if we have expiry info
    String expiryText = '';
    if (profile.expiresAt != null) {
      final now = DateTime.now();
      final diff = profile.expiresAt!.difference(now);
      if (diff.isNegative) {
        expiryText = 'Expired (pending cleanup)';
      } else if (diff.inHours > 0) {
        expiryText = '${diff.inHours}h ${diff.inMinutes % 60}m remaining';
      } else if (diff.inMinutes > 0) {
        expiryText = '${diff.inMinutes}m remaining';
      } else {
        expiryText = 'Less than 1 minute remaining';
      }
    }

    return Card(
      color: Colors.deepOrange.withAlpha(isDark ? 45 : 30),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const Icon(Icons.auto_fix_high, color: Colors.deepOrange, size: 32),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'AUTO-BLOCKED',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.deepOrange,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'This IP was automatically blocked after exceeding the bot block threshold ($threshold blocks).',
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark ? Colors.white70 : Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Text(
                        'Bot blocks: ${formatNumber(profile.botBlockCount)}',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? Colors.white60 : Colors.black54,
                        ),
                      ),
                      if (expiryText.isNotEmpty) ...[
                        const SizedBox(width: 16),
                        Icon(Icons.timer, size: 14, color: isDark ? Colors.white60 : Colors.black54),
                        const SizedBox(width: 4),
                        Text(
                          expiryText,
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark ? Colors.white60 : Colors.black54,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            Column(
              children: [
                Tooltip(
                  message: 'Add to global whitelist (bypasses ALL blocking)',
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.verified_user_outlined, size: 18),
                    label: const Text('Whitelist IP'),
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.green),
                    onPressed: () => _confirmWhitelistIp(profile),
                  ),
                ),
                const SizedBox(height: 8),
                Tooltip(
                  message: 'Go to Bot Protection settings',
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.settings, size: 18),
                    label: const Text('Auto-Block Settings'),
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.deepOrange),
                    onPressed: () => context.go('/bot-protection'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Check if this IP would be blocked in warn mode
  bool _wouldBeBlocked(ConnectionProfile profile) {
    final state = ref.read(connectionsProvider(_selectedTenantId!));
    final threshold = state.autoBlockThreshold;
    final isWarnMode = state.isWarnMode;
    return isWarnMode && threshold > 0 && profile.botBlockCount >= threshold && !profile.autoBlocked;
  }

  Widget _buildWouldBeBlockedCard(ConnectionProfile profile, bool isDark) {
    final state = ref.watch(connectionsProvider(_selectedTenantId!));
    final threshold = state.autoBlockThreshold;

    return Card(
      color: Colors.amber.withAlpha(isDark ? 45 : 30),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const Icon(Icons.warning_amber, color: Colors.amber, size: 32),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'WOULD BE BLOCKED',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.amber,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'This IP exceeds the bot block threshold ($threshold blocks) and would be blocked if auto-block mode is enabled.',
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark ? Colors.white70 : Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Bot blocks: ${formatNumber(profile.botBlockCount)}',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? Colors.white60 : Colors.black54,
                    ),
                  ),
                ],
              ),
            ),
            Column(
              children: [
                Tooltip(
                  message: 'Add to global whitelist (bypasses ALL blocking)',
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.verified_user_outlined, size: 18),
                    label: const Text('Whitelist IP'),
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.green),
                    onPressed: () => _confirmWhitelistIp(profile),
                  ),
                ),
                const SizedBox(height: 8),
                Tooltip(
                  message: 'Go to Bot Protection settings to enable auto-block mode',
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.settings, size: 18),
                    label: const Text('Auto-Block Settings'),
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.amber),
                    onPressed: () => context.go('/bot-protection'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Check if this IP would be blocked by CRS auto-block in warn mode
  bool _crsWouldBeBlocked(ConnectionProfile profile) {
    final state = ref.read(connectionsProvider(_selectedTenantId!));
    final threshold = state.crsAutoBlockThreshold;
    final isWarnMode = state.isCrsWarnMode;
    return isWarnMode && threshold > 0 && profile.crsBlockCount >= threshold && !profile.crsAutoBlocked;
  }

  Widget _buildCrsAutoBlockedCard(ConnectionProfile profile, bool isDark) {
    final state = ref.watch(connectionsProvider(_selectedTenantId!));
    final threshold = state.crsAutoBlockThreshold;

    // Calculate time remaining if we have expiry info
    String expiryText = '';
    if (profile.expiresAt != null) {
      final now = DateTime.now();
      final diff = profile.expiresAt!.difference(now);
      if (diff.isNegative) {
        expiryText = 'Expired (pending cleanup)';
      } else if (diff.inHours > 0) {
        expiryText = '${diff.inHours}h ${diff.inMinutes % 60}m remaining';
      } else if (diff.inMinutes > 0) {
        expiryText = '${diff.inMinutes}m remaining';
      } else {
        expiryText = 'Less than 1 minute remaining';
      }
    }

    return Card(
      color: Colors.red.withAlpha(isDark ? 45 : 30),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const Icon(Icons.shield, color: Colors.red, size: 32),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'CRS AUTO-BLOCKED',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.red,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'This IP was automatically blocked after exceeding the WAF violation threshold ($threshold blocks).',
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark ? Colors.white70 : Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Text(
                        'WAF blocks: ${formatNumber(profile.crsBlockCount)}',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? Colors.white60 : Colors.black54,
                        ),
                      ),
                      if (expiryText.isNotEmpty) ...[
                        const SizedBox(width: 16),
                        Icon(Icons.timer, size: 14, color: isDark ? Colors.white60 : Colors.black54),
                        const SizedBox(width: 4),
                        Text(
                          expiryText,
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark ? Colors.white60 : Colors.black54,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            Column(
              children: [
                Tooltip(
                  message: 'Add to global whitelist (bypasses ALL blocking)',
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.verified_user_outlined, size: 18),
                    label: const Text('Whitelist IP'),
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.green),
                    onPressed: () => _confirmWhitelistIp(profile),
                  ),
                ),
                const SizedBox(height: 8),
                Tooltip(
                  message: 'Go to OWASP Rules settings',
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.settings, size: 18),
                    label: const Text('Auto-Block Settings'),
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                    onPressed: () => context.go('/owasp-rules'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCrsWouldBeBlockedCard(ConnectionProfile profile, bool isDark) {
    final state = ref.watch(connectionsProvider(_selectedTenantId!));
    final threshold = state.crsAutoBlockThreshold;

    return Card(
      color: Colors.amber.withAlpha(isDark ? 45 : 30),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const Icon(Icons.warning_amber, color: Colors.amber, size: 32),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'CRS WOULD BE BLOCKED',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.amber,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'This IP exceeds the WAF violation threshold ($threshold blocks) and would be blocked if CRS auto-block mode is enabled.',
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark ? Colors.white70 : Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'WAF blocks: ${formatNumber(profile.crsBlockCount)}',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? Colors.white60 : Colors.black54,
                    ),
                  ),
                ],
              ),
            ),
            Column(
              children: [
                Tooltip(
                  message: 'Add to global whitelist (bypasses ALL blocking)',
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.verified_user_outlined, size: 18),
                    label: const Text('Whitelist IP'),
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.green),
                    onPressed: () => _confirmWhitelistIp(profile),
                  ),
                ),
                const SizedBox(height: 8),
                Tooltip(
                  message: 'Go to OWASP Rules settings to enable auto-block mode',
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.settings, size: 18),
                    label: const Text('Auto-Block Settings'),
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.amber),
                    onPressed: () => context.go('/owasp-rules'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmWhitelistIp(ConnectionProfile profile) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.shield_outlined, color: Colors.green),
            SizedBox(width: 8),
            Text('Whitelist IP'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Add ${profile.ip} to the global whitelist?'),
            const SizedBox(height: 8),
            Text(
              'This IP will bypass ALL blocking rules (IP blocks, bot protection, and auto-blocking).',
              style: TextStyle(color: Colors.grey[600], fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.green),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Whitelist'),
          ),
        ],
      ),
    );

    if (confirmed == true && _selectedTenantId != null) {
      try {
        final apiClient = ref.read(apiClientProvider);
        await apiClient.addGlobalWhitelistEntry(
          _selectedTenantId!,
          type: 'ip',
          value: profile.ip,
          note: 'Added from Connections view',
        );

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('${profile.ip} added to global whitelist'),
              backgroundColor: Colors.green,
            ),
          );
          // Refresh connections to reflect whitelist status
          _loadConnections();
          // Also refresh Block Rules whitelist so it shows immediately
          ref.read(globalWhitelistProvider(_selectedTenantId!).notifier).load();
        }
      } catch (e) {
        if (mounted) {
          final errorStr = e.toString();
          // If already exists (409), the UI is stale - refresh to sync
          if (errorStr.contains('409') || errorStr.contains('already exists')) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('IP is already whitelisted'),
                backgroundColor: Colors.green,
              ),
            );
            // Refresh to sync the UI with actual state
            _loadConnections();
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Failed to whitelist IP: $e'),
                backgroundColor: Colors.red,
              ),
            );
          }
        }
      }
    }
  }

  Future<void> _confirmRemoveWhitelist(ConnectionProfile profile) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.remove_circle_outline, color: Colors.orange),
            SizedBox(width: 8),
            Text('Remove from Whitelist'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Remove ${profile.ip} from the global whitelist?'),
            const SizedBox(height: 8),
            Text(
              'This IP will no longer bypass blocking rules.',
              style: TextStyle(color: Colors.grey[600], fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.orange),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (confirmed == true && _selectedTenantId != null) {
      try {
        final apiClient = ref.read(apiClientProvider);
        await apiClient.removeGlobalWhitelistEntry(
          _selectedTenantId!,
          'ip:${profile.ip}',
        );

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('${profile.ip} removed from whitelist'),
              backgroundColor: Colors.orange,
            ),
          );
          // Refresh connections to reflect whitelist status
          _loadConnections();
          // Also refresh Block Rules whitelist so it shows immediately
          ref.read(globalWhitelistProvider(_selectedTenantId!).notifier).load();
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to remove from whitelist: $e'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    }
  }

  String _formatDateTime(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inHours < 1) return '${diff.inMinutes}m ago';
    if (diff.inDays < 1) return '${diff.inHours}h ago';
    return '${dt.month}/${dt.day} ${dt.hour}:${dt.minute.toString().padLeft(2, '0')}';
  }

  Widget _buildBotSummary(ConnectionProfile profile, bool isDark, bool isPermanentlyBlocked) {
    // Compute status and signals
    final negativeSignals = <String>[];
    final positiveSignals = <String>[];

    // Check each signal and add explanation
    if (profile.isKnownBot) {
      negativeSignals.add('User-Agent identifies as bot/crawler (e.g., Googlebot, curl, python-requests)');
    }
    if (!profile.hasAcceptLanguage) {
      negativeSignals.add('Missing Accept-Language header - all browsers send this automatically');
    }
    if (profile.burstDetected) {
      negativeSignals.add('Sent 10+ requests in 1 second - faster than human browsing');
    }
    if (profile.errorRate > 10) {
      negativeSignals.add('High error rate (${profile.errorRate.toStringAsFixed(1)}%) suggests probing or scanning');
    }
    if (!profile.uaConsistent && profile.uniqueUaCount > 1) {
      negativeSignals.add('Used ${profile.uniqueUaCount} different User-Agents - suggests automation or spoofing');
    }
    if (profile.robotsTxtAccessed) {
      negativeSignals.add('Accessed robots.txt - typical crawler behavior');
    }
    if (profile.sitemapAccessed) {
      negativeSignals.add('Accessed sitemap.xml - typical crawler behavior');
    }
    if (profile.unusualHeaders) {
      negativeSignals.add('Sent unusual headers (X-Bot-*, X-Crawler-*, etc.)');
    }
    if (!profile.hasReferer && profile.requests > 100) {
      negativeSignals.add('Made ${profile.requests} requests without Referer header - no navigation trail');
    }
    if (!profile.hasCookie && profile.requests > 50) {
      negativeSignals.add('Made ${profile.requests} requests without cookies - not maintaining session');
    }

    // Check for single route hammering
    if (profile.topRoutes.isNotEmpty && profile.requests > 10) {
      final topRoute = profile.topRoutes.first;
      final topCount = topRoute['count'] as int? ?? 0;
      final percentage = (topCount / profile.requests * 100);
      if (percentage > 90) {
        negativeSignals.add('Hammering single endpoint - ${topRoute['path']} received ${percentage.toStringAsFixed(0)}% of requests');
      }
    }

    // Check for high unique paths (crawler behavior)
    if (profile.uniquePaths > 100) {
      negativeSignals.add('Accessed ${profile.uniquePaths} unique paths - suggests systematic crawling');
    }

    // Positive signals
    if (profile.hasAcceptLanguage) {
      positiveSignals.add('Has Accept-Language header (browsers send this)');
    }
    if (profile.hasCookie) {
      positiveSignals.add('Has Cookie header (maintains session like a browser)');
    }
    if (profile.hasReferer) {
      positiveSignals.add('Has Referer header (following links between pages)');
    }
    if (profile.hasSecFetch) {
      positiveSignals.add('Has Sec-Fetch-* headers (modern browser security features)');
    }
    if (profile.uaConsistent && profile.uniqueUaCount <= 1) {
      positiveSignals.add('User-Agent remained consistent throughout session');
    }
    if (!profile.burstDetected) {
      positiveSignals.add('Request rate is within normal human browsing speed');
    }
    if (profile.errorRate < 5) {
      positiveSignals.add('Low error rate (${profile.errorRate.toStringAsFixed(1)}%) - not probing');
    }

    // Determine overall status
    final String status;
    final Color statusColor;
    final IconData statusIcon;

    if (profile.isKnownBot) {
      status = 'KNOWN BOT';
      statusColor = Colors.red;
      statusIcon = Icons.smart_toy;
    } else if (negativeSignals.length >= 3) {
      status = 'LIKELY BOT';
      statusColor = Colors.orange;
      statusIcon = Icons.psychology_alt;
    } else if (negativeSignals.isNotEmpty) {
      status = 'SUSPICIOUS';
      statusColor = Colors.amber;
      statusIcon = Icons.warning_amber;
    } else {
      status = 'LEGITIMATE';
      statusColor = Colors.green;
      statusIcon = Icons.verified_user;
    }

    return Card(
      color: statusColor.withAlpha(isDark ? 40 : 25),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(statusIcon, color: statusColor, size: 28),
                const SizedBox(width: 12),
                Text(
                  'Bot Detection: $status',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: statusColor,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (negativeSignals.isNotEmpty) ...[
              Text(
                'Why this assessment:',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.white : Colors.black87,
                ),
              ),
              const SizedBox(height: 8),
              ...negativeSignals.map((s) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.warning_amber, size: 16, color: Colors.orange[400]),
                    const SizedBox(width: 8),
                    Expanded(child: Text(s, style: TextStyle(color: isDark ? Colors.white70 : Colors.black87))),
                  ],
                ),
              )),
            ],
            if (positiveSignals.isNotEmpty) ...[
              if (negativeSignals.isNotEmpty) const SizedBox(height: 12),
              Text(
                'Positive signals:',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.white : Colors.black87,
                ),
              ),
              const SizedBox(height: 8),
              ...positiveSignals.take(4).map((s) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.check_circle, size: 16, color: Colors.green[400]),
                    const SizedBox(width: 8),
                    Expanded(child: Text(s, style: TextStyle(color: isDark ? Colors.white70 : Colors.black87))),
                  ],
                ),
              )),
              if (positiveSignals.length > 4)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '... and ${positiveSignals.length - 4} more positive signals',
                    style: TextStyle(
                      fontStyle: FontStyle.italic,
                      color: isDark ? Colors.white54 : Colors.black54,
                    ),
                  ),
                ),
            ],
            if (negativeSignals.isEmpty && positiveSignals.isEmpty)
              Text(
                'This connection shows normal browser-like behavior.',
                style: TextStyle(color: isDark ? Colors.white70 : Colors.black87),
              ),
            // Quick action buttons
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                // Session Block button
                Tooltip(
                  message: profile.isBlocked
                      ? 'Remove the 1-hour session block'
                      : 'Session block for 1 hour',
                  child: profile.isBlocked
                      ? OutlinedButton.icon(
                          icon: const Icon(Icons.timer_off, size: 18),
                          label: const Text('Unblock Session'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.orange,
                            side: const BorderSide(color: Colors.orange),
                          ),
                          onPressed: () => _confirmUnblock(profile),
                        )
                      : FilledButton.icon(
                          icon: const Icon(Icons.timer, size: 18),
                          label: const Text('Session Block'),
                          style: FilledButton.styleFrom(backgroundColor: Colors.orange),
                          onPressed: () => _confirmBlock(profile),
                        ),
                ),
                // Permanent Block button
                Tooltip(
                  message: isPermanentlyBlocked
                      ? 'Remove permanent block'
                      : 'Permanently block this IP',
                  child: isPermanentlyBlocked
                      ? OutlinedButton.icon(
                          icon: const Icon(Icons.lock_open, size: 18),
                          label: const Text('Remove Block'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppTheme.error,
                            side: BorderSide(color: AppTheme.error),
                          ),
                          onPressed: () => _confirmRemovePermanentBlock(profile),
                        )
                      : FilledButton.icon(
                          icon: const Icon(Icons.lock, size: 18),
                          label: const Text('Permanent Block'),
                          style: FilledButton.styleFrom(backgroundColor: AppTheme.error),
                          onPressed: () => _confirmPermanentBlock(profile),
                        ),
                ),
                // Whitelist button
                Tooltip(
                  message: profile.isWhitelisted
                      ? 'Remove from whitelist'
                      : 'Add to global whitelist (bypasses ALL blocking)',
                  child: profile.isWhitelisted
                      ? OutlinedButton.icon(
                          icon: const Icon(Icons.shield, size: 18),
                          label: const Text('Remove Whitelist'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.green,
                            side: const BorderSide(color: Colors.green),
                          ),
                          onPressed: () => _confirmRemoveWhitelist(profile),
                        )
                      : FilledButton.icon(
                          icon: const Icon(Icons.verified_user, size: 18),
                          label: const Text('Whitelist'),
                          style: FilledButton.styleFrom(backgroundColor: Colors.green),
                          onPressed: () => _confirmWhitelistIp(profile),
                        ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoCard({
    required String title,
    required Widget child,
    required bool isDark,
    IconData? icon,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 16, color: AppTheme.primary),
                  const SizedBox(width: 6),
                ],
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                    color: isDark ? Colors.white70 : Colors.black54,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            child,
          ],
        ),
      ),
    );
  }

  Widget _buildTimelineCard(ConnectionProfile profile, bool isDark) {
    String formatTime(DateTime? dt) {
      if (dt == null) return 'N/A';
      final now = DateTime.now();
      final diff = now.difference(dt);
      if (diff.inMinutes < 1) return 'Just now';
      if (diff.inHours < 1) return '${diff.inMinutes}m ago';
      if (diff.inHours < 24) return '${diff.inHours}h ${diff.inMinutes % 60}m ago';
      return '${diff.inDays}d ago';
    }

    String formatDuration(DateTime? start, DateTime? end) {
      if (start == null || end == null) return 'N/A';
      final diff = end.difference(start);
      if (diff.inMinutes < 1) return '< 1 minute';
      if (diff.inHours < 1) return '${diff.inMinutes} minutes';
      if (diff.inHours < 24) return '${diff.inHours}h ${diff.inMinutes % 60}m';
      return '${diff.inDays}d ${diff.inHours % 24}h';
    }

    return _buildInfoCard(
      title: 'TIMELINE',
      icon: Icons.schedule,
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildLabelValue('First seen', formatTime(profile.firstSeen), isDark),
          const SizedBox(height: 6),
          _buildLabelValue('Last seen', formatTime(profile.lastSeen), isDark),
          const SizedBox(height: 6),
          _buildLabelValue('Active for', formatDuration(profile.firstSeen, profile.lastSeen), isDark),
        ],
      ),
    );
  }

  Widget _buildRequestPatternsCard(ConnectionProfile profile, bool isDark) {
    return _buildInfoCard(
      title: 'REQUEST PATTERNS',
      icon: Icons.trending_up,
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildLabelValue('Rate', '${profile.requestsPerMinute.toStringAsFixed(1)}/min', isDark),
          const SizedBox(height: 6),
          Row(
            children: [
              Text('Burst: ', style: TextStyle(color: isDark ? Colors.white54 : Colors.black54, fontSize: 13)),
              Icon(
                profile.burstDetected ? Icons.warning : Icons.check,
                size: 14,
                color: profile.burstDetected ? Colors.orange : Colors.green,
              ),
              const SizedBox(width: 4),
              Text(
                profile.burstDetected ? 'Detected' : 'None',
                style: TextStyle(
                  color: profile.burstDetected ? Colors.orange : Colors.green,
                  fontSize: 13,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          _buildLabelValue('Error rate', '${profile.errorRate.toStringAsFixed(1)}%', isDark,
              valueColor: profile.errorRate > 10 ? Colors.red : null),
          const SizedBox(height: 6),
          _buildLabelValue('Bytes In', formatBytes(profile.bytesIn), isDark),
          const SizedBox(height: 6),
          _buildLabelValue('Bytes Out', formatBytes(profile.bytesOut), isDark),
        ],
      ),
    );
  }

  Widget _buildTrafficBreakdownCard(ConnectionProfile profile, bool isDark) {
    final total = profile.requests;
    if (total == 0) {
      return _buildInfoCard(
        title: 'TRAFFIC BREAKDOWN',
        icon: Icons.pie_chart,
        isDark: isDark,
        child: Text('No requests', style: TextStyle(color: isDark ? Colors.white54 : Colors.black54)),
      );
    }

    Widget buildStatusRow(String label, int count, Color color) {
      final pct = (count / total * 100);
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          children: [
            SizedBox(
              width: 35,
              child: Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 12)),
            ),
            Expanded(
              child: LinearProgressIndicator(
                value: pct / 100,
                backgroundColor: isDark ? Colors.grey[800] : Colors.grey[200],
                valueColor: AlwaysStoppedAnimation(color),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 60,
              child: Text(
                '${formatNumber(count)} (${pct.toStringAsFixed(0)}%)',
                style: TextStyle(fontSize: 11, color: isDark ? Colors.white70 : Colors.black87),
                textAlign: TextAlign.right,
              ),
            ),
          ],
        ),
      );
    }

    return _buildInfoCard(
      title: 'TRAFFIC BREAKDOWN',
      icon: Icons.pie_chart,
      isDark: isDark,
      child: Column(
        children: [
          buildStatusRow('2xx', profile.status2xx, Colors.green),
          buildStatusRow('3xx', profile.status3xx, Colors.blue),
          buildStatusRow('4xx', profile.status4xx, Colors.orange),
          buildStatusRow('5xx', profile.status5xx, Colors.red),
          const SizedBox(height: 6),
          Row(
            children: [
              Text('Total: ', style: TextStyle(color: isDark ? Colors.white54 : Colors.black54, fontSize: 12)),
              Text(
                '${formatNumber(total)} requests',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12, color: isDark ? Colors.white : Colors.black87),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeaderFingerprintCard(ConnectionProfile profile, bool isDark) {
    Widget buildHeaderChip(String name, bool present) {
      return Container(
        margin: const EdgeInsets.only(right: 8, bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: present
              ? (isDark ? Colors.green.withAlpha(40) : Colors.green.withAlpha(30))
              : (isDark ? Colors.red.withAlpha(40) : Colors.red.withAlpha(30)),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: present ? Colors.green.withAlpha(100) : Colors.red.withAlpha(100),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              present ? Icons.check : Icons.close,
              size: 12,
              color: present ? Colors.green : Colors.red,
            ),
            const SizedBox(width: 4),
            Text(
              name,
              style: TextStyle(
                fontSize: 11,
                color: isDark ? Colors.white70 : Colors.black87,
              ),
            ),
          ],
        ),
      );
    }

    return _buildInfoCard(
      title: 'HEADER FINGERPRINT',
      icon: Icons.fingerprint,
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            children: [
              buildHeaderChip('Accept-Language', profile.hasAcceptLanguage),
              buildHeaderChip('Accept-Encoding', profile.hasAcceptEncoding),
              buildHeaderChip('Referer', profile.hasReferer),
              buildHeaderChip('Cookie', profile.hasCookie),
              buildHeaderChip('DNT', profile.hasDNT),
              buildHeaderChip('Sec-Fetch-*', profile.hasSecFetch),
              buildHeaderChip('Origin', profile.hasOrigin),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                'Browser score: ',
                style: TextStyle(color: isDark ? Colors.white54 : Colors.black54, fontSize: 12),
              ),
              Text(
                '${profile.browserHeaderScore}/7 headers',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                  color: profile.browserHeaderScore >= 5
                      ? Colors.green
                      : profile.browserHeaderScore >= 3
                          ? Colors.orange
                          : Colors.red,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildUserAgentCard(ConnectionProfile profile, bool isDark) {
    return _buildInfoCard(
      title: 'USER-AGENT ANALYSIS',
      icon: Icons.devices,
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Primary UA:',
            style: TextStyle(color: isDark ? Colors.white54 : Colors.black54, fontSize: 11),
          ),
          const SizedBox(height: 4),
          SelectableText(
            profile.userAgent.isEmpty ? '(none)' : profile.userAgent,
            style: TextStyle(
              fontSize: 11,
              fontFamily: 'monospace',
              color: isDark ? Colors.white70 : Colors.black87,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text('Consistency: ', style: TextStyle(color: isDark ? Colors.white54 : Colors.black54, fontSize: 12)),
              Icon(
                profile.uaConsistent ? Icons.check_circle : Icons.warning,
                size: 14,
                color: profile.uaConsistent ? Colors.green : Colors.orange,
              ),
              const SizedBox(width: 4),
              Text(
                profile.uaConsistent ? 'Stable' : 'Changed',
                style: TextStyle(
                  color: profile.uaConsistent ? Colors.green : Colors.orange,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          _buildLabelValue('Unique UAs seen', '${profile.uniqueUaCount}', isDark,
              valueColor: profile.uniqueUaCount > 1 ? Colors.orange : null),
          const SizedBox(height: 6),
          Row(
            children: [
              Text('Known bot pattern: ', style: TextStyle(color: isDark ? Colors.white54 : Colors.black54, fontSize: 12)),
              Icon(
                profile.isKnownBot ? Icons.smart_toy : Icons.check_circle,
                size: 14,
                color: profile.isKnownBot ? Colors.red : Colors.green,
              ),
              const SizedBox(width: 4),
              Text(
                profile.isKnownBot ? 'Yes' : 'No',
                style: TextStyle(
                  color: profile.isKnownBot ? Colors.red : Colors.green,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTopRoutesCard(ConnectionProfile profile, bool isDark) {
    final routes = profile.topRoutes;
    final total = profile.requests;

    return _buildInfoCard(
      title: 'TOP ROUTES ACCESSED',
      icon: Icons.route,
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (routes.isEmpty)
            Text('No route data', style: TextStyle(color: isDark ? Colors.white54 : Colors.black54))
          else ...[
            ...routes.take(5).map((route) {
              final path = route['path'] as String? ?? '/';
              final count = route['count'] as int? ?? 0;
              final pct = total > 0 ? (count / total * 100) : 0.0;
              return Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        path,
                        style: TextStyle(
                          fontSize: 11,
                          fontFamily: 'monospace',
                          color: isDark ? Colors.white70 : Colors.black87,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${formatNumber(count)} (${pct.toStringAsFixed(0)}%)',
                      style: TextStyle(fontSize: 11, color: isDark ? Colors.white54 : Colors.black54),
                    ),
                  ],
                ),
              );
            }),
            const SizedBox(height: 6),
            Text(
              'Unique paths: ${profile.uniquePaths}',
              style: TextStyle(
                fontSize: 11,
                color: isDark ? Colors.white54 : Colors.black54,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTopParamsCard(ConnectionProfile profile, bool isDark) {
    final params = profile.topParams;

    return _buildInfoCard(
      title: 'TOP QUERY PARAMETERS',
      icon: Icons.tune,
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (params.isEmpty)
            Text('No query parameters', style: TextStyle(color: isDark ? Colors.white54 : Colors.black54))
          else ...[
            ...params.take(5).map((param) {
              final name = param['name'] as String? ?? '?';
              final count = param['count'] as int? ?? 0;
              return Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        name,
                        style: TextStyle(
                          fontSize: 11,
                          fontFamily: 'monospace',
                          color: isDark ? Colors.white70 : Colors.black87,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      formatNumber(count),
                      style: TextStyle(fontSize: 11, color: isDark ? Colors.white54 : Colors.black54),
                    ),
                  ],
                ),
              );
            }),
            const SizedBox(height: 6),
            Text(
              'Unique params: ${profile.uniqueParams}',
              style: TextStyle(
                fontSize: 11,
                color: isDark ? Colors.white54 : Colors.black54,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHeadersSeenCard(ConnectionProfile profile, bool isDark) {
    final headers = profile.headersSeen;

    return _buildInfoCard(
      title: 'ALL HEADERS SEEN (${profile.headerCount} unique)',
      icon: Icons.list_alt,
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (headers.isEmpty)
            Text('No headers recorded', style: TextStyle(color: isDark ? Colors.white54 : Colors.black54))
          else ...[
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: headers.take(20).map((h) => Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: isDark ? Colors.grey[800] : Colors.grey[200],
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  h,
                  style: TextStyle(fontSize: 10, fontFamily: 'monospace', color: isDark ? Colors.white70 : Colors.black87),
                ),
              )).toList(),
            ),
            if (headers.length > 20)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '... and ${headers.length - 20} more',
                  style: TextStyle(fontSize: 11, fontStyle: FontStyle.italic, color: isDark ? Colors.white54 : Colors.black54),
                ),
              ),
            if (profile.unusualHeaders) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(Icons.warning_amber, size: 14, color: Colors.orange),
                  const SizedBox(width: 4),
                  Text(
                    'Unusual headers detected',
                    style: TextStyle(fontSize: 11, color: Colors.orange),
                  ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildCrawlerSignalsCard(ConnectionProfile profile, bool isDark) {
    Widget buildSignal(String label, bool detected) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          children: [
            Icon(
              detected ? Icons.check_circle : Icons.cancel,
              size: 16,
              color: detected ? Colors.orange : Colors.grey,
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: detected
                    ? (isDark ? Colors.orange[300] : Colors.orange[800])
                    : (isDark ? Colors.white54 : Colors.black54),
              ),
            ),
          ],
        ),
      );
    }

    return _buildInfoCard(
      title: 'CRAWLER SIGNALS',
      icon: Icons.bug_report,
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          buildSignal('Accessed robots.txt', profile.robotsTxtAccessed),
          buildSignal('Accessed sitemap.xml', profile.sitemapAccessed),
        ],
      ),
    );
  }

  Widget _buildLabelValue(String label, String value, bool isDark, {Color? valueColor}) {
    return Row(
      children: [
        Text('$label: ', style: TextStyle(color: isDark ? Colors.white54 : Colors.black54, fontSize: 12)),
        Text(
          value,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 12,
            color: valueColor ?? (isDark ? Colors.white : Colors.black87),
          ),
        ),
      ],
    );
  }
}

/// Dialog for blocking an IP with optional reason
class _BlockDialog extends StatefulWidget {
  final String ip;
  final String suggestedReason;

  const _BlockDialog({required this.ip, required this.suggestedReason});

  @override
  State<_BlockDialog> createState() => _BlockDialogState();
}

class _BlockDialogState extends State<_BlockDialog> {
  late TextEditingController _reasonController;

  @override
  void initState() {
    super.initState();
    _reasonController = TextEditingController(text: widget.suggestedReason);
  }

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.block, color: Colors.red),
          SizedBox(width: 8),
          Text('Block IP'),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Block IP address: ${widget.ip}'),
          const SizedBox(height: 8),
          Text(
            'This IP will be blocked until it stops making requests for 1 hour.',
            style: TextStyle(
              fontSize: 12,
              color: isDark ? Colors.white60 : Colors.black54,
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _reasonController,
            decoration: const InputDecoration(
              labelText: 'Reason (optional)',
              hintText: 'Why is this IP being blocked?',
            ),
            maxLines: 2,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.red),
          onPressed: () => Navigator.pop(context, _reasonController.text),
          child: const Text('Block'),
        ),
      ],
    );
  }
}

class _PermanentBlockDialog extends StatefulWidget {
  final String ip;
  final String suggestedReason;

  const _PermanentBlockDialog({required this.ip, required this.suggestedReason});

  @override
  State<_PermanentBlockDialog> createState() => _PermanentBlockDialogState();
}

class _PermanentBlockDialogState extends State<_PermanentBlockDialog> {
  late TextEditingController _reasonController;

  @override
  void initState() {
    super.initState();
    _reasonController = TextEditingController(text: widget.suggestedReason);
  }

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.lock, color: Colors.red),
          SizedBox(width: 8),
          Text('Permanent Block'),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('IP Address: '),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: isDark ? Colors.grey[800] : Colors.grey[200],
                  borderRadius: BorderRadius.circular(4),
                ),
                child: SelectableText(
                  widget.ip,
                  style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.orange.withAlpha(30),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.orange.withAlpha(100)),
            ),
            child: Row(
              children: [
                const Icon(Icons.warning_amber, color: Colors.orange, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'This block is permanent and will remain active until manually removed from the Block Rules screen.',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? Colors.white70 : Colors.black87,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _reasonController,
            decoration: const InputDecoration(
              labelText: 'Reason',
              hintText: 'Why is this IP being blocked?',
            ),
            maxLines: 2,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: Colors.red),
          onPressed: () => Navigator.pop(context, _reasonController.text),
          icon: const Icon(Icons.lock, size: 18),
          label: const Text('Block Permanently'),
        ),
      ],
    );
  }
}
