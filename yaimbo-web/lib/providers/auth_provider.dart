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
  final bool isInitialized;
  final String? userId;
  final String? email;
  final String? token;
  final bool isDeveloper;
  final String? error;
  final bool verificationRequired;
  final String? pendingVerificationEmail;

  const AuthState({
    this.isAuthenticated = false,
    this.isLoading = false,
    this.isInitialized = false,
    this.userId,
    this.email,
    this.token,
    this.isDeveloper = false,
    this.error,
    this.verificationRequired = false,
    this.pendingVerificationEmail,
  });

  AuthState copyWith({
    bool? isAuthenticated,
    bool? isLoading,
    bool? isInitialized,
    String? userId,
    String? email,
    String? token,
    bool? isDeveloper,
    String? error,
    bool? verificationRequired,
    String? pendingVerificationEmail,
  }) {
    return AuthState(
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      isLoading: isLoading ?? this.isLoading,
      isInitialized: isInitialized ?? this.isInitialized,
      userId: userId ?? this.userId,
      email: email ?? this.email,
      token: token ?? this.token,
      isDeveloper: isDeveloper ?? this.isDeveloper,
      error: error,
      verificationRequired: verificationRequired ?? this.verificationRequired,
      pendingVerificationEmail: pendingVerificationEmail ?? this.pendingVerificationEmail,
    );
  }

  AuthState clearError() {
    return AuthState(
      isAuthenticated: isAuthenticated,
      isLoading: isLoading,
      isInitialized: isInitialized,
      userId: userId,
      email: email,
      token: token,
      isDeveloper: isDeveloper,
      error: null,
      verificationRequired: verificationRequired,
      pendingVerificationEmail: pendingVerificationEmail,
    );
  }

  AuthState clearVerification() {
    return AuthState(
      isAuthenticated: isAuthenticated,
      isLoading: isLoading,
      isInitialized: isInitialized,
      userId: userId,
      email: email,
      token: token,
      isDeveloper: isDeveloper,
      error: error,
      verificationRequired: false,
      pendingVerificationEmail: null,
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
          isInitialized: true,
          userId: userInfo.customer.id,
          email: userInfo.customer.email,
          token: _api.token,
          isDeveloper: userInfo.customer.isDeveloper,
        );
      } else {
        state = const AuthState(isLoading: false, isInitialized: true);
      }
    } catch (e) {
      // Token invalid or expired
      await _api.clearToken();
      state = const AuthState(isLoading: false, isInitialized: true);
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

      // Handle verification required response
      if (response.verificationRequired) {
        state = AuthState(
          isLoading: false,
          isInitialized: true,
          verificationRequired: true,
          pendingVerificationEmail: response.email ?? email,
        );
        return true; // Registration succeeded, verification pending
      }

      if (response.success && response.customer != null) {
        state = AuthState(
          isAuthenticated: true,
          isLoading: false,
          isInitialized: true,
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

      // Handle verification required response
      if (response.verificationRequired) {
        state = AuthState(
          isLoading: false,
          isInitialized: true,
          verificationRequired: true,
          pendingVerificationEmail: response.email ?? email,
          error: response.error,
        );
        return false; // Login blocked due to unverified email
      }

      if (response.success && response.customer != null) {
        state = AuthState(
          isAuthenticated: true,
          isLoading: false,
          isInitialized: true,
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
    state = const AuthState(isInitialized: true);
  }

  /// Verify email with token
  Future<bool> verifyEmail(String token) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final response = await _api.verifyEmail(token);

      if (response.success && response.customer != null) {
        state = AuthState(
          isAuthenticated: true,
          isLoading: false,
          isInitialized: true,
          userId: response.customer!.id,
          email: response.customer!.email,
          token: response.token,
          verificationRequired: false,
          pendingVerificationEmail: null,
        );
        return true;
      } else {
        state = state.copyWith(
          isLoading: false,
          error: response.error ?? 'Verification failed',
        );
        return false;
      }
    } on ApiException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
      return false;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: 'Verification failed: $e');
      return false;
    }
  }

  /// Resend verification email
  Future<bool> resendVerification() async {
    final email = state.pendingVerificationEmail;
    if (email == null) {
      state = state.copyWith(error: 'No email address to verify');
      return false;
    }

    state = state.copyWith(isLoading: true, error: null);

    try {
      await _api.resendVerificationEmail(email);
      state = state.copyWith(isLoading: false);
      return true;
    } on ApiException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
      return false;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: 'Failed to resend email: $e');
      return false;
    }
  }

  /// Check if email verification is complete
  Future<bool> checkVerificationStatus() async {
    final email = state.pendingVerificationEmail;
    if (email == null) {
      state = state.copyWith(error: 'No email address to check');
      return false;
    }

    state = state.copyWith(isLoading: true, error: null);

    try {
      final isVerified = await _api.checkVerificationStatus(email);
      state = state.copyWith(isLoading: false);
      return isVerified;
    } on ApiException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
      return false;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: 'Failed to check status: $e');
      return false;
    }
  }

  /// Clear verification state (go back to login)
  void clearVerification() {
    state = state.clearVerification();
  }

  /// Clear error message
  void clearError() {
    state = state.clearError();
  }

  /// Delete current user's account
  Future<bool> deleteAccount() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      await _api.deleteAccount();
      state = const AuthState(isInitialized: true); // Reset to logged out state
      return true;
    } on ApiException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
      return false;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: 'Failed to delete account: $e');
      return false;
    }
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

/// Provider to check if email verification is required
final verificationRequiredProvider = Provider<bool>((ref) {
  return ref.watch(authStateProvider).verificationRequired;
});

/// Provider to get the pending verification email
final pendingVerificationEmailProvider = Provider<String?>((ref) {
  return ref.watch(authStateProvider).pendingVerificationEmail;
});
