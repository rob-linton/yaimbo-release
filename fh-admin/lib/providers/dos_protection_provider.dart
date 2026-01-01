import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/api_client.dart';
import 'auth_provider.dart';

/// DoS protection configuration
class DosConfig {
  final bool enabled;
  final String mode; // off, warn, throttle, block
  final int ipBurstLimit;
  final int ipSustainedLimit;
  final int tenantLimit;
  final bool adaptiveEnabled;
  final bool slowlorisEnabled;
  final int slowlorisThreshold;
  final bool ddosDetectionEnabled;
  final int autoBlockThreshold;
  final int autoBlockDurationSecs;

  DosConfig({
    required this.enabled,
    required this.mode,
    required this.ipBurstLimit,
    required this.ipSustainedLimit,
    required this.tenantLimit,
    required this.adaptiveEnabled,
    required this.slowlorisEnabled,
    required this.slowlorisThreshold,
    required this.ddosDetectionEnabled,
    required this.autoBlockThreshold,
    required this.autoBlockDurationSecs,
  });

  factory DosConfig.fromJson(Map<String, dynamic> json) {
    return DosConfig(
      enabled: json['enabled'] as bool? ?? false,
      mode: json['mode'] as String? ?? 'block',
      ipBurstLimit: json['ip_burst_limit'] as int? ?? 100,
      ipSustainedLimit: json['ip_sustained_limit'] as int? ?? 1000,
      tenantLimit: json['tenant_limit'] as int? ?? 10000,
      adaptiveEnabled: json['adaptive_enabled'] as bool? ?? true,
      slowlorisEnabled: json['slowloris_enabled'] as bool? ?? true,
      slowlorisThreshold: json['slowloris_threshold'] as int? ?? 5,
      ddosDetectionEnabled: json['ddos_detection_enabled'] as bool? ?? true,
      autoBlockThreshold: json['auto_block_threshold'] as int? ?? 5,
      autoBlockDurationSecs: json['auto_block_duration_secs'] as int? ?? 3600,
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'mode': mode,
        'ip_burst_limit': ipBurstLimit,
        'ip_sustained_limit': ipSustainedLimit,
        'tenant_limit': tenantLimit,
        'adaptive_enabled': adaptiveEnabled,
        'slowloris_enabled': slowlorisEnabled,
        'slowloris_threshold': slowlorisThreshold,
        'ddos_detection_enabled': ddosDetectionEnabled,
        'auto_block_threshold': autoBlockThreshold,
        'auto_block_duration_secs': autoBlockDurationSecs,
      };

  DosConfig copyWith({
    bool? enabled,
    String? mode,
    int? ipBurstLimit,
    int? ipSustainedLimit,
    int? tenantLimit,
    bool? adaptiveEnabled,
    bool? slowlorisEnabled,
    int? slowlorisThreshold,
    bool? ddosDetectionEnabled,
    int? autoBlockThreshold,
    int? autoBlockDurationSecs,
  }) {
    return DosConfig(
      enabled: enabled ?? this.enabled,
      mode: mode ?? this.mode,
      ipBurstLimit: ipBurstLimit ?? this.ipBurstLimit,
      ipSustainedLimit: ipSustainedLimit ?? this.ipSustainedLimit,
      tenantLimit: tenantLimit ?? this.tenantLimit,
      adaptiveEnabled: adaptiveEnabled ?? this.adaptiveEnabled,
      slowlorisEnabled: slowlorisEnabled ?? this.slowlorisEnabled,
      slowlorisThreshold: slowlorisThreshold ?? this.slowlorisThreshold,
      ddosDetectionEnabled: ddosDetectionEnabled ?? this.ddosDetectionEnabled,
      autoBlockThreshold: autoBlockThreshold ?? this.autoBlockThreshold,
      autoBlockDurationSecs:
          autoBlockDurationSecs ?? this.autoBlockDurationSecs,
    );
  }
}

/// DoS protection real-time status
class DosStatus {
  final String threatLevel; // normal, low, medium, high, critical
  final int blockedIpsCount;
  final int totalBlocked;
  final int totalThrottled;
  final List<Map<String, dynamic>> topOffenders;

