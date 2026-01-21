import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth_provider.dart';
import '../services/api_client.dart';

/// CRS WAF mode
enum CrsMode {
  off,   // Disabled
  warn,  // Log only, no blocking
  block, // Active blocking
}

/// Performance tier for CRS rules
///
/// Tiers balance performance vs protection (tested at 200 connections):
/// - highPerformance: Fast pattern matching, ~100 rules, ~78,000 RPS
/// - standard: Regex patterns, ~300 rules, ~77,000 RPS
/// - maximumSecurity: Full protection, ~500+ rules, ~76,000 RPS
///
/// Note: Tier selection has minimal impact (~3% difference). The significant
/// performance impact comes from enabling response inspection (phases 3/4),
/// which reduces throughput by ~24% to ~63,000 RPS.
enum PerformanceTier {
  highPerformance,   // Was: essential
  standard,          // Was: balanced
  maximumSecurity,   // Was: comprehensive
}

/// Extension for PerformanceTier
extension PerformanceTierExtension on PerformanceTier {
  /// Display name for UI
  String get displayName => switch (this) {
    PerformanceTier.highPerformance => 'High Performance',
    PerformanceTier.standard => 'Standard',
    PerformanceTier.maximumSecurity => 'Maximum Security',
  };

  /// Redis value for API communication (backwards compatible)
  String get redisValue => switch (this) {
    PerformanceTier.highPerformance => 'essential',
    PerformanceTier.standard => 'balanced',
    PerformanceTier.maximumSecurity => 'comprehensive',
  };

  /// Parse from Redis value string
  static PerformanceTier fromRedisValue(String value) => switch (value) {
    'essential' => PerformanceTier.highPerformance,
    'balanced' => PerformanceTier.standard,
    'comprehensive' => PerformanceTier.maximumSecurity,
    _ => PerformanceTier.standard,
  };

  String get subtitle => switch (this) {
    PerformanceTier.highPerformance => '~78,000 RPS • Basic Protection',
    PerformanceTier.standard => '~77,000 RPS • Recommended',
    PerformanceTier.maximumSecurity => '~76,000 RPS • Full Protection',
  };

  String get description => switch (this) {
    PerformanceTier.highPerformance =>
        'Basic protection using fast pattern matching (@pm, @ipMatch). Best for static sites and high-RPS APIs where latency is critical.',
    PerformanceTier.standard =>
        'Standard protection with regex patterns. Suitable for most web applications and APIs.',
    PerformanceTier.maximumSecurity =>
        'Full protection including libinjection and character anomaly detection. For banking, healthcare, and high-security targets.',
  };

  String get ruleCountDescription => switch (this) {
    PerformanceTier.highPerformance => '~30 rules',
    PerformanceTier.standard => '~390 rules',
    PerformanceTier.maximumSecurity => '~505 rules',
  };

  String get performanceEstimate => switch (this) {
    PerformanceTier.highPerformance => '~78K RPS',
    PerformanceTier.standard => '~77K RPS',
    PerformanceTier.maximumSecurity => '~76K RPS',
  };

  String get protectionLevel => switch (this) {
    PerformanceTier.highPerformance => 'Basic',
    PerformanceTier.standard => 'Standard',
    PerformanceTier.maximumSecurity => 'Maximum',
  };
}

/// Auto-block mode for CRS: off, warn (monitor only), or block (active blocking)
enum CrsAutoBlockMode {
  off,   // Disabled - no tracking or blocking
  warn,  // Monitor only - track what would be blocked but don't block
  block, // Active - actually block IPs that exceed threshold
}

/// Auto-block configuration model for CRS
class CrsAutoBlockConfig {
  final CrsAutoBlockMode mode;
  final int threshold;
  final int durationHours;
  final String resetMode;
  final int lastReset;

  const CrsAutoBlockConfig({
    this.mode = CrsAutoBlockMode.off,
    this.threshold = 5,  // Lower than bot protection (25) since WAF violations are more serious
    this.durationHours = 24,
    this.resetMode = 'daily',
    this.lastReset = 0,
  });

  factory CrsAutoBlockConfig.fromJson(Map<String, dynamic> json) {
    final modeStr = json['mode'] as String? ?? 'off';
    final mode = CrsAutoBlockMode.values.firstWhere(
      (m) => m.name == modeStr,
      orElse: () => CrsAutoBlockMode.off,
    );

    return CrsAutoBlockConfig(
      mode: mode,
      threshold: json['threshold'] as int? ?? 5,
      durationHours: json['duration_hours'] as int? ?? 24,
      resetMode: json['reset_mode'] as String? ?? 'daily',
      lastReset: json['last_reset'] as int? ?? 0,
    );
  }

  CrsAutoBlockConfig copyWith({
    CrsAutoBlockMode? mode,
    int? threshold,
    int? durationHours,
    String? resetMode,
    int? lastReset,
  }) {
    return CrsAutoBlockConfig(
      mode: mode ?? this.mode,
      threshold: threshold ?? this.threshold,
      durationHours: durationHours ?? this.durationHours,
      resetMode: resetMode ?? this.resetMode,
      lastReset: lastReset ?? this.lastReset,
    );
  }

  /// Whether auto-blocking is enabled (warn or block mode)
  bool get enabled => mode != CrsAutoBlockMode.off;

  /// Whether we're in warn-only mode (monitor but don't block)
  bool get isWarnMode => mode == CrsAutoBlockMode.warn;

  /// Whether we're actively blocking
  bool get isBlockMode => mode == CrsAutoBlockMode.block;

  /// Returns the threshold preset name based on current value
  String get presetName {
    switch (threshold) {
      case 3:
        return 'Strict';
      case 5:
        return 'Moderate';
      case 10:
        return 'Permissive';
      case 25:
        return 'Very Permissive';
      case 0:
        return 'Disabled';
      default:
        return 'Custom ($threshold)';
    }
  }

  /// Returns human-readable duration
  String get durationLabel {
    if (durationHours == 1) return '1 hour';
    if (durationHours < 24) return '$durationHours hours';
    if (durationHours == 24) return '1 day';
    if (durationHours == 168) return '7 days';
    if (durationHours == 720) return '30 days';
    return '$durationHours hours';
  }

