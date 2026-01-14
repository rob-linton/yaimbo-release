import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/api_client.dart';
import 'auth_provider.dart';

// Config state
class ConfigState {
  final Map<String, String> config;
  final Map<String, String> defaults;
  final bool isLoading;
  final String? error;
  final bool isDirty;

  const ConfigState({
    this.config = const {},
    this.defaults = const {},
    this.isLoading = false,
    this.error,
    this.isDirty = false,
  });

  ConfigState copyWith({
    Map<String, String>? config,
    Map<String, String>? defaults,
    bool? isLoading,
    String? error,
    bool? isDirty,
  }) {
    return ConfigState(
      config: config ?? this.config,
      defaults: defaults ?? this.defaults,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      isDirty: isDirty ?? this.isDirty,
    );
  }

  // Config field definitions with defaults
  static const configFields = {
    'dead_upstream_cooldown': ConfigField(
      key: 'dead_upstream_cooldown',
      label: 'Dead Upstream Cooldown',
      description: 'Seconds to wait before retrying a dead upstream',
      defaultValue: '30',
      unit: 'seconds',
    ),
    'failures_until_dead': ConfigField(
      key: 'failures_until_dead',
      label: 'Failures Until Dead',
      description: 'Number of failures before marking upstream as dead',
      defaultValue: '3',
    ),
    'health_check_timeout': ConfigField(
      key: 'health_check_timeout',
      label: 'Health Check Timeout',
      description: 'Timeout for health check requests',
      defaultValue: '5',
      unit: 'seconds',
    ),
    'default_health_check_interval': ConfigField(
      key: 'default_health_check_interval',
      label: 'Default Health Check Interval',
      description: 'Default interval between health checks',
      defaultValue: '30',
      unit: 'seconds',
    ),
    'max_retries': ConfigField(
      key: 'max_retries',
      label: 'Max Retries',
      description: 'Maximum number of retry attempts per request',
      defaultValue: '3',
    ),
    'max_body_size': ConfigField(
      key: 'max_body_size',
      label: 'Max Body Size',
      description: 'Maximum request body size allowed',
      defaultValue: '10485760',
      unit: 'bytes',
    ),
    'tenant_cache_ttl_secs': ConfigField(
      key: 'tenant_cache_ttl_secs',
      label: 'Tenant Cache TTL',
      description:
          'How long tenant configurations are cached in memory before reloading from Redis. '
          'Tenants are lazy-loaded on first request and cached for this duration. '
          'Set to 0 to disable TTL (cache until pub/sub invalidation). '
          'Lower values mean faster config propagation but more Redis reads.',
      defaultValue: '86400',
      unit: 'seconds',
    ),
    'ws_sticky_enabled': ConfigField(
      key: 'ws_sticky_enabled',
      label: 'Enable Sticky Sessions',
      description: 'Route WebSocket reconnects to the same upstream server',
      defaultValue: 'false',
      isBoolean: true,
    ),
    'ws_sticky_ttl_seconds': ConfigField(
      key: 'ws_sticky_ttl_seconds',
      label: 'Session TTL',
      description: 'How long to remember client-to-upstream mapping after disconnect',
      defaultValue: '300',
      unit: 'seconds',
    ),
    'http_sticky_enabled': ConfigField(
      key: 'http_sticky_enabled',
      label: 'Enable Sticky Sessions (HTTP)',
      description: 'Route HTTP requests from same IP to same upstream server',
      defaultValue: 'false',
      isBoolean: true,
    ),
    'http_sticky_ttl_seconds': ConfigField(
      key: 'http_sticky_ttl_seconds',
      label: 'HTTP Session TTL',
      description: 'How long to remember client-to-upstream mapping',
      defaultValue: '300',
      unit: 'seconds',
    ),
  };
}

class ConfigField {
  final String key;
  final String label;
  final String description;
  final String defaultValue;
  final String? unit;
  final bool isBoolean;

  const ConfigField({
    required this.key,
    required this.label,
    required this.description,
    required this.defaultValue,
    this.unit,
    this.isBoolean = false,
  });
}

class ConfigNotifier extends StateNotifier<ConfigState> {
  final ApiClient apiClient;
  final String tenantId;

  ConfigNotifier(this.apiClient, this.tenantId) : super(const ConfigState());

  Future<void> loadConfig() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.getConfig(tenantId);
      final config = <String, String>{};

      if (result['config'] != null) {
        final configData = result['config'] as Map<String, dynamic>;
        configData.forEach((key, value) {
          config[key] = value.toString();
        });
      }

      state = state.copyWith(config: config, isLoading: false, isDirty: false);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  void setValue(String key, String value) {
    final newConfig = Map<String, String>.from(state.config);
    if (value.isEmpty) {
      newConfig.remove(key);
    } else {
      newConfig[key] = value;
    }
    state = state.copyWith(config: newConfig, isDirty: true);
  }

  Future<bool> saveConfig() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      await apiClient.updateConfig(tenantId, state.config);
      state = state.copyWith(isLoading: false, isDirty: false);
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return false;
    }
  }

  void reset() {
    state = const ConfigState();
  }
}

final configProvider = StateNotifierProvider.family<ConfigNotifier, ConfigState, String>(
  (ref, tenantId) {
    final apiClient = ref.watch(apiClientProvider);
    return ConfigNotifier(apiClient, tenantId);
  },
);

