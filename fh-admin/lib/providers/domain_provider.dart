import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/domain.dart';
import '../services/api_client.dart';
import 'auth_provider.dart';

// Domain list state
class DomainListState {
  final List<Domain> domains;
  final bool isLoading;
  final String? error;
  final String searchQuery;
  final DomainFilter filter;

  const DomainListState({
    this.domains = const [],
    this.isLoading = false,
    this.error,
    this.searchQuery = '',
    this.filter = DomainFilter.all,
  });

  DomainListState copyWith({
    List<Domain>? domains,
    bool? isLoading,
    String? error,
    String? searchQuery,
    DomainFilter? filter,
  }) {
    return DomainListState(
      domains: domains ?? this.domains,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      searchQuery: searchQuery ?? this.searchQuery,
      filter: filter ?? this.filter,
    );
  }

  List<Domain> get filteredDomains {
    var filtered = domains;

    // Apply search
    if (searchQuery.isNotEmpty) {
      filtered = filtered
          .where((d) =>
              d.name.toLowerCase().contains(searchQuery.toLowerCase()) ||
              d.tenantId.toLowerCase().contains(searchQuery.toLowerCase()))
          .toList();
    }

    // Apply filter
    switch (filter) {
      case DomainFilter.all:
        break;
      case DomainFilter.verified:
        filtered = filtered.where((d) => d.isVerified).toList();
      case DomainFilter.pending:
        filtered = filtered.where((d) => d.isPendingVerification).toList();
      case DomainFilter.unverified:
        filtered = filtered.where((d) => !d.isVerified && !d.isPendingVerification).toList();
    }

    return filtered;
  }
}

enum DomainFilter {
  all,
  verified,
  pending,
  unverified;

  String get displayName {
    switch (this) {
      case DomainFilter.all:
        return 'All';
      case DomainFilter.verified:
        return 'Verified';
      case DomainFilter.pending:
        return 'Pending';
      case DomainFilter.unverified:
        return 'Unverified';
    }
  }
}

// Domain list notifier
class DomainListNotifier extends StateNotifier<DomainListState> {
  final ApiClient apiClient;

  DomainListNotifier(this.apiClient) : super(const DomainListState());

  Future<void> loadDomains() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.listDomains();
      final domainsJson = result['domains'] as List<dynamic>? ?? [];
      final domains = domainsJson
          .map((d) => Domain.fromJson(d as Map<String, dynamic>))
          .toList();

      // Sort: unverified first, then by name
      domains.sort((a, b) {
        if (a.isVerified != b.isVerified) {
          return a.isVerified ? 1 : -1;
        }
        return a.name.compareTo(b.name);
      });

      state = state.copyWith(domains: domains, isLoading: false);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  void setFilter(DomainFilter filter) {
    state = state.copyWith(filter: filter);
  }

  Future<bool> deleteDomain(String domainName) async {
    try {
      await apiClient.deleteDomain(domainName);
      state = state.copyWith(
        domains: state.domains.where((d) => d.name != domainName).toList(),
      );
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  Future<Domain?> createDomain(String domainName, {String? tenantId}) async {
    try {
      final result = await apiClient.createDomain(domainName, tenantId: tenantId);
      final domain = Domain.fromJson(result);
      state = state.copyWith(
        domains: [...state.domains, domain],
      );
      return domain;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return null;
    }
  }
}

final domainListProvider =
    StateNotifierProvider<DomainListNotifier, DomainListState>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return DomainListNotifier(apiClient);
});

// Domain verification state
class DomainVerificationState {
  final String? domainName;
  final String? verificationToken;
  final String? status; // idle, checking, verified, failed
  final String? error;
  final bool isLoading;

  const DomainVerificationState({
    this.domainName,
    this.verificationToken,
    this.status = 'idle',
    this.error,
    this.isLoading = false,
  });

  DomainVerificationState copyWith({
    String? domainName,
    String? verificationToken,
    String? status,
    String? error,
    bool? isLoading,
  }) {
    return DomainVerificationState(
      domainName: domainName ?? this.domainName,
      verificationToken: verificationToken ?? this.verificationToken,
      status: status ?? this.status,
      error: error,
      isLoading: isLoading ?? this.isLoading,
    );
  }

  String get cnameRecord => '_yaimbo-verify.$domainName';
  String get cnameTarget => 'yaimbo-verify-${verificationToken ?? 'unknown'}.yaimbo.example.com';

  bool get isVerified => status == 'verified';
  bool get isPending => status == 'pending' || status == 'checking';
  bool get isFailed => status == 'failed';
}

// Domain verification notifier
class DomainVerificationNotifier extends StateNotifier<DomainVerificationState> {
  final ApiClient apiClient;

  DomainVerificationNotifier(this.apiClient) : super(const DomainVerificationState());

  Future<void> initiateVerification(String domainName) async {
    state = state.copyWith(
      domainName: domainName,
      isLoading: true,
      status: 'pending',
      error: null,
    );

    try {
      final result = await apiClient.initiateVerification(domainName);
      state = state.copyWith(
        verificationToken: result['verification_token'] as String?,
        status: 'pending',
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        status: 'failed',
        error: e.toString(),
      );
    }
  }

  Future<void> checkVerification() async {
    if (state.domainName == null) return;

    state = state.copyWith(isLoading: true, status: 'checking', error: null);

    try {
      final result = await apiClient.checkVerification(state.domainName!);
      final verified = result['verified'] as bool? ?? false;
      final status = result['status'] as String? ?? (verified ? 'verified' : 'pending');

      state = state.copyWith(
        isLoading: false,
        status: status,
        error: verified ? null : result['message'] as String?,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        status: 'failed',
        error: e.toString(),
      );
    }
  }

  void reset() {
    state = const DomainVerificationState();
  }
}

final domainVerificationProvider =
    StateNotifierProvider<DomainVerificationNotifier, DomainVerificationState>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return DomainVerificationNotifier(apiClient);
});

// Add domain state
class AddDomainState {
  final bool isLoading;
  final String? error;
  final Domain? createdDomain;

  const AddDomainState({
    this.isLoading = false,
    this.error,
    this.createdDomain,
  });

  AddDomainState copyWith({
    bool? isLoading,
    String? error,
    Domain? createdDomain,
  }) {
    return AddDomainState(
      isLoading: isLoading ?? this.isLoading,
      error: error,
      createdDomain: createdDomain ?? this.createdDomain,
    );
  }
}

class AddDomainNotifier extends StateNotifier<AddDomainState> {
  final ApiClient apiClient;

  AddDomainNotifier(this.apiClient) : super(const AddDomainState());

  Future<bool> addDomain(String domainName, {String? tenantId}) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.createDomain(domainName, tenantId: tenantId);
      final domain = Domain.fromJson(result);
      state = state.copyWith(isLoading: false, createdDomain: domain);
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return false;
    }
  }

  void reset() {
    state = const AddDomainState();
  }
}

final addDomainProvider =
    StateNotifierProvider<AddDomainNotifier, AddDomainState>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return AddDomainNotifier(apiClient);
});