  /// Returns human-readable mode label
  String get modeLabel {
    switch (mode) {
      case CrsAutoBlockMode.off:
        return 'Off';
      case CrsAutoBlockMode.warn:
        return 'Warn';
      case CrsAutoBlockMode.block:
        return 'Block';
    }
  }
}

/// CRS category model
class CrsCategory {
  final String id;
  final String name;
  final String description;
  final int ruleCount;
  final bool enabled;
  final int blockCount;
  // Tier counts - rules per performance tier
  final int essentialCount;
  final int balancedCount;
  final int comprehensiveCount;
  // Paranoia level counts
  final int pl1Count;
  final int pl2Count;
  final int pl3Count;
  final int pl4Count;
  // Phase counts - rules per WAF phase
  final int phase1Count;
  final int phase2Count;
  final int phase3Count;
  final int phase4Count;
  // Per-category exclusion/inclusion counts for state detection
  final int exclusionsCount;
  final int inclusionsCount;

  CrsCategory({
    required this.id,
    required this.name,
    required this.description,
    this.ruleCount = 0,
    this.enabled = false,
    this.blockCount = 0,
    this.essentialCount = 0,
    this.balancedCount = 0,
    this.comprehensiveCount = 0,
    this.pl1Count = 0,
    this.pl2Count = 0,
    this.pl3Count = 0,
    this.pl4Count = 0,
    this.phase1Count = 0,
    this.phase2Count = 0,
    this.phase3Count = 0,
    this.phase4Count = 0,
    this.exclusionsCount = 0,
    this.inclusionsCount = 0,
  });

  factory CrsCategory.fromJson(String id, Map<String, dynamic> json, {bool enabled = false}) {
    return CrsCategory(
      id: id,
      name: json['name'] as String? ?? id,
      description: json['description'] as String? ?? '',
      ruleCount: json['rule_count'] as int? ?? 0,
      enabled: enabled,
      blockCount: 0,
      essentialCount: json['essential_count'] as int? ?? 0,
      balancedCount: json['balanced_count'] as int? ?? 0,
      comprehensiveCount: json['comprehensive_count'] as int? ?? 0,
      pl1Count: json['pl1_count'] as int? ?? 0,
      pl2Count: json['pl2_count'] as int? ?? 0,
      pl3Count: json['pl3_count'] as int? ?? 0,
      pl4Count: json['pl4_count'] as int? ?? 0,
      phase1Count: json['phase1_count'] as int? ?? 0,
      phase2Count: json['phase2_count'] as int? ?? 0,
      phase3Count: json['phase3_count'] as int? ?? 0,
      phase4Count: json['phase4_count'] as int? ?? 0,
      exclusionsCount: json['exclusions_count'] as int? ?? 0,
      inclusionsCount: json['inclusions_count'] as int? ?? 0,
    );
  }

  CrsCategory copyWith({bool? enabled, int? blockCount, int? exclusionsCount, int? inclusionsCount}) {
    return CrsCategory(
      id: id,
      name: name,
      description: description,
      ruleCount: ruleCount,
      enabled: enabled ?? this.enabled,
      blockCount: blockCount ?? this.blockCount,
      essentialCount: essentialCount,
      balancedCount: balancedCount,
      comprehensiveCount: comprehensiveCount,
      pl1Count: pl1Count,
      pl2Count: pl2Count,
      pl3Count: pl3Count,
      pl4Count: pl4Count,
      phase1Count: phase1Count,
      phase2Count: phase2Count,
      phase3Count: phase3Count,
      phase4Count: phase4Count,
      exclusionsCount: exclusionsCount ?? this.exclusionsCount,
      inclusionsCount: inclusionsCount ?? this.inclusionsCount,
    );
  }

  /// Calculate active rule count based on performance tier and paranoia level
  int activeRuleCount(PerformanceTier tier, int paranoiaLevel) {
    // First filter by tier
    int tierFiltered;
    switch (tier) {
      case PerformanceTier.highPerformance:
        tierFiltered = essentialCount;
        break;
      case PerformanceTier.standard:
        tierFiltered = essentialCount + balancedCount;
        break;
      case PerformanceTier.maximumSecurity:
        tierFiltered = ruleCount; // All rules
        break;
    }

    // If no tier data available, fall back to paranoia-level-only calculation
    if (essentialCount == 0 && balancedCount == 0 && comprehensiveCount == 0) {
      // Fall back to paranoia level filtering only
      int plFiltered = 0;
      if (paranoiaLevel >= 1) plFiltered += pl1Count;
      if (paranoiaLevel >= 2) plFiltered += pl2Count;
      if (paranoiaLevel >= 3) plFiltered += pl3Count;
      if (paranoiaLevel >= 4) plFiltered += pl4Count;
      return plFiltered > 0 ? plFiltered : ruleCount;
    }

    // For simplicity, return the tier-filtered count
    // In practice, the intersection of tier and paranoia level is complex
    // but tier is the primary filter in fh-client
    return tierFiltered;
  }
}

/// CRS block entry model
class CrsBlockEntry {
  final DateTime timestamp;
  final String ip;
  final String ruleId;
  final String category;
  final String severity;
  final String message;
  final String path;

  CrsBlockEntry({
    required this.timestamp,
    required this.ip,
    required this.ruleId,
    required this.category,
    required this.severity,
    required this.message,
    required this.path,
  });

  factory CrsBlockEntry.fromJson(Map<String, dynamic> json) {
    return CrsBlockEntry(
      timestamp: DateTime.fromMillisecondsSinceEpoch((json['ts'] as int? ?? 0) * 1000),
      ip: json['ip'] as String? ?? '',
      ruleId: json['rule_id'] as String? ?? '',
      category: json['category'] as String? ?? '',
      severity: json['severity'] as String? ?? '',
      message: json['message'] as String? ?? '',
      path: json['path'] as String? ?? '',
    );
  }
}

/// Individual CRS rule with exclusion/inclusion status
class CrsRule {
  final String id;
  final String msg;
  final String severity;
  final int paranoiaLevel;
  final int phase;
  final bool excluded;  // Rule explicitly turned OFF
  final bool included;  // Rule explicitly turned ON (overrides tier filtering)
  final String performanceTier; // 'essential', 'balanced', or 'comprehensive'
  // Rule definition details
  final List<Map<String, dynamic>> variables;
  final String operatorType;
  final String operatorValue;
  final bool operatorNegated;
  final List<String> transformations;