/// Warning for approaching quota limit (80%+)
class QuotaWarning {
  final String type; // 'rps' or 'bandwidth'
  final int warningAt; // Unix timestamp
  final int current;
  final int max;

  const QuotaWarning({
    required this.type,
    required this.warningAt,
    required this.current,
    required this.max,
  });

  factory QuotaWarning.fromJson(Map<String, dynamic> json) {
    return QuotaWarning(
      type: json['type'] as String,
      warningAt: json['warning_at'] as int? ?? 0,
      current: json['current'] as int? ?? 0,
      max: json['max'] as int? ?? 0,
    );
  }

  int get percentage => max > 0 ? ((current / max) * 100).round() : 0;

  String get displayType {
    switch (type) {
      case 'rps':
        return 'RPS';
      case 'bandwidth':
        return 'Bandwidth';
      default:
        return type;
    }
  }
}

// Quota state
class QuotaState {
  final Map<String, String> quota;
  final bool isLoading;
  final String? error;
  final bool isDirty;
  final String preset; // '1', '2', '3', '4', or 'custom'
  final String? presetName; // Display name if preset is 1-4
  final int? priceMonthly; // Monthly price in cents
  final int? priceYearly; // Yearly price in cents
  final List<QuotaWarning> warnings; // Active warnings (80%+ usage)

  const QuotaState({
    this.quota = const {},
    this.isLoading = false,
    this.error,
    this.isDirty = false,
    this.preset = 'custom',
    this.presetName,
    this.priceMonthly,
    this.priceYearly,
    this.warnings = const [],
  });

  QuotaState copyWith({
    Map<String, String>? quota,
    bool? isLoading,
    String? error,
    bool? isDirty,
    String? preset,
    String? presetName,
    bool clearPresetName = false,
    int? priceMonthly,
    int? priceYearly,
    bool clearPricing = false,
    List<QuotaWarning>? warnings,
  }) {
    return QuotaState(
      quota: quota ?? this.quota,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      isDirty: isDirty ?? this.isDirty,
      preset: preset ?? this.preset,
      presetName: clearPresetName ? null : (presetName ?? this.presetName),
      priceMonthly: clearPricing ? null : (priceMonthly ?? this.priceMonthly),
      priceYearly: clearPricing ? null : (priceYearly ?? this.priceYearly),
      warnings: warnings ?? this.warnings,
    );
  }

  /// Format price in cents as a currency string (e.g., "$25.00")
  String formatPrice(int? cents) {
    if (cents == null) return '-';
    final dollars = cents / 100;
    return '\$${dollars.toStringAsFixed(cents % 100 == 0 ? 0 : 2)}';
  }

  /// Get formatted monthly price
  String get formattedMonthlyPrice => formatPrice(priceMonthly);

  /// Get formatted yearly price
  String get formattedYearlyPrice => formatPrice(priceYearly);

  /// Get display name for current preset
  String get presetDisplayName {
    if (preset == 'custom') return 'Custom';
    return presetName ?? 'Level $preset';
  }

  /// Check if there are any active warnings
  bool get hasWarnings => warnings.isNotEmpty;

  /// Get warning for a specific type
  QuotaWarning? getWarning(String type) {
    return warnings.where((w) => w.type == type).firstOrNull;
  }

  // Quota field definitions
  static const quotaFields = {
    'max_routes': QuotaField(
      key: 'max_routes',
      label: 'Max Routes',
      description: 'Maximum number of routes allowed',
      defaultValue: '10',
    ),
    'max_domains': QuotaField(
      key: 'max_domains',
      label: 'Max Domains',
      description: 'Maximum number of domains allowed',
      defaultValue: '5',
    ),
    'max_rps': QuotaField(
      key: 'max_rps',
      label: 'Max Requests/Second',
      description: 'Maximum requests per second allowed',
      defaultValue: '1000',
    ),
    'max_apikeys': QuotaField(
      key: 'max_apikeys',
      label: 'Max API Keys',
      description: 'Maximum number of API keys allowed',
      defaultValue: '5',
    ),
    'max_bandwidth': QuotaField(
      key: 'max_bandwidth',
      label: 'Max Bandwidth',
      description: 'Maximum bandwidth per month',
      defaultValue: '100',
      unit: 'GB',
    ),
  };
}

class QuotaField {
  final String key;
  final String label;
  final String description;
  final String defaultValue;
  final String? unit;

  const QuotaField({
    required this.key,
    required this.label,
    required this.description,
    required this.defaultValue,
    this.unit,
  });
}

class QuotaNotifier extends StateNotifier<QuotaState> {
  final ApiClient apiClient;
  final String tenantId;

  QuotaNotifier(this.apiClient, this.tenantId) : super(const QuotaState());

  Future<void> loadQuota() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.getQuota(tenantId);
      final quota = <String, String>{};

      if (result['quota'] != null) {
        final quotaData = result['quota'] as Map<String, dynamic>;
        quotaData.forEach((key, value) {
          quota[key] = value.toString();
        });
      }

      final preset = result['preset'] as String? ?? 'custom';
      final presetName = result['preset_name'] as String?;
      final priceMonthly = result['price_monthly'] as int?;
      final priceYearly = result['price_yearly'] as int?;

