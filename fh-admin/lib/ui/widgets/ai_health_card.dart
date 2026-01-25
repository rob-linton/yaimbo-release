import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/auth_provider.dart';
import '../../providers/license_provider.dart';
import '../../services/api_client.dart';
import '../theme/app_theme.dart';

/// State for AI health proactive monitoring
class AiHealthState {
  final bool isLoading;
  final bool isAvailable;
  final int? healthScore;
  final int pendingIssues;
  final DateTime? lastRun;
  final String? error;

  const AiHealthState({
    this.isLoading = false,
    this.isAvailable = false,
    this.healthScore,
    this.pendingIssues = 0,
    this.lastRun,
    this.error,
  });

  AiHealthState copyWith({
    bool? isLoading,
    bool? isAvailable,
    int? healthScore,
    int? pendingIssues,
    DateTime? lastRun,
    String? error,
  }) {
    return AiHealthState(
      isLoading: isLoading ?? this.isLoading,
      isAvailable: isAvailable ?? this.isAvailable,
      healthScore: healthScore ?? this.healthScore,
      pendingIssues: pendingIssues ?? this.pendingIssues,
      lastRun: lastRun ?? this.lastRun,
      error: error,
    );
  }
}

/// Notifier for AI health state
class AiHealthNotifier extends StateNotifier<AiHealthState> {
  final ApiClient api;
  final String tenantId;

  AiHealthNotifier({required this.api, required this.tenantId})
      : super(const AiHealthState());

  Future<void> loadStatus() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final response = await api.get('/api/tenants/$tenantId/ai-assistant/proactive/status');

      final enabled = response['enabled'] as bool? ?? false;
      final lastHealthScore = response['last_health_score'] as int?;
      final pendingIssues = response['pending_issues'] as int? ?? 0;

      DateTime? lastRun;
      if (response['last_run'] != null) {
        lastRun = DateTime.tryParse(response['last_run'] as String);
      }

      state = state.copyWith(
        isLoading: false,
        isAvailable: enabled,
        healthScore: lastHealthScore,
        pendingIssues: pendingIssues,
        lastRun: lastRun,
      );
    } catch (e) {
      // If 402 (payment required) or 503 (not configured), AI is not available
      if (e.toString().contains('402') || e.toString().contains('503')) {
        state = state.copyWith(
          isLoading: false,
          isAvailable: false,
        );
      } else {
        state = state.copyWith(
          isLoading: false,
          error: e.toString(),
        );
      }
    }
  }
}

/// Provider for AI health status (per-tenant)
final aiHealthProvider =
    StateNotifierProvider.family<AiHealthNotifier, AiHealthState, String>(
  (ref, tenantId) {
    final api = ref.watch(apiClientProvider);
    return AiHealthNotifier(api: api, tenantId: tenantId);
  },
);

/// A compact AI WAF health card for dashboard display
class AiHealthCard extends ConsumerStatefulWidget {
  /// Height of the card (matches dashboard metric cards)
  final double? height;

  /// Whether to use dark theme styling (for dashboard)
  final bool darkMode;

  const AiHealthCard({
    super.key,
    this.height,
    this.darkMode = false,
  });

  @override
  ConsumerState<AiHealthCard> createState() => _AiHealthCardState();
}

