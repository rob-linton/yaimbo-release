import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/api_service.dart';
import 'auth_provider.dart';

/// License list state
class LicenseState {
  final List<License> licenses;
  final bool isLoading;
  final String? error;
  final License? selectedLicense;

  const LicenseState({
    this.licenses = const [],
    this.isLoading = false,
    this.error,
    this.selectedLicense,
  });

  LicenseState copyWith({
    List<License>? licenses,
    bool? isLoading,
    String? error,
    License? selectedLicense,
  }) {
    return LicenseState(
      licenses: licenses ?? this.licenses,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      selectedLicense: selectedLicense ?? this.selectedLicense,
    );
  }

  /// Get active licenses
  List<License> get activeLicenses =>
      licenses.where((l) => l.status == 'active' && !l.isExpired).toList();

  /// Get expired licenses
  List<License> get expiredLicenses =>
      licenses.where((l) => l.status == 'expired' || l.isExpired).toList();

  /// Get total domains across all active licenses
  int get totalDomains =>
      activeLicenses.fold(0, (sum, l) => sum + l.maxDomains);
}

/// License state notifier
class LicenseStateNotifier extends StateNotifier<LicenseState> {
  final ApiService _api;

  LicenseStateNotifier(this._api) : super(const LicenseState());

  /// Load all licenses for current user
  Future<void> loadLicenses() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final licenses = await _api.getLicenses();
      state = LicenseState(
        licenses: licenses,
        isLoading: false,
      );
    } on ApiException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: 'Failed to load licenses: $e');
    }
  }

  /// Select a license for detailed view
  void selectLicense(License license) {
    state = state.copyWith(selectedLicense: license);
  }

  /// Clear selected license
  void clearSelection() {
    state = LicenseState(
      licenses: state.licenses,
      isLoading: state.isLoading,
      error: state.error,
      selectedLicense: null,
    );
  }

  /// Download license key
  Future<LicenseDownload?> downloadLicense(String licenseId) async {
    try {
      return await _api.downloadLicense(licenseId);
    } on ApiException catch (e) {
      state = state.copyWith(error: e.message);
      return null;
    } catch (e) {
      state = state.copyWith(error: 'Failed to download license: $e');
      return null;
    }
  }

  /// Release license binding
  Future<bool> releaseLicense(String licenseId) async {
    try {
      await _api.releaseLicense(licenseId);
      // Reload licenses to reflect changes
      await loadLicenses();
      return true;
    } on ApiException catch (e) {
      state = state.copyWith(error: e.message);
      return false;
    } catch (e) {
      state = state.copyWith(error: 'Failed to release license: $e');
      return false;
    }
  }

  /// Upgrade license to a higher tier
  Future<LicenseUpdateResult> upgradeLicense(
    String licenseId, {
    required String tier,
    bool yearly = false,
  }) async {
    try {
      final result = await _api.upgradeLicense(
        licenseId,
        tier: tier,
        yearly: yearly,
      );

      if (result.success) {
        // Reload licenses to reflect changes
        await loadLicenses();
      } else if (result.error != null) {
        state = state.copyWith(error: result.error);
      }

      return result;
    } on ApiException catch (e) {
      state = state.copyWith(error: e.message);
      return LicenseUpdateResult(success: false, error: e.message);
    } catch (e) {
      final message = 'Failed to upgrade license: $e';
      state = state.copyWith(error: message);
      return LicenseUpdateResult(success: false, error: message);
    }
  }

  /// Downgrade license to a lower tier
  Future<LicenseUpdateResult> downgradeLicense(
    String licenseId, {
    required String tier,
    bool yearly = false,
  }) async {
    try {
      final result = await _api.downgradeLicense(
        licenseId,
        tier: tier,
        yearly: yearly,
      );

      if (result.success) {
        // Reload licenses to reflect changes
        await loadLicenses();
      } else if (result.error != null) {
        state = state.copyWith(error: result.error);
      }

      return result;
    } on ApiException catch (e) {
      state = state.copyWith(error: e.message);
      return LicenseUpdateResult(success: false, error: e.message);
    } catch (e) {
      final message = 'Failed to downgrade license: $e';
      state = state.copyWith(error: message);
      return LicenseUpdateResult(success: false, error: message);
    }
  }

  /// Cancel license subscription
  Future<LicenseCancelResult> cancelLicense(String licenseId) async {
    try {
      final result = await _api.cancelLicense(licenseId);

      if (result.success) {
        // Reload licenses to reflect changes
        await loadLicenses();
      } else if (result.error != null) {
        state = state.copyWith(error: result.error);
      }

      return result;
    } on ApiException catch (e) {
      state = state.copyWith(error: e.message);
      return LicenseCancelResult(success: false, error: e.message);
    } catch (e) {
      final message = 'Failed to cancel license: $e';
      state = state.copyWith(error: message);
      return LicenseCancelResult(success: false, error: message);
    }
  }

  /// Clear error
  void clearError() {
    state = LicenseState(
      licenses: state.licenses,
      isLoading: state.isLoading,
      selectedLicense: state.selectedLicense,
      error: null,
    );
  }
}

/// License state provider
final licenseStateProvider = StateNotifierProvider<LicenseStateNotifier, LicenseState>(
  (ref) {
    final api = ref.watch(apiServiceProvider);
    return LicenseStateNotifier(api);
  },
);

/// Provider for active license count
final activeLicenseCountProvider = Provider<int>((ref) {
  return ref.watch(licenseStateProvider).activeLicenses.length;
});

/// Provider for total domains
final totalDomainsProvider = Provider<int>((ref) {
  return ref.watch(licenseStateProvider).totalDomains;
});

/// Provider for licenses expiring soon (within 14 days)
final expiringSoonProvider = Provider<List<License>>((ref) {
  final licenses = ref.watch(licenseStateProvider).activeLicenses;
  return licenses.where((l) => l.daysUntilExpiry <= 14 && l.daysUntilExpiry > 0).toList();
});
