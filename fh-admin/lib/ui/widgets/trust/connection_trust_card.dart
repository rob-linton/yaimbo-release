import 'package:flutter/material.dart';

import '../../../providers/trust_provider.dart';
import 'trust_level_badge.dart';

/// Trust profile card for connection expanded details
///
/// Shows:
/// - Current trust level with badge
/// - Request history (clean/warned/blocked counts)
/// - Trust indicators (behavioral score, last violation, last request)
/// - Mini journey indicator showing current position
/// - Contextual action suggestion
/// - Action buttons (Reset, Promote, Demote, Block, Set Level)
class ConnectionTrustCard extends StatelessWidget {
  final String ip;
  final TrustLookupResult? trustProfile;
  final bool isLoading;
  final bool isSuperAdmin;
  final VoidCallback? onReset;
  final VoidCallback? onPromote;
  final VoidCallback? onDemote;
  final VoidCallback? onBlock;
  final void Function(int level)? onSetLevel;
  final String? error;

  const ConnectionTrustCard({
    super.key,
    required this.ip,
    this.trustProfile,
    this.isLoading = false,
    this.isSuperAdmin = false,
    this.onReset,
    this.onPromote,
    this.onDemote,
    this.onBlock,
    this.onSetLevel,
    this.error,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (isLoading) {
      return _buildLoadingState(isDark);
    }

    if (error != null) {
      return _buildErrorState(isDark);
    }

    if (trustProfile == null || !trustProfile!.found) {
      return _buildNotTrackedState(isDark);
    }

    return _buildTrustProfile(context, isDark);
  }

  Widget _buildLoadingState(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? Colors.grey.shade900 : Colors.grey.shade50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark ? Colors.grey.shade800 : Colors.grey.shade200,
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: isDark ? Colors.grey.shade600 : Colors.grey.shade400,
            ),
          ),
          const SizedBox(width: 12),
          Text(
            'Loading trust profile...',
            style: TextStyle(
              color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.red.withValues(alpha: isDark ? 0.1 : 0.05),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: Colors.red.withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, color: Colors.red.shade400, size: 18),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              error ?? 'Failed to load trust profile',
              style: TextStyle(
                color: Colors.red.shade400,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNotTrackedState(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? Colors.grey.shade900 : Colors.grey.shade50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark ? Colors.grey.shade800 : Colors.grey.shade200,
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.info_outline,
            color: isDark ? Colors.grey.shade500 : Colors.grey.shade600,
            size: 18,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Not tracked by Trust System',
                  style: TextStyle(
                    color: isDark ? Colors.grey.shade300 : Colors.grey.shade700,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'This IP has not made any requests that triggered WAF evaluation, '
                  'or the Trust System is disabled.',
                  style: TextStyle(
                    color: isDark ? Colors.grey.shade500 : Colors.grey.shade600,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTrustProfile(BuildContext context, bool isDark) {
    final profile = trustProfile!;
    final level = profile.trustLevel ?? 0;
    final clean = profile.cleanRequests ?? 0;
    final warned = profile.warnedRequests ?? 0;
    final blocked = profile.blockedRequests ?? 0;
    final total = clean + warned + blocked;
    final behavioral = profile.behavioralAdjustment ?? 0;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? Colors.grey.shade900 : Colors.grey.shade50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: _getLevelColor(level).withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header with level badge and actions
          _buildHeader(context, isDark, level),

          Divider(
            height: 1,
            color: isDark ? Colors.grey.shade800 : Colors.grey.shade200,
          ),

          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Stats row
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Request history
                    Expanded(
                      child: _buildStatCard(
                        isDark,
                        'Request History',
                        [
                          _StatRow('Clean', clean.toString(), Colors.green),
                          _StatRow(
                            'Warned',
                            total > 0
                                ? '$warned (${(warned / total * 100).round()}%)'
                                : '0',
                            Colors.orange,
                          ),
                          _StatRow('Blocked', blocked.toString(), Colors.red),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    // Trust indicators
                    Expanded(
                      child: _buildStatCard(
                        isDark,
                        'Trust Indicators',
                        [
                          _StatRow(
                            'Behavioral',
                            _formatBehavioral(behavioral),
                            behavioral > 0
                                ? Colors.green
                                : (behavioral < 0 ? Colors.red : Colors.grey),
                          ),
                          _StatRow(
                            'Last Violation',
                            _formatTimestamp(profile.lastViolation),
                            Colors.orange,
                          ),
                          _StatRow(
                            'Last Request',
                            _formatTimestamp(profile.lastRequest),
                            Colors.blue,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 16),

                // Mini journey indicator
                _buildMiniJourney(isDark, level),

                const SizedBox(height: 16),

                // Contextual suggestion
                _buildSuggestion(isDark, profile),

                // Action buttons (super-admin only)
                if (isSuperAdmin) ...[
                  const SizedBox(height: 16),
                  _buildActions(context, isDark, level),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context, bool isDark, int level) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: _getLevelColor(level).withValues(alpha: isDark ? 0.1 : 0.05),
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(7),
          topRight: Radius.circular(7),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.shield,
            size: 18,
            color: _getLevelColor(level),
          ),
          const SizedBox(width: 8),
          Text(
            'TRUST PROFILE',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
              color: isDark ? Colors.grey.shade300 : Colors.grey.shade700,
            ),
          ),
          const SizedBox(width: 12),
          TrustLevelBadge(trustLevel: level),
          const Spacer(),
          Text(
            ip,
            style: TextStyle(
              fontSize: 12,
              fontFamily: 'monospace',
              color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatCard(bool isDark, String title, List<_StatRow> rows) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? Colors.grey.shade800.withValues(alpha: 0.5) : Colors.white,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: isDark ? Colors.grey.shade700 : Colors.grey.shade200,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
            ),
          ),
          const SizedBox(height: 8),
          ...rows.map((row) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: row.color.withValues(alpha: 0.3),
                        shape: BoxShape.circle,
                        border: Border.all(color: row.color, width: 1.5),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      row.label,
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      row.value,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.grey.shade200 : Colors.grey.shade800,
                      ),
                    ),
                  ],
                ),
              )),
        ],
      ),
    );
  }

  Widget _buildMiniJourney(bool isDark, int currentLevel) {
    final levels = [
      ('Unknown', 0, Colors.grey),
      ('Establishing', 1, Colors.blue),
      ('Trusted', 2, Colors.green),
      ('Suspect', 3, Colors.orange),
      ('Malicious', 4, Colors.red),
    ];

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? Colors.grey.shade800.withValues(alpha: 0.5) : Colors.white,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: isDark ? Colors.grey.shade700 : Colors.grey.shade200,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          for (int i = 0; i < levels.length; i++) ...[
            _buildJourneyNode(
              isDark,
              levels[i].$1,
              levels[i].$2,
              levels[i].$3,
              currentLevel == levels[i].$2,
            ),
            if (i < levels.length - 1)
              Expanded(
                child: Container(
                  height: 2,
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  color: i < 2
                      ? Colors.green.withValues(alpha: 0.3)
                      : Colors.orange.withValues(alpha: 0.3),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildJourneyNode(
    bool isDark,
    String name,
    int level,
    Color color,
    bool isCurrent,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: isCurrent ? 28 : 20,
          height: isCurrent ? 28 : 20,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isCurrent ? color.withValues(alpha: 0.2) : Colors.transparent,
            border: Border.all(
              color: isCurrent ? color : color.withValues(alpha: 0.4),
              width: isCurrent ? 2.5 : 1.5,
            ),
          ),
          child: isCurrent
              ? Icon(Icons.person, size: 14, color: color)
              : null,
        ),
        const SizedBox(height: 4),
        Text(
          name,
          style: TextStyle(
            fontSize: 9,
            fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w400,
            color: isCurrent
                ? color
                : (isDark ? Colors.grey.shade500 : Colors.grey.shade600),
          ),
        ),
      ],
    );
  }

  Widget _buildSuggestion(bool isDark, TrustLookupResult profile) {
    final suggestion = _getSuggestedAction(profile);

    if (suggestion == null) {
      return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.blue.withValues(alpha: isDark ? 0.1 : 0.05),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: Colors.blue.withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.lightbulb_outline,
            size: 16,
            color: Colors.blue.shade400,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Suggested Action',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Colors.blue.shade400,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  suggestion,
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? Colors.grey.shade300 : Colors.grey.shade700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActions(BuildContext context, bool isDark, int currentLevel) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Actions',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _ActionButton(
              icon: Icons.refresh,
              label: 'Reset to Unknown',
              tooltip: 'Start fresh - use if false positive caused wrongful demotion',
              onPressed: onReset,
              color: Colors.grey,
              isDark: isDark,
            ),
            if (currentLevel != 2)
              _ActionButton(
                icon: Icons.arrow_upward,
                label: 'Promote to Trusted',
                tooltip: 'Manually trust - use for known good IPs like partners',
                onPressed: onPromote,
                color: Colors.green,
                isDark: isDark,
              ),
            if (currentLevel != 3 && currentLevel != 4)
              _ActionButton(
                icon: Icons.arrow_downward,
                label: 'Demote to Suspect',
                tooltip: 'Increase scrutiny - use if suspicious but not blocked yet',
                onPressed: onDemote,
                color: Colors.orange,
                isDark: isDark,
              ),
            if (currentLevel != 4)
              _ActionButton(
                icon: Icons.block,
                label: 'Block IP',
                tooltip: 'Add to permanent blocklist - use for confirmed attackers',
                onPressed: onBlock,
                color: Colors.red,
                isDark: isDark,
              ),
            // Set Level dropdown
            _SetLevelDropdown(
              currentLevel: currentLevel,
              onSetLevel: onSetLevel,
              isDark: isDark,
            ),
          ],
        ),
      ],
    );
  }

  String? _getSuggestedAction(TrustLookupResult profile) {
    final level = profile.trustLevel ?? 0;
    final clean = profile.cleanRequests ?? 0;
    final blocked = profile.blockedRequests ?? 0;
    final lastViolation = profile.lastViolation;
    final minutesSinceViolation = lastViolation != null
        ? DateTime.now()
            .difference(
                DateTime.fromMillisecondsSinceEpoch(lastViolation * 1000))
            .inMinutes
        : null;

    // Malicious - only option is to unblock
    if (level == 4) {
      return 'This IP is permanently blocked. Remove from blocklist to allow recovery.';
    }

    // Suspect with continued bad behavior
    if (level == 3 &&
        blocked > 20 &&
        minutesSinceViolation != null &&
        minutesSinceViolation < 30) {
      return 'High block count continues ($blocked blocks). Consider adding to permanent blocklist.';
    }

    // Suspect recovering
    if (level == 3 &&
        clean > 30 &&
        minutesSinceViolation != null &&
        minutesSinceViolation > 15) {
      final remainingMinutes = 30 - minutesSinceViolation;
      if (remainingMinutes > 0) {
        return 'Recovering well: $clean clean requests. Will auto-promote in ~$remainingMinutes min.';
      }
    }

    // Unknown/Establishing with excellent history
    if ((level == 0 || level == 1) && clean > 50 && blocked == 0) {
      return 'Excellent track record ($clean clean, 0 blocks). Consider promoting to Trusted.';
    }

    // Trusted just demoted (likely false positive)
    if (level == 3 && blocked < 3 && clean > 100) {
      return 'Recently demoted despite strong history. Reset if this was a false positive.';
    }

    return null;
  }

  String _formatTimestamp(int? timestamp) {
    if (timestamp == null || timestamp == 0) {
      return 'Never';
    }

    final dt = DateTime.fromMillisecondsSinceEpoch(timestamp * 1000);
    final now = DateTime.now();
    final diff = now.difference(dt);

    if (diff.inSeconds < 60) {
      return 'Just now';
    } else if (diff.inMinutes < 60) {
      return '${diff.inMinutes}m ago';
    } else if (diff.inHours < 24) {
      return '${diff.inHours}h ago';
    } else {
      return '${diff.inDays}d ago';
    }
  }

  String _formatBehavioral(int score) {
    if (score > 0) {
      return '+$score (good)';
    } else if (score < 0) {
      return '$score (bad)';
    }
    return '0 (neutral)';
  }

  Color _getLevelColor(int level) {
    switch (level) {
      case 0:
        return Colors.grey;
      case 1:
        return Colors.blue;
      case 2:
        return Colors.green;
      case 3:
        return Colors.orange;
      case 4:
        return Colors.red;
      default:
        return Colors.grey;
    }
  }
}

