import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/api_client.dart';
import 'auth_provider.dart';

/// State for version update checking
class VersionState {
  final String currentVersion;
  final String? latestVersion;
  final bool updateAvailable;
  final String? releaseNotesUrl;
  final String? dockerImage;
  final bool isLoading;
  final String? error;
  final String? dismissedVersion;

  const VersionState({
    this.currentVersion = 'unknown',
    this.latestVersion,
    this.updateAvailable = false,
    this.releaseNotesUrl,
    this.dockerImage,
    this.isLoading = false,
    this.error,
    this.dismissedVersion,
  });

  /// Whether to show the update banner
  /// Only show if update available AND not dismissed for this version
  bool get shouldShowBanner =>
      updateAvailable &&
      latestVersion != null &&
      dismissedVersion != latestVersion;

  VersionState copyWith({
    String? currentVersion,
    String? latestVersion,
    bool? updateAvailable,
    String? releaseNotesUrl,
    String? dockerImage,
    bool? isLoading,
    String? error,
    String? dismissedVersion,
  }) {
    return VersionState(
      currentVersion: currentVersion ?? this.currentVersion,
      latestVersion: latestVersion ?? this.latestVersion,
      updateAvailable: updateAvailable ?? this.updateAvailable,
      releaseNotesUrl: releaseNotesUrl ?? this.releaseNotesUrl,
      dockerImage: dockerImage ?? this.dockerImage,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      dismissedVersion: dismissedVersion ?? this.dismissedVersion,
    );
  }
}

/// Version state notifier
class VersionNotifier extends StateNotifier<VersionState> {
  final ApiClient apiClient;

  VersionNotifier(this.apiClient) : super(const VersionState());

  /// Check for updates (called on app load for super-admins)
  Future<void> checkForUpdates() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      // Fetch both version check and dismissed version
      final results = await Future.wait([
        apiClient.checkVersion(),
        apiClient.getDismissedVersion(),
      ]);

      final versionResult = results[0];
      final dismissedResult = results[1];

      state = state.copyWith(
        currentVersion:
            versionResult['current_version'] as String? ?? 'unknown',
        latestVersion: versionResult['latest_version'] as String?,
        updateAvailable: versionResult['update_available'] as bool? ?? false,
        releaseNotesUrl: versionResult['release_notes_url'] as String?,
        dockerImage: versionResult['docker_image'] as String?,
        dismissedVersion: dismissedResult['dismissed_version'] as String?,
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  /// Dismiss the update banner for the current latest version
  Future<void> dismissUpdate() async {
    if (state.latestVersion == null) return;

    try {
      await apiClient.dismissUpdate(state.latestVersion!);
      state = state.copyWith(dismissedVersion: state.latestVersion);
    } catch (e) {
      // Silently fail - dismissal is not critical
    }
  }
}

/// Version provider
final versionProvider =
    StateNotifierProvider<VersionNotifier, VersionState>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return VersionNotifier(apiClient);
});