class _AiHealthCardState extends ConsumerState<AiHealthCard> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadStatus();
    });
  }

  void _loadStatus() {
    final authState = ref.read(authProvider);
    final licenseState = ref.read(licenseProvider);

    // Only load if Professional+ tier
    final tier = licenseState.tier ?? 'free';
    if (!['professional', 'business', 'agency'].contains(tier)) {
      return;
    }

    final tenantId = authState.isSuperAdmin ? 'default' : authState.tenantId;
    if (tenantId != null) {
      ref.read(aiHealthProvider(tenantId).notifier).loadStatus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final licenseState = ref.watch(licenseProvider);
    final isDark = widget.darkMode || Theme.of(context).brightness == Brightness.dark;

    // Check tier access
    final tier = licenseState.tier ?? 'free';
    final hasAccess = ['professional', 'business', 'agency'].contains(tier);

    if (!hasAccess) {
      return _buildUpgradeCard(isDark);
    }

    final tenantId = authState.isSuperAdmin ? 'default' : authState.tenantId;
    if (tenantId == null) {
      return const SizedBox.shrink();
    }

    final healthState = ref.watch(aiHealthProvider(tenantId));

    return Container(
      height: widget.height,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161B22) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF30363D) : AppTheme.lightBorder,
        ),
      ),
      child: healthState.isLoading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header
                Row(
                  children: [
                    Icon(
                      Icons.auto_awesome,
                      color: _getHealthColor(healthState.healthScore),
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'AI WAF Health',
                        style: TextStyle(
                          color: isDark ? Colors.white70 : AppTheme.lightTextSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () => context.go('/ai-assistant'),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('Open'),
                          const SizedBox(width: 2),
                          const Icon(Icons.arrow_forward, size: 12),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Health score or no data message
                Expanded(
                  child: healthState.healthScore != null
                      ? _buildHealthDisplay(healthState, isDark)
                      : _buildNoDataDisplay(isDark),
                ),

                // Issues indicator
                if (healthState.pendingIssues > 0) ...[
                  const Divider(height: 16),
                  Row(
                    children: [
                      Icon(
                        Icons.warning_amber,
                        color: AppTheme.warning,
                        size: 14,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${healthState.pendingIssues} issue${healthState.pendingIssues > 1 ? 's' : ''} need attention',
                        style: TextStyle(
                          color: AppTheme.warning,
                          fontSize: 11,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }

  Widget _buildHealthDisplay(AiHealthState healthState, bool isDark) {
    final score = healthState.healthScore!;
    final color = _getHealthColor(score);

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        // Health score circle
        Stack(
          alignment: Alignment.center,
          children: [
            SizedBox(
              width: 60,
              height: 60,
              child: CircularProgressIndicator(
                value: score / 100,
                backgroundColor: color.withAlpha(30),
                valueColor: AlwaysStoppedAnimation<Color>(color),
                strokeWidth: 6,
              ),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  score.toString(),
                  style: TextStyle(
                    color: color,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  '%',
                  style: TextStyle(
                    color: color.withAlpha(150),
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(width: 16),
        // Status text
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _getHealthLabel(score),
                style: TextStyle(
                  color: color,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (healthState.lastRun != null) ...[
                const SizedBox(height: 4),
                Text(
                  _formatLastRun(healthState.lastRun!),
                  style: TextStyle(
                    color: isDark ? Colors.white38 : AppTheme.lightTextSecondary,
                    fontSize: 10,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildNoDataDisplay(bool isDark) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.analytics_outlined,
            color: isDark ? Colors.white24 : AppTheme.lightTextSecondary.withAlpha(100),
            size: 28,
          ),
          const SizedBox(height: 8),
          Text(
            'No analysis yet',
            style: TextStyle(
              color: isDark ? Colors.white38 : AppTheme.lightTextSecondary,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUpgradeCard(bool isDark) {
    return Container(
      height: widget.height,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161B22) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF30363D) : AppTheme.lightBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.auto_awesome,
                color: isDark ? Colors.white38 : AppTheme.lightTextSecondary,
                size: 18,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'AI WAF Health',
                  style: TextStyle(
                    color: isDark ? Colors.white70 : AppTheme.lightTextSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const Spacer(),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.lock_outline,
                  color: isDark ? Colors.white24 : AppTheme.lightTextSecondary.withAlpha(100),
                  size: 24,
                ),
                const SizedBox(height: 8),
                Text(
                  'Professional+',
                  style: TextStyle(
                    color: isDark ? Colors.white38 : AppTheme.lightTextSecondary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
        ],
      ),
    );
  }

  Color _getHealthColor(int? score) {
    if (score == null) return Colors.grey;
    if (score >= 80) return AppTheme.success;
    if (score >= 60) return AppTheme.warning;
    return AppTheme.error;
  }

  String _getHealthLabel(int score) {
    if (score >= 90) return 'Excellent';
    if (score >= 80) return 'Good';
    if (score >= 60) return 'Fair';
    if (score >= 40) return 'Poor';
    return 'Critical';
  }

  String _formatLastRun(DateTime lastRun) {
    final now = DateTime.now();
    final diff = now.difference(lastRun);

    if (diff.inMinutes < 60) {
      return 'Updated ${diff.inMinutes}m ago';
    } else if (diff.inHours < 24) {
      return 'Updated ${diff.inHours}h ago';
    } else {
      return 'Updated ${diff.inDays}d ago';
    }
  }
}