  DosStatus({
    required this.threatLevel,
    required this.blockedIpsCount,
    required this.totalBlocked,
    required this.totalThrottled,
    required this.topOffenders,
  });

  factory DosStatus.fromJson(Map<String, dynamic> json) {
    return DosStatus(
      threatLevel: json['threat_level'] as String? ?? 'normal',
      blockedIpsCount: json['blocked_ips_count'] as int? ?? 0,
      totalBlocked: json['total_blocked'] as int? ?? 0,
      totalThrottled: json['total_throttled'] as int? ?? 0,
      topOffenders: (json['top_offenders'] as List<dynamic>?)
              ?.map((e) => e as Map<String, dynamic>)
              .toList() ??
          [],
    );
  }
}

/// Blocked IP entry
class DosBlockedIp {
  final String ip;
  final String reason;
  final int blockedAt;
  final int expiresAt;
  final int penaltyLevel;
  final int remainingSecs;

  DosBlockedIp({
    required this.ip,
    required this.reason,
    required this.blockedAt,
    required this.expiresAt,
    required this.penaltyLevel,
    required this.remainingSecs,
  });

  factory DosBlockedIp.fromJson(Map<String, dynamic> json) {
    return DosBlockedIp(
      ip: json['ip'] as String? ?? '',
      reason: json['reason'] as String? ?? 'Unknown',
      blockedAt: json['blocked_at'] as int? ?? 0,
      expiresAt: json['expires_at'] as int? ?? 0,
      penaltyLevel: json['penalty_level'] as int? ?? 0,
      remainingSecs: json['remaining_secs'] as int? ?? 0,
    );
  }
}

/// DoS metrics summary
class DosMetricsSummary {
  final String mode;
  final bool enabled;
  final int totalBlocked;
  final int totalThrottled;
  final int activeBlocks;
  final List<Map<String, dynamic>> topOffenders;
  final List<Map<String, dynamic>> recentBlocks;

  DosMetricsSummary({
    required this.mode,
    required this.enabled,
    required this.totalBlocked,
    required this.totalThrottled,
    required this.activeBlocks,
    required this.topOffenders,
    required this.recentBlocks,
  });

  factory DosMetricsSummary.fromJson(Map<String, dynamic> json) {
    return DosMetricsSummary(
      mode: json['mode'] as String? ?? 'block',
      enabled: json['enabled'] as bool? ?? false,
      totalBlocked: json['total_blocked'] as int? ?? 0,
      totalThrottled: json['total_throttled'] as int? ?? 0,
      activeBlocks: json['active_blocks'] as int? ?? 0,
      topOffenders: (json['top_offenders'] as List<dynamic>?)
              ?.map((e) => e as Map<String, dynamic>)
              .toList() ??
          [],
      recentBlocks: (json['recent_blocks'] as List<dynamic>?)
              ?.map((e) => e as Map<String, dynamic>)
              .toList() ??
          [],
    );
  }
}

/// DoS protection state
class DosProtectionState {
  final DosConfig? config;
  final DosStatus? status;
  final List<DosBlockedIp> blockedIps;
  final DosMetricsSummary? metricsSummary;
  final bool isLoading;
  final String? error;

  DosProtectionState({
    this.config,
    this.status,
    this.blockedIps = const [],
    this.metricsSummary,
    this.isLoading = false,
    this.error,
  });

  DosProtectionState copyWith({
    DosConfig? config,
    DosStatus? status,
    List<DosBlockedIp>? blockedIps,
    DosMetricsSummary? metricsSummary,
    bool? isLoading,
    String? error,
  }) {
    return DosProtectionState(
      config: config ?? this.config,
      status: status ?? this.status,
      blockedIps: blockedIps ?? this.blockedIps,
      metricsSummary: metricsSummary ?? this.metricsSummary,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }
}

/// DoS protection provider
class DosProtectionNotifier extends StateNotifier<DosProtectionState> {
  final ApiClient _apiClient;
  final String _tenantId;

