import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/domain.dart';
import '../services/api_client.dart';
import 'auth_provider.dart';

/// TLS summary state for dashboard
class TlsSummaryState {
  final int activeCount;
  final int expiringSoonCount;
  final int errorCount;
  final int notConfiguredCount;
  final List<Map<String, dynamic>> expiringDomains;
  final bool isLoading;
  final String? error;

  const TlsSummaryState({
    this.activeCount = 0,
    this.expiringSoonCount = 0,
    this.errorCount = 0,
    this.notConfiguredCount = 0,
    this.expiringDomains = const [],
    this.isLoading = false,
    this.error,
  });

  TlsSummaryState copyWith({
    int? activeCount,
    int? expiringSoonCount,
    int? errorCount,
    int? notConfiguredCount,
    List<Map<String, dynamic>>? expiringDomains,
    bool? isLoading,
    String? error,
  }) {
    return TlsSummaryState(
      activeCount: activeCount ?? this.activeCount,
      expiringSoonCount: expiringSoonCount ?? this.expiringSoonCount,
      errorCount: errorCount ?? this.errorCount,
      notConfiguredCount: notConfiguredCount ?? this.notConfiguredCount,
      expiringDomains: expiringDomains ?? this.expiringDomains,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }

  int get totalConfigured => activeCount + expiringSoonCount + errorCount;
  bool get hasIssues => expiringSoonCount > 0 || errorCount > 0;
}

class TlsSummaryNotifier extends StateNotifier<TlsSummaryState> {
  final ApiClient apiClient;

  TlsSummaryNotifier(this.apiClient) : super(const TlsSummaryState());

  Future<void> loadSummary() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.getTlsSummary();
      state = state.copyWith(
        activeCount: result['active_count'] as int? ?? 0,
        expiringSoonCount: result['expiring_soon_count'] as int? ?? 0,
        errorCount: result['error_count'] as int? ?? 0,
        notConfiguredCount: result['not_configured_count'] as int? ?? 0,
        expiringDomains:
            (result['expiring_domains'] as List<dynamic>?)?.cast<Map<String, dynamic>>() ?? [],
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }
}

final tlsSummaryProvider =
    StateNotifierProvider<TlsSummaryNotifier, TlsSummaryState>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return TlsSummaryNotifier(apiClient);
});

/// Single domain TLS configuration state
class DomainTlsState {
  final String domainName;
  final DomainTlsConfig? config;
  final bool isLoading;
  final bool isSaving;
  final String? error;
  final String? successMessage;

  const DomainTlsState({
    required this.domainName,
    this.config,
    this.isLoading = false,
    this.isSaving = false,
    this.error,
    this.successMessage,
  });

  DomainTlsState copyWith({
    String? domainName,
    DomainTlsConfig? config,
    bool? isLoading,
    bool? isSaving,
    String? error,
    String? successMessage,
  }) {
    return DomainTlsState(
      domainName: domainName ?? this.domainName,
      config: config ?? this.config,
      isLoading: isLoading ?? this.isLoading,
      isSaving: isSaving ?? this.isSaving,
      error: error,
      successMessage: successMessage,
    );
  }
}

class DomainTlsNotifier extends StateNotifier<DomainTlsState> {
  final ApiClient apiClient;

  DomainTlsNotifier(this.apiClient, String domainName)
      : super(DomainTlsState(domainName: domainName));

