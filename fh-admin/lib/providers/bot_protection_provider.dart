import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth_provider.dart';
import '../services/api_client.dart';

/// Bot protection category model
class BotCategory {
  final String id;
  final String name;
  final String description;
  final String performance;
  final List<String> uaPatterns;
  final List<String> pathPatterns;
  final List<String> headerRules;
  final bool enabled;
  final int blockCount;

  BotCategory({
    required this.id,
    required this.name,
    required this.description,
    required this.performance,
    this.uaPatterns = const [],
    this.pathPatterns = const [],
    this.headerRules = const [],
    this.enabled = false,
    this.blockCount = 0,
  });

  factory BotCategory.fromJson(Map<String, dynamic> json, {bool enabled = false, int blockCount = 0}) {
    return BotCategory(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      description: json['description'] as String? ?? '',
      performance: json['performance'] as String? ?? 'low',
      uaPatterns: (json['ua_patterns'] as List<dynamic>?)?.cast<String>() ?? [],
      pathPatterns: (json['path_patterns'] as List<dynamic>?)?.cast<String>() ?? [],
      headerRules: (json['header_rules'] as List<dynamic>?)?.cast<String>() ?? [],
      enabled: enabled,
      blockCount: blockCount,
    );
  }

  BotCategory copyWith({bool? enabled, int? blockCount}) {
    return BotCategory(
      id: id,
      name: name,
      description: description,
      performance: performance,
      uaPatterns: uaPatterns,
      pathPatterns: pathPatterns,
      headerRules: headerRules,
      enabled: enabled ?? this.enabled,
      blockCount: blockCount ?? this.blockCount,
    );
  }
}

/// Bot block entry model
class BotBlockEntry {
  final DateTime timestamp;
  final String ip;
  final String category;
  final String path;

  BotBlockEntry({
    required this.timestamp,
    required this.ip,
    required this.category,
    required this.path,
  });

  factory BotBlockEntry.fromJson(Map<String, dynamic> json) {
    return BotBlockEntry(
      timestamp: DateTime.fromMillisecondsSinceEpoch((json['ts'] as int? ?? 0) * 1000),
      ip: json['ip'] as String? ?? '',
      category: json['category'] as String? ?? '',
      path: json['path'] as String? ?? '',
    );
  }
}

/// Auto-block mode: off, warn (monitor only), or block (active blocking)
enum AutoBlockMode {
  off,   // Disabled - no tracking or blocking
  warn,  // Monitor only - track what would be blocked but don't block
  block, // Active - actually block IPs that exceed threshold
}

/// Auto-block configuration model
class AutoBlockConfig {
  final AutoBlockMode mode;
  final int threshold;
  final int durationHours;
  final String resetMode;
  final int lastReset;

  const AutoBlockConfig({
    this.mode = AutoBlockMode.off,
    this.threshold = 25,
    this.durationHours = 24,
    this.resetMode = 'daily',
    this.lastReset = 0,
  });

  factory AutoBlockConfig.fromJson(Map<String, dynamic> json) {
    // Parse mode - support both new 'mode' field and legacy 'enabled' boolean
    AutoBlockMode mode;
    if (json.containsKey('mode')) {
      final modeStr = json['mode'] as String? ?? 'off';
      mode = AutoBlockMode.values.firstWhere(
        (m) => m.name == modeStr,
        orElse: () => AutoBlockMode.off,
      );
    } else {
      // Legacy: convert enabled boolean to mode
      mode = (json['enabled'] as bool? ?? false) ? AutoBlockMode.block : AutoBlockMode.off;
    }

    return AutoBlockConfig(
      mode: mode,
      threshold: json['threshold'] as int? ?? 25,
      durationHours: json['duration_hours'] as int? ?? 24,
      resetMode: json['reset_mode'] as String? ?? 'daily',
      lastReset: json['last_reset'] as int? ?? 0,
    );
  }

  AutoBlockConfig copyWith({
    AutoBlockMode? mode,
    int? threshold,
    int? durationHours,
    String? resetMode,
    int? lastReset,
  }) {
    return AutoBlockConfig(
      mode: mode ?? this.mode,
      threshold: threshold ?? this.threshold,
      durationHours: durationHours ?? this.durationHours,
      resetMode: resetMode ?? this.resetMode,
      lastReset: lastReset ?? this.lastReset,
    );
  }

  /// Whether auto-blocking is enabled (warn or block mode)
  bool get enabled => mode != AutoBlockMode.off;

  /// Whether we're in warn-only mode (monitor but don't block)
  bool get isWarnMode => mode == AutoBlockMode.warn;

  /// Whether we're actively blocking
  bool get isBlockMode => mode == AutoBlockMode.block;

  /// Returns the threshold preset name based on current value
  String get presetName {
    switch (threshold) {
      case 10:
        return 'Strict';
      case 25:
        return 'Moderate';
      case 50:
        return 'Permissive';
      case 100:
        return 'Very Permissive';
      case 0:
        return 'Disabled';
      default:
        return 'Custom ($threshold)';
    }
  }

  /// Returns human-readable duration
  String get durationLabel {
    if (durationHours == 1) return '1 hour';
    if (durationHours < 24) return '$durationHours hours';
    if (durationHours == 24) return '1 day';
    if (durationHours == 168) return '7 days';
    if (durationHours == 720) return '30 days';
    return '$durationHours hours';
  }

  /// Returns human-readable mode label
  String get modeLabel {
    switch (mode) {
      case AutoBlockMode.off:
        return 'Off';
      case AutoBlockMode.warn:
        return 'Warn';
      case AutoBlockMode.block:
        return 'Block';
    }
  }
}

