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
  };
}

class ConfigField {
  final String key;
  final String label;
  final String description;
  final String defaultValue;
  final String? unit;

  const ConfigField({
    required this.key,
    required this.label,
    required this.description,
    required this.defaultValue,
    this.unit,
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

// Quota state
class QuotaState {
  final Map<String, String> quota;
  final bool isLoading;
  final String? error;
  final bool isDirty;

  const QuotaState({
    this.quota = const {},
    this.isLoading = false,
    this.error,
    this.isDirty = false,
  });

  QuotaState copyWith({
    Map<String, String>? quota,
    bool? isLoading,
    String? error,
    bool? isDirty,
  }) {
    return QuotaState(
      quota: quota ?? this.quota,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      isDirty: isDirty ?? this.isDirty,
    );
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

      state = state.copyWith(quota: quota, isLoading: false, isDirty: false);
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
    state = state.copyWith(quota: newQuota, isDirty: true);
  }

  Future<bool> saveQuota() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      await apiClient.updateQuota(tenantId, state.quota);
      state = state.copyWith(isLoading: false, isDirty: false);
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return false;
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

  const ApiKeysState({
    this.keys = const [],
    this.isLoading = false,
    this.error,
    this.newlyCreatedKey,
  });

  ApiKeysState copyWith({
    List<ApiKey>? keys,
    bool? isLoading,
    String? error,
    ApiKey? newlyCreatedKey,
  }) {
    return ApiKeysState(
      keys: keys ?? this.keys,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      newlyCreatedKey: newlyCreatedKey,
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

      state = state.copyWith(keys: keys, isLoading: false);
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

// Global Quota Defaults State
class GlobalQuotaDefaultsState {
  final Map<String, String> defaults;
  final bool isLoading;
  final String? error;
  final bool isDirty;

  const GlobalQuotaDefaultsState({
    this.defaults = const {},
    this.isLoading = false,
    this.error,
    this.isDirty = false,
  });

  GlobalQuotaDefaultsState copyWith({
    Map<String, String>? defaults,
    bool? isLoading,
    String? error,
    bool? isDirty,
  }) {
    return GlobalQuotaDefaultsState(
      defaults: defaults ?? this.defaults,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      isDirty: isDirty ?? this.isDirty,
    );
  }
}

class GlobalQuotaDefaultsNotifier extends StateNotifier<GlobalQuotaDefaultsState> {
  final ApiClient apiClient;

  GlobalQuotaDefaultsNotifier(this.apiClient) : super(const GlobalQuotaDefaultsState());

  Future<void> loadDefaults() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.getGlobalQuotaDefaults();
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
      await apiClient.updateGlobalQuotaDefaults(state.defaults);
      state = state.copyWith(isLoading: false, isDirty: false);
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return false;
    }
  }

  void reset() {
    state = const GlobalQuotaDefaultsState();
  }
}

final globalQuotaDefaultsProvider =
    StateNotifierProvider<GlobalQuotaDefaultsNotifier, GlobalQuotaDefaultsState>(
  (ref) {
    final apiClient = ref.watch(apiClientProvider);
    return GlobalQuotaDefaultsNotifier(apiClient);
  },
);
