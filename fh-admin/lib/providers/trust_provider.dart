import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/api_client.dart';
import 'auth_provider.dart';

/// Trust system configuration
class TrustConfig {
  final bool enabled;
  final int level0Adjustment; // Unknown
  final int level1Adjustment; // Establishing
  final int level2Adjustment; // Trusted
  final int level3Adjustment; // Suspect
  final int promoteThreshold;
  final int recoveryCooldownSecs;
  final bool behavioralEnabled;
  final bool crossSystemEnabled;

  TrustConfig({
    required this.enabled,
    required this.level0Adjustment,
    required this.level1Adjustment,
    required this.level2Adjustment,
    required this.level3Adjustment,
    required this.promoteThreshold,
    required this.recoveryCooldownSecs,
    required this.behavioralEnabled,
    required this.crossSystemEnabled,
  });

  factory TrustConfig.fromJson(Map<String, dynamic> json) {
    return TrustConfig(
      enabled: json['enabled'] as bool? ?? false,
      level0Adjustment: json['level_0_adjustment'] as int? ?? 0,
      level1Adjustment: json['level_1_adjustment'] as int? ?? 0,
      level2Adjustment: json['level_2_adjustment'] as int? ?? 5,
      level3Adjustment: json['level_3_adjustment'] as int? ?? -2,
      promoteThreshold: json['promote_threshold'] as int? ?? 100,
      recoveryCooldownSecs: json['recovery_cooldown_secs'] as int? ?? 1800,
      behavioralEnabled: json['behavioral_enabled'] as bool? ?? true,
      crossSystemEnabled: json['cross_system_enabled'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'level_0_adjustment': level0Adjustment,
        'level_1_adjustment': level1Adjustment,
        'level_2_adjustment': level2Adjustment,
        'level_3_adjustment': level3Adjustment,
        'promote_threshold': promoteThreshold,
        'recovery_cooldown_secs': recoveryCooldownSecs,
        'behavioral_enabled': behavioralEnabled,
        'cross_system_enabled': crossSystemEnabled,
      };

  TrustConfig copyWith({
    bool? enabled,
    int? level0Adjustment,
    int? level1Adjustment,
    int? level2Adjustment,
    int? level3Adjustment,
    int? promoteThreshold,
    int? recoveryCooldownSecs,
    bool? behavioralEnabled,
    bool? crossSystemEnabled,
  }) {
    return TrustConfig(
      enabled: enabled ?? this.enabled,
      level0Adjustment: level0Adjustment ?? this.level0Adjustment,
      level1Adjustment: level1Adjustment ?? this.level1Adjustment,
      level2Adjustment: level2Adjustment ?? this.level2Adjustment,
      level3Adjustment: level3Adjustment ?? this.level3Adjustment,
      promoteThreshold: promoteThreshold ?? this.promoteThreshold,
      recoveryCooldownSecs: recoveryCooldownSecs ?? this.recoveryCooldownSecs,
      behavioralEnabled: behavioralEnabled ?? this.behavioralEnabled,
      crossSystemEnabled: crossSystemEnabled ?? this.crossSystemEnabled,
    );
  }
}

/// Trust system statistics
class TrustStats {
  final int totalProfiles;
  final int unknownCount;
  final int establishingCount;
  final int trustedCount;
  final int suspectCount;
  final int maliciousCount;

  TrustStats({
    required this.totalProfiles,
    required this.unknownCount,
    required this.establishingCount,
    required this.trustedCount,
    required this.suspectCount,
    required this.maliciousCount,
  });

  factory TrustStats.fromJson(Map<String, dynamic> json) {
    return TrustStats(
      totalProfiles: json['total_profiles'] as int? ?? 0,
      unknownCount: json['unknown_count'] as int? ?? 0,
      establishingCount: json['establishing_count'] as int? ?? 0,
      trustedCount: json['trusted_count'] as int? ?? 0,
      suspectCount: json['suspect_count'] as int? ?? 0,
      maliciousCount: json['malicious_count'] as int? ?? 0,
    );
  }
}

/// Trust level change event
class TrustEvent {
  final int timestamp;
  final String ipMasked;
  final String ipHash;
  final int previousLevel;
  final String previousLevelName;
  final int newLevel;
  final String newLevelName;
  final String trigger;

  TrustEvent({
    required this.timestamp,
    required this.ipMasked,
    required this.ipHash,
    required this.previousLevel,
    required this.previousLevelName,
    required this.newLevel,
    required this.newLevelName,
    required this.trigger,
  });

  factory TrustEvent.fromJson(Map<String, dynamic> json) {
    return TrustEvent(
      timestamp: json['timestamp'] as int? ?? 0,
      ipMasked: json['ip_masked'] as String? ?? '',
      ipHash: json['ip_hash'] as String? ?? '',
      previousLevel: json['previous_level'] as int? ?? 0,
      previousLevelName: json['previous_level_name'] as String? ?? 'Unknown',
      newLevel: json['new_level'] as int? ?? 0,
      newLevelName: json['new_level_name'] as String? ?? 'Unknown',
      trigger: json['trigger'] as String? ?? 'unknown',
    );
  }
}

/// IP trust profile lookup result
class TrustLookupResult {
  final bool found;
  final String ip;
  final int? trustLevel;
  final String? trustLevelName;
  final int? cleanRequests;
  final int? warnedRequests;
  final int? blockedRequests;
  final int? lastViolation;
  final int? lastRequest;
  final int? behavioralAdjustment;

  TrustLookupResult({
    required this.found,
    required this.ip,
    this.trustLevel,
    this.trustLevelName,
    this.cleanRequests,
    this.warnedRequests,
    this.blockedRequests,
    this.lastViolation,
    this.lastRequest,
    this.behavioralAdjustment,
  });

  factory TrustLookupResult.fromJson(Map<String, dynamic> json) {
    return TrustLookupResult(
      found: json['found'] as bool? ?? false,
      ip: json['ip'] as String? ?? '',
      trustLevel: json['trust_level'] as int?,
      trustLevelName: json['trust_level_name'] as String?,
      cleanRequests: json['clean_requests'] as int?,
      warnedRequests: json['warned_requests'] as int?,
      blockedRequests: json['blocked_requests'] as int?,
      lastViolation: json['last_violation'] as int?,
      lastRequest: json['last_request'] as int?,
      behavioralAdjustment: json['behavioral_adjustment'] as int?,
    );
  }
}

/// Trust system state
class TrustState {
  final TrustConfig? config;
  final TrustStats? stats;
  final List<TrustEvent> events;
  final TrustLookupResult? lookupResult;
  final bool isLoading;
  final String? error;

  TrustState({
    this.config,
    this.stats,
    this.events = const [],
    this.lookupResult,
    this.isLoading = false,
    this.error,
  });

  TrustState copyWith({
    TrustConfig? config,
    TrustStats? stats,
    List<TrustEvent>? events,
    TrustLookupResult? lookupResult,
    bool? isLoading,
    String? error,
  }) {
    return TrustState(
      config: config ?? this.config,
      stats: stats ?? this.stats,
      events: events ?? this.events,
      lookupResult: lookupResult ?? this.lookupResult,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }
}

/// Trust system provider
class TrustNotifier extends StateNotifier<TrustState> {
  final ApiClient _apiClient;
  final String _tenantId;

  TrustNotifier(this._apiClient, this._tenantId) : super(TrustState());

  Future<void> loadAll() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      await Future.wait([
        loadConfigAndStats(),
        loadEvents(),
      ]);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    } finally {
      state = state.copyWith(isLoading: false);
    }
  }

  Future<void> loadConfigAndStats() async {
    try {
      final data = await _apiClient.get('/api/tenants/$_tenantId/trust');
      final config = TrustConfig.fromJson(data['config'] as Map<String, dynamic>);
      final stats = TrustStats.fromJson(data['stats'] as Map<String, dynamic>);
      state = state.copyWith(config: config, stats: stats);
    } catch (e) {
      state = state.copyWith(error: 'Failed to load trust config: $e');
    }
  }

  Future<void> loadStats() async {
    try {
      final data = await _apiClient.get('/api/tenants/$_tenantId/trust/stats');
      final stats = TrustStats.fromJson(data);
      state = state.copyWith(stats: stats);
    } catch (e) {
      // Stats may not be available
    }
  }

  Future<void> loadEvents({int limit = 50}) async {
    try {
      final data = await _apiClient.get('/api/tenants/$_tenantId/trust/events?limit=$limit');
      final events = (data['events'] as List<dynamic>?)
              ?.map((e) => TrustEvent.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [];
      state = state.copyWith(events: events);
    } catch (e) {
      // Events may not be available
    }
  }

  Future<bool> updateConfig(Map<String, dynamic> updates) async {
    try {
      await _apiClient.put('/api/tenants/$_tenantId/trust', updates);
      await loadConfigAndStats();
      return true;
    } catch (e) {
      state = state.copyWith(error: 'Failed to update config: $e');
      return false;
    }
  }

  Future<bool> setEnabled(bool enabled) async {
    return updateConfig({'enabled': enabled});
  }

  Future<void> lookupIp(String ip) async {
    try {
      final encodedIp = Uri.encodeComponent(ip);
      final data = await _apiClient.get('/api/tenants/$_tenantId/trust/lookup/$encodedIp');
      final result = TrustLookupResult.fromJson(data);
      state = state.copyWith(lookupResult: result);
    } catch (e) {
      state = state.copyWith(error: 'Failed to lookup IP: $e');
    }
  }

  void clearLookup() {
    state = state.copyWith(lookupResult: null);
  }

  Future<bool> resetIp(String ip) async {
    try {
      final encodedIp = Uri.encodeComponent(ip);
      await _apiClient.post('/api/tenants/$_tenantId/trust/reset/$encodedIp', {});
      await loadStats();
      await loadEvents();
      // Re-lookup to update the displayed profile
      if (state.lookupResult != null) {
        await lookupIp(ip);
      }
      return true;
    } catch (e) {
      state = state.copyWith(error: 'Failed to reset IP: $e');
      return false;
    }
  }

  Future<bool> setIpLevel(String ip, int level) async {
    try {
      final encodedIp = Uri.encodeComponent(ip);
      await _apiClient.post('/api/tenants/$_tenantId/trust/set-level/$encodedIp', {
        'level': level,
      });
      await loadStats();
      await loadEvents();
      // Re-lookup to update the displayed profile
      if (state.lookupResult != null) {
        await lookupIp(ip);
      }
      return true;
    } catch (e) {
      state = state.copyWith(error: 'Failed to set IP level: $e');
      return false;
    }
  }
}

/// Provider for trust state
final trustProvider = StateNotifierProvider.family<TrustNotifier, TrustState, String>(
  (ref, tenantId) {
    final apiClient = ref.watch(apiClientProvider);
    return TrustNotifier(apiClient, tenantId);
  },
);

/// Provider that uses the current tenant from auth
final currentTenantTrustProvider = StateNotifierProvider<TrustNotifier, TrustState>(
  (ref) {
    final authState = ref.watch(authProvider);
    final tenantId = authState.tenantId ?? 'default';
    final apiClient = ref.watch(apiClientProvider);
    return TrustNotifier(apiClient, tenantId);
  },
);

/// Helper to get trust level name
String getTrustLevelName(int level) {
  switch (level) {
    case 0:
      return 'Unknown';
    case 1:
      return 'Establishing';
    case 2:
      return 'Trusted';
    case 3:
      return 'Suspect';
    case 4:
      return 'Malicious';
    default:
      return 'Unknown';
  }
}

/// Helper to get trust level color
int getTrustLevelColorValue(int level) {
  switch (level) {
    case 0:
      return 0xFF9E9E9E; // Grey
    case 1:
      return 0xFF2196F3; // Blue
    case 2:
      return 0xFF4CAF50; // Green
    case 3:
      return 0xFFFF9800; // Orange
    case 4:
      return 0xFFF44336; // Red
    default:
      return 0xFF9E9E9E;
  }
}