      // Parse warnings
      final warningsData = result['warnings'] as List<dynamic>? ?? [];
      final warnings = warningsData
          .map((w) => QuotaWarning.fromJson(w as Map<String, dynamic>))
          .toList();

      state = state.copyWith(
        quota: quota,
        isLoading: false,
        isDirty: false,
        preset: preset,
        presetName: presetName,
        clearPresetName: presetName == null,
        priceMonthly: priceMonthly,
        priceYearly: priceYearly,
        clearPricing: priceMonthly == null && priceYearly == null,
        warnings: warnings,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  void setValue(String key, String value) {
    final newQuota = Map<String, String>.from(state.quota);
    if (value.isEmpty) {
      newQuota.remove(key);
    } else {
      newQuota[key] = value;
    }
    // When editing values manually, switch to custom preset
    state = state.copyWith(
      quota: newQuota,
      isDirty: true,
      preset: 'custom',
      clearPresetName: true,
    );
  }

  /// Apply a preset (1, 2, 3, or 4)
  /// This sets values locally and marks dirty for save
  void applyPreset(QuotaPreset preset) {
    final newQuota = Map<String, String>.from(state.quota);
    newQuota['max_domains'] = preset.maxDomains.toString();
    newQuota['max_rps'] = preset.maxRps.toString();
    newQuota['max_bandwidth'] = preset.maxBandwidth.toString();

    state = state.copyWith(
      quota: newQuota,
      isDirty: true,
      preset: preset.level,
      presetName: preset.name,
    );
  }

  Future<bool> saveQuota() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      // If using a preset (not custom), send the preset level to backend
      if (state.preset != 'custom' && ['1', '2', '3', '4'].contains(state.preset)) {
        await apiClient.updateQuota(tenantId, {'preset': state.preset});
      } else {
        await apiClient.updateQuota(tenantId, state.quota);
      }
      state = state.copyWith(isLoading: false, isDirty: false);
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return false;
    }
  }

  /// Self-service plan change (tenant users can use this)
  /// Returns error message on failure, null on success
  Future<String?> saveQuotaSelfService() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      if (state.preset == 'custom' || !['1', '2', '3', '4'].contains(state.preset)) {
        state = state.copyWith(isLoading: false, error: 'Please select a plan');
        return 'Please select a plan';
      }

      await apiClient.updateQuotaSelfService(tenantId, state.preset);
      state = state.copyWith(isLoading: false, isDirty: false);
      return null;
    } catch (e) {
      final errorMsg = e.toString();
      state = state.copyWith(isLoading: false, error: errorMsg);
      return errorMsg;
    }
  }

  void reset() {
    state = const QuotaState();
  }
}

final quotaProvider = StateNotifierProvider.family<QuotaNotifier, QuotaState, String>(
  (ref, tenantId) {
    final apiClient = ref.watch(apiClientProvider);
    return QuotaNotifier(apiClient, tenantId);
  },
);

// API Keys state
class ApiKey {
  final String id;
  final String name;
  final String? key; // Only returned on creation
  final int? createdAt;
  final int? lastUsedAt;

  ApiKey({
    required this.id,
    required this.name,
    this.key,
    this.createdAt,
    this.lastUsedAt,
  });

  factory ApiKey.fromJson(Map<String, dynamic> json) {
    return ApiKey(
      id: json['id'] as String,
      name: json['name'] as String? ?? 'Unnamed',
      key: json['key'] as String?,
      createdAt: json['created_at'] as int?,
      lastUsedAt: json['last_used_at'] as int?,
    );
  }

  DateTime? get createdAtDateTime =>
      createdAt != null ? DateTime.fromMillisecondsSinceEpoch(createdAt! * 1000) : null;

  DateTime? get lastUsedAtDateTime =>
      lastUsedAt != null ? DateTime.fromMillisecondsSinceEpoch(lastUsedAt! * 1000) : null;
}

class ApiKeysState {
  final List<ApiKey> keys;
  final bool isLoading;
  final String? error;
  final ApiKey? newlyCreatedKey; // Temporary storage for showing the key once
  final bool hasLoaded; // Whether keys have been loaded at least once

  const ApiKeysState({
    this.keys = const [],
    this.isLoading = false,
    this.error,
    this.newlyCreatedKey,
    this.hasLoaded = false,
  });

  ApiKeysState copyWith({
    List<ApiKey>? keys,
    bool? isLoading,
    String? error,
    ApiKey? newlyCreatedKey,
    bool? hasLoaded,
  }) {
    return ApiKeysState(
      keys: keys ?? this.keys,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      newlyCreatedKey: newlyCreatedKey,
      hasLoaded: hasLoaded ?? this.hasLoaded,
    );
  }
}

class ApiKeysNotifier extends StateNotifier<ApiKeysState> {
  final ApiClient apiClient;
  final String tenantId;

  ApiKeysNotifier(this.apiClient, this.tenantId) : super(const ApiKeysState());

  Future<void> loadApiKeys() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.listApiKeys(tenantId);
      final keysJson = result['apikeys'] as List<dynamic>? ?? [];
      final keys = keysJson.map((k) => ApiKey.fromJson(k as Map<String, dynamic>)).toList();

      state = state.copyWith(keys: keys, isLoading: false, hasLoaded: true);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<ApiKey?> createApiKey({String? name}) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.createApiKey(tenantId, name: name);
      final newKey = ApiKey.fromJson(result);

