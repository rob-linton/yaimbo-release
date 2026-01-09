import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/api_client.dart';
import 'auth_provider.dart';

/// Setup status state
class SetupStatus {
  final bool initialized;
  final bool hasPassword;
  final bool needsSetup;
  final bool accountLinked;
  final String? accountEmail;
  final bool verificationRequired;
  final String? pendingVerificationEmail;
  final String? pendingPassword; // Stored temporarily for auto-login after verification
  final bool isLoading;
  final String? error;
  final String? licenseStatus;
  final String? licenseTier;

  const SetupStatus({
    this.initialized = false,
    this.hasPassword = false,
    this.needsSetup = false,
    this.accountLinked = false,
    this.accountEmail,
    this.verificationRequired = false,
    this.pendingVerificationEmail,
    this.pendingPassword,
    this.isLoading = true,
    this.error,
    this.licenseStatus,
    this.licenseTier,
  });

  SetupStatus copyWith({
    bool? initialized,
    bool? hasPassword,
    bool? needsSetup,
    bool? accountLinked,
    String? accountEmail,
    bool? verificationRequired,
    String? pendingVerificationEmail,
    String? pendingPassword,
    bool clearPendingPassword = false,
    bool? isLoading,
    String? error,
    String? licenseStatus,
    String? licenseTier,
  }) {
    return SetupStatus(
      initialized: initialized ?? this.initialized,
      hasPassword: hasPassword ?? this.hasPassword,
      needsSetup: needsSetup ?? this.needsSetup,
      accountLinked: accountLinked ?? this.accountLinked,
      accountEmail: accountEmail ?? this.accountEmail,
      verificationRequired: verificationRequired ?? this.verificationRequired,
      pendingVerificationEmail: pendingVerificationEmail ?? this.pendingVerificationEmail,
      pendingPassword: clearPendingPassword ? null : (pendingPassword ?? this.pendingPassword),
      isLoading: isLoading ?? this.isLoading,
      error: error,
      licenseStatus: licenseStatus ?? this.licenseStatus,
      licenseTier: licenseTier ?? this.licenseTier,
    );
  }
}

/// Setup notifier for managing first-run setup state
class SetupNotifier extends StateNotifier<SetupStatus> {
  final ApiClient apiClient;

  SetupNotifier(this.apiClient) : super(const SetupStatus()) {
    checkStatus();
  }

  /// Check if setup is needed
  Future<void> checkStatus() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.getSetupStatus();
      state = SetupStatus(
        initialized: result['initialized'] as bool? ?? false,
        hasPassword: result['has_password'] as bool? ?? false,
        needsSetup: result['needs_setup'] as bool? ?? true,
        accountLinked: result['account_linked'] as bool? ?? false,
        accountEmail: result['account_email'] as String?,
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: 'Failed to check setup status: $e',
      );
    }
  }

  /// Set the super-admin password and optional email
  Future<bool> setPassword(String password, String confirmPassword, {String? email}) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      await apiClient.setSetupPassword(password, confirmPassword, email: email);
      state = state.copyWith(
        hasPassword: true,
        isLoading: false,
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

  /// Create default tenant
  Future<bool> createDefaultTenant(String password) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      await apiClient.createSetupTenant(password);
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

  /// Complete setup - sets auth token and returns it if successful
  /// The [authNotifier] is used to set the auth token BEFORE updating
  /// needsSetup to false, preventing a race condition where the router
  /// redirects to login before auth state is set.
  Future<String?> completeSetup(AuthNotifier authNotifier) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.completeSetup();
      final token = result['token'] as String?;

      // CRITICAL: Set auth token BEFORE setting needsSetup to false
      // Otherwise the app rebuilds with the router which redirects to /login
      // before auth state is set
      if (token != null) {
        authNotifier.setTokenFromSetup(token);
      }

      state = SetupStatus(
        initialized: true,
        hasPassword: true,
        needsSetup: false,
        isLoading: false,
      );
      return token;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
      return null;
    }
  }

  /// Clear error
  void clearError() {
    state = state.copyWith(error: null);
  }

  /// Login with yaimbo-web account
  /// Set [silent] to true to skip loading state updates (used for auto-login during polling)
  Future<bool> yaimboLogin(String email, String password, {bool silent = false}) async {
    if (!silent) {
      state = state.copyWith(isLoading: true, error: null);
    }

    try {
      final result = await apiClient.yaimboLogin(email, password);

      // Check if verification is required
      if (result['verification_required'] == true) {
        state = state.copyWith(
          isLoading: false,
          verificationRequired: true,
          pendingVerificationEmail: email,
          pendingPassword: password, // Store for auto-login after verification
        );
        return false;
      }

      // Extract license info from nested object
      final license = result['license'] as Map<String, dynamic>?;

      // Login successful - account is now linked
      state = state.copyWith(
        isLoading: false,
        accountLinked: true,
        accountEmail: result['email'] as String? ?? email,
        licenseStatus: license?['status'] as String?,
        licenseTier: license?['tier'] as String?,
        verificationRequired: false,
        pendingVerificationEmail: null,
        clearPendingPassword: true, // Clear stored password
      );
      return true;
    } catch (e) {
      if (!silent) {
        state = state.copyWith(
          isLoading: false,
          error: e.toString(),
        );
      }
      return false;
    }
  }

  /// Register new yaimbo-web account
  Future<bool> yaimboRegister(String email, String password) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      await apiClient.yaimboRegister(email, password);

      // Registration successful - verification required
      // Store password for auto-login after verification
      state = state.copyWith(
        isLoading: false,
        verificationRequired: true,
        pendingVerificationEmail: email,
        pendingPassword: password,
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

  /// Check if email verification is complete
  /// Returns true if verified, false otherwise
  /// If verified and we have stored credentials, auto-login is attempted
  Future<bool> checkVerification() async {
    final email = state.pendingVerificationEmail;
    if (email == null) return false;

    try {
      final result = await apiClient.checkYaimboVerification(email);
      final verified = result['verified'] as bool? ?? false;

      if (verified && state.pendingPassword != null) {
        // Auto-login with stored credentials (silent to avoid UI flashing during polling)
        return await yaimboLogin(email, state.pendingPassword!, silent: true);
      }

      return verified;
    } catch (e) {
      return false;
    }
  }

  /// Resend verification email
  Future<bool> resendVerification() async {
    final email = state.pendingVerificationEmail;
    if (email == null) return false;

    state = state.copyWith(isLoading: true, error: null);

    try {
      await apiClient.resendYaimboVerification(email);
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

  /// Clear verification state (go back to login)
  void clearVerification() {
    state = state.copyWith(
      verificationRequired: false,
      pendingVerificationEmail: null,
      clearPendingPassword: true,
    );
  }
}

/// Provider for setup state
final setupProvider = StateNotifierProvider<SetupNotifier, SetupStatus>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return SetupNotifier(apiClient);
});
