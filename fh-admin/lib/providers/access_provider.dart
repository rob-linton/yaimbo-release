import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth_provider.dart';
import '../services/api_client.dart';

/// Represents a user authorized to access this instance
class AccessUser {
  final String customerId;
  final String email;
  final DateTime? addedAt;
  final String? addedBy;

  AccessUser({
    required this.customerId,
    required this.email,
    this.addedAt,
    this.addedBy,
  });

  factory AccessUser.fromJson(Map<String, dynamic> json) {
    return AccessUser(
      customerId: json['customer_id'] as String,
      email: json['email'] as String? ?? '',
      addedAt: json['added_at'] != null
          ? DateTime.fromMillisecondsSinceEpoch(
              (json['added_at'] as int) * 1000,
            )
          : null,
      addedBy: json['added_by'] as String?,
    );
  }

  /// Check if this is the initial setup user
  bool get isSetupUser => addedBy == '__setup__';

  /// Check if this is a migrated user
  bool get isMigratedUser => addedBy == '__migration__';
}

/// Result of looking up a portal user
class LookupResult {
  final bool found;
  final String? customerId;
  final String email;

  LookupResult({
    required this.found,
    this.customerId,
    required this.email,
  });

  factory LookupResult.fromJson(Map<String, dynamic> json) {
    return LookupResult(
      found: json['found'] as bool? ?? false,
      customerId: json['customer_id'] as String?,
      email: json['email'] as String? ?? '',
    );
  }
}

/// State for access list management
class AccessListState {
  final List<AccessUser> users;
  final bool isLoading;
  final String? error;
  final LookupResult? lookupResult;
  final bool isLookingUp;

  AccessListState({
    this.users = const [],
    this.isLoading = false,
    this.error,
    this.lookupResult,
    this.isLookingUp = false,
  });

  AccessListState copyWith({
    List<AccessUser>? users,
    bool? isLoading,
    String? error,
    LookupResult? lookupResult,
    bool clearLookupResult = false,
    bool? isLookingUp,
  }) {
    return AccessListState(
      users: users ?? this.users,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      lookupResult: clearLookupResult ? null : (lookupResult ?? this.lookupResult),
      isLookingUp: isLookingUp ?? this.isLookingUp,
    );
  }

  /// Check if the list only has one user (prevent lockout)
  bool get hasOnlyOneUser => users.length <= 1;

  /// Check if a customer is in the list
  bool isAuthorized(String customerId) {
    return users.any((u) => u.customerId == customerId);
  }
}

/// Notifier for managing the instance access list
class AccessListNotifier extends StateNotifier<AccessListState> {
  final ApiClient _apiClient;

  AccessListNotifier(this._apiClient) : super(AccessListState());

  /// Load the access list from the server
  Future<void> load() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final data = await _apiClient.getAccessList();
      final usersList = (data['users'] as List<dynamic>?) ?? [];

      final users = usersList
          .map((json) => AccessUser.fromJson(json as Map<String, dynamic>))
          .toList();

      state = AccessListState(
        users: users,
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  /// Lookup a portal user by email
  Future<LookupResult?> lookupUser(String email) async {
    state = state.copyWith(isLookingUp: true, error: null, clearLookupResult: true);

    try {
      final data = await _apiClient.lookupAccessUser(email);
      final result = LookupResult.fromJson(data);
      state = state.copyWith(lookupResult: result, isLookingUp: false);
      return result;
    } catch (e) {
      state = state.copyWith(isLookingUp: false, error: e.toString());
      return null;
    }
  }

  /// Add a user to the access list
  Future<bool> addUser({
    required String customerId,
    required String email,
  }) async {
    try {
      await _apiClient.addAccessUser(
        customerId: customerId,
        email: email,
      );

      // Reload the list to get the full user data
      await load();

      // Clear the lookup result
      state = state.copyWith(clearLookupResult: true);

      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  /// Remove a user from the access list
  Future<bool> removeUser(String customerId) async {
    // Prevent removing the last user
    if (state.hasOnlyOneUser) {
      state = state.copyWith(
        error: 'Cannot remove the last user - this would lock you out of the instance',
      );
      return false;
    }

    try {
      await _apiClient.removeAccessUser(customerId);

      // Update local state
      state = state.copyWith(
        users: state.users.where((u) => u.customerId != customerId).toList(),
      );

      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  /// Clear the lookup result
  void clearLookupResult() {
    state = state.copyWith(clearLookupResult: true);
  }

  /// Clear any error
  void clearError() {
    state = state.copyWith(error: null);
  }
}

/// Provider for the access list
final accessListProvider = StateNotifierProvider<AccessListNotifier, AccessListState>(
  (ref) {
    final apiClient = ref.watch(apiClientProvider);
    return AccessListNotifier(apiClient);
  },
);