  CrsRule({
    required this.id,
    required this.msg,
    required this.severity,
    required this.paranoiaLevel,
    required this.phase,
    required this.excluded,
    this.included = false,
    this.performanceTier = 'balanced',
    this.variables = const [],
    this.operatorType = '',
    this.operatorValue = '',
    this.operatorNegated = false,
    this.transformations = const [],
  });

  factory CrsRule.fromJson(Map<String, dynamic> json) {
    return CrsRule(
      id: json['id'] as String? ?? '',
      msg: json['msg'] as String? ?? '',
      severity: json['severity'] as String? ?? 'unknown',
      paranoiaLevel: json['paranoia_level'] as int? ?? 1,
      phase: json['phase'] as int? ?? 1,
      excluded: json['excluded'] as bool? ?? false,
      included: json['included'] as bool? ?? false,
      performanceTier: json['performance_tier'] as String? ?? 'balanced',
      variables: (json['variables'] as List<dynamic>?)
              ?.map((v) => v as Map<String, dynamic>)
              .toList() ??
          [],
      operatorType: json['operator_type'] as String? ?? '',
      operatorValue: json['operator_value'] as String? ?? '',
      operatorNegated: json['operator_negated'] as bool? ?? false,
      transformations: (json['transformations'] as List<dynamic>?)
              ?.map((t) => t.toString())
              .toList() ??
          [],
    );
  }

  CrsRule copyWith({bool? excluded, bool? included}) {
    return CrsRule(
      id: id,
      msg: msg,
      severity: severity,
      paranoiaLevel: paranoiaLevel,
      phase: phase,
      excluded: excluded ?? this.excluded,
      included: included ?? this.included,
      performanceTier: performanceTier,
      variables: variables,
      operatorType: operatorType,
      operatorValue: operatorValue,
      operatorNegated: operatorNegated,
      transformations: transformations,
    );
  }

  /// Check if this rule is effectively enabled for the given tier
  /// A rule is enabled if:
  /// 1. It's in the inclusions list (force enabled), OR
  /// 2. It's in the current tier AND not in exclusions
  bool isEffectivelyEnabled(PerformanceTier tier) {
    if (excluded) return false;
    if (included) return true;
    return isActiveForTier(tier);
  }

  /// Check if this rule is active for the given performance tier
  bool isActiveForTier(PerformanceTier tier) {
    switch (tier) {
      case PerformanceTier.highPerformance:
        return performanceTier == 'essential';
      case PerformanceTier.standard:
        return performanceTier == 'essential' || performanceTier == 'balanced';
      case PerformanceTier.maximumSecurity:
        return true; // All rules included
    }
  }

  /// Reconstruct a simplified SecRule-style representation
  String toSecRuleFormat() {
    // Build variables string
    final varsStr = variables.map((v) {
      final type = v['type'] as String? ?? '';
      final name = v['name'] as String?;
      final exclusions = v['exclusions'] as List<dynamic>?;

      String varStr = type;
      if (name != null && name.isNotEmpty) {
        varStr += ':$name';
      }
      if (exclusions != null && exclusions.isNotEmpty) {
        for (final exc in exclusions) {
          varStr = '!$varStr|${exc.toString()}';
        }
      }
      return varStr;
    }).join('|');

    // Build operator string
    final negation = operatorNegated ? '!' : '';
    final opStr = '"$negation@$operatorType ${_truncateOperatorValue(operatorValue)}"';

    // Build transformations
    final tStr = transformations.isNotEmpty
        ? 't:${transformations.join(',t:')}'
        : '';

    return 'SecRule $varsStr $opStr\n'
        '    "id:$id,phase:$phase,${tStr.isNotEmpty ? '$tStr,' : ''}..."';
  }

  /// Truncate long operator values for display
  String _truncateOperatorValue(String value) {
    if (value.length <= 80) return value;
    return '${value.substring(0, 77)}...';
  }
}

/// Parameters for the category rules provider
class CrsCategoryRulesParams {
  final String tenantId;
  final String category;

  CrsCategoryRulesParams({required this.tenantId, required this.category});

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CrsCategoryRulesParams &&
          tenantId == other.tenantId &&
          category == other.category;

  @override
  int get hashCode => Object.hash(tenantId, category);
}

/// Per-tenant CRS configuration state
class CrsConfigState {
  final bool enabled;
  final CrsMode mode;
  final int paranoiaLevel;
  final int anomalyThreshold;
  final PerformanceTier performanceTier;
  final String? appliedPreset;
  final List<CrsCategory> categories;
  final List<String> exclusions;
  final List<String> inclusions; // Rules forced ON (override tier filtering)
  final List<String> whitelist;
  final List<CrsBlockEntry> recentBlocks;
  final int totalBlocked;
  final int totalWarned;
  final String? crsVersion;
  final String? crsLoadedAt;
  final bool crsSeeded; // Pre-seeded during Docker build
  // Aggregate rule counts by tier
  final int tierEssentialCount;
  final int tierBalancedCount;
  final int tierComprehensiveCount;
  // Aggregate rule counts by paranoia level
  final int paranoiaPl1Count;
  final int paranoiaPl2Count;
  final int paranoiaPl3Count;
  final int paranoiaPl4Count;
  // Enabled phases (1=request headers, 2=request body, 3=response headers, 4=response body)
  final List<int> enabledPhases;
  // Rule counts per phase
  final int phase1Count;
  final int phase2Count;
  final int phase3Count;
  final int phase4Count;
  // Phase warnings for UI display
  final Map<String, String> phaseWarnings;
  // Auto-block configuration
  final CrsAutoBlockConfig autoBlockConfig;
  final bool isLoading;
  final String? error;

  CrsConfigState({
    this.enabled = false,
    this.mode = CrsMode.warn,
    this.paranoiaLevel = 1,
    this.anomalyThreshold = 5,
    this.performanceTier = PerformanceTier.standard,
    this.appliedPreset,
    this.categories = const [],
    this.exclusions = const [],
    this.inclusions = const [],
    this.whitelist = const [],
    this.recentBlocks = const [],
    this.totalBlocked = 0,
    this.totalWarned = 0,
    this.crsVersion,
    this.crsLoadedAt,
    this.crsSeeded = false,
    this.tierEssentialCount = 0,
    this.tierBalancedCount = 0,
    this.tierComprehensiveCount = 0,
    this.paranoiaPl1Count = 0,
    this.paranoiaPl2Count = 0,
    this.paranoiaPl3Count = 0,
    this.paranoiaPl4Count = 0,
    this.enabledPhases = const [1, 2], // Default: request phases only
    this.phase1Count = 0,
    this.phase2Count = 0,
    this.phase3Count = 0,
    this.phase4Count = 0,
    this.phaseWarnings = const {},
    this.autoBlockConfig = const CrsAutoBlockConfig(),
    this.isLoading = false,
    this.error,
  });