  Future<void> loadConfig() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.getTlsConfig(state.domainName);
      state = state.copyWith(
        config: DomainTlsConfig.fromJson(result),
        isLoading: false,
      );
    } catch (e) {
      // Not configured is not an error
      if (e.toString().contains('404') || e.toString().contains('not configured')) {
        state = state.copyWith(
          config: const DomainTlsConfig(),
          isLoading: false,
        );
      } else {
        state = state.copyWith(isLoading: false, error: e.toString());
      }
    }
  }

  Future<bool> updateConfig(TlsMode mode) async {
    state = state.copyWith(isSaving: true, error: null, successMessage: null);

    try {
      await apiClient.updateTlsConfig(state.domainName, {'mode': mode.name});
      await loadConfig();
      state = state.copyWith(
        isSaving: false,
        successMessage: 'TLS configuration updated',
      );
      return true;
    } catch (e) {
      state = state.copyWith(isSaving: false, error: e.toString());
      return false;
    }
  }

  Future<bool> disableTls() async {
    state = state.copyWith(isSaving: true, error: null, successMessage: null);

    try {
      await apiClient.removeTlsConfig(state.domainName);
      state = state.copyWith(
        config: const DomainTlsConfig(),
        isSaving: false,
        successMessage: 'TLS disabled',
      );
      return true;
    } catch (e) {
      state = state.copyWith(isSaving: false, error: e.toString());
      return false;
    }
  }

  Future<bool> requestAcmeCertificate({
    required String email,
    bool staging = true,
  }) async {
    state = state.copyWith(isSaving: true, error: null, successMessage: null);

    try {
      await apiClient.requestAcmeCertificate(
        state.domainName,
        email: email,
        staging: staging,
      );
      await loadConfig();
      state = state.copyWith(
        isSaving: false,
        successMessage: "Let's Encrypt certificate requested",
      );
      return true;
    } catch (e) {
      state = state.copyWith(isSaving: false, error: e.toString());
      return false;
    }
  }

  Future<bool> uploadCertificate({
    required String certPem,
    required String keyPem,
    String? chainPem,
  }) async {
    state = state.copyWith(isSaving: true, error: null, successMessage: null);

    try {
      await apiClient.uploadTlsCertificate(
        state.domainName,
        certPem: certPem,
        keyPem: keyPem,
        chainPem: chainPem,
      );
      await loadConfig();
      state = state.copyWith(
        isSaving: false,
        successMessage: 'Certificate uploaded',
      );
      return true;
    } catch (e) {
      state = state.copyWith(isSaving: false, error: e.toString());
      return false;
    }
  }

  Future<bool> renewCertificate() async {
    state = state.copyWith(isSaving: true, error: null, successMessage: null);

    try {
      await apiClient.renewTlsCertificate(state.domainName);
      await loadConfig();
      state = state.copyWith(
        isSaving: false,
        successMessage: 'Certificate renewal requested',
      );
      return true;
    } catch (e) {
      state = state.copyWith(isSaving: false, error: e.toString());
      return false;
    }
  }

  void clearMessages() {
    state = state.copyWith(error: null, successMessage: null);
  }
}

/// Family provider for per-domain TLS management
final domainTlsProvider =
    StateNotifierProvider.family<DomainTlsNotifier, DomainTlsState, String>(
        (ref, domainName) {
  final apiClient = ref.watch(apiClientProvider);
  return DomainTlsNotifier(apiClient, domainName);
});

/// ACME request state for the request flow
class AcmeRequestState {
  final String? domainName;
  final String email;
  final bool staging;
  final bool isRequesting;
  final bool dnsVerified;
  final String? error;
  final String? serverIp;

  const AcmeRequestState({
    this.domainName,
    this.email = '',
    this.staging = true,
    this.isRequesting = false,
    this.dnsVerified = false,
    this.error,
    this.serverIp,
  });

  AcmeRequestState copyWith({
    String? domainName,
    String? email,
    bool? staging,
    bool? isRequesting,
    bool? dnsVerified,
    String? error,
    String? serverIp,
  }) {
    return AcmeRequestState(
      domainName: domainName ?? this.domainName,
      email: email ?? this.email,
      staging: staging ?? this.staging,
      isRequesting: isRequesting ?? this.isRequesting,
      dnsVerified: dnsVerified ?? this.dnsVerified,
      error: error,
      serverIp: serverIp ?? this.serverIp,
    );
  }
}

class AcmeRequestNotifier extends StateNotifier<AcmeRequestState> {
  final ApiClient apiClient;

  AcmeRequestNotifier(this.apiClient) : super(const AcmeRequestState());

  void setDomain(String domain) {
    state = state.copyWith(domainName: domain);
  }

  void setEmail(String email) {
    state = state.copyWith(email: email);
  }

  void setStaging(bool staging) {
    state = state.copyWith(staging: staging);
  }

  void setDnsVerified(bool verified) {
    state = state.copyWith(dnsVerified: verified);
  }

  void setServerIp(String ip) {
    state = state.copyWith(serverIp: ip);
  }

  Future<bool> requestCertificate() async {
    if (state.domainName == null || state.email.isEmpty) {
      state = state.copyWith(error: 'Domain and email are required');
      return false;
    }

    state = state.copyWith(isRequesting: true, error: null);

    try {
      await apiClient.requestAcmeCertificate(
        state.domainName!,
        email: state.email,
        staging: state.staging,
      );
      state = state.copyWith(isRequesting: false);
      return true;
    } catch (e) {
      state = state.copyWith(isRequesting: false, error: e.toString());
      return false;
    }
  }

  void reset() {
    state = const AcmeRequestState();
  }
}

final acmeRequestProvider =
    StateNotifierProvider<AcmeRequestNotifier, AcmeRequestState>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return AcmeRequestNotifier(apiClient);
});