class _StatRow {
  final String label;
  final String value;
  final Color color;

  _StatRow(this.label, this.value, this.color);
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color color;
  final bool isDark;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.tooltip,
    this.onPressed,
    required this.color,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 14),
        label: Text(label, style: const TextStyle(fontSize: 12)),
        style: OutlinedButton.styleFrom(
          foregroundColor: color,
          side: BorderSide(color: color.withValues(alpha: 0.5)),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          minimumSize: Size.zero,
        ),
      ),
    );
  }
}

class _SetLevelDropdown extends StatelessWidget {
  final int currentLevel;
  final void Function(int level)? onSetLevel;
  final bool isDark;

  const _SetLevelDropdown({
    required this.currentLevel,
    this.onSetLevel,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<int>(
      onSelected: onSetLevel,
      tooltip: 'Advanced: Manually set to any trust level',
      itemBuilder: (context) => [
        _buildMenuItem(0, 'Unknown', Colors.grey),
        _buildMenuItem(1, 'Establishing', Colors.blue),
        _buildMenuItem(2, 'Trusted', Colors.green),
        _buildMenuItem(3, 'Suspect', Colors.orange),
        _buildMenuItem(4, 'Malicious', Colors.red),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          border: Border.all(
            color: isDark ? Colors.grey.shade600 : Colors.grey.shade400,
          ),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.tune,
              size: 14,
              color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
            ),
            const SizedBox(width: 6),
            Text(
              'Set Level',
              style: TextStyle(
                fontSize: 12,
                color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.arrow_drop_down,
              size: 16,
              color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
            ),
          ],
        ),
      ),
    );
  }

  PopupMenuItem<int> _buildMenuItem(int level, String name, Color color) {
    final isSelected = currentLevel == level;
    return PopupMenuItem(
      value: level,
      child: Row(
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: 0.2),
              border: Border.all(color: color, width: 1.5),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            name,
            style: TextStyle(
              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            ),
          ),
          if (isSelected) ...[
            const Spacer(),
            Icon(Icons.check, size: 16, color: color),
          ],
        ],
      ),
    );
  }
}
