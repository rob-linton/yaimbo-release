import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/auth_provider.dart';
import '../../../providers/dos_protection_provider.dart';
import '../../../providers/screen_context_provider.dart';
import '../../../providers/tenant_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/floating_label_field.dart';

class DosProtectionScreen extends ConsumerStatefulWidget {
  const DosProtectionScreen({super.key});

  @override
  ConsumerState<DosProtectionScreen> createState() => _DosProtectionScreenState();
}

class _DosProtectionScreenState extends ConsumerState<DosProtectionScreen> {
  String? _selectedTenantId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final authState = ref.read(authProvider);
      if (authState.isSuperAdmin) {
        ref.read(tenantListProvider.notifier).loadTenants();
      } else if (authState.tenantId != null) {
        setState(() => _selectedTenantId = authState.tenantId);
        ref.read(dosProtectionProvider(authState.tenantId!).notifier).loadAll();
        _updateScreenContext(authState.tenantId!);
      }
    });
  }

  @override
  void dispose() {
    // Clear screen context when leaving
    ref.read(screenContextProvider.notifier).clearContext();
    super.dispose();
  }

  void _updateScreenContext(String tenantId) {
    final dosState = ref.read(dosProtectionProvider(tenantId));
    ref.read(screenContextProvider.notifier).setContext(
      ScreenContext(
        screenType: ScreenType.dosProtection,
        tenantId: tenantId,
        focusData: {
          'mode': dosState.config?.mode ?? 'unknown',
          'blocked_count': dosState.blockedIps.length,
          'threat_level': dosState.status?.threatLevel ?? 'normal',
        },
      ),
    );
  }

  void _onTenantChanged(String? tenantId) {
    setState(() => _selectedTenantId = tenantId);
    if (tenantId != null) {
      ref.read(dosProtectionProvider(tenantId).notifier).loadAll();
      _updateScreenContext(tenantId);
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
                      'DoS Protection',
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Rate limiting and attack detection with adaptive thresholds and behavioral fingerprinting',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: isDark
                                ? AppTheme.darkTextSecondary
                                : AppTheme.lightTextSecondary,
                          ),
                    ),
                  ],
                ),
              ),
              // Refresh button
              if (_selectedTenantId != null)
                IconButton(
                  onPressed: () {
                    ref.read(dosProtectionProvider(_selectedTenantId!).notifier).loadAll();
                  },
                  icon: const Icon(Icons.refresh),
                  tooltip: 'Refresh',
                ),
            ],
          ),
          const SizedBox(height: 16),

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
            Icons.speed_outlined,
            size: 64,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
          const SizedBox(height: 16),
          Text(
            'Select a tenant to configure DoS protection',
            style: TextStyle(
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMainContent(String tenantId, bool isDark) {
    final state = ref.watch(dosProtectionProvider(tenantId));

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
                ref.read(dosProtectionProvider(tenantId).notifier).loadAll();
              },
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Main panel
        Expanded(
          flex: 3,
          child: Column(
            children: [
              // Top row: Threat gauge + Real-time stats
              SizedBox(
                height: 180,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: _buildThreatLevelCard(state, isDark)),
                    const SizedBox(width: 16),
                    Expanded(flex: 2, child: _buildRealTimeStatsCard(state, isDark)),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              // Configuration card
              Expanded(child: _buildConfigurationCard(tenantId, state, isDark)),
            ],
          ),
        ),
        const SizedBox(width: 16),
        // Sidebar
        SizedBox(
          width: 340,
          child: Column(
            children: [
              // Blocked IPs
              Expanded(
                flex: 2,
                child: _buildBlockedIpsPanel(tenantId, state, isDark),
              ),
              const SizedBox(height: 16),
              // Top offenders
              Expanded(
                child: _buildTopOffendersPanel(state, isDark),
              ),
              const SizedBox(height: 16),
              // Actions
              _buildActionsPanel(tenantId, state, isDark),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildThreatLevelCard(DosProtectionState state, bool isDark) {
    final threatLevel = state.status?.threatLevel ?? 'normal';
    final color = _getThreatColor(threatLevel);
    final icon = _getThreatIcon(threatLevel);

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
                    color: color.withAlpha(25),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Icon(Icons.shield, color: color, size: 16),
                ),
                const SizedBox(width: 8),
                Text(
                  'Threat Level',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
            const Spacer(),
            Center(
              child: Column(
                children: [
                  Icon(icon, size: 48, color: color),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    decoration: BoxDecoration(
                      color: color.withAlpha(25),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      threatLevel.toUpperCase(),
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Spacer(),
          ],
        ),
      ),
    );
  }

  Color _getThreatColor(String level) {
    switch (level.toLowerCase()) {
      case 'critical':
        return Colors.red.shade900;
      case 'high':
        return Colors.red;
      case 'medium':
        return Colors.orange;
      case 'low':
        return Colors.amber;
      case 'normal':
      default:
        return Colors.green;
    }
  }

  IconData _getThreatIcon(String level) {
    switch (level.toLowerCase()) {
      case 'critical':
        return Icons.dangerous;
      case 'high':
        return Icons.warning;
      case 'medium':
        return Icons.shield;
      case 'low':
        return Icons.verified_user;
      case 'normal':
      default:
        return Icons.check_circle;
    }
  }

  Widget _buildRealTimeStatsCard(DosProtectionState state, bool isDark) {
    final config = state.config;
    final status = state.status;
    final summary = state.metricsSummary;

    final modeText = config?.mode ?? 'block';
    final modeColor = _getModeColor(modeText);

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
                    color: AppTheme.primary.withAlpha(25),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Icon(Icons.analytics, color: AppTheme.primary, size: 16),
                ),
                const SizedBox(width: 8),
                Text(
                  'Real-Time Stats',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                // Mode badge
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: modeColor.withAlpha(25),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(_getModeIcon(modeText), size: 14, color: modeColor),
                      const SizedBox(width: 4),
                      Text(
                        modeText.toUpperCase(),
                        style: TextStyle(
                          color: modeColor,
                          fontWeight: FontWeight.bold,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                // Enabled badge
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: (config?.enabled ?? false)
                        ? AppTheme.success.withAlpha(25)
                        : Colors.grey.withAlpha(25),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    (config?.enabled ?? false) ? 'ENABLED' : 'DISABLED',
                    style: TextStyle(
                      color: (config?.enabled ?? false) ? AppTheme.success : Colors.grey,
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Expanded(
              child: Row(
                children: [
                  Expanded(
                    child: _buildStatItem(
                      'Blocked IPs',
                      '${status?.blockedIpsCount ?? 0}',
                      Icons.block,
                      AppTheme.error,
                      isDark,
                    ),
                  ),
                  Expanded(
                    child: _buildStatItem(
                      'Total Blocked',
                      _formatNumber(summary?.totalBlocked ?? status?.totalBlocked ?? 0),
                      Icons.cancel,
                      Colors.red,
                      isDark,
                    ),
                  ),
                  Expanded(
                    child: _buildStatItem(
                      'Total Throttled',
                      _formatNumber(summary?.totalThrottled ?? status?.totalThrottled ?? 0),
                      Icons.speed,
                      Colors.orange,
                      isDark,
                    ),
                  ),
                  Expanded(
                    child: _buildStatItem(
                      'Active Blocks',
                      '${summary?.activeBlocks ?? state.blockedIps.length}',
                      Icons.gpp_bad,
                      Colors.deepOrange,
                      isDark,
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

  Widget _buildStatItem(String label, String value, IconData icon, Color color, bool isDark) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 24, color: color),
        const SizedBox(height: 8),
        Text(
          value,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: isDark ? Colors.white : Colors.black87,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Color _getModeColor(String mode) {
    switch (mode.toLowerCase()) {
      case 'block':
        return Colors.red;
      case 'throttle':
        return Colors.orange;
      case 'warn':
        return Colors.amber;
      case 'off':
      default:
        return Colors.grey;
    }
  }

  IconData _getModeIcon(String mode) {
    switch (mode.toLowerCase()) {
      case 'block':
        return Icons.block;
      case 'throttle':
        return Icons.speed;
      case 'warn':
        return Icons.warning;
      case 'off':
      default:
        return Icons.power_settings_new;
    }
  }

  Widget _buildConfigurationCard(String tenantId, DosProtectionState state, bool isDark) {
    final config = state.config;

    return Card(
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
                    color: AppTheme.primary.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(Icons.settings, color: AppTheme.primary, size: 20),
                ),
                const SizedBox(width: 12),
                Text(
                  'Configuration',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Enable/Disable toggle
                    _buildConfigRow(
                      'Protection Enabled',
                      'Enable or disable DoS protection for this tenant',
                      Icons.power_settings_new,
                      Semantics(
                        identifier: 'dos-protection-enabled',
                        toggled: config?.enabled ?? false,
                        excludeSemantics: true,
                        child: Switch(
                          value: config?.enabled ?? false,
                          onChanged: (value) async {
                            await ref
                                .read(dosProtectionProvider(tenantId).notifier)
                                .setEnabled(value);
                          },
                          activeTrackColor: AppTheme.primary.withAlpha(100),
                          activeThumbColor: AppTheme.primary,
                        ),
                      ),
                      isDark,
                    ),
                    const Divider(height: 32),

                    // Mode selector
                    _buildConfigRow(
                      'Protection Mode',
                      'How to respond to rate limit violations',
                      Icons.tune,
                      _buildModeSelector(tenantId, config?.mode ?? 'block', isDark),
                      isDark,
                    ),
                    const Divider(height: 32),

                    // Rate limits section
                    Text(
                      'Rate Limits',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: AppTheme.primary,
                          ),
                    ),
                    const SizedBox(height: 16),

                    SettingsField(
                      label: 'Per-IP Burst Limit',
                      helperText: 'Max requests per second from a single IP',
                      icon: Icons.flash_on,
                      initialValue: '${config?.ipBurstLimit ?? 100}',
                      onFieldSubmitted: (value) async {
                        final intValue = int.tryParse(value);
                        if (intValue != null && intValue > 0) {
                          await ref
                              .read(dosProtectionProvider(tenantId).notifier)
                              .updateConfig({'ip_burst_limit': intValue});
                        }
                      },
                    ),
                    const SizedBox(height: 16),
                    SettingsField(
                      label: 'Per-IP Sustained Limit',
                      helperText: 'Max requests per minute from a single IP',
                      icon: Icons.trending_up,
                      initialValue: '${config?.ipSustainedLimit ?? 1000}',
                      onFieldSubmitted: (value) async {
                        final intValue = int.tryParse(value);
                        if (intValue != null && intValue > 0) {
                          await ref
                              .read(dosProtectionProvider(tenantId).notifier)
                              .updateConfig({'ip_sustained_limit': intValue});
                        }
                      },
                    ),
                    const SizedBox(height: 16),
                    SettingsField(
                      label: 'Tenant Limit',
                      helperText: 'Max requests per second for entire tenant',
                      icon: Icons.groups,
                      initialValue: '${config?.tenantLimit ?? 10000}',
                      onFieldSubmitted: (value) async {
                        final intValue = int.tryParse(value);
                        if (intValue != null && intValue > 0) {
                          await ref
                              .read(dosProtectionProvider(tenantId).notifier)
                              .updateConfig({'tenant_limit': intValue});
                        }
                      },
                    ),

                    const Divider(height: 32),

                    // Advanced features section
                    Text(
                      'Advanced Detection',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: AppTheme.primary,
                          ),
                    ),
                    const SizedBox(height: 16),

                    _buildFeatureToggle(
                      tenantId,
                      'Adaptive Thresholds',
                      'Learn normal traffic patterns using EMA',
                      Icons.auto_graph,
                      config?.adaptiveEnabled ?? true,
                      'adaptive_enabled',
                      isDark,
                    ),
                    const SizedBox(height: 12),
                    _buildFeatureToggle(
                      tenantId,
                      'Slowloris Detection',
                      'Detect slow-read attacks before connection exhaustion',
                      Icons.timer,
                      config?.slowlorisEnabled ?? true,
                      'slowloris_enabled',
                      isDark,
                    ),
                    const SizedBox(height: 12),
                    _buildFeatureToggle(
                      tenantId,
                      'DDoS Detection',
                      'Fingerprint clustering to detect distributed attacks',
                      Icons.hub,
                      config?.ddosDetectionEnabled ?? true,
                      'ddos_detection_enabled',
                      isDark,
                    ),

                    const Divider(height: 32),

                    // Auto-block settings
                    Text(
                      'Auto-Block Escalation',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: AppTheme.primary,
                          ),
                    ),
                    const SizedBox(height: 16),

                    SettingsField(
                      label: 'Auto-Block Threshold',
                      helperText: 'Number of violations before auto-blocking',
                      icon: Icons.gavel,
                      initialValue: '${config?.autoBlockThreshold ?? 5}',
                      onFieldSubmitted: (value) async {
                        final intValue = int.tryParse(value);
                        if (intValue != null && intValue > 0) {
                          await ref
                              .read(dosProtectionProvider(tenantId).notifier)
                              .updateConfig({'auto_block_threshold': intValue});
                        }
                      },
                    ),
                    const SizedBox(height: 16),
                    SettingsField(
                      label: 'Auto-Block Duration',
                      helperText: 'How long to block offending IPs',
                      icon: Icons.timer_off,
                      initialValue: '${config?.autoBlockDurationSecs ?? 3600}',
                      suffix: 'seconds',
                      onFieldSubmitted: (value) async {
                        final intValue = int.tryParse(value);
                        if (intValue != null && intValue > 0) {
                          await ref
                              .read(dosProtectionProvider(tenantId).notifier)
                              .updateConfig({'auto_block_duration_secs': intValue});
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildConfigRow(
    String title,
    String subtitle,
    IconData icon,
    Widget trailing,
    bool isDark,
  ) {
    return Row(
      children: [
        Icon(icon, size: 20, color: isDark ? Colors.white54 : Colors.black54),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
              ),
            ],
          ),
        ),
        trailing,
      ],
    );
  }

  Widget _buildModeSelector(String tenantId, String currentMode, bool isDark) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? Colors.white10 : Colors.grey[200],
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildModeButton(tenantId, currentMode, 'off', 'Off', Colors.grey, isDark),
          _buildModeButton(tenantId, currentMode, 'warn', 'Warn', Colors.amber, isDark),
          _buildModeButton(tenantId, currentMode, 'throttle', 'Throttle', Colors.orange, isDark),
          _buildModeButton(tenantId, currentMode, 'block', 'Block', Colors.red, isDark),
        ],
      ),
    );
  }

  Widget _buildModeButton(
    String tenantId,
    String currentMode,
    String mode,
    String label,
    Color color,
    bool isDark,
  ) {
    final isSelected = currentMode.toLowerCase() == mode;
    return Semantics(
      button: true,
      identifier: 'dos-mode-$mode',
      selected: isSelected,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () async {
            if (!isSelected) {
              await ref
                  .read(dosProtectionProvider(tenantId).notifier)
                  .setMode(mode);
            }
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: isSelected ? color.withAlpha(isDark ? 80 : 60) : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                color: isSelected ? color : (isDark ? Colors.white54 : Colors.black54),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFeatureToggle(
    String tenantId,
    String title,
    String subtitle,
    IconData icon,
    bool enabled,
    String configKey,
    bool isDark,
  ) {
    return Row(
      children: [
        Icon(icon, size: 18, color: isDark ? Colors.white54 : Colors.black54),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w500)),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 11,
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
              ),
            ],
          ),
        ),
        Semantics(
          identifier: 'dos-$configKey',
          toggled: enabled,
          excludeSemantics: true,
          child: Switch(
            value: enabled,
            onChanged: (value) async {
              await ref
                  .read(dosProtectionProvider(tenantId).notifier)
                  .updateConfig({configKey: value});
            },
            activeTrackColor: AppTheme.primary.withAlpha(100),
            activeThumbColor: AppTheme.primary,
          ),
        ),
      ],
    );
  }

  Widget _buildBlockedIpsPanel(String tenantId, DosProtectionState state, bool isDark) {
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
                    color: AppTheme.error.withAlpha(25),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Icon(Icons.block, color: AppTheme.error, size: 16),
                ),
                const SizedBox(width: 8),
                Text(
                  'Blocked IPs',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.add, size: 18),
                  onPressed: () => _showBlockIpDialog(context, tenantId),
                  tooltip: 'Block IP manually',
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (state.blockedIps.isEmpty)
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.check_circle_outline,
                        size: 32,
                        color: isDark ? Colors.white24 : Colors.black26,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'No blocked IPs',
                        style: TextStyle(
                          color: isDark ? Colors.white38 : Colors.black38,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              Expanded(
                child: ListView.separated(
                  itemCount: state.blockedIps.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final block = state.blockedIps[index];
                    return _buildBlockedIpEntry(tenantId, block, isDark);
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBlockedIpEntry(String tenantId, DosBlockedIp block, bool isDark) {
    final remainingMins = (block.remainingSecs / 60).ceil();
    final timeText = remainingMins > 60
        ? '${(remainingMins / 60).toStringAsFixed(1)}h'
        : '${remainingMins}m';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  block.ip,
                  style: const TextStyle(
                    fontWeight: FontWeight.w500,
                    fontFamily: 'monospace',
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: AppTheme.primary.withAlpha(25),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        block.reason,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w500,
                          color: AppTheme.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (block.penaltyLevel > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: Colors.orange.withAlpha(25),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          'Level ${block.penaltyLevel}',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w500,
                            color: Colors.orange,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                timeText,
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? Colors.white54 : Colors.black54,
                ),
              ),
              Text(
                'remaining',
                style: TextStyle(
                  fontSize: 10,
                  color: isDark ? Colors.white38 : Colors.black38,
                ),
              ),
            ],
          ),
          const SizedBox(width: 8),
          IconButton(
            icon: Icon(Icons.close, size: 16, color: Colors.grey),
            onPressed: () async {
              await ref
                  .read(dosProtectionProvider(tenantId).notifier)
                  .unblockIp(block.ip);
            },
            tooltip: 'Unblock',
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  Widget _buildTopOffendersPanel(DosProtectionState state, bool isDark) {
    final offenders = state.status?.topOffenders ?? state.metricsSummary?.topOffenders ?? [];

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
                    color: Colors.orange.withAlpha(25),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Icon(Icons.warning_amber, color: Colors.orange, size: 16),
                ),
                const SizedBox(width: 8),
                Text(
                  'Top Offenders',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (offenders.isEmpty)
              Expanded(
                child: Center(
                  child: Text(
                    'No offenders yet',
                    style: TextStyle(
                      color: isDark ? Colors.white38 : Colors.black38,
                    ),
                  ),
                ),
              )
            else
              Expanded(
                child: ListView.builder(
                  itemCount: offenders.length,
                  itemBuilder: (context, index) {
                    final offender = offenders[index];
                    final ip = offender['ip'] as String? ?? '';
                    final count = offender['count'] as int? ?? 0;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Text(
                            '${index + 1}.',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: isDark ? Colors.white54 : Colors.black54,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              ip,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.red.withAlpha(25),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              _formatNumber(count),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Colors.red,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionsPanel(String tenantId, DosProtectionState state, bool isDark) {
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
                  child: Icon(Icons.build, color: Colors.purple, size: 16),
                ),
                const SizedBox(width: 8),
                Text(
                  'Actions',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _showResetCountersDialog(context, tenantId),
                icon: const Icon(Icons.restart_alt, size: 16),
                label: const Text('Reset Rate Limit Counters'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.orange,
                  side: BorderSide(color: Colors.orange.withAlpha(180)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showBlockIpDialog(BuildContext context, String tenantId) async {
    final ipController = TextEditingController();
    final reasonController = TextEditingController(text: 'Manual block');
    int durationHours = 24;

    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Block IP Address'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: ipController,
                decoration: const InputDecoration(
                  labelText: 'IP Address',
                  hintText: 'e.g., 192.168.1.100',
                ),
                autofocus: true,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: reasonController,
                decoration: const InputDecoration(
                  labelText: 'Reason',
                  hintText: 'Reason for blocking',
                ),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<int>(
                initialValue: durationHours,
                decoration: const InputDecoration(
                  labelText: 'Duration',
                  hintText: 'Select duration',
                ),
                items: const [
                  DropdownMenuItem(value: 1, child: Text('1 hour')),
                  DropdownMenuItem(value: 6, child: Text('6 hours')),
                  DropdownMenuItem(value: 24, child: Text('1 day')),
                  DropdownMenuItem(value: 168, child: Text('7 days')),
                  DropdownMenuItem(value: 720, child: Text('30 days')),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setState(() => durationHours = value);
                  }
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Block'),
            ),
          ],
        ),
      ),
    );

    if (result == true && ipController.text.isNotEmpty) {
      await ref
          .read(dosProtectionProvider(tenantId).notifier)
          .blockIp(ipController.text, reasonController.text, durationHours * 3600);
    }
  }

  Future<void> _showResetCountersDialog(BuildContext context, String tenantId) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset Rate Limit Counters'),
        content: const Text(
          'This will reset all rate limit counters for all IPs. '
          'IPs that were blocked will remain blocked until their duration expires.\n\n'
          'Are you sure you want to continue?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.orange),
            child: const Text('Reset Counters'),
          ),
        ],
      ),
    );

    if (result == true) {
      await ref.read(dosProtectionProvider(tenantId).notifier).resetCounters();
    }
  }

  String _formatNumber(int number) {
    if (number >= 1000000) {
      return '${(number / 1000000).toStringAsFixed(1)}M';
    } else if (number >= 1000) {
      return '${(number / 1000).toStringAsFixed(1)}K';
    }
    return '$number';
  }
}