  CrsConfigState copyWith({
    bool? enabled,
    CrsMode? mode,
    int? paranoiaLevel,
    int? anomalyThreshold,
    PerformanceTier? performanceTier,
    String? appliedPreset,
    bool clearPreset = false,
    List<CrsCategory>? categories,
    List<String>? exclusions,
    List<String>? inclusions,
    List<String>? whitelist,
    List<CrsBlockEntry>? recentBlocks,
    int? totalBlocked,
    int? totalWarned,
    String? crsVersion,
    String? crsLoadedAt,
    bool? crsSeeded,
    int? tierEssentialCount,
    int? tierBalancedCount,
    int? tierComprehensiveCount,
    int? paranoiaPl1Count,
    int? paranoiaPl2Count,
    int? paranoiaPl3Count,
    int? paranoiaPl4Count,
    List<int>? enabledPhases,
    int? phase1Count,
    int? phase2Count,
    int? phase3Count,
    int? phase4Count,
    Map<String, String>? phaseWarnings,
    CrsAutoBlockConfig? autoBlockConfig,
    bool? isLoading,
    String? error,
  }) {
    return CrsConfigState(
      enabled: enabled ?? this.enabled,
      mode: mode ?? this.mode,
      paranoiaLevel: paranoiaLevel ?? this.paranoiaLevel,
      anomalyThreshold: anomalyThreshold ?? this.anomalyThreshold,
      performanceTier: performanceTier ?? this.performanceTier,
      appliedPreset: clearPreset ? null : (appliedPreset ?? this.appliedPreset),
      categories: categories ?? this.categories,
      exclusions: exclusions ?? this.exclusions,
      inclusions: inclusions ?? this.inclusions,
      whitelist: whitelist ?? this.whitelist,
      recentBlocks: recentBlocks ?? this.recentBlocks,
      totalBlocked: totalBlocked ?? this.totalBlocked,
      totalWarned: totalWarned ?? this.totalWarned,
      crsVersion: crsVersion ?? this.crsVersion,
      crsLoadedAt: crsLoadedAt ?? this.crsLoadedAt,
      crsSeeded: crsSeeded ?? this.crsSeeded,
      tierEssentialCount: tierEssentialCount ?? this.tierEssentialCount,
      tierBalancedCount: tierBalancedCount ?? this.tierBalancedCount,
      tierComprehensiveCount: tierComprehensiveCount ?? this.tierComprehensiveCount,
      paranoiaPl1Count: paranoiaPl1Count ?? this.paranoiaPl1Count,
      paranoiaPl2Count: paranoiaPl2Count ?? this.paranoiaPl2Count,
      paranoiaPl3Count: paranoiaPl3Count ?? this.paranoiaPl3Count,
      paranoiaPl4Count: paranoiaPl4Count ?? this.paranoiaPl4Count,
      enabledPhases: enabledPhases ?? this.enabledPhases,
      phase1Count: phase1Count ?? this.phase1Count,
      phase2Count: phase2Count ?? this.phase2Count,
      phase3Count: phase3Count ?? this.phase3Count,
      phase4Count: phase4Count ?? this.phase4Count,
      phaseWarnings: phaseWarnings ?? this.phaseWarnings,
      autoBlockConfig: autoBlockConfig ?? this.autoBlockConfig,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }

  /// Human-readable mode label
  String get modeLabel {
    switch (mode) {
      case CrsMode.off:
        return 'Off';
      case CrsMode.warn:
        return 'Warn';
      case CrsMode.block:
        return 'Block';
    }
  }

  /// Paranoia level description
  String get paranoiaDescription {
    switch (paranoiaLevel) {
      case 1:
        return 'PL1 - Low false positives, blocks common attacks';
      case 2:
        return 'PL2 - Moderate, additional evasion detection';
      case 3:
        return 'PL3 - Strict, more aggressive detection';
      case 4:
        return 'PL4 - Very strict, maximum protection';
      default:
        return 'Unknown';
    }
  }
}

/// Per-tenant CRS configuration notifier
class CrsConfigNotifier extends StateNotifier<CrsConfigState> {
  final ApiClient _apiClient;
  final String _tenantId;

  CrsConfigNotifier(this._apiClient, this._tenantId) : super(CrsConfigState());

  Future<void> load() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      // Load tenant CRS config
      final configData = await _apiClient.get('/api/tenants/$_tenantId/crs');

      final enabled = configData['enabled'] as bool? ?? false;
      final modeStr = configData['mode'] as String? ?? 'warn';
      final mode = CrsMode.values.firstWhere(
        (m) => m.name == modeStr,
        orElse: () => CrsMode.warn,
      );
      final paranoiaLevel = configData['paranoia_level'] as int? ?? 1;
      final anomalyThreshold = configData['anomaly_threshold'] as int? ?? 5;

      // Parse performance tier (using Redis value for backwards compatibility)
      final tierStr = configData['performance_tier'] as String? ?? 'balanced';
      final performanceTier = PerformanceTierExtension.fromRedisValue(tierStr);
      final appliedPreset = configData['applied_preset'] as String?;

      final exclusions = (configData['exclusions'] as List<dynamic>?)?.cast<String>() ?? [];
      final inclusions = (configData['inclusions'] as List<dynamic>?)?.cast<String>() ?? [];
      final whitelist = (configData['whitelist'] as List<dynamic>?)?.cast<String>() ?? [];
      final totalBlocked = configData['total_blocked'] as int? ?? 0;
      final totalWarned = configData['total_warned'] as int? ?? 0;
      final crsVersion = configData['crs_version'] as String?;
      final crsLoadedAt = configData['crs_loaded_at'] as String?;
      final crsSeeded = configData['crs_seeded'] as bool? ?? false;

