import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/api_client.dart';
import 'auth_provider.dart';

/// Represents a Redis key with its type and value
class RedisKey {
  final String key;
  final String type;
  final dynamic value;
  final int? ttl;

  const RedisKey({
    required this.key,
    required this.type,
    this.value,
    this.ttl,
  });

  factory RedisKey.fromJson(Map<String, dynamic> json) {
    return RedisKey(
      key: json['key'] as String? ?? '',
      type: json['type'] as String? ?? 'string',
      value: json['value'],
      ttl: json['ttl'] as int?,
    );
  }

  /// Get a display-friendly representation of the value
  String get displayValue {
    if (value == null) return '(nil)';
    if (value is List) {
      return '(${value.length} items)';
    }
    if (value is Map) {
      return '(${(value as Map).length} fields)';
    }
    return value.toString();
  }

  /// Check if value is a complex type that needs special display
  bool get isComplex => value is List || value is Map;
}

/// Result of a pub/sub publish operation
class PublishResult {
  final String channel;
  final Map<String, dynamic> message;
  final bool success;
  final String? error;
  final DateTime timestamp;

  PublishResult({
    required this.channel,
    required this.message,
    required this.success,
    this.error,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();
}

/// State for the raw key browser
class RawBrowserState {
  final List<String> keys;
  final Map<String, RedisKey> loadedKeys;
  final String? selectedKey;
  final String searchPattern;
  final bool isLoading;
  final bool isLoadingKey;
  final String? error;
  final List<CommandResult> commandHistory;
  final List<PublishResult> publishHistory;

  const RawBrowserState({
    this.keys = const [],
    this.loadedKeys = const {},
    this.selectedKey,
    this.searchPattern = 'fh:*',
    this.isLoading = false,
    this.isLoadingKey = false,
    this.error,
    this.commandHistory = const [],
    this.publishHistory = const [],
  });

  RawBrowserState copyWith({
    List<String>? keys,
    Map<String, RedisKey>? loadedKeys,
    String? selectedKey,
    String? searchPattern,
    bool? isLoading,
    bool? isLoadingKey,
    String? error,
    List<CommandResult>? commandHistory,
    List<PublishResult>? publishHistory,
  }) {
    return RawBrowserState(
      keys: keys ?? this.keys,
      loadedKeys: loadedKeys ?? this.loadedKeys,
      selectedKey: selectedKey ?? this.selectedKey,
      searchPattern: searchPattern ?? this.searchPattern,
      isLoading: isLoading ?? this.isLoading,
      isLoadingKey: isLoadingKey ?? this.isLoadingKey,
      error: error,
      commandHistory: commandHistory ?? this.commandHistory,
      publishHistory: publishHistory ?? this.publishHistory,
    );
  }

  /// Get the currently selected key data
  RedisKey? get selectedKeyData =>
      selectedKey != null ? loadedKeys[selectedKey] : null;

  /// Group keys by prefix for tree view
  Map<String, List<String>> get groupedKeys {
    final groups = <String, List<String>>{};
    for (final key in keys) {
      final parts = key.split(':');
      final prefix = parts.length > 1 ? parts.sublist(0, 2).join(':') : key;
      groups.putIfAbsent(prefix, () => []).add(key);
    }
    return groups;
  }
}

/// Result of a raw Redis command
class CommandResult {
  final String command;
  final dynamic result;
  final String? error;
  final DateTime timestamp;

  CommandResult({
    required this.command,
    this.result,
    this.error,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  bool get isSuccess => error == null;

  String get displayResult {
    if (error != null) return 'ERROR: $error';
    if (result == null) return '(nil)';
    if (result is List) {
      if ((result as List).isEmpty) return '(empty list)';
      return (result as List)
          .asMap()
          .entries
          .map((e) => '${e.key + 1}) ${e.value}')
          .join('\n');
    }
    if (result is Map) {
      return (result as Map)
          .entries
          .map((e) => '${e.key}: ${e.value}')
          .join('\n');
    }
    return result.toString();
  }
}

/// Notifier for raw key browser state
class RawBrowserNotifier extends StateNotifier<RawBrowserState> {
  final ApiClient _apiClient;

  RawBrowserNotifier(this._apiClient) : super(const RawBrowserState());

  /// Search for keys matching a pattern
  Future<void> searchKeys(String pattern) async {
    state = state.copyWith(
      isLoading: true,
      error: null,
      searchPattern: pattern,
    );

    try {
      final response = await _apiClient.scanKeys(pattern: pattern);
      final keys = (response['keys'] as List?)?.cast<String>() ?? [];
      keys.sort();

      state = state.copyWith(
        keys: keys,
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
    }
  }

  /// Load a specific key's value
  Future<void> loadKey(String key) async {
    state = state.copyWith(
      isLoadingKey: true,
      selectedKey: key,
      error: null,
    );

    try {
      final response = await _apiClient.getKey(key);
      final redisKey = RedisKey(
        key: key,
        type: response['type'] as String? ?? 'string',
        value: response['value'],
        ttl: response['ttl'] as int?,
      );

      final newLoadedKeys = Map<String, RedisKey>.from(state.loadedKeys);
      newLoadedKeys[key] = redisKey;

      state = state.copyWith(
        loadedKeys: newLoadedKeys,
        isLoadingKey: false,
      );
    } catch (e) {
      state = state.copyWith(
        isLoadingKey: false,
        error: e.toString(),
      );
    }
  }

  /// Set a key's value
  Future<bool> setKey(String key, String value, {String type = 'string'}) async {
    try {
      await _apiClient.setKey(key, value, type: type);
      await loadKey(key);
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  /// Delete a key
  Future<bool> deleteKey(String key) async {
    try {
      await _apiClient.deleteKey(key);

      final newKeys = List<String>.from(state.keys)..remove(key);
      final newLoadedKeys = Map<String, RedisKey>.from(state.loadedKeys)
        ..remove(key);

      state = state.copyWith(
        keys: newKeys,
        loadedKeys: newLoadedKeys,
        selectedKey: state.selectedKey == key ? null : state.selectedKey,
      );
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  /// Execute a raw Redis command
  Future<void> executeCommand(String command) async {
    try {
      final response = await _apiClient.executeCommand(command);
      final newHistory = [
        CommandResult(
          command: command,
          result: response['result'],
        ),
        ...state.commandHistory,
      ];

      state = state.copyWith(commandHistory: newHistory.take(50).toList());
    } catch (e) {
      final newHistory = [
        CommandResult(
          command: command,
          error: e.toString(),
        ),
        ...state.commandHistory,
      ];

      state = state.copyWith(commandHistory: newHistory.take(50).toList());
    }
  }

  /// Clear selection
  void clearSelection() {
    state = state.copyWith(selectedKey: null);
  }

  /// Clear command history
  void clearHistory() {
    state = state.copyWith(commandHistory: []);
  }

  /// Clear error
  void clearError() {
    state = state.copyWith(error: null);
  }

  /// Publish a message to a Redis channel
  Future<bool> publishMessage(String channel, Map<String, dynamic> message) async {
    try {
      await _apiClient.publishMessage(channel, message);
      final newHistory = [
        PublishResult(
          channel: channel,
          message: message,
          success: true,
        ),
        ...state.publishHistory,
      ];

      state = state.copyWith(publishHistory: newHistory.take(20).toList());
      return true;
    } catch (e) {
      final newHistory = [
        PublishResult(
          channel: channel,
          message: message,
          success: false,
          error: e.toString(),
        ),
        ...state.publishHistory,
      ];

      state = state.copyWith(publishHistory: newHistory.take(20).toList());
      return false;
    }
  }

  /// Clear publish history
  void clearPublishHistory() {
    state = state.copyWith(publishHistory: []);
  }
}

/// Provider for raw browser state
final rawBrowserProvider =
    StateNotifierProvider<RawBrowserNotifier, RawBrowserState>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return RawBrowserNotifier(apiClient);
});
