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

  /// Complete setup
  Future<bool> completeSetup() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      await apiClient.completeSetup();
      state = SetupStatus(
        initialized: true,
        hasPassword: true,
        needsSetup: false,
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

  /// Clear error
  void clearError() {
    state = state.copyWith(error: null);
  }

  /// Login with yaimbo-web account
  Future<bool> yaimboLogin(String email, String password) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.yaimboLogin(email, password);

      // Check if verification is required
      if (result['verification_required'] == true) {
        state = state.copyWith(
          isLoading: false,
          verificationRequired: true,
          pendingVerificationEmail: email,
        );
        return false;
      }

      // Login successful - account is now linked
      state = state.copyWith(
        isLoading: false,
        accountLinked: true,
        accountEmail: result['email'] as String? ?? email,
        licenseStatus: result['license_status'] as String?,
        licenseTier: result['license_tier'] as String?,
        verificationRequired: false,
        pendingVerificationEmail: null,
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

  /// Register new yaimbo-web account
  Future<bool> yaimboRegister(String email, String password) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      await apiClient.yaimboRegister(email, password);

      // Registration successful - verification required
      state = state.copyWith(
        isLoading: false,
        verificationRequired: true,
        pendingVerificationEmail: email,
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
  Future<bool> checkVerification() async {
    final email = state.pendingVerificationEmail;
    if (email == null) return false;

    try {
      final result = await apiClient.checkYaimboVerification(email);
      return result['verified'] as bool? ?? false;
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
    );
  }
}

/// Provider for setup state
final setupProvider = StateNotifierProvider<SetupNotifier, SetupStatus>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return SetupNotifier(apiClient);
});