      state = state.copyWith(
        keys: [...state.keys, newKey],
        isLoading: false,
        newlyCreatedKey: newKey,
      );

      return newKey;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return null;
    }
  }

  Future<bool> deleteApiKey(String keyId) async {
    try {
      await apiClient.deleteApiKey(tenantId, keyId);
      state = state.copyWith(
        keys: state.keys.where((k) => k.id != keyId).toList(),
      );
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  void clearNewlyCreatedKey() {
    state = state.copyWith(newlyCreatedKey: null);
  }
}

final apiKeysProvider = StateNotifierProvider.family<ApiKeysNotifier, ApiKeysState, String>(
  (ref, tenantId) {
    final apiClient = ref.watch(apiClientProvider);
    return ApiKeysNotifier(apiClient, tenantId);
  },
);

/// Admin API Keys Notifier (Super-Admin only, global scope)
/// Reuses ApiKey and ApiKeysState since the data structure is identical
class AdminApiKeysNotifier extends StateNotifier<ApiKeysState> {
  final ApiClient apiClient;

  AdminApiKeysNotifier(this.apiClient) : super(const ApiKeysState());

  Future<void> loadApiKeys() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.listAdminApiKeys();
      final keysJson = result['apikeys'] as List<dynamic>? ?? [];
      final keys = keysJson.map((k) => ApiKey.fromJson(k as Map<String, dynamic>)).toList();

      state = state.copyWith(keys: keys, isLoading: false, hasLoaded: true);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<ApiKey?> createApiKey({String? name}) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.createAdminApiKey(name: name);
      final newKey = ApiKey.fromJson(result);

      state = state.copyWith(
        keys: [...state.keys, newKey],
        isLoading: false,
        newlyCreatedKey: newKey,
      );

      return newKey;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return null;
    }
  }

  Future<bool> deleteApiKey(String keyId) async {
    try {
      await apiClient.deleteAdminApiKey(keyId);
      state = state.copyWith(
        keys: state.keys.where((k) => k.id != keyId).toList(),
      );
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  void clearNewlyCreatedKey() {
    state = state.copyWith(newlyCreatedKey: null);
  }
}

final adminApiKeysProvider = StateNotifierProvider<AdminApiKeysNotifier, ApiKeysState>(
  (ref) {
    final apiClient = ref.watch(apiClientProvider);
    return AdminApiKeysNotifier(apiClient);
  },
);

// ============================================================
// GLOBAL DEFAULTS (Super-Admin Only)
// ============================================================

// Global Config Defaults State
class GlobalConfigDefaultsState {
  final Map<String, String> defaults;
  final bool isLoading;
  final String? error;
  final bool isDirty;

  const GlobalConfigDefaultsState({
    this.defaults = const {},
    this.isLoading = false,
    this.error,
    this.isDirty = false,
  });

  GlobalConfigDefaultsState copyWith({
    Map<String, String>? defaults,
    bool? isLoading,
    String? error,
    bool? isDirty,
  }) {
    return GlobalConfigDefaultsState(
      defaults: defaults ?? this.defaults,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      isDirty: isDirty ?? this.isDirty,
    );
  }
}

class GlobalConfigDefaultsNotifier extends StateNotifier<GlobalConfigDefaultsState> {
  final ApiClient apiClient;

  GlobalConfigDefaultsNotifier(this.apiClient) : super(const GlobalConfigDefaultsState());

  Future<void> loadDefaults() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.getGlobalConfigDefaults();
      final defaults = <String, String>{};

      if (result['defaults'] != null) {
        final data = result['defaults'] as Map<String, dynamic>;
        data.forEach((key, value) {
          defaults[key] = value.toString();
        });
      }

      state = state.copyWith(defaults: defaults, isLoading: false, isDirty: false);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  void setValue(String key, String value) {
    final newDefaults = Map<String, String>.from(state.defaults);
    if (value.isEmpty) {
      newDefaults.remove(key);
    } else {
      newDefaults[key] = value;
    }
    state = state.copyWith(defaults: newDefaults, isDirty: true);
  }

  Future<bool> saveDefaults() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      await apiClient.updateGlobalConfigDefaults(state.defaults);
      state = state.copyWith(isLoading: false, isDirty: false);
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return false;
    }
  }

  void reset() {
    state = const GlobalConfigDefaultsState();
  }
}

final globalConfigDefaultsProvider =
    StateNotifierProvider<GlobalConfigDefaultsNotifier, GlobalConfigDefaultsState>(
  (ref) {
    final apiClient = ref.watch(apiClientProvider);
    return GlobalConfigDefaultsNotifier(apiClient);
  },
);

// ============================================================
// DOS PROTECTION DEFAULTS (Super-Admin Only, Global Settings)
// ============================================================

/// State for global DoS protection defaults
class DoSDefaultsState {
  final Map<String, String> defaults;
  final bool isLoading;
  final String? error;
  final bool isDirty;

  const DoSDefaultsState({
    this.defaults = const {},
    this.isLoading = false,
    this.error,
    this.isDirty = false,
  });

  DoSDefaultsState copyWith({
    Map<String, String>? defaults,
    bool? isLoading,
    String? error,
    bool? isDirty,
  }) {
    return DoSDefaultsState(
      defaults: defaults ?? this.defaults,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      isDirty: isDirty ?? this.isDirty,
    );
  }
}

