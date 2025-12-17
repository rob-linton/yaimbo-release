import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/api_client.dart';
import 'auth_provider.dart';

// Audit log entry
class AuditEntry {
  final DateTime timestamp;
  final String action;
  final String? user;
  final String? tenantId;
  final Map<String, dynamic>? details;

  const AuditEntry({
    required this.timestamp,
    required this.action,
    this.user,
    this.tenantId,
    this.details,
  });

  factory AuditEntry.fromJson(Map<String, dynamic> json) {
    return AuditEntry(
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        _toInt(json['timestamp']) * 1000,
      ),
      action: json['action'] as String? ?? 'unknown',
      user: json['user'] as String?,
      tenantId: json['tenant_id'] as String?,
      details: json['details'] as Map<String, dynamic>?,
    );
  }

  static int _toInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is double) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }
}

// Audit log state
class AuditState {
  final List<AuditEntry> entries;
  final bool isLoading;
  final String? error;

  const AuditState({
    this.entries = const [],
    this.isLoading = false,
    this.error,
  });

  AuditState copyWith({
    List<AuditEntry>? entries,
    bool? isLoading,
    String? error,
  }) {
    return AuditState(
      entries: entries ?? this.entries,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }
}

class AuditNotifier extends StateNotifier<AuditState> {
  final ApiClient apiClient;
  final String tenantId;

  AuditNotifier(this.apiClient, this.tenantId) : super(const AuditState());

  Future<void> loadAuditLog() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.getAuditLog(tenantId);
      final entries = <AuditEntry>[];

      if (result['audit'] != null) {
        for (final item in result['audit'] as List) {
          entries.add(AuditEntry.fromJson(item as Map<String, dynamic>));
        }
      }

      state = state.copyWith(
        entries: entries,
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }
}

final auditProvider = StateNotifierProvider.family<AuditNotifier, AuditState, String>(
  (ref, tenantId) {
    final apiClient = ref.watch(apiClientProvider);
    return AuditNotifier(apiClient, tenantId);
  },
);
