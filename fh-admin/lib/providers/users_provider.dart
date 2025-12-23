import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/api_client.dart';
import 'auth_provider.dart';

/// Represents an operational user within a tenant
class TenantUser {
  final String id;
  final String username;
  final String role; // 'admin' or 'operator'
  final bool enabled;
  final int? createdAt;
  final int? lastLogin;

  const TenantUser({
    required this.id,
    required this.username,
    required this.role,
    this.enabled = true,
    this.createdAt,
    this.lastLogin,
  });

  factory TenantUser.fromJson(Map<String, dynamic> json) {
    return TenantUser(
      id: json['id'] as String,
      username: json['username'] as String,
      role: json['role'] as String? ?? 'operator',
      enabled: json['enabled'] as bool? ?? true,
      createdAt: json['created_at'] as int?,
      lastLogin: json['last_login'] as int?,
    );
  }

  bool get isAdmin => role == 'admin';
  bool get isOperator => role == 'operator';
}

/// State for user management
class UsersState {
  final List<TenantUser> users;
  final bool isLoading;
  final String? error;

  const UsersState({
    this.users = const [],
    this.isLoading = false,
    this.error,
  });

  UsersState copyWith({
    List<TenantUser>? users,
    bool? isLoading,
    String? error,
  }) {
    return UsersState(
      users: users ?? this.users,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }
}

/// Notifier for managing tenant users
class UsersNotifier extends StateNotifier<UsersState> {
  final ApiClient apiClient;
  final String? tenantId;

  UsersNotifier(this.apiClient, this.tenantId) : super(const UsersState()) {
    if (tenantId != null) {
      loadUsers();
    }
  }

  Future<void> loadUsers() async {
    if (tenantId == null) return;

    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.listUsers(tenantId!);
      final usersList = (result['users'] as List<dynamic>?)
              ?.map((u) => TenantUser.fromJson(u as Map<String, dynamic>))
              .toList() ??
          [];

      state = state.copyWith(users: usersList, isLoading: false);
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
    }
  }

  Future<bool> createUser({
    required String username,
    required String password,
    required String role,
  }) async {
    if (tenantId == null) return false;

    state = state.copyWith(isLoading: true, error: null);

    try {
      await apiClient.createUser(
        tenantId!,
        username: username,
        password: password,
        role: role,
      );
      await loadUsers();
      return true;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
      return false;
    }
  }

  Future<bool> deleteUser(String userId) async {
    if (tenantId == null) return false;

    state = state.copyWith(isLoading: true, error: null);

    try {
      await apiClient.deleteUser(tenantId!, userId);
      await loadUsers();
      return true;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
      return false;
    }
  }

  Future<bool> updateUserPassword(String userId, String password) async {
    if (tenantId == null) return false;

    state = state.copyWith(isLoading: true, error: null);

    try {
      await apiClient.updateUserPassword(tenantId!, userId, password);
      state = state.copyWith(isLoading: false);
      return true;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
      return false;
    }
  }

  Future<bool> setUserEnabled(String userId, bool enabled) async {
    if (tenantId == null) return false;

    state = state.copyWith(isLoading: true, error: null);

    try {
      await apiClient.updateUserEnabled(tenantId!, userId, enabled);
      await loadUsers();
      return true;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
      return false;
    }
  }

  void clearError() {
    state = state.copyWith(error: null);
  }
}

/// Provider for users state
final usersProvider = StateNotifierProvider<UsersNotifier, UsersState>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  final tenantId = ref.watch(currentTenantIdProvider);
  return UsersNotifier(apiClient, tenantId);
});