/// Notifier for global DoS protection defaults
class DoSDefaultsNotifier extends StateNotifier<DoSDefaultsState> {
  final ApiClient apiClient;

  DoSDefaultsNotifier(this.apiClient) : super(const DoSDefaultsState());

  Future<void> loadDefaults() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.getGlobalDosDefaults();
      final defaults = <String, String>{};

      if (result['defaults'] != null) {
        final data = result['defaults'] as Map<String, dynamic>;
        data.forEach((key, value) {
          defaults[key] = value.toString();
        });
      }

      state = state.copyWith(defaults: defaults, isLoading: false, isDirty: false);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  void setValue(String key, String value) {
    final newDefaults = Map<String, String>.from(state.defaults);
    if (value.isEmpty) {
      newDefaults.remove(key);
    } else {
      newDefaults[key] = value;
    }
    state = state.copyWith(defaults: newDefaults, isDirty: true);
  }

  Future<bool> saveDefaults() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      await apiClient.updateGlobalDosDefaults(state.defaults);
      state = state.copyWith(isLoading: false, isDirty: false);
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return false;
    }
  }

  void reset() {
    state = const DoSDefaultsState();
  }
}

final dosDefaultsProvider =
    StateNotifierProvider<DoSDefaultsNotifier, DoSDefaultsState>(
  (ref) {
    final apiClient = ref.watch(apiClientProvider);
    return DoSDefaultsNotifier(apiClient);
  },
);

// ============================================================
// GEOIP DATABASE (Super-Admin Only, Global Settings)
// ============================================================

/// Status of the GeoIP database
enum GeoIpStatus {
  notConfigured,
  downloading,
  downloaded,
  loading,
  ready,
  error;

  static GeoIpStatus fromString(String? value) {
    switch (value) {
      case 'downloading':
        return GeoIpStatus.downloading;
      case 'downloaded':
        return GeoIpStatus.downloaded;
      case 'loading':
        return GeoIpStatus.loading;
      case 'ready':
        return GeoIpStatus.ready;
      case 'error':
        return GeoIpStatus.error;
      default:
        return GeoIpStatus.notConfigured;
    }
  }

  String get displayName {
    switch (this) {
      case GeoIpStatus.notConfigured:
        return 'Not Configured';
      case GeoIpStatus.downloading:
        return 'Downloading...';
      case GeoIpStatus.downloaded:
        return 'Downloaded';
      case GeoIpStatus.loading:
        return 'Loading...';
      case GeoIpStatus.ready:
        return 'Ready';
      case GeoIpStatus.error:
        return 'Error';
    }
  }
}

/// GeoIP lookup result
class GeoIpLookupResult {
  final String ip;
  final String? countryCode;
  final String? asn;

  const GeoIpLookupResult({
    required this.ip,
    this.countryCode,
    this.asn,
  });

  factory GeoIpLookupResult.fromJson(Map<String, dynamic> json) {
    return GeoIpLookupResult(
      ip: json['ip'] as String,
      countryCode: json['country_code'] as String?,
      asn: json['asn'] as String?,
    );
  }
}

/// GeoIP database state
class GeoIpState {
  final GeoIpStatus status;
  final String? error;
  final String accountId;
  final bool hasLicenseKey;
  final DateTime? lastUpdated;
  final String? countryVersion;
  final String? asnVersion;
  final int countryEntriesV4;
  final int countryEntriesV6;
  final int asnEntriesV4;
  final int asnEntriesV6;
  final bool isLoading;
  final bool isDownloading;
  final bool isLoadingDb;
  final bool isDirty;
  final GeoIpLookupResult? lastLookup;
  // Progress tracking for loading
  final String? loadingPhase; // 'starting', 'loading', 'swapping', 'complete'
  final String? loadingCurrentDb; // 'country', 'asn'
  final int loadingEntriesLoaded;
  final int loadingExpectedTotal; // Expected total entries (~6M)

  const GeoIpState({
    this.status = GeoIpStatus.notConfigured,
    this.error,
    this.accountId = '',
    this.hasLicenseKey = false,
    this.lastUpdated,
    this.countryVersion,
    this.asnVersion,
    this.countryEntriesV4 = 0,
    this.countryEntriesV6 = 0,
    this.asnEntriesV4 = 0,
    this.asnEntriesV6 = 0,
    this.isLoading = false,
    this.isDownloading = false,
    this.isLoadingDb = false,
    this.isDirty = false,
    this.lastLookup,
    this.loadingPhase,
    this.loadingCurrentDb,
    this.loadingEntriesLoaded = 0,
    this.loadingExpectedTotal = 5950000, // ~6M entries (3.1M country + 2.85M ASN)
  });

  int get totalCountryEntries => countryEntriesV4 + countryEntriesV6;
  int get totalAsnEntries => asnEntriesV4 + asnEntriesV6;