      // Parse tier rule counts
      final tierCounts = configData['tier_rule_counts'] as Map<String, dynamic>? ?? {};
      final tierEssentialCount = tierCounts['essential'] as int? ?? 0;
      final tierBalancedCount = tierCounts['balanced'] as int? ?? 0;
      final tierComprehensiveCount = tierCounts['comprehensive'] as int? ?? 0;

      // Parse paranoia level rule counts
      final paranoiaCounts = configData['paranoia_rule_counts'] as Map<String, dynamic>? ?? {};
      final paranoiaPl1Count = paranoiaCounts['pl1'] as int? ?? 0;
      final paranoiaPl2Count = paranoiaCounts['pl2'] as int? ?? 0;
      final paranoiaPl3Count = paranoiaCounts['pl3'] as int? ?? 0;
      final paranoiaPl4Count = paranoiaCounts['pl4'] as int? ?? 0;

      // Parse enabled phases (default: 1 and 2; phases 3 and 4 are opt-in)
      final enabledPhases = (configData['enabled_phases'] as List<dynamic>?)
              ?.map((e) => e as int)
              .toList() ??
          [1, 2];

      // Parse phase rule counts
      final phaseCounts = configData['phase_rule_counts'] as Map<String, dynamic>? ?? {};
      final phase1Count = phaseCounts['phase1'] as int? ?? 0;
      final phase2Count = phaseCounts['phase2'] as int? ?? 0;
      final phase3Count = phaseCounts['phase3'] as int? ?? 0;
      final phase4Count = phaseCounts['phase4'] as int? ?? 0;

      // Parse phase warnings
      final phaseWarningsRaw = configData['phase_warnings'] as Map<String, dynamic>? ?? {};
      final phaseWarnings = phaseWarningsRaw.map((k, v) => MapEntry(k, v.toString()));

      // Parse categories
      final categoriesData = (configData['categories'] as Map<String, dynamic>?) ?? {};
      final categories = categoriesData.entries.map((entry) {
        final catData = entry.value as Map<String, dynamic>;
        final isEnabled = catData['enabled'] as bool? ?? false;
        return CrsCategory.fromJson(entry.key, catData, enabled: isEnabled);
      }).toList();

      // Load recent blocks
      final blocksData = await _apiClient.get('/api/tenants/$_tenantId/crs/recent-blocks');
      final blocksList = (blocksData['blocks'] as List<dynamic>?) ?? [];
      final recentBlocks = blocksList.map((json) => CrsBlockEntry.fromJson(json as Map<String, dynamic>)).toList();

      // Load auto-block config
      final autoBlockData = await _apiClient.get('/api/tenants/$_tenantId/crs/auto-block');
      final autoBlockConfig = CrsAutoBlockConfig.fromJson(autoBlockData);

