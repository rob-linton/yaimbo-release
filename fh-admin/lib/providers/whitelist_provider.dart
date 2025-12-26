import 'dart:math' show pow;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth_provider.dart';
import '../services/api_client.dart';

/// Whitelist entry model
class WhitelistEntry {
  final String type; // 'ip' or 'cidr'
  final String value;
  final String entry; // Full entry string: "type:value"
  final String? note;
  final DateTime? addedAt;
  final String? addedBy;
  final int? addressCount; // For CIDR ranges

  WhitelistEntry({
    required this.type,
    required this.value,
    required this.entry,
    this.note,
    this.addedAt,
    this.addedBy,
    this.addressCount,
  });

  factory WhitelistEntry.fromJson(Map<String, dynamic> json) {
    return WhitelistEntry(
      type: json['type'] as String? ?? 'ip',
      value: json['value'] as String? ?? '',
      entry: json['entry'] as String? ?? '',
      note: json['note'] as String?,
      addedAt: json['added_at'] != null
          ? DateTime.tryParse(json['added_at'] as String)
          : null,
      addedBy: json['added_by'] as String?,
      addressCount: json['address_count'] as int?,
    );
  }

  /// Display string for the entry
  String get displayValue => type == 'cidr' ? '$value (CIDR)' : value;

  /// Human-readable address count for CIDR ranges
  String get addressCountLabel {
    if (addressCount == null || addressCount! <= 0) return '';
    if (addressCount == 1) return '1 address';
    if (addressCount! < 1000) return '$addressCount addresses';
    if (addressCount! < 1000000) return '${(addressCount! / 1000).toStringAsFixed(0)}K addresses';
    if (addressCount! < 1000000000) return '${(addressCount! / 1000000).toStringAsFixed(1)}M addresses';
    return '${(addressCount! / 1000000000).toStringAsFixed(1)}B addresses';
  }

  /// Calculate address count for a CIDR prefix length (IPv4)
  static int calculateAddressCount(int prefixLength) {
    if (prefixLength < 0 || prefixLength > 32) return 0;
    return pow(2, 32 - prefixLength).toInt();
  }
}

/// Whitelist state
class WhitelistState {
  final List<WhitelistEntry> entries;
  final int ipCount;
  final int cidrCount;
  final bool isLoading;
  final String? error;

  WhitelistState({
    this.entries = const [],
    this.ipCount = 0,
    this.cidrCount = 0,
    this.isLoading = false,
    this.error,
  });

  WhitelistState copyWith({
    List<WhitelistEntry>? entries,
    int? ipCount,
    int? cidrCount,
    bool? isLoading,
    String? error,
  }) {
    return WhitelistState(
      entries: entries ?? this.entries,
      ipCount: ipCount ?? this.ipCount,
      cidrCount: cidrCount ?? this.cidrCount,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }

  /// Get only IP entries
  List<WhitelistEntry> get ipEntries =>
      entries.where((e) => e.type == 'ip').toList();

  /// Get only CIDR entries
  List<WhitelistEntry> get cidrEntries =>
      entries.where((e) => e.type == 'cidr').toList();

  /// Check if empty
  bool get isEmpty => entries.isEmpty;
}

/// Whitelist notifier
class WhitelistNotifier extends StateNotifier<WhitelistState> {
  final ApiClient _apiClient;
  final String _tenantId;

  WhitelistNotifier(this._apiClient, this._tenantId) : super(WhitelistState());

  Future<void> load() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final data = await _apiClient.getGlobalWhitelist(_tenantId);
      final entriesList = (data['entries'] as List<dynamic>?) ?? [];

      final entries = entriesList
          .map((json) => WhitelistEntry.fromJson(json as Map<String, dynamic>))
          .toList();

      state = WhitelistState(
        entries: entries,
        ipCount: data['ip_count'] as int? ?? 0,
        cidrCount: data['cidr_count'] as int? ?? 0,
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<bool> addEntry({
    required String type,
    required String value,
    String? note,
  }) async {
    try {
      final response = await _apiClient.addGlobalWhitelistEntry(
        _tenantId,
        type: type,
        value: value,
        note: note,
      );

      // Create the new entry from response
      final newEntry = WhitelistEntry(
        type: type,
        value: response['value'] as String? ?? value,
        entry: response['entry'] as String? ?? '$type:$value',
        note: note,
        addedAt: DateTime.now(),
        addressCount: response['address_count'] as int?,
      );

      // Update local state
      state = state.copyWith(
        entries: [...state.entries, newEntry],
        ipCount: type == 'ip' ? state.ipCount + 1 : state.ipCount,
        cidrCount: type == 'cidr' ? state.cidrCount + 1 : state.cidrCount,
      );

      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  Future<bool> removeEntry(String entry) async {
    try {
      await _apiClient.removeGlobalWhitelistEntry(_tenantId, entry);

      // Find the entry being removed
      final removedEntry = state.entries.firstWhere(
        (e) => e.entry == entry,
        orElse: () => WhitelistEntry(type: 'ip', value: '', entry: entry),
      );

      // Update local state
      state = state.copyWith(
        entries: state.entries.where((e) => e.entry != entry).toList(),
        ipCount: removedEntry.type == 'ip' ? state.ipCount - 1 : state.ipCount,
        cidrCount: removedEntry.type == 'cidr' ? state.cidrCount - 1 : state.cidrCount,
      );

      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  Future<bool> updateEntry(String entry, {String? note}) async {
    try {
      await _apiClient.updateGlobalWhitelistEntry(_tenantId, entry, note: note);

      // Update local state
      state = state.copyWith(
        entries: state.entries.map((e) {
          if (e.entry == entry) {
            return WhitelistEntry(
              type: e.type,
              value: e.value,
              entry: e.entry,
              note: note ?? e.note,
              addedAt: e.addedAt,
              addedBy: e.addedBy,
              addressCount: e.addressCount,
            );
          }
          return e;
        }).toList(),
      );

      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  /// Check if an IP is whitelisted (for UI display)
  bool isWhitelisted(String ip) {
    // Check exact IP match
    if (state.entries.any((e) => e.type == 'ip' && e.value == ip)) {
      return true;
    }
    // Note: CIDR checking would require IP parsing which is complex in Dart
    // The backend already handles this, so we just check exact matches for UI
    return false;
  }
}

/// Provider for whitelist state
final whitelistProvider = StateNotifierProvider.family<WhitelistNotifier, WhitelistState, String>(
  (ref, tenantId) {
    final apiClient = ref.watch(apiClientProvider);
    return WhitelistNotifier(apiClient, tenantId);
  },
);
