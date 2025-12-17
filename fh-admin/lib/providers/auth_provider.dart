import 'dart:html' as html;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/api_client.dart';

// Auth state
class AuthState {
  final bool isAuthenticated;
  final bool isLoading;
  final String? tenantId;
  final bool isSuperAdmin;
  final String? error;

  const AuthState({
    this.isAuthenticated = false,
    this.isLoading = false,
    this.tenantId,
    this.isSuperAdmin = false,
    this.error,
  });

  AuthState copyWith({
    bool? isAuthenticated,
    bool? isLoading,
    String? tenantId,
    bool? isSuperAdmin,
    String? error,
  }) {
    return AuthState(
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      isLoading: isLoading ?? this.isLoading,
      tenantId: tenantId ?? this.tenantId,
      isSuperAdmin: isSuperAdmin ?? this.isSuperAdmin,
      error: error,
    );
  }
}

// API client provider
final apiClientProvider = Provider<ApiClient>((ref) {
  // In production, backend serves Flutter web, so same origin works
  // In development, Flutter runs on port 3000, backend on port 8888
  final origin = html.window.location.origin;
  final baseUrl = origin.contains(':3000')
      ? origin.replaceFirst(':3000', ':8888')
      : origin;
  return ApiClient(baseUrl: baseUrl);
});

// Auth notifier
class AuthNotifier extends StateNotifier<AuthState> {
  final ApiClient apiClient;

  AuthNotifier(this.apiClient) : super(const AuthState()) {
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    final token = html.window.localStorage['fh_admin_token'];
    if (token != null && token.isNotEmpty) {
      state = state.copyWith(isLoading: true);
      apiClient.setToken(token);

      try {
        final session = await apiClient.getSession();
        state = AuthState(
          isAuthenticated: true,
          tenantId: session['tenant_id'] as String?,
          isSuperAdmin: session['is_super_admin'] as bool? ?? false,
        );
      } catch (e) {
        // Token invalid, clear it
        html.window.localStorage.remove('fh_admin_token');
        apiClient.setToken(null);
        state = const AuthState();
      }
    }
  }

  Future<bool> loginAsTenant(String tenantId, String password) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.loginTenant(tenantId, password);
      final token = result['token'] as String;

      // Store token
      html.window.localStorage['fh_admin_token'] = token;
      apiClient.setToken(token);

      state = AuthState(
        isAuthenticated: true,
        tenantId: result['tenant_id'] as String?,
        isSuperAdmin: result['is_super_admin'] as bool? ?? false,
      );

      return true;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
      return false;
    }
  }

  Future<bool> loginAsSuperAdmin(String password) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.loginSuperAdmin(password);
      final token = result['token'] as String;

      // Store token
      html.window.localStorage['fh_admin_token'] = token;
      apiClient.setToken(token);

      state = AuthState(
        isAuthenticated: true,
        tenantId: result['tenant_id'] as String?,
        isSuperAdmin: result['is_super_admin'] as bool? ?? false,
      );

      return true;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
      return false;
    }
  }

  Future<void> logout() async {
    try {
      await apiClient.logout();
    } catch (_) {
      // Ignore errors on logout
    }

    html.window.localStorage.remove('fh_admin_token');
    apiClient.setToken(null);
    state = const AuthState();
  }

  void clearError() {
    state = state.copyWith(error: null);
  }
}

// Auth provider
final authProvider = StateNotifierProvider<AuthNotifier, AuthState>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return AuthNotifier(apiClient);
});

// Convenience providers
final isAuthenticatedProvider = Provider<bool>((ref) {
  return ref.watch(authProvider).isAuthenticated;
});

final isSuperAdminProvider = Provider<bool>((ref) {
  return ref.watch(authProvider).isSuperAdmin;
});

final currentTenantIdProvider = Provider<String?>((ref) {
  return ref.watch(authProvider).tenantId;
});
