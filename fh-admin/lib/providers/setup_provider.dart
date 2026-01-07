import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/api_client.dart';
import 'auth_provider.dart';

/// Setup status state
class SetupStatus {
  final bool initialized;
  final bool hasPassword;
  final bool needsSetup;
  final bool isLoading;
  final String? error;

  const SetupStatus({
    this.initialized = false,
    this.hasPassword = false,
    this.needsSetup = false,
    this.isLoading = true,
    this.error,
  });

  SetupStatus copyWith({
    bool? initialized,
    bool? hasPassword,
    bool? needsSetup,
    bool? isLoading,
    String? error,
  }) {
    return SetupStatus(
      initialized: initialized ?? this.initialized,
      hasPassword: hasPassword ?? this.hasPassword,
      needsSetup: needsSetup ?? this.needsSetup,
      isLoading: isLoading ?? this.isLoading,
      error: error,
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
}

/// Provider for setup state
final setupProvider = StateNotifierProvider<SetupNotifier, SetupStatus>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return SetupNotifier(apiClient);
});
