import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/api_service.dart';

/// API service provider
final apiServiceProvider = Provider<ApiService>((ref) {
  // Default to localhost for development, can be configured via environment
  const baseUrl = String.fromEnvironment(
    'API_URL',
    defaultValue: 'http://localhost:8080',
  );
  return ApiService(baseUrl: baseUrl);
});

/// Authentication state
class AuthState {
  final bool isAuthenticated;
  final bool isLoading;
  final String? userId;
  final String? email;
  final String? token;
  final bool isDeveloper;
  final String? error;

  const AuthState({
    this.isAuthenticated = false,
    this.isLoading = false,
    this.userId,
    this.email,
    this.token,
    this.isDeveloper = false,
    this.error,
  });

  AuthState copyWith({
    bool? isAuthenticated,
    bool? isLoading,
    String? userId,
    String? email,
    String? token,
    bool? isDeveloper,
    String? error,
  }) {
    return AuthState(
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      isLoading: isLoading ?? this.isLoading,
      userId: userId ?? this.userId,
      email: email ?? this.email,
      token: token ?? this.token,
      isDeveloper: isDeveloper ?? this.isDeveloper,
      error: error,
    );
  }

  AuthState clearError() {
    return AuthState(
      isAuthenticated: isAuthenticated,
      isLoading: isLoading,
      userId: userId,
      email: email,
      token: token,
      isDeveloper: isDeveloper,
      error: null,
    );
  }
}

/// Auth state notifier with API integration
class AuthStateNotifier extends StateNotifier<AuthState> {
  final ApiService _api;

  AuthStateNotifier(this._api) : super(const AuthState());

  /// Initialize auth state from stored token
  Future<void> initialize() async {
    state = state.copyWith(isLoading: true);

    try {
      await _api.loadToken();

      if (_api.token != null) {
        // Validate token by fetching user info
        final userInfo = await _api.getCurrentUser();
        state = AuthState(
          isAuthenticated: true,
          isLoading: false,
          userId: userInfo.customer.id,
          email: userInfo.customer.email,
          token: _api.token,
          isDeveloper: userInfo.customer.isDeveloper,
        );
      } else {
        state = const AuthState(isLoading: false);
      }
    } catch (e) {
      // Token invalid or expired
      await _api.clearToken();
      state = const AuthState(isLoading: false);
    }
  }

  /// Register new account
  Future<bool> register({
    required String email,
    required String password,
  }) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final response = await _api.register(email: email, password: password);

      if (response.success && response.customer != null) {
        state = AuthState(
          isAuthenticated: true,
          isLoading: false,
          userId: response.customer!.id,
          email: response.customer!.email,
          token: response.token,
          isDeveloper: response.customer!.isDeveloper,
        );
        return true;
      } else {
        state = state.copyWith(
          isLoading: false,
          error: response.error ?? 'Registration failed',
        );
        return false;
      }
    } on ApiException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
      return false;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: 'Registration failed: $e');
      return false;
    }
  }

  /// Login with email/password
  Future<bool> login({
    required String email,
    required String password,
  }) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final response = await _api.login(email: email, password: password);

      if (response.success && response.customer != null) {
        state = AuthState(
          isAuthenticated: true,
          isLoading: false,
          userId: response.customer!.id,
          email: response.customer!.email,
          token: response.token,
          isDeveloper: response.customer!.isDeveloper,
        );
        return true;
      } else {
        state = state.copyWith(
          isLoading: false,
          error: response.error ?? 'Login failed',
        );
        return false;
      }
    } on ApiException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
      return false;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: 'Login failed: $e');
      return false;
    }
  }

  /// Logout
  Future<void> logout() async {
    await _api.logout();
    state = const AuthState();
  }

  /// Clear error message
  void clearError() {
    state = state.clearError();
  }
}

/// Auth state provider
final authStateProvider = StateNotifierProvider<AuthStateNotifier, AuthState>(
  (ref) {
    final api = ref.watch(apiServiceProvider);
    return AuthStateNotifier(api);
  },
);

/// Provider to check if user is authenticated
final isAuthenticatedProvider = Provider<bool>((ref) {
  return ref.watch(authStateProvider).isAuthenticated;
});

/// Provider to check if user is a developer
final isDeveloperProvider = Provider<bool>((ref) {
  return ref.watch(authStateProvider).isDeveloper;
});