/// Bot protection state
class BotProtectionState {
  final List<BotCategory> categories;
  final List<String> enabledCategories;
  final List<String> whitelist;
  final List<BotBlockEntry> recentBlocks;
  final int totalBlocks;
  final AutoBlockConfig autoBlockConfig;
  final bool isLoading;
  final String? error;

  BotProtectionState({
    this.categories = const [],
    this.enabledCategories = const [],
    this.whitelist = const [],
    this.recentBlocks = const [],
    this.totalBlocks = 0,
    this.autoBlockConfig = const AutoBlockConfig(),
    this.isLoading = false,
    this.error,
  });

  BotProtectionState copyWith({
    List<BotCategory>? categories,
    List<String>? enabledCategories,
    List<String>? whitelist,
    List<BotBlockEntry>? recentBlocks,
    int? totalBlocks,
    AutoBlockConfig? autoBlockConfig,
    bool? isLoading,
    String? error,
  }) {
    return BotProtectionState(
      categories: categories ?? this.categories,
      enabledCategories: enabledCategories ?? this.enabledCategories,
      whitelist: whitelist ?? this.whitelist,
      recentBlocks: recentBlocks ?? this.recentBlocks,
      totalBlocks: totalBlocks ?? this.totalBlocks,
      autoBlockConfig: autoBlockConfig ?? this.autoBlockConfig,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }
}

/// Bot protection notifier
class BotProtectionNotifier extends StateNotifier<BotProtectionState> {
  final ApiClient _apiClient;
  final String _tenantId;

  BotProtectionNotifier(this._apiClient, this._tenantId) : super(BotProtectionState());

  Future<void> load() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      // Load all available signatures
      final signaturesData = await _apiClient.get('/api/bot-signatures');
      final categoriesList = (signaturesData['categories'] as List<dynamic>?) ?? [];

      // Load tenant config
      final configData = await _apiClient.get('/api/tenants/$_tenantId/bot-protection');
      final enabledCategories = (configData['enabled_categories'] as List<dynamic>?)?.cast<String>() ?? [];
      final whitelist = (configData['whitelist'] as List<dynamic>?)?.cast<String>() ?? [];
      final categoryStats = (configData['category_stats'] as Map<String, dynamic>?) ?? {};
      final totalBlocks = configData['total_blocks'] as int? ?? 0;

      // Build categories with enabled state and block counts
      final categories = categoriesList.map((json) {
        final cat = BotCategory.fromJson(json as Map<String, dynamic>);
        final enabled = enabledCategories.contains(cat.id);
        final blockCount = categoryStats[cat.id] as int? ?? 0;
        return cat.copyWith(enabled: enabled, blockCount: blockCount);
      }).toList();

      // Load recent blocks
      final blocksData = await _apiClient.get('/api/tenants/$_tenantId/bot-protection/recent-blocks');
      final blocksList = (blocksData['blocks'] as List<dynamic>?) ?? [];
      final recentBlocks = blocksList.map((json) => BotBlockEntry.fromJson(json as Map<String, dynamic>)).toList();

      // Load auto-block configuration
      final autoBlockData = await _apiClient.getAutoBlockConfig(_tenantId);
      final autoBlockConfig = AutoBlockConfig.fromJson(autoBlockData);

      state = BotProtectionState(
        categories: categories,
        enabledCategories: enabledCategories,
        whitelist: whitelist,
        recentBlocks: recentBlocks,
        totalBlocks: totalBlocks,
        autoBlockConfig: autoBlockConfig,
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> toggleCategory(String categoryId, bool enabled) async {
    try {
      await _apiClient.put(
        '/api/tenants/$_tenantId/bot-protection/categories/$categoryId',
        {'enabled': enabled},
      );

      // Update local state
      final updatedCategories = state.categories.map((cat) {
        if (cat.id == categoryId) {
          return cat.copyWith(enabled: enabled);
        }
        return cat;
      }).toList();

      final updatedEnabled = enabled
          ? [...state.enabledCategories, categoryId]
          : state.enabledCategories.where((id) => id != categoryId).toList();

      state = state.copyWith(
        categories: updatedCategories,
        enabledCategories: updatedEnabled,
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> addWhitelist(String type, String pattern) async {
    try {
      await _apiClient.post(
        '/api/tenants/$_tenantId/bot-protection/whitelist',
        {'type': type, 'pattern': pattern},
      );

      final entry = '$type:$pattern';
      state = state.copyWith(
        whitelist: [...state.whitelist, entry],
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> removeWhitelist(String entry) async {
    try {
      await _apiClient.delete(
        '/api/tenants/$_tenantId/bot-protection/whitelist/${Uri.encodeComponent(entry)}',
      );

      state = state.copyWith(
        whitelist: state.whitelist.where((e) => e != entry).toList(),
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> updateAutoBlockConfig(AutoBlockConfig config) async {
    try {
      await _apiClient.updateAutoBlockConfig(
        _tenantId,
        mode: config.mode.name,
        threshold: config.threshold,
        durationHours: config.durationHours,
        resetMode: config.resetMode,
      );

      state = state.copyWith(autoBlockConfig: config);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> resetAutoBlockCounts() async {
    try {
      await _apiClient.resetAutoBlockCounts(_tenantId);

      // Update local state with new lastReset timestamp
      state = state.copyWith(
        autoBlockConfig: state.autoBlockConfig.copyWith(
          lastReset: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        ),
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }
}

/// Provider for bot protection state
final botProtectionProvider = StateNotifierProvider.family<BotProtectionNotifier, BotProtectionState, String>(
  (ref, tenantId) {
    final apiClient = ref.watch(apiClientProvider);
    return BotProtectionNotifier(apiClient, tenantId);
  },
);
