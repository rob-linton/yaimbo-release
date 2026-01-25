import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Enum of all screen types that can provide context to the AI drawer.
enum ScreenType {
  dashboard,
  tenants,
  tenantDetail,
  domains,
  domainDetail,
  routes,
  routeDetail,
  routeEditor,
  metrics,
  metricsWall,
  connections,
  blockRules,
  botProtection,
  dosProtection,
  trust,
  owaspRules,
  aiAssistant,
  settings,
  audit,
  billing,
  notifications,
  unknown,
}

/// Extension to provide human-readable names for screen types.
extension ScreenTypeExtension on ScreenType {
  String get displayName {
    switch (this) {
      case ScreenType.dashboard:
        return 'Dashboard';
      case ScreenType.tenants:
        return 'Tenants';
      case ScreenType.tenantDetail:
        return 'Tenant Details';
      case ScreenType.domains:
        return 'Domains';
      case ScreenType.domainDetail:
        return 'Domain Details';
      case ScreenType.routes:
        return 'Routes';
      case ScreenType.routeDetail:
        return 'Route Details';
      case ScreenType.routeEditor:
        return 'Route Editor';
      case ScreenType.metrics:
        return 'Metrics';
      case ScreenType.metricsWall:
        return 'Metrics Wall';
      case ScreenType.connections:
        return 'Connections';
      case ScreenType.blockRules:
        return 'Block Rules';
      case ScreenType.botProtection:
        return 'Bot Protection';
      case ScreenType.dosProtection:
        return 'DoS Protection';
      case ScreenType.trust:
        return 'Yaimbo Trust';
      case ScreenType.owaspRules:
        return 'OWASP Rules';
      case ScreenType.aiAssistant:
        return 'AI Assistant';
      case ScreenType.settings:
        return 'Settings';
      case ScreenType.audit:
        return 'Audit Log';
      case ScreenType.billing:
        return 'Billing';
      case ScreenType.notifications:
        return 'Notifications';
      case ScreenType.unknown:
        return 'Unknown';
    }
  }

  /// Returns a brief description of what kind of context the AI should focus on.
  String get contextHint {
    switch (this) {
      case ScreenType.dashboard:
        return 'Overview of tenant health and metrics';
      case ScreenType.dosProtection:
        return 'DoS protection configuration, rate limits, and blocked IPs';
      case ScreenType.botProtection:
        return 'Bot detection categories, whitelists, and auto-block settings';
      case ScreenType.owaspRules:
        return 'WAF rules, CRS categories, exclusions, and thresholds';
      case ScreenType.trust:
        return 'Trust system configuration and IP trust profiles';
      case ScreenType.routes:
      case ScreenType.routeDetail:
      case ScreenType.routeEditor:
        return 'Route configuration, upstreams, and load balancing';
      case ScreenType.domains:
      case ScreenType.domainDetail:
        return 'Domain configuration, DNS, and TLS certificates';
      case ScreenType.connections:
        return 'Active connections and IP behavioral profiles';
      case ScreenType.blockRules:
        return 'IP blocklists and whitelist configuration';
      case ScreenType.metrics:
      case ScreenType.metricsWall:
        return 'Traffic metrics, error rates, and performance data';
      default:
        return 'General configuration and settings';
    }
  }
}

/// Context information from the currently active screen.
/// This is passed to the AI to help it understand what the user is looking at.
class ScreenContext {
  /// The type of screen currently displayed.
  final ScreenType screenType;

  /// The tenant ID this screen is showing (if applicable).
  final String? tenantId;

  /// The tenant name for display purposes.
  final String? tenantName;

  /// Additional screen-specific data that might be useful for context.
  /// Examples:
  /// - DoS Protection: {'current_tab': 'config', 'mode': 'block', 'blocked_count': 5}
  /// - OWASP Rules: {'current_category': 'sqli', 'paranoia_level': 2}
  /// - Routes: {'selected_route_id': 'abc123', 'route_count': 10}
  final Map<String, dynamic> focusData;