  GeoIpState copyWith({
    GeoIpStatus? status,
    String? error,
    String? accountId,
    bool? hasLicenseKey,
    DateTime? lastUpdated,
    String? countryVersion,
    String? asnVersion,
    int? countryEntriesV4,
    int? countryEntriesV6,
    int? asnEntriesV4,
    int? asnEntriesV6,
    bool? isLoading,
    bool? isDownloading,
    bool? isLoadingDb,
    bool? isDirty,
    GeoIpLookupResult? lastLookup,
    String? loadingPhase,
    String? loadingCurrentDb,
    int? loadingEntriesLoaded,
    int? loadingExpectedTotal,
  }) {
    return GeoIpState(
      status: status ?? this.status,
      error: error,
      accountId: accountId ?? this.accountId,
      hasLicenseKey: hasLicenseKey ?? this.hasLicenseKey,
      lastUpdated: lastUpdated ?? this.lastUpdated,
      countryVersion: countryVersion ?? this.countryVersion,
      asnVersion: asnVersion ?? this.asnVersion,
      countryEntriesV4: countryEntriesV4 ?? this.countryEntriesV4,
      countryEntriesV6: countryEntriesV6 ?? this.countryEntriesV6,
      asnEntriesV4: asnEntriesV4 ?? this.asnEntriesV4,
      asnEntriesV6: asnEntriesV6 ?? this.asnEntriesV6,
      isLoading: isLoading ?? this.isLoading,
      isDownloading: isDownloading ?? this.isDownloading,
      isLoadingDb: isLoadingDb ?? this.isLoadingDb,
      isDirty: isDirty ?? this.isDirty,
      lastLookup: lastLookup ?? this.lastLookup,
      loadingPhase: loadingPhase ?? this.loadingPhase,
      loadingCurrentDb: loadingCurrentDb ?? this.loadingCurrentDb,
      loadingEntriesLoaded: loadingEntriesLoaded ?? this.loadingEntriesLoaded,
      loadingExpectedTotal: loadingExpectedTotal ?? this.loadingExpectedTotal,
    );
  }
}

class GeoIpNotifier extends StateNotifier<GeoIpState> {
  final ApiClient apiClient;

  GeoIpNotifier(this.apiClient) : super(const GeoIpState());

  /// Load both settings and status
  Future<void> load() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      // Load settings and status in parallel
      final results = await Future.wait([
        apiClient.getGeoIpSettings(),
        apiClient.getGeoIpStatus(),
      ]);

      final settings = results[0];
      final status = results[1];

      // Parse last_updated timestamp
      DateTime? lastUpdated;
      final lastUpdatedStr = status['last_updated'] as String?;
      if (lastUpdatedStr != null) {
        final timestamp = int.tryParse(lastUpdatedStr);
        if (timestamp != null) {
          lastUpdated = DateTime.fromMillisecondsSinceEpoch(timestamp * 1000);
        }
      }

      // Parse entry counts
      final countryEntries = status['country_entries'] as Map<String, dynamic>? ?? {};
      final asnEntries = status['asn_entries'] as Map<String, dynamic>? ?? {};

      final geoStatus = GeoIpStatus.fromString(status['status'] as String?);

      state = state.copyWith(
        status: geoStatus,
        error: status['error'] as String?,
        accountId: settings['account_id'] as String? ?? '',
        hasLicenseKey: settings['has_license_key'] as bool? ?? false,
        lastUpdated: lastUpdated,
        countryVersion: status['country_version'] as String?,
        asnVersion: status['asn_version'] as String?,
        countryEntriesV4: countryEntries['v4'] as int? ?? 0,
        countryEntriesV6: countryEntries['v6'] as int? ?? 0,
        asnEntriesV4: asnEntries['v4'] as int? ?? 0,
        asnEntriesV6: asnEntries['v6'] as int? ?? 0,
        isLoading: false,
        isDirty: false,
      );

      // If loading is in progress (e.g., page was refreshed), start polling for progress
      if (geoStatus == GeoIpStatus.loading) {
        _startProgressPolling();
      }
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  /// Track whether we're actively polling for progress
  bool _isPolling = false;

  /// Start polling for progress updates
  void _startProgressPolling() {
    if (_isPolling) return; // Don't start multiple polling loops
    _isPolling = true;

    state = state.copyWith(isLoadingDb: true);

    _pollProgressLoop();
  }

  /// Polling loop that continues until loading is complete
  Future<void> _pollProgressLoop() async {
    while (_isPolling && mounted) {
      try {
        final progress = await apiClient.getGeoIpProgress();
        final statusStr = progress['status'] as String?;
        final progressData = progress['progress'] as Map<String, dynamic>?;

        final currentStatus = GeoIpStatus.fromString(statusStr);

        // Update state with progress info
        if (progressData != null) {
          final newEntriesLoaded = progressData['entries_loaded'] as int? ?? 0;
          // Only update if progress increased (guards against out-of-order updates)
          final entriesLoaded = newEntriesLoaded > state.loadingEntriesLoaded
              ? newEntriesLoaded
              : state.loadingEntriesLoaded;

          state = state.copyWith(
            status: currentStatus,
            loadingPhase: progressData['phase'] as String?,
            loadingCurrentDb: progressData['current_db'] as String?,
            loadingEntriesLoaded: entriesLoaded,
            loadingExpectedTotal: progressData['expected_total'] as int? ?? state.loadingExpectedTotal,
          );
        } else {
          state = state.copyWith(status: currentStatus);
        }

        // Stop polling if no longer loading
        if (currentStatus != GeoIpStatus.loading) {
          _isPolling = false;
          state = state.copyWith(isLoadingDb: false);

          // Reload full state to get updated entry counts
          if (currentStatus == GeoIpStatus.ready) {
            await load();
          }
          break;
        }
      } catch (_) {
        // Ignore polling errors, continue trying
      }

      await Future.delayed(const Duration(seconds: 1));
    }
    _isPolling = false;
  }