      state = CrsConfigState(
        enabled: enabled,
        mode: mode,
        paranoiaLevel: paranoiaLevel,
        anomalyThreshold: anomalyThreshold,
        performanceTier: performanceTier,
        appliedPreset: appliedPreset,
        categories: categories,
        exclusions: exclusions,
        inclusions: inclusions,
        whitelist: whitelist,
        recentBlocks: recentBlocks,
        totalBlocked: totalBlocked,
        totalWarned: totalWarned,
        crsVersion: crsVersion,
        crsLoadedAt: crsLoadedAt,
        crsSeeded: crsSeeded,
        tierEssentialCount: tierEssentialCount,
        tierBalancedCount: tierBalancedCount,
        tierComprehensiveCount: tierComprehensiveCount,
        paranoiaPl1Count: paranoiaPl1Count,
        paranoiaPl2Count: paranoiaPl2Count,
        paranoiaPl3Count: paranoiaPl3Count,
        paranoiaPl4Count: paranoiaPl4Count,
        enabledPhases: enabledPhases,
        phase1Count: phase1Count,
        phase2Count: phase2Count,
        phase3Count: phase3Count,
        phase4Count: phase4Count,
        phaseWarnings: phaseWarnings,
        autoBlockConfig: autoBlockConfig,
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> updateConfig({
    bool? enabled,
    CrsMode? mode,
    int? paranoiaLevel,
    int? anomalyThreshold,
    PerformanceTier? performanceTier,
  }) async {
    try {
      final body = <String, dynamic>{};
      if (enabled != null) body['enabled'] = enabled;
      if (mode != null) body['mode'] = mode.name;
      if (paranoiaLevel != null) body['paranoia_level'] = paranoiaLevel;
      if (anomalyThreshold != null) body['anomaly_threshold'] = anomalyThreshold;
      if (performanceTier != null) body['performance_tier'] = performanceTier.redisValue;

      await _apiClient.put('/api/tenants/$_tenantId/crs', body);

      state = state.copyWith(
        enabled: enabled ?? state.enabled,
        mode: mode ?? state.mode,
        paranoiaLevel: paranoiaLevel ?? state.paranoiaLevel,
        anomalyThreshold: anomalyThreshold ?? state.anomalyThreshold,
        performanceTier: performanceTier ?? state.performanceTier,
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Toggle a WAF phase on/off
  ///
  /// Phases 1-2 (request inspection) are always enabled by default.
  /// Phases 3-4 (response inspection) are opt-in and have performance implications.
  Future<void> togglePhase(int phase, bool enabled) async {
    try {
      // Build the new enabled phases list
      final currentPhases = Set<int>.from(state.enabledPhases);
      if (enabled) {
        currentPhases.add(phase);
      } else {
        currentPhases.remove(phase);
      }

      // Ensure phases 1-2 are always enabled (request inspection is mandatory)
      currentPhases.add(1);
      currentPhases.add(2);

      final newPhases = currentPhases.toList()..sort();

      await _apiClient.put('/api/tenants/$_tenantId/crs', {
        'enabled_phases': newPhases,
      });

      state = state.copyWith(enabledPhases: newPhases);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Update performance tier (with optional preset clear)
  Future<void> updatePerformanceTier(PerformanceTier tier) async {
    try {
      await _apiClient.put('/api/tenants/$_tenantId/crs', {
        'performance_tier': tier.redisValue,
      });

      // Clear applied preset when manually changing tier
      state = state.copyWith(
        performanceTier: tier,
        clearPreset: true,
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Apply an application preset
  Future<void> applyPreset(String presetId) async {
    try {
      await _apiClient.post('/api/tenants/$_tenantId/crs/preset', {
        'preset_id': presetId,
      });

      // Reload to get updated config
      await load();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Clear applied preset (restore manual configuration)
  Future<void> clearPreset() async {
    try {
      await _apiClient.delete('/api/tenants/$_tenantId/crs/preset');

      state = state.copyWith(clearPreset: true);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> toggleCategory(String categoryId, bool enabled) async {
    try {
      await _apiClient.put(
        '/api/tenants/$_tenantId/crs/categories/$categoryId',
        {'enabled': enabled},
      );

      // Update local state
      final updatedCategories = state.categories.map((cat) {
        if (cat.id == categoryId) {
          return cat.copyWith(enabled: enabled);
        }
        return cat;
      }).toList();

      state = state.copyWith(categories: updatedCategories);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> addExclusion(String ruleId, String categoryId) async {
    try {
      await _apiClient.post(
        '/api/tenants/$_tenantId/crs/exclusions',
        {'rule_id': ruleId},
      );

      // Update category's exclusionsCount
      final updatedCategories = state.categories.map((cat) {
        if (cat.id == categoryId) {
          return cat.copyWith(exclusionsCount: cat.exclusionsCount + 1);
        }
        return cat;
      }).toList();

      state = state.copyWith(
        exclusions: [...state.exclusions, ruleId],
        categories: updatedCategories,
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> removeExclusion(String ruleId, String categoryId) async {
    try {
      await _apiClient.delete(
        '/api/tenants/$_tenantId/crs/exclusions/$ruleId',
      );

      // Update category's exclusionsCount
      final updatedCategories = state.categories.map((cat) {
        if (cat.id == categoryId) {
          return cat.copyWith(exclusionsCount: (cat.exclusionsCount - 1).clamp(0, cat.ruleCount));
        }
        return cat;
      }).toList();

      state = state.copyWith(
        exclusions: state.exclusions.where((id) => id != ruleId).toList(),
        categories: updatedCategories,
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Add a rule to inclusions (force enable, overrides tier filtering)
  Future<void> addInclusion(String ruleId, String categoryId) async {
    try {
      await _apiClient.post(
        '/api/tenants/$_tenantId/crs/inclusions',
        {'rule_id': ruleId},
      );

      final wasExcluded = state.exclusions.contains(ruleId);

      // Update category counts
      final updatedCategories = state.categories.map((cat) {
        if (cat.id == categoryId) {
          return cat.copyWith(
            inclusionsCount: cat.inclusionsCount + 1,
            // Decrement exclusionsCount if rule was excluded
            exclusionsCount: wasExcluded ? (cat.exclusionsCount - 1).clamp(0, cat.ruleCount) : cat.exclusionsCount,
          );
        }
        return cat;
      }).toList();

      state = state.copyWith(
        inclusions: [...state.inclusions, ruleId],
        // Also remove from exclusions if present
        exclusions: state.exclusions.where((id) => id != ruleId).toList(),
        categories: updatedCategories,
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Remove a rule from inclusions
  Future<void> removeInclusion(String ruleId, String categoryId) async {
    try {
      await _apiClient.delete(
        '/api/tenants/$_tenantId/crs/inclusions/$ruleId',
      );

      // Update category's inclusionsCount
      final updatedCategories = state.categories.map((cat) {
        if (cat.id == categoryId) {
          return cat.copyWith(inclusionsCount: (cat.inclusionsCount - 1).clamp(0, cat.ruleCount));
        }
        return cat;
      }).toList();

      state = state.copyWith(
        inclusions: state.inclusions.where((id) => id != ruleId).toList(),
        categories: updatedCategories,
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Toggle a rule's enabled state
  /// If rule is currently enabled, it will be excluded
  /// If rule is currently disabled (excluded or tier-filtered), it will be included
  Future<void> toggleRule(String ruleId, String categoryId, bool enable) async {
    if (enable) {
      // Enable the rule - add to inclusions
      await addInclusion(ruleId, categoryId);
    } else {
      // Disable the rule - add to exclusions
      await removeInclusion(ruleId, categoryId);
      await addExclusion(ruleId, categoryId);
    }
  }

  /// Bulk update all rules in a category (turn all ON or all OFF)
  Future<void> bulkUpdateCategoryRules(String categoryId, bool allEnabled) async {
    try {
      final response = await _apiClient.put(
        '/api/tenants/$_tenantId/crs/categories/$categoryId/rules',
        {'all_enabled': allEnabled},
      );

      // Parse the response to get updated exclusions/inclusions
      final data = response;
      final newExclusions = List<String>.from(data['exclusions'] as List? ?? []);
      final newInclusions = List<String>.from(data['inclusions'] as List? ?? []);
      final rulesAffected = data['rules_affected'] as int? ?? 0;

      // Update categories: set enabled state and update exclusion/inclusion counts
      final updatedCategories = state.categories.map((cat) {
        if (cat.id == categoryId) {
          if (allEnabled) {
            // All ON: enabled, all rules in inclusions, none in exclusions
            return cat.copyWith(enabled: true, exclusionsCount: 0, inclusionsCount: rulesAffected);
          } else {
            // All OFF: disabled, all rules in exclusions, none in inclusions
            return cat.copyWith(enabled: false, exclusionsCount: rulesAffected, inclusionsCount: 0);
          }
        }
        return cat;
      }).toList();

      // Update state with new exclusions/inclusions from the authoritative backend response
      state = state.copyWith(
        categories: updatedCategories,
        exclusions: newExclusions,
        inclusions: newInclusions,
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Reset a category to tier defaults (AUTO state)
  ///
  /// Removes all rules in this category from both exclusions AND inclusions,
  /// making the category follow tier defaults. Updates local state without
  /// full reload to preserve scroll position.
  Future<void> resetCategoryToDefaults(String categoryId) async {
    try {
      final response = await _apiClient.post(
        '/api/tenants/$_tenantId/crs/categories/$categoryId/reset',
        {},
      );

      // Parse the response to get updated exclusions/inclusions
      final data = response;
      final newExclusions = List<String>.from(data['exclusions'] as List? ?? []);
      final newInclusions = List<String>.from(data['inclusions'] as List? ?? []);

      // Update categories: enable the reset category and set its counts to 0
      final updatedCategories = state.categories.map((cat) {
        if (cat.id == categoryId) {
          // Category is enabled after reset, with zero exclusions/inclusions
          return cat.copyWith(enabled: true, exclusionsCount: 0, inclusionsCount: 0);
        }
        return cat;
      }).toList();

      // Update state with new exclusions/inclusions from the authoritative backend response
      state = state.copyWith(
        categories: updatedCategories,
        exclusions: newExclusions,
        inclusions: newInclusions,
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> addWhitelist(String path) async {
    try {
      await _apiClient.post(
        '/api/tenants/$_tenantId/crs/whitelist',
        {'path': path},
      );

      state = state.copyWith(
        whitelist: [...state.whitelist, path],
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> removeWhitelist(String path) async {
    try {
      await _apiClient.delete(
        '/api/tenants/$_tenantId/crs/whitelist/${Uri.encodeComponent(path)}',
      );

      state = state.copyWith(
        whitelist: state.whitelist.where((p) => p != path).toList(),
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Test WAF rules against a sample request
  /// Returns a WafTestResult with matched rules and anomaly score
  Future<WafTestResult> testRules({
    required String method,
    required String path,
    String? queryString,
    Map<String, String>? headers,
    String? body,
  }) async {
    try {
      final response = await _apiClient.post(
        '/api/tenants/$_tenantId/crs/test',
        {
          'method': method,
          'path': path,
          if (queryString != null) 'query_string': queryString,
          if (headers != null) 'headers': headers,
          if (body != null) 'body': body,
        },
      );

      return WafTestResult.fromJson(response);
    } catch (e) {
      return WafTestResult(
        success: false,
        error: e.toString(),
        matchedRules: [],
        anomalyScore: 0,
        wouldBlock: false,
      );
    }
  }

  /// Update auto-block configuration
  Future<void> updateAutoBlockConfig(CrsAutoBlockConfig config) async {
    try {
      await _apiClient.put('/api/tenants/$_tenantId/crs/auto-block', {
        'mode': config.mode.name,
        'threshold': config.threshold,
        'duration_hours': config.durationHours,
        'reset_mode': config.resetMode,
      });

      state = state.copyWith(autoBlockConfig: config);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Reset CRS block counts for all IPs
  Future<void> resetAutoBlockCounts() async {
    try {
      final response = await _apiClient.post('/api/tenants/$_tenantId/crs/auto-block/reset', {});
      final timestamp = response['timestamp'] as int? ?? 0;

      // Update the lastReset timestamp in the config
      state = state.copyWith(
        autoBlockConfig: state.autoBlockConfig.copyWith(lastReset: timestamp),
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }
}

/// WAF test result model
class WafTestResult {
  final bool success;
  final String? error;
  final List<WafTestMatch> matchedRules;
  final int anomalyScore;
  final bool wouldBlock;

  WafTestResult({
    required this.success,
    this.error,
    required this.matchedRules,
    required this.anomalyScore,
    required this.wouldBlock,
  });

  factory WafTestResult.fromJson(Map<String, dynamic> json) {
    final matches = (json['matched_rules'] as List<dynamic>?)
        ?.map((e) => WafTestMatch.fromJson(e as Map<String, dynamic>))
        .toList() ?? [];

    return WafTestResult(
      success: json['success'] as bool? ?? true,
      error: json['error'] as String?,
      matchedRules: matches,
      anomalyScore: json['anomaly_score'] as int? ?? 0,
      wouldBlock: json['would_block'] as bool? ?? false,
    );
  }
}

/// Individual rule match from WAF test
class WafTestMatch {
  final String ruleId;
  final String message;
  final String category;
  final String severity;
  final int scoreDelta;
  final String matchedVariable;
  final String matchedData;

  WafTestMatch({
    required this.ruleId,
    required this.message,
    required this.category,
    required this.severity,
    required this.scoreDelta,
    required this.matchedVariable,
    required this.matchedData,
  });

  factory WafTestMatch.fromJson(Map<String, dynamic> json) {
    return WafTestMatch(
      ruleId: json['rule_id'] as String? ?? '',
      message: json['message'] as String? ?? '',
      category: json['category'] as String? ?? '',
      severity: json['severity'] as String? ?? '',
      scoreDelta: json['score_delta'] as int? ?? 0,
      matchedVariable: json['matched_variable'] as String? ?? '',
      matchedData: json['matched_data'] as String? ?? '',
    );
  }
}

/// Provider for per-tenant CRS configuration
final crsConfigProvider = StateNotifierProvider.family<CrsConfigNotifier, CrsConfigState, String>(
  (ref, tenantId) {
    final apiClient = ref.watch(apiClientProvider);
    return CrsConfigNotifier(apiClient, tenantId);
  },
);

// ==================== Global CRS Status (Super-Admin Only) ====================

/// CRS GitHub release model
class CrsRelease {
  final String tag;
  final String name;
  final String publishedAt;
  final bool prerelease;

  CrsRelease({
    required this.tag,
    required this.name,
    required this.publishedAt,
    this.prerelease = false,
  });

  factory CrsRelease.fromJson(Map<String, dynamic> json) {
    return CrsRelease(
      tag: json['tag'] as String? ?? '',
      name: json['name'] as String? ?? '',
      publishedAt: json['published_at'] as String? ?? '',
      prerelease: json['prerelease'] as bool? ?? false,
    );
  }
}

/// Global CRS database status
class CrsStatus {
  final String status; // not_configured, downloading, downloaded, loading, ready, error
  final String? error;
  final String? version;
  final String? loadedAt;
  final int totalRules;
  final Map<String, int> categoryRuleCounts;
  final Map<String, dynamic>? progress;

  CrsStatus({
    required this.status,
    this.error,
    this.version,
    this.loadedAt,
    this.totalRules = 0,
    this.categoryRuleCounts = const {},
    this.progress,
  });

  factory CrsStatus.fromJson(Map<String, dynamic> json) {
    return CrsStatus(
      status: json['status'] as String? ?? 'not_configured',
      error: json['error'] as String?,
      version: json['version'] as String?,
      loadedAt: json['loaded_at']?.toString(),
      totalRules: json['total_rules'] as int? ?? 0,
      categoryRuleCounts: (json['categories'] as Map<String, dynamic>?)?.map(
        (k, v) => MapEntry(k, v as int),
      ) ?? {},
    );
  }

  bool get isReady => status == 'ready';
  bool get isLoading => status == 'loading' || status == 'downloading';
  bool get hasError => status == 'error';
  bool get needsConfiguration => status == 'not_configured';
}

/// Global CRS state (super-admin)
class CrsGlobalState {
  final CrsStatus? status;
  final List<CrsRelease> releases;
  final bool isLoading;
  final String? error;

  CrsGlobalState({
    this.status,
    this.releases = const [],
    this.isLoading = false,
    this.error,
  });

  CrsGlobalState copyWith({
    CrsStatus? status,
    List<CrsRelease>? releases,
    bool? isLoading,
    String? error,
  }) {
    return CrsGlobalState(
      status: status ?? this.status,
      releases: releases ?? this.releases,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }
}

/// Global CRS notifier (super-admin operations)
class CrsGlobalNotifier extends StateNotifier<CrsGlobalState> {
  final ApiClient _apiClient;

  CrsGlobalNotifier(this._apiClient) : super(CrsGlobalState());

  Future<void> loadStatus() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final statusData = await _apiClient.get('/api/crs/status');
      final status = CrsStatus.fromJson(statusData);

      state = state.copyWith(status: status, isLoading: false);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> loadReleases() async {
    try {
      final releasesData = await _apiClient.get('/api/crs/releases');
      final releasesList = (releasesData['releases'] as List<dynamic>?) ?? [];
      final releases = releasesList.map((json) => CrsRelease.fromJson(json as Map<String, dynamic>)).toList();

      state = state.copyWith(releases: releases);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> downloadCrs(String version) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      await _apiClient.post('/api/crs/download', {'version': version});

      // Reload status after download
      await loadStatus();
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> loadCrs() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      await _apiClient.post('/api/crs/load');

      // Reload status after load
      await loadStatus();
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<Map<String, dynamic>?> getProgress() async {
    try {
      final data = await _apiClient.get('/api/crs/progress');
      return data['progress'] as Map<String, dynamic>?;
    } catch (e) {
      return null;
    }
  }
}

/// Provider for global CRS state (super-admin)
final crsGlobalProvider = StateNotifierProvider<CrsGlobalNotifier, CrsGlobalState>(
  (ref) {
    final apiClient = ref.watch(apiClientProvider);
    return CrsGlobalNotifier(apiClient);
  },
);

/// Lazy-loaded provider for rules in a specific category
///
/// This provider fetches rules only when a category is expanded,
/// avoiding loading all 600+ rules at once.
final crsCategoryRulesProvider = FutureProvider.family<List<CrsRule>, CrsCategoryRulesParams>(
  (ref, params) async {
    final apiClient = ref.watch(apiClientProvider);

    final data = await apiClient.get(
      '/api/tenants/${params.tenantId}/crs/categories/${params.category}/rules',
    );

    final rulesList = (data['rules'] as List<dynamic>?) ?? [];
    return rulesList
        .map((json) => CrsRule.fromJson(json as Map<String, dynamic>))
        .toList();
  },
);

// ==================== Application Presets ====================

/// Application preset model
class ApplicationPreset {
  final String id;
  final String name;
  final String description;
  final String recommendedTier;
  final List<String> enabledCategories;
  final List<String> disabledCategories;
  final List<String> ruleExclusions;
  final List<String> pathWhitelist;
  final int recommendedAnomalyThreshold;
  final String warningMessage;
  final List<String> importantNotes;

  ApplicationPreset({
    required this.id,
    required this.name,
    required this.description,
    required this.recommendedTier,
    this.enabledCategories = const [],
    this.disabledCategories = const [],
    this.ruleExclusions = const [],
    this.pathWhitelist = const [],
    this.recommendedAnomalyThreshold = 5,
    this.warningMessage = '',
    this.importantNotes = const [],
  });

  factory ApplicationPreset.fromJson(Map<String, dynamic> json) {
    return ApplicationPreset(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      description: json['description'] as String? ?? '',
      recommendedTier: json['recommended_tier'] as String? ?? 'balanced',
      enabledCategories: (json['enabled_categories'] as List<dynamic>?)?.cast<String>() ?? [],
      disabledCategories: (json['disabled_categories'] as List<dynamic>?)?.cast<String>() ?? [],
      ruleExclusions: (json['rule_exclusions'] as List<dynamic>?)?.cast<String>() ?? [],
      pathWhitelist: (json['path_whitelist'] as List<dynamic>?)?.cast<String>() ?? [],
      recommendedAnomalyThreshold: json['recommended_anomaly_threshold'] as int? ?? 5,
      warningMessage: json['warning_message'] as String? ?? '',
      importantNotes: (json['important_notes'] as List<dynamic>?)?.cast<String>() ?? [],
    );
  }
}

/// Provider for fetching application presets
final crsPresetsProvider = FutureProvider<List<ApplicationPreset>>(
  (ref) async {
    final apiClient = ref.watch(apiClientProvider);

    final data = await apiClient.get('/api/crs/presets');
    final presetsList = (data['presets'] as List<dynamic>?) ?? [];
    return presetsList
        .map((json) => ApplicationPreset.fromJson(json as Map<String, dynamic>))
        .toList();
  },
);

/// Performance stats model
class CrsPerformanceStats {
  final int essentialCount;
  final int balancedCount;
  final int comprehensiveCount;
  final int totalRules;

  CrsPerformanceStats({
    this.essentialCount = 0,
    this.balancedCount = 0,
    this.comprehensiveCount = 0,
    this.totalRules = 0,
  });

  factory CrsPerformanceStats.fromJson(Map<String, dynamic> json) {
    return CrsPerformanceStats(
      essentialCount: json['essential_count'] as int? ?? 0,
      balancedCount: json['balanced_count'] as int? ?? 0,
      comprehensiveCount: json['comprehensive_count'] as int? ?? 0,
      totalRules: json['total_rules'] as int? ?? 0,
    );
  }
}

/// Provider for fetching CRS performance stats
final crsPerformanceStatsProvider = FutureProvider<CrsPerformanceStats>(
  (ref) async {
    final apiClient = ref.watch(apiClientProvider);

    final data = await apiClient.get('/api/crs/performance-stats');
    return CrsPerformanceStats.fromJson(data);
  },
);