  DosProtectionNotifier(this._apiClient, this._tenantId)
      : super(DosProtectionState());

  Future<void> loadAll() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      await Future.wait([
        loadConfig(),
        loadStatus(),
        loadBlockedIps(),
        loadMetricsSummary(),
      ]);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    } finally {
      state = state.copyWith(isLoading: false);
    }
  }

  Future<void> loadConfig() async {
    try {
      final data = await _apiClient.get('/api/tenants/$_tenantId/dos');
      final config = DosConfig.fromJson(data);
      state = state.copyWith(config: config);
    } catch (e) {
      state = state.copyWith(error: 'Failed to load DoS config: $e');
    }
  }

  Future<void> loadStatus() async {
    try {
      final data = await _apiClient.get('/api/tenants/$_tenantId/dos/status');
      final status = DosStatus.fromJson(data);
      state = state.copyWith(status: status);
    } catch (e) {
      // Status may not be available if DoS is not enabled
    }
  }

  Future<void> loadBlockedIps() async {
    try {
      final data = await _apiClient.get('/api/tenants/$_tenantId/dos/blocks');
      final blocks = (data['blocks'] as List<dynamic>?)
              ?.map((e) => DosBlockedIp.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [];
      state = state.copyWith(blockedIps: blocks);
    } catch (e) {
      // Blocks may not be available
    }
  }

  Future<void> loadMetricsSummary() async {
    try {
      final data =
          await _apiClient.get('/api/tenants/$_tenantId/metrics/dos-summary');
      final summary = DosMetricsSummary.fromJson(data);
      state = state.copyWith(metricsSummary: summary);
    } catch (e) {
      // Summary may not be available
    }
  }

  Future<bool> updateConfig(Map<String, dynamic> updates) async {
    try {
      await _apiClient.put('/api/tenants/$_tenantId/dos', updates);
      await loadConfig();
      return true;
    } catch (e) {
      state = state.copyWith(error: 'Failed to update config: $e');
      return false;
    }
  }

  Future<bool> setEnabled(bool enabled) async {
    return updateConfig({'enabled': enabled});
  }

  Future<bool> setMode(String mode) async {
    return updateConfig({'mode': mode});
  }

  Future<bool> blockIp(String ip, String reason, int durationSecs) async {
    try {
      await _apiClient.post('/api/tenants/$_tenantId/dos/blocks', {
        'ip': ip,
        'reason': reason,
        'duration_secs': durationSecs,
      });
      await loadBlockedIps();
      await loadStatus();
      return true;
    } catch (e) {
      state = state.copyWith(error: 'Failed to block IP: $e');
      return false;
    }
  }

  Future<bool> unblockIp(String ip) async {
    try {
      final encodedIp = Uri.encodeComponent(ip);
      await _apiClient.delete('/api/tenants/$_tenantId/dos/blocks/$encodedIp');
      await loadBlockedIps();
      await loadStatus();
      return true;
    } catch (e) {
      state = state.copyWith(error: 'Failed to unblock IP: $e');
      return false;
    }
  }

  Future<bool> resetCounters() async {
    try {
      await _apiClient.post('/api/tenants/$_tenantId/dos/reset-counters', {});
      await loadAll();
      return true;
    } catch (e) {
      state = state.copyWith(error: 'Failed to reset counters: $e');
      return false;
    }
  }
}

/// Provider for DoS protection state
final dosProtectionProvider = StateNotifierProvider.family<
    DosProtectionNotifier, DosProtectionState, String>(
  (ref, tenantId) {
    final apiClient = ref.watch(apiClientProvider);
    return DosProtectionNotifier(apiClient, tenantId);
  },
);

/// Provider that uses the current tenant from auth
final currentTenantDosProtectionProvider =
    StateNotifierProvider<DosProtectionNotifier, DosProtectionState>(
  (ref) {
    final authState = ref.watch(authProvider);
    final tenantId = authState.tenantId ?? 'default';
    final apiClient = ref.watch(apiClientProvider);
    return DosProtectionNotifier(apiClient, tenantId);
  },
);