  /// Update account ID (marks as dirty)
  void setAccountId(String value) {
    state = state.copyWith(accountId: value, isDirty: true);
  }

  /// Save settings (account_id and optionally license_key)
  Future<bool> saveSettings({String? licenseKey}) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final settings = <String, dynamic>{
        'account_id': state.accountId,
      };
      if (licenseKey != null && licenseKey.isNotEmpty) {
        settings['license_key'] = licenseKey;
      }

      await apiClient.updateGeoIpSettings(settings);
      state = state.copyWith(
        isLoading: false,
        isDirty: false,
        hasLicenseKey: licenseKey != null && licenseKey.isNotEmpty ? true : state.hasLicenseKey,
      );
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return false;
    }
  }

  /// Download databases from MaxMind
  Future<bool> downloadDatabases() async {
    // Prevent double-clicking from starting multiple downloads
    if (state.isDownloading) {
      return false;
    }

    state = state.copyWith(
      isDownloading: true,
      status: GeoIpStatus.downloading,
      error: null,
    );

    try {
      await apiClient.downloadGeoIpDatabases();
      state = state.copyWith(
        isDownloading: false,
        status: GeoIpStatus.downloaded,
      );
      return true;
    } catch (e) {
      state = state.copyWith(
        isDownloading: false,
        status: GeoIpStatus.error,
        error: e.toString(),
      );
      return false;
    }
  }

  /// Load databases into Redis with progress polling
  Future<bool> loadDatabases() async {
    // Prevent double-clicking from starting multiple loads
    if (state.isLoadingDb) {
      return false;
    }

    state = state.copyWith(
      isLoadingDb: true,
      status: GeoIpStatus.loading,
      error: null,
      loadingPhase: 'starting',
      loadingCurrentDb: '',
      loadingEntriesLoaded: 0,
    );

    // Start the load request first, then start polling
    // This ensures the server has set status='loading' before we poll
    final loadFuture = apiClient.loadGeoIpDatabases();

    // Small delay to let the server process the request and set status
    await Future.delayed(const Duration(milliseconds: 500));

    // Start progress polling in background
    _startProgressPolling();

    try {
      final result = await loadFuture;
      _isPolling = false; // Stop background polling

      // Parse result counts
      final country = result['country'] as Map<String, dynamic>? ?? {};
      final asn = result['asn'] as Map<String, dynamic>? ?? {};

      state = state.copyWith(
        isLoadingDb: false,
        status: GeoIpStatus.ready,
        countryEntriesV4: country['v4'] as int? ?? 0,
        countryEntriesV6: country['v6'] as int? ?? 0,
        asnEntriesV4: asn['v4'] as int? ?? 0,
        asnEntriesV6: asn['v6'] as int? ?? 0,
        lastUpdated: DateTime.now(),
        loadingPhase: 'complete',
        loadingCurrentDb: '',
        loadingEntriesLoaded: (country['total'] as int? ?? 0) + (asn['total'] as int? ?? 0),
      );
      return true;
    } catch (e) {
      _isPolling = false; // Stop background polling
      state = state.copyWith(
        isLoadingDb: false,
        status: GeoIpStatus.error,
        error: e.toString(),
        loadingPhase: null,
        loadingCurrentDb: null,
        loadingEntriesLoaded: 0,
      );
      return false;
    }
  }

  /// Lookup an IP address
  Future<GeoIpLookupResult?> lookupIp(String ip) async {
    try {
      final result = await apiClient.lookupGeoIp(ip);
      final lookup = GeoIpLookupResult.fromJson(result);
      state = state.copyWith(lastLookup: lookup);
      return lookup;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return null;
    }
  }

  void reset() {
    _isPolling = false; // Stop any active polling
    state = const GeoIpState();
  }
}

final geoIpProvider = StateNotifierProvider<GeoIpNotifier, GeoIpState>(
  (ref) {
    final apiClient = ref.watch(apiClientProvider);
    return GeoIpNotifier(apiClient);
  },
);

// ============================================================
// QUOTA PRESETS (Super-Admin Only, Global Settings)
// ============================================================

/// Single quota preset (one of levels 1-4)
class QuotaPreset {
  final String level;
  final String name;
  final int maxDomains;
  final int maxRps;
  final int maxBandwidth; // bytes
  final int priceMonthly; // cents
  final int priceYearly; // cents

  const QuotaPreset({
    required this.level,
    required this.name,
    required this.maxDomains,
    required this.maxRps,
    required this.maxBandwidth,
    this.priceMonthly = 0,
    this.priceYearly = 0,
  });