  /// Timestamp when this context was set.
  final DateTime setAt;

  ScreenContext({
    required this.screenType,
    this.tenantId,
    this.tenantName,
    this.focusData = const {},
    DateTime? setAt,
  }) : setAt = setAt ?? DateTime.now();

  /// Creates a copy with updated fields.
  ScreenContext copyWith({
    ScreenType? screenType,
    String? tenantId,
    String? tenantName,
    Map<String, dynamic>? focusData,
  }) {
    return ScreenContext(
      screenType: screenType ?? this.screenType,
      tenantId: tenantId ?? this.tenantId,
      tenantName: tenantName ?? this.tenantName,
      focusData: focusData ?? this.focusData,
      setAt: DateTime.now(),
    );
  }

  /// Updates the focus data while keeping other fields.
  ScreenContext withFocusData(Map<String, dynamic> newData) {
    return copyWith(
      focusData: {...focusData, ...newData},
    );
  }

  /// Converts to a map for API transmission.
  Map<String, dynamic> toJson() {
    return {
      'screen_type': screenType.name,
      'screen_display_name': screenType.displayName,
      'context_hint': screenType.contextHint,
      'tenant_id': tenantId,
      'tenant_name': tenantName,
      'focus_data': focusData,
      'set_at': setAt.toIso8601String(),
    };
  }

  /// Returns a brief display string for the context bar.
  String get displayString {
    final buffer = StringBuffer(screenType.displayName);
    if (tenantName != null) {
      buffer.write(' - $tenantName');
    } else if (tenantId != null && tenantId != 'default') {
      buffer.write(' - $tenantId');
    }
    return buffer.toString();
  }

  @override
  String toString() {
    return 'ScreenContext(screenType: $screenType, tenantId: $tenantId, focusData: $focusData)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ScreenContext &&
        other.screenType == screenType &&
        other.tenantId == tenantId &&
        other.tenantName == tenantName &&
        _mapEquals(other.focusData, focusData);
  }

  @override
  int get hashCode {
    return Object.hash(screenType, tenantId, tenantName, focusData.hashCode);
  }
}

bool _mapEquals(Map<String, dynamic> a, Map<String, dynamic> b) {
  if (a.length != b.length) return false;
  for (final key in a.keys) {
    if (!b.containsKey(key) || a[key] != b[key]) return false;
  }
  return true;
}

/// State notifier for managing the current screen context.
class ScreenContextNotifier extends StateNotifier<ScreenContext?> {
  ScreenContextNotifier() : super(null);

  /// Sets the current screen context.
  /// Called by screens when they become active.
  void setContext(ScreenContext context) {
    state = context;
  }

  /// Updates just the focus data without changing the screen type.
  /// Useful for when the user changes tabs or selects items within a screen.
  void updateFocusData(Map<String, dynamic> data) {
    if (state != null) {
      state = state!.withFocusData(data);
    }
  }

  /// Updates the tenant information.
  void updateTenant(String? tenantId, {String? tenantName}) {
    if (state != null) {
      state = state!.copyWith(tenantId: tenantId, tenantName: tenantName);
    }
  }

  /// Clears the current context.
  /// Called when navigating away or when context is no longer relevant.
  void clearContext() {
    state = null;
  }
}

/// Provider for the current screen context.
final screenContextProvider =
    StateNotifierProvider<ScreenContextNotifier, ScreenContext?>((ref) {
  return ScreenContextNotifier();
});

/// Convenience provider to check if context is available.
final hasScreenContextProvider = Provider<bool>((ref) {
  return ref.watch(screenContextProvider) != null;
});

/// Provider for just the screen type (for conditional UI rendering).
final currentScreenTypeProvider = Provider<ScreenType?>((ref) {
  return ref.watch(screenContextProvider)?.screenType;
});
