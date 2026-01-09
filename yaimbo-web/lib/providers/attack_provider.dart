import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/api_service.dart';
import 'auth_provider.dart';

/// Attack dashboard state
class AttackState {
  final bool isLoading;
  final String? error;
  final AttackMapData? mapData;
  final AttackStats? stats;
  final List<Map<String, dynamic>> timeline;
  final String selectedTimeRange;
  final String? selectedAttackType; // null = all, 'bot', 'waf', 'dos'

  const AttackState({
    this.isLoading = false,
    this.error,
    this.mapData,
    this.stats,
    this.timeline = const [],
    this.selectedTimeRange = '24h',
    this.selectedAttackType,
  });

  AttackState copyWith({
    bool? isLoading,
    String? error,
    AttackMapData? mapData,
    AttackStats? stats,
    List<Map<String, dynamic>>? timeline,
    String? selectedTimeRange,
    String? selectedAttackType,
    bool clearError = false,
    bool clearAttackType = false,
  }) {
    return AttackState(
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      mapData: mapData ?? this.mapData,
      stats: stats ?? this.stats,
      timeline: timeline ?? this.timeline,
      selectedTimeRange: selectedTimeRange ?? this.selectedTimeRange,
      selectedAttackType: clearAttackType ? null : (selectedAttackType ?? this.selectedAttackType),
    );
  }
}

/// Attack state notifier for developer dashboard
class AttackStateNotifier extends StateNotifier<AttackState> {
  final ApiService _api;
  final bool _isDeveloper;

  AttackStateNotifier(this._api, this._isDeveloper) : super(const AttackState());

  /// Load attack map data
  Future<void> loadMapData() async {
    state = state.copyWith(isLoading: true, clearError: true);

    try {
      final mapData = _isDeveloper
          ? await _api.getDevAttackMap(timeRange: state.selectedTimeRange)
          : await _api.getPublicAttackMap(timeRange: state.selectedTimeRange);

      state = state.copyWith(
        isLoading: false,
        mapData: mapData,
      );
    } on ApiException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: 'Failed to load attack map: $e');
    }
  }

  /// Load attack stats (public only)
  Future<void> loadStats() async {
    try {
      final stats = await _api.getPublicAttackStats();
      state = state.copyWith(stats: stats);
    } on ApiException catch (e) {
      state = state.copyWith(error: e.message);
    } catch (e) {
      state = state.copyWith(error: 'Failed to load attack stats: $e');
    }
  }

  /// Load attack timeline (developer only)
  Future<void> loadTimeline() async {
    if (!_isDeveloper) return;

    try {
      final timeline = await _api.getDevAttackTimeline(timeRange: state.selectedTimeRange);
      state = state.copyWith(timeline: timeline);
    } on ApiException catch (e) {
      state = state.copyWith(error: e.message);
    } catch (e) {
      state = state.copyWith(error: 'Failed to load attack timeline: $e');
    }
  }

  /// Load all data
  Future<void> loadAll() async {
    state = state.copyWith(isLoading: true, clearError: true);

    try {
      // Load map data and stats in parallel
      final futures = <Future>[
        _isDeveloper
            ? _api.getDevAttackMap(timeRange: state.selectedTimeRange)
            : _api.getPublicAttackMap(timeRange: state.selectedTimeRange),
        _api.getPublicAttackStats(),
      ];

      if (_isDeveloper) {
        futures.add(_api.getDevAttackTimeline(timeRange: state.selectedTimeRange));
      }

      final results = await Future.wait(futures);

      state = state.copyWith(
        isLoading: false,
        mapData: results[0] as AttackMapData,
        stats: results[1] as AttackStats,
        timeline: _isDeveloper ? results[2] as List<Map<String, dynamic>> : [],
      );
    } on ApiException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: 'Failed to load attack data: $e');
    }
  }

  /// Set time range and reload data
  Future<void> setTimeRange(String timeRange) async {
    if (state.selectedTimeRange == timeRange) return;
    state = state.copyWith(selectedTimeRange: timeRange);
    await loadMapData();
  }

  /// Set attack type filter
  void setAttackType(String? attackType) {
    if (attackType == state.selectedAttackType) return;
    state = state.copyWith(
      selectedAttackType: attackType,
      clearAttackType: attackType == null,
    );
  }

  /// Get filtered flows based on attack type
  List<AttackFlow> get filteredFlows {
    final flows = state.mapData?.flows ?? [];
    final attackType = state.selectedAttackType;

    if (attackType == null) return flows;

    return flows.where((flow) {
      switch (attackType) {
        case 'bot':
          return flow.bot > 0;
        case 'waf':
          return flow.waf > 0;
        case 'dos':
          return flow.dos > 0;
        default:
          return true;
      }
    }).toList();
  }

  /// Clear error
  void clearError() {
    state = state.copyWith(clearError: true);
  }
}

/// Public attack state provider (no auth required)
final publicAttackStateProvider = StateNotifierProvider<AttackStateNotifier, AttackState>(
  (ref) {
    final api = ref.watch(apiServiceProvider);
    return AttackStateNotifier(api, false);
  },
);

/// Developer attack state provider (auth required)
final devAttackStateProvider = StateNotifierProvider<AttackStateNotifier, AttackState>(
  (ref) {
    final api = ref.watch(apiServiceProvider);
    return AttackStateNotifier(api, true);
  },
);

/// Time range options for the attack map
const attackTimeRanges = {
  '1h': 'Last Hour',
  '6h': 'Last 6 Hours',
  '24h': 'Last 24 Hours',
  '7d': 'Last 7 Days',
  '30d': 'Last 30 Days',
};

/// Attack type filter options
const attackTypeFilters = {
  null: 'All Attacks',
  'bot': 'Bot Protection',
  'waf': 'WAF/CRS',
  'dos': 'DoS Protection',
};