  factory QuotaPreset.fromJson(String level, Map<String, dynamic> json) {
    return QuotaPreset(
      level: level,
      name: json['name'] as String? ?? 'Level $level',
      maxDomains: json['max_domains'] as int? ?? 0,
      maxRps: json['max_rps'] as int? ?? 0,
      maxBandwidth: json['max_bandwidth'] as int? ?? 0,
      priceMonthly: json['price_monthly'] as int? ?? 0,
      priceYearly: json['price_yearly'] as int? ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'max_domains': maxDomains,
    'max_rps': maxRps,
    'max_bandwidth': maxBandwidth,
    'price_monthly': priceMonthly,
    'price_yearly': priceYearly,
  };

  /// Get bandwidth in GB for display
  double get maxBandwidthGb => maxBandwidth / (1024 * 1024 * 1024);

  /// Get monthly price as dollars
  double get priceMonthlyDollars => priceMonthly / 100;

  /// Get yearly price as dollars
  double get priceYearlyDollars => priceYearly / 100;

  /// Format price for display
  String get priceMonthlyFormatted => priceMonthly == 0
      ? 'Free'
      : '\$${priceMonthlyDollars.toStringAsFixed(priceMonthlyDollars == priceMonthlyDollars.truncate() ? 0 : 2)}/mo';

  String get priceYearlyFormatted => priceYearly == 0
      ? 'Free'
      : '\$${priceYearlyDollars.toStringAsFixed(priceYearlyDollars == priceYearlyDollars.truncate() ? 0 : 2)}/yr';

  QuotaPreset copyWith({
    String? level,
    String? name,
    int? maxDomains,
    int? maxRps,
    int? maxBandwidth,
    int? priceMonthly,
    int? priceYearly,
  }) {
    return QuotaPreset(
      level: level ?? this.level,
      name: name ?? this.name,
      maxDomains: maxDomains ?? this.maxDomains,
      maxRps: maxRps ?? this.maxRps,
      maxBandwidth: maxBandwidth ?? this.maxBandwidth,
      priceMonthly: priceMonthly ?? this.priceMonthly,
      priceYearly: priceYearly ?? this.priceYearly,
    );
  }
}

/// State for quota presets management
class QuotaPresetsState {
  final Map<String, QuotaPreset> presets; // keyed by level "1", "2", "3", "4"
  final bool isLoading;
  final String? error;
  final bool isDirty;
  final bool hasAttemptedLoad; // Prevents retry loop on 403 errors

  const QuotaPresetsState({
    this.presets = const {},
    this.isLoading = false,
    this.error,
    this.isDirty = false,
    this.hasAttemptedLoad = false,
  });

  QuotaPresetsState copyWith({
    Map<String, QuotaPreset>? presets,
    bool? isLoading,
    String? error,
    bool? isDirty,
    bool? hasAttemptedLoad,
  }) {
    return QuotaPresetsState(
      presets: presets ?? this.presets,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      isDirty: isDirty ?? this.isDirty,
      hasAttemptedLoad: hasAttemptedLoad ?? this.hasAttemptedLoad,
    );
  }

  /// Get presets as a sorted list (1, 2, 3, 4)
  List<QuotaPreset> get sortedPresets {
    final levels = ['1', '2', '3', '4'];
    return levels
        .where((l) => presets.containsKey(l))
        .map((l) => presets[l]!)
        .toList();
  }
}

/// Notifier for quota presets (super-admin only)
class QuotaPresetsNotifier extends StateNotifier<QuotaPresetsState> {
  final ApiClient apiClient;

  QuotaPresetsNotifier(this.apiClient) : super(const QuotaPresetsState());

  /// Load all quota presets from backend
  Future<void> loadPresets() async {
    // Don't retry if we've already attempted and got an error (prevents 403 loop)
    if (state.hasAttemptedLoad && state.error != null) return;

    state = state.copyWith(isLoading: true, hasAttemptedLoad: true);

    try {
      final result = await apiClient.getQuotaPresets();
      final presetsMap = result['presets'] as Map<String, dynamic>? ?? {};

      final presets = <String, QuotaPreset>{};
      for (final entry in presetsMap.entries) {
        final level = entry.key;
        final data = entry.value as Map<String, dynamic>;
        presets[level] = QuotaPreset.fromJson(level, data);
      }

      state = state.copyWith(presets: presets, isLoading: false, isDirty: false, error: null);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  /// Update a preset's values
  void updatePreset(String level, {
    String? name,
    int? maxDomains,
    int? maxRps,
    int? maxBandwidth,
    int? priceMonthly,
    int? priceYearly,
  }) {
    final current = state.presets[level];
    if (current == null) return;

    final updated = current.copyWith(
      name: name,
      maxDomains: maxDomains,
      maxRps: maxRps,
      maxBandwidth: maxBandwidth,
      priceMonthly: priceMonthly,
      priceYearly: priceYearly,
    );

    final newPresets = Map<String, QuotaPreset>.from(state.presets);
    newPresets[level] = updated;
    state = state.copyWith(presets: newPresets, isDirty: true);
  }

  /// Save all presets to backend
  Future<bool> savePresets() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final presetsJson = <String, dynamic>{};
      for (final entry in state.presets.entries) {
        presetsJson[entry.key] = entry.value.toJson();
      }

      await apiClient.updateQuotaPresets(presetsJson);
      state = state.copyWith(isLoading: false, isDirty: false);
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return false;
    }
  }

  void reset() {
    state = const QuotaPresetsState();
  }
}

final quotaPresetsProvider =
    StateNotifierProvider<QuotaPresetsNotifier, QuotaPresetsState>(
  (ref) {
    final apiClient = ref.watch(apiClientProvider);
    return QuotaPresetsNotifier(apiClient);
  },
);
