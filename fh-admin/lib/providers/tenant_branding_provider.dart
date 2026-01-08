import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/api_client.dart';
import 'auth_provider.dart';

/// Available branding colors for tenants
const Map<String, Color> brandingColors = {
  'purple': Color(0xFF8B5CF6), // Default Yaimbo purple
  'blue': Color(0xFF3B82F6),
  'indigo': Color(0xFF6366F1),
  'cyan': Color(0xFF06B6D4),
  'teal': Color(0xFF14B8A6),
  'green': Color(0xFF10B981),
  'yellow': Color(0xFFCA8A04), // Darker for white text contrast
  'orange': Color(0xFFF97316),
  'red': Color(0xFFEF4444),
  'pink': Color(0xFFEC4899),
};

/// Default branding color key
const String defaultBrandingColorKey = 'purple';

/// Default branding name
const String defaultBrandingName = 'Yaimbo';

/// Get color from color key, with fallback to default
Color getBrandingColor(String? colorKey) {
  return brandingColors[colorKey] ?? brandingColors[defaultBrandingColorKey]!;
}

/// Tenant branding configuration
class TenantBranding {
  final String displayName;
  final String colorKey;
  final Color color;

  const TenantBranding({
    required this.displayName,
    required this.colorKey,
    required this.color,
  });

  /// Default Yaimbo branding
  static const TenantBranding defaultBranding = TenantBranding(
    displayName: defaultBrandingName,
    colorKey: defaultBrandingColorKey,
    color: Color(0xFF8B5CF6),
  );

  /// Create branding from tenant metadata
  factory TenantBranding.fromMetadata(
    Map<String, String> metadata,
    String tenantId,
  ) {
    final displayName = metadata['display_name']?.isNotEmpty == true
        ? metadata['display_name']!
        : metadata['company_name']?.isNotEmpty == true
            ? metadata['company_name']!
            : tenantId;
    final colorKey = metadata['theme_color'] ?? defaultBrandingColorKey;
    final color = getBrandingColor(colorKey);

    return TenantBranding(
      displayName: displayName,
      colorKey: colorKey,
      color: color,
    );
  }

  /// Get the first letter for avatar display
  String get avatarLetter {
    if (displayName.isEmpty) return '?';
    return displayName[0].toUpperCase();
  }

  TenantBranding copyWith({
    String? displayName,
    String? colorKey,
  }) {
    final newColorKey = colorKey ?? this.colorKey;
    return TenantBranding(
      displayName: displayName ?? this.displayName,
      colorKey: newColorKey,
      color: getBrandingColor(newColorKey),
    );
  }
}

/// State for tenant branding
class TenantBrandingState {
  final TenantBranding branding;
  final bool isLoading;
  final String? error;

  const TenantBrandingState({
    this.branding = TenantBranding.defaultBranding,
    this.isLoading = false,
    this.error,
  });

  TenantBrandingState copyWith({
    TenantBranding? branding,
    bool? isLoading,
    String? error,
  }) {
    return TenantBrandingState(
      branding: branding ?? this.branding,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }
}

/// Notifier for managing tenant branding
class TenantBrandingNotifier extends StateNotifier<TenantBrandingState> {
  final ApiClient apiClient;
  final String? tenantId;

  TenantBrandingNotifier(this.apiClient, this.tenantId)
      : super(const TenantBrandingState()) {
    if (tenantId != null) {
      _loadBranding();
    }
  }

  Future<void> _loadBranding() async {
    if (tenantId == null) return;

    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.getTenant(tenantId!);
      final metadata = (result['metadata'] as Map<String, dynamic>?)
              ?.map((k, v) => MapEntry(k, v.toString())) ??
          {};

      final branding = TenantBranding.fromMetadata(metadata, tenantId!);
      state = state.copyWith(branding: branding, isLoading: false);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  /// Reload branding from server
  Future<void> reload() async {
    await _loadBranding();
  }

  /// Update branding (saves to server)
  Future<bool> updateBranding({
    String? displayName,
    String? colorKey,
  }) async {
    if (tenantId == null) return false;

    try {
      // First get current metadata
      final result = await apiClient.getTenant(tenantId!);
      final currentMetadata = (result['metadata'] as Map<String, dynamic>?)
              ?.map((k, v) => MapEntry(k, v.toString())) ??
          {};

      // Update branding fields
      final newMetadata = Map<String, String>.from(currentMetadata);
      if (displayName != null) {
        newMetadata['display_name'] = displayName;
      }
      if (colorKey != null) {
        newMetadata['theme_color'] = colorKey;
      }

      // Save to server
      await apiClient.updateTenant(tenantId!, {'metadata': newMetadata});

      // Update local state
      state = state.copyWith(
        branding: state.branding.copyWith(
          displayName: displayName,
          colorKey: colorKey,
        ),
      );

      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }
}

/// Provider for current user's tenant branding
/// For tenant users: shows their tenant's branding
/// For super-admin: shows default Yaimbo branding
final tenantBrandingProvider =
    StateNotifierProvider<TenantBrandingNotifier, TenantBrandingState>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  final authState = ref.watch(authProvider);

  // For super-admin, show default branding
  // For tenant users, load their tenant's branding
  final tenantId = authState.isSuperAdmin ? null : authState.tenantId;

  return TenantBrandingNotifier(apiClient, tenantId);
});

/// Convenience provider for just the branding object
final currentBrandingProvider = Provider<TenantBranding>((ref) {
  return ref.watch(tenantBrandingProvider).branding;
});

/// Convenience provider for the branding color
final brandingColorProvider = Provider<Color>((ref) {
  return ref.watch(currentBrandingProvider).color;
});
