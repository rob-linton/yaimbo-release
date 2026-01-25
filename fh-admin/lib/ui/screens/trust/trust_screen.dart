import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/auth_provider.dart';
import '../../../providers/screen_context_provider.dart';
import '../../../providers/trust_provider.dart';
import '../../../providers/tenant_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/floating_label_field.dart';
import '../../widgets/trust/trust_journey_diagram.dart';
import '../../widgets/trust/trust_journey_fullscreen.dart';
import '../../widgets/trust/trust_level_card.dart';

class TrustScreen extends ConsumerStatefulWidget {
  const TrustScreen({super.key});

  @override
  ConsumerState<TrustScreen> createState() => _TrustScreenState();
}

class _TrustScreenState extends ConsumerState<TrustScreen> {
  String? _selectedTenantId;
  final _ipController = TextEditingController();
  int? _selectedLevel;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final authState = ref.read(authProvider);
      if (authState.isSuperAdmin) {
        ref.read(tenantListProvider.notifier).loadTenants();
      } else if (authState.tenantId != null) {
        setState(() => _selectedTenantId = authState.tenantId);
        ref.read(trustProvider(authState.tenantId!).notifier).loadAll();
        _updateScreenContext();
      }
    });
  }

  @override
  void dispose() {
    ref.read(screenContextProvider.notifier).clearContext();
    _ipController.dispose();
    super.dispose();
  }

  void _updateScreenContext() {
    if (_selectedTenantId == null) return;
    final trustState = ref.read(trustProvider(_selectedTenantId!));
    ref.read(screenContextProvider.notifier).setContext(
      ScreenContext(
        screenType: ScreenType.trust,
        tenantId: _selectedTenantId!,
        focusData: {
          'enabled': trustState.config?.enabled ?? false,
          'total_profiles': trustState.stats?.totalProfiles ?? 0,
          'trusted_count': trustState.stats?.trustedCount ?? 0,
          'suspect_count': trustState.stats?.suspectCount ?? 0,
        },
      ),
    );
  }

  void _onTenantChanged(String? tenantId) {
    setState(() => _selectedTenantId = tenantId);
    if (tenantId != null) {
      ref.read(trustProvider(tenantId).notifier).loadAll();
      _updateScreenContext();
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
          // Tenant selector for super admin
          if (authState.isSuperAdmin) ...[
            _buildTenantSelector(isDark),
            const SizedBox(height: 16),
          ],

          // Main content
          if (_selectedTenantId == null)
            Expanded(child: _buildSelectTenantMessage(isDark))
          else
            Expanded(
              child: _buildMainContent(_selectedTenantId!, isDark),
            ),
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
                      onChanged: _onTenantChanged,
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
            Icons.verified_user_outlined,
            size: 64,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
          const SizedBox(height: 16),
          Text(
            'Select a tenant to configure Yaimbo Trust',
            style: TextStyle(
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMainContent(String tenantId, bool isDark) {
    final state = ref.watch(trustProvider(tenantId));

    if (state.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (state.error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, color: AppTheme.error, size: 48),
            const SizedBox(height: 16),
            Text('Error: ${state.error}'),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () {
                ref.read(trustProvider(tenantId).notifier).loadAll();
              },
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    final config = state.config;
    final stats = state.stats;
    final notifier = ref.read(trustProvider(tenantId).notifier);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Main content area
        Expanded(
          flex: 3,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Hero Section
                _buildHeroSection(config, notifier, isDark),
                const SizedBox(height: 24),

                // Journey Diagram
                _buildJourneyDiagramSection(tenantId, stats, config, isDark),
                const SizedBox(height: 24),

                // Trust Level Cards
                _buildTrustLevelCardsSection(tenantId, stats, config, isDark),
                const SizedBox(height: 24),

                // Advanced Settings (collapsed by default)
                _buildAdvancedSettingsSection(tenantId, config, notifier, isDark),
              ],
            ),
          ),
        ),
        const SizedBox(width: 24),

        // Sidebar
        SizedBox(
          width: 340,
          child: Column(
            children: [
              // Recent Events
              Expanded(
                flex: 2,
                child: _buildRecentEventsPanel(state, isDark),
              ),
              const SizedBox(height: 16),
              // IP Lookup
              Expanded(
                child: _buildIpLookupPanel(tenantId, state, isDark),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHeroSection(TrustConfig? config, TrustNotifier notifier, bool isDark) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Icon
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppTheme.primary.withAlpha(20),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(
                Icons.verified_user,
                color: AppTheme.primary,
                size: 40,
              ),
            ),
            const SizedBox(width: 24),

            // Content
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'Yaimbo Trust System',
                        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                      const Spacer(),
                      // Enable/Disable toggle
                      Switch(
                        value: config?.enabled ?? false,
                        onChanged: (value) => notifier.setEnabled(value),
                      ),
                      Text(
                        config?.enabled == true ? 'Active' : 'Disabled',
                        style: TextStyle(
                          color: config?.enabled == true ? Colors.green : Colors.grey,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        onPressed: () => notifier.loadAll(),
                        icon: const Icon(Icons.refresh),
                        tooltip: 'Refresh',
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Traditional WAFs have a problem: one false positive leads to stricter rules, '
                    'which cause more false positives, until you either disable protection or block '
                    'legitimate users.',
                    style: TextStyle(
                      color: isDark ? Colors.grey.shade400 : Colors.grey.shade700,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.green.withAlpha(20)
                          : Colors.green.withAlpha(15),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: Colors.green.withAlpha(50),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.lightbulb_outline,
                          color: Colors.green.shade600,
                          size: 20,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'The Trust System breaks this cycle by learning which visitors are legitimate '
                            'and adjusting WAF sensitivity accordingly.',
                            style: TextStyle(
                              color: isDark ? Colors.green.shade300 : Colors.green.shade800,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildJourneyDiagramSection(
      String tenantId, TrustStats? stats, TrustConfig? config, bool isDark) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.purple.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.route, color: Colors.purple, size: 20),
                ),
                const SizedBox(width: 12),
                Text(
                  'The Trust Journey',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                Text(
                  '${stats?.totalProfiles ?? 0} IPs tracked',
                  style: TextStyle(
                    color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(width: 12),
                IconButton(
                  onPressed: () => _showFullscreenDiagram(
                    context,
                    stats,
                    config,
                    isDark,
                  ),
                  icon: const Icon(Icons.fullscreen),
                  tooltip: 'Expand to fullscreen',
                  style: IconButton.styleFrom(
                    backgroundColor: isDark
                        ? Colors.grey.shade800
                        : Colors.grey.shade200,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Watch your visitors journey from unknown strangers to trusted friends. '
              'Click a level to see details.',
              style: TextStyle(
                color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 16),

            // The interactive diagram
            SizedBox(
              height: 320,
              child: TrustJourneyDiagram(
                unknownCount: stats?.unknownCount ?? 0,
                establishingCount: stats?.establishingCount ?? 0,
                trustedCount: stats?.trustedCount ?? 0,
                suspectCount: stats?.suspectCount ?? 0,
                maliciousCount: stats?.maliciousCount ?? 0,
                level0Adjustment: config?.level0Adjustment ?? 3,
                level1Adjustment: config?.level1Adjustment ?? 0,
                level2Adjustment: config?.level2Adjustment ?? 5,
                level3Adjustment: config?.level3Adjustment ?? -2,
                selectedLevel: _selectedLevel,
                showParticles: config?.enabled ?? false,
                onNodeTap: (level) {
                  setState(() {
                    _selectedLevel = _selectedLevel == level ? null : level;
                  });
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showFullscreenDiagram(
    BuildContext context,
    TrustStats? stats,
    TrustConfig? config,
    bool isDark,
  ) {
    showDialog(
      context: context,
      barrierColor: Colors.black.withAlpha(230),
      builder: (context) => TrustJourneyFullscreen(
        unknownCount: stats?.unknownCount ?? 0,
        establishingCount: stats?.establishingCount ?? 0,
        trustedCount: stats?.trustedCount ?? 0,
        suspectCount: stats?.suspectCount ?? 0,
        maliciousCount: stats?.maliciousCount ?? 0,
        level0Adjustment: config?.level0Adjustment ?? 3,
        level1Adjustment: config?.level1Adjustment ?? 0,
        level2Adjustment: config?.level2Adjustment ?? 5,
        level3Adjustment: config?.level3Adjustment ?? -2,
        showParticles: config?.enabled ?? false,
        initialSelectedLevel: _selectedLevel,
        onSelectedLevelChanged: (level) {
          setState(() {
            _selectedLevel = level;
          });
        },
      ),
    );
  }

  Widget _buildTrustLevelCardsSection(
      String tenantId, TrustStats? stats, TrustConfig? config, bool isDark) {
    final notifier = ref.read(trustProvider(tenantId).notifier);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.blue.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.tune, color: Colors.blue, size: 20),
                ),
                const SizedBox(width: 12),
                Text(
                  'Trust Levels',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                Text(
                  'Adjust thresholds per level',
                  style: TextStyle(
                    color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TrustLevelCardList(
              unknownCount: stats?.unknownCount ?? 0,
              establishingCount: stats?.establishingCount ?? 0,
              trustedCount: stats?.trustedCount ?? 0,
              suspectCount: stats?.suspectCount ?? 0,
              maliciousCount: stats?.maliciousCount ?? 0,
              level0Adjustment: config?.level0Adjustment ?? 3,
              level1Adjustment: config?.level1Adjustment ?? 0,
              level2Adjustment: config?.level2Adjustment ?? 5,
              level3Adjustment: config?.level3Adjustment ?? -2,
              expandedLevel: _selectedLevel,
              onExpandedLevelChanged: (level) {
                setState(() {
                  _selectedLevel = level;
                });
              },
              onThresholdChanged: (level, value) {
                final key = 'level_${level}_adjustment';
                notifier.updateConfig({key: value});
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAdvancedSettingsSection(
      String tenantId, TrustConfig? config, TrustNotifier notifier, bool isDark) {
    return ExpansionTile(
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.grey.withAlpha(25),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              Icons.settings,
              color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          const Text('Advanced Settings'),
        ],
      ),
      children: [
        Card(
          margin: const EdgeInsets.only(top: 8),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Promote Threshold
                _buildAdvancedSettingRow(
                  'Promote Threshold',
                  'Clean requests needed to become Trusted',
                  config?.promoteThreshold ?? 100,
                  (v) => notifier.updateConfig({'promote_threshold': v}),
                  isDark,
                ),
                const SizedBox(height: 16),

                // Recovery Cooldown
                _buildAdvancedSettingRow(
                  'Recovery Cooldown',
                  'Seconds before Suspect can start recovering',
                  config?.recoveryCooldownSecs ?? 1800,
                  (v) => notifier.updateConfig({'recovery_cooldown_secs': v}),
                  isDark,
                  suffix: 's',
                ),
                const SizedBox(height: 20),

                // Feature Toggles
                Text(
                  'Integration Features',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  title: const Text('Behavioral Signals'),
                  subtitle: const Text(
                      'Use connection profile signals (request patterns, timing) to adjust trust'),
                  value: config?.behavioralEnabled ?? true,
                  onChanged: (v) => notifier.updateConfig({'behavioral_enabled': v}),
                  contentPadding: EdgeInsets.zero,
                ),
                SwitchListTile(
                  title: const Text('Cross-System Integration'),
                  subtitle: const Text(
                      'Feed DoS protection and Bot protection blocks into trust system'),
                  value: config?.crossSystemEnabled ?? true,
                  onChanged: (v) => notifier.updateConfig({'cross_system_enabled': v}),
                  contentPadding: EdgeInsets.zero,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAdvancedSettingRow(
    String label,
    String hint,
    int value,
    Function(int) onChanged,
    bool isDark, {
    String? suffix,
  }) {
    return Row(
      children: [
        Expanded(
          flex: 2,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              Text(
                hint,
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? Colors.grey.shade500 : Colors.grey.shade600,
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          width: 120,
          child: TextFormField(
            initialValue: value.toString(),
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            decoration: InputDecoration(
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              suffixText: suffix,
            ),
            onFieldSubmitted: (v) {
              final newValue = int.tryParse(v);
              if (newValue != null) onChanged(newValue);
            },
          ),
        ),
      ],
    );
  }

  Widget _buildRecentEventsPanel(TrustState state, bool isDark) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.purple.withAlpha(25),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Icon(Icons.history, color: Colors.purple, size: 16),
                ),
                const SizedBox(width: 8),
                Text(
                  'Activity Feed',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Real-time trust level changes',
              style: TextStyle(
                fontSize: 11,
                color: isDark ? Colors.grey.shade500 : Colors.grey.shade600,
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: state.events.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.hourglass_empty,
                            size: 32,
                            color: isDark ? Colors.grey.shade600 : Colors.grey.shade400,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'No events yet',
                            style: TextStyle(
                              color: isDark
                                  ? AppTheme.darkTextSecondary
                                  : AppTheme.lightTextSecondary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Events appear as IPs change trust levels',
                            style: TextStyle(
                              fontSize: 11,
                              color: isDark
                                  ? Colors.grey.shade600
                                  : Colors.grey.shade500,
                            ),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      itemCount: state.events.length,
                      itemBuilder: (context, index) {
                        final event = state.events[index];
                        return _buildEventTile(event, isDark);
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEventTile(TrustEvent event, bool isDark) {
    final fromColor = Color(getTrustLevelColorValue(event.previousLevel));
    final toColor = Color(getTrustLevelColorValue(event.newLevel));
    final timeAgo = _formatTimeAgo(event.timestamp);
    final isPromotion = event.newLevel < event.previousLevel ||
        (event.previousLevel == 0 && event.newLevel == 1);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          // Direction indicator
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: (isPromotion ? Colors.green : Colors.orange).withAlpha(25),
              shape: BoxShape.circle,
            ),
            child: Icon(
              isPromotion ? Icons.trending_up : Icons.trending_down,
              size: 14,
              color: isPromotion ? Colors.green : Colors.orange,
            ),
          ),
          const SizedBox(width: 8),
          // IP and level change
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  event.ipMasked,
                  style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 12),
                ),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: fromColor.withAlpha(40),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        event.previousLevelName,
                        style: TextStyle(fontSize: 9, color: fromColor),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4),
                      child: Icon(Icons.arrow_forward, size: 10, color: Colors.grey),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: toColor.withAlpha(40),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        event.newLevelName,
                        style: TextStyle(fontSize: 9, color: toColor),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          // Time
          Text(
            timeAgo,
            style: TextStyle(
              fontSize: 10,
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
          ),
        ],
      ),
    );
  }

  String _formatTimeAgo(int timestamp) {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final diff = now - timestamp;

    if (diff < 60) return '${diff}s ago';
    if (diff < 3600) return '${diff ~/ 60}m ago';
    if (diff < 86400) return '${diff ~/ 3600}h ago';
    return '${diff ~/ 86400}d ago';
  }

  Widget _buildIpLookupPanel(String tenantId, TrustState state, bool isDark) {
    final notifier = ref.read(trustProvider(tenantId).notifier);
    final authState = ref.watch(authProvider);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.teal.withAlpha(25),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Icon(Icons.search, color: Colors.teal, size: 16),
                ),
                const SizedBox(width: 8),
                Text(
                  'IP Lookup',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FloatingLabelField(
                    controller: _ipController,
                    label: 'IP Address',
                    hintText: '192.168.1.100',
                    prefixIcon: Icons.computer,
                    onFieldSubmitted: (_) => notifier.lookupIp(_ipController.text),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: () => notifier.lookupIp(_ipController.text),
                  icon: const Icon(Icons.search),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: state.lookupResult == null
                  ? Center(
                      child: Text(
                        'Enter an IP to lookup its trust profile',
                        style: TextStyle(
                          color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                          fontSize: 12,
                        ),
                      ),
                    )
                  : _buildLookupResult(
                      tenantId, state.lookupResult!, authState.isSuperAdmin, isDark),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLookupResult(
      String tenantId, TrustLookupResult result, bool isSuperAdmin, bool isDark) {
    final notifier = ref.read(trustProvider(tenantId).notifier);

    if (!result.found) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.search_off, size: 32, color: Colors.grey),
            const SizedBox(height: 8),
            const Text('IP not found in trust cache'),
            Text(
              result.ip,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ),
      );
    }

    final color = Color(getTrustLevelColorValue(result.trustLevel ?? 0));

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Trust Level
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: color.withAlpha(40),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  result.trustLevelName ?? 'Unknown',
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const Spacer(),
              Text(
                result.ip,
                style: TextStyle(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  fontSize: 11,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Stats
          _buildStatRow('Clean', result.cleanRequests ?? 0, Colors.green, isDark),
          _buildStatRow('Warned', result.warnedRequests ?? 0, Colors.orange, isDark),
          _buildStatRow('Blocked', result.blockedRequests ?? 0, Colors.red, isDark),
          _buildStatRow('Behavioral', result.behavioralAdjustment ?? 0, Colors.purple, isDark),
          const SizedBox(height: 8),
          // Admin Actions
          if (isSuperAdmin) ...[
            const Divider(),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => notifier.resetIp(_ipController.text),
                    icon: const Icon(Icons.refresh, size: 14),
                    label: const Text('Reset', style: TextStyle(fontSize: 12)),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: PopupMenuButton<int>(
                    onSelected: (level) => notifier.setIpLevel(_ipController.text, level),
                    itemBuilder: (context) => [
                      const PopupMenuItem(value: 0, child: Text('Set Unknown')),
                      const PopupMenuItem(value: 1, child: Text('Set Establishing')),
                      const PopupMenuItem(value: 2, child: Text('Set Trusted')),
                      const PopupMenuItem(value: 3, child: Text('Set Suspect')),
                      const PopupMenuItem(value: 4, child: Text('Set Malicious')),
                    ],
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        border: Border.all(color: Theme.of(context).dividerColor),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.edit, size: 14),
                          SizedBox(width: 4),
                          Text('Set Level', style: TextStyle(fontSize: 12)),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStatRow(String label, int value, Color color, bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Text(label, style: const TextStyle(fontSize: 12)),
          const Spacer(),
          Text(
            value.toString(),
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 12,
              color: isDark ? Colors.white : Colors.black,
            ),
          ),
        ],
      ),
    );
  }
}
