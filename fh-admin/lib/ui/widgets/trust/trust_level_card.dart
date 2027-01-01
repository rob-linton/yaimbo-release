import 'package:flutter/material.dart';

/// An expandable card showing details for a single trust level
///
/// Shows:
/// - Level name and color indicator
/// - IP count
/// - Threshold adjustment with visual slider
/// - How to reach this level
/// - What happens when blocked
class TrustLevelCard extends StatefulWidget {
  final int level;
  final String name;
  final String description;
  final int count;
  final Color color;
  final int thresholdAdjustment;
  final bool isExpanded;
  final bool isEditable;
  final ValueChanged<bool>? onExpandChanged;
  final ValueChanged<int>? onThresholdChanged;

  const TrustLevelCard({
    super.key,
    required this.level,
    required this.name,
    required this.description,
    required this.count,
    required this.color,
    required this.thresholdAdjustment,
    this.isExpanded = false,
    this.isEditable = true,
    this.onExpandChanged,
    this.onThresholdChanged,
  });

  @override
  State<TrustLevelCard> createState() => _TrustLevelCardState();
}

class _TrustLevelCardState extends State<TrustLevelCard>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _expandAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 200),
      vsync: this,
    );
    _expandAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeInOut,
    );

    if (widget.isExpanded) {
      _controller.value = 1.0;
    }
  }

  @override
  void didUpdateWidget(TrustLevelCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isExpanded != oldWidget.isExpanded) {
      if (widget.isExpanded) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _getHowToReach() {
    switch (widget.level) {
      case 0:
        return 'All new IPs start here';
      case 1:
        return '10 clean requests with >90% clean ratio';
      case 2:
        return '100 clean requests with >95% clean ratio';
      case 3:
        return 'Any blocked request drops here';
      case 4:
        return '5 blocked requests while Suspect';
      default:
        return '';
    }
  }

  String _getWhatHappens() {
    switch (widget.level) {
      case 0:
        return 'If blocked: immediately drops to Suspect';
      case 1:
        return 'If blocked: drops to Suspect, must wait cooldown to recover';
      case 2:
        return 'If blocked: drops to Suspect but can recover faster';
      case 3:
        return 'Can recover after 30min cooldown + 50 clean requests';
      case 4:
        return 'Permanently blocked for this session';
      default:
        return '';
    }
  }

  String _getThresholdExplanation() {
    final adj = widget.thresholdAdjustment;
    if (widget.level == 4) {
      return 'Instantly blocked regardless of score';
    }
    if (adj > 0) {
      return 'Gets +$adj extra threshold tolerance (more lenient)';
    } else if (adj < 0) {
      return 'Gets $adj threshold penalty (stricter)';
    } else {
      return 'Uses base threshold (normal sensitivity)';
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;

    return Card(
      elevation: widget.isExpanded ? 2 : 0,
      margin: const EdgeInsets.symmetric(vertical: 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: widget.isExpanded
              ? widget.color.withValues(alpha: 0.5)
              : (isDarkMode ? Colors.grey.shade800 : Colors.grey.shade300),
          width: widget.isExpanded ? 2 : 1,
        ),
      ),
      child: Column(
        children: [
          // Header (always visible)
          InkWell(
            onTap: () => widget.onExpandChanged?.call(!widget.isExpanded),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  // Color indicator
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: widget.color,
                    ),
                  ),
                  const SizedBox(width: 12),

                  // Name and description
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.name,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 15,
                            color: isDarkMode
                                ? Colors.grey.shade200
                                : Colors.grey.shade800,
                          ),
                        ),
                        Text(
                          widget.description,
                          style: TextStyle(
                            fontSize: 12,
                            color: isDarkMode
                                ? Colors.grey.shade400
                                : Colors.grey.shade600,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Count badge
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: widget.color.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      '${widget.count} IPs',
                      style: TextStyle(
                        color: widget.color,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Threshold indicator
                  _buildThresholdBadge(),
                  const SizedBox(width: 8),

                  // Expand icon
                  AnimatedRotation(
                    turns: widget.isExpanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(
                      Icons.keyboard_arrow_down,
                      color: isDarkMode
                          ? Colors.grey.shade400
                          : Colors.grey.shade600,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Expandable content
          SizeTransition(
            sizeFactor: _expandAnimation,
            child: _buildExpandedContent(isDarkMode),
          ),
        ],
      ),
    );
  }

  Widget _buildThresholdBadge() {
    final adj = widget.thresholdAdjustment;
    if (widget.level == 4) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.red.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Text(
          'BLOCK',
          style: TextStyle(
            color: Colors.red,
            fontWeight: FontWeight.bold,
            fontSize: 10,
          ),
        ),
      );
    }

    final color =
        adj > 0 ? Colors.green : (adj < 0 ? Colors.orange : Colors.grey);
    final text = adj > 0 ? '+$adj' : '$adj';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w600,
          fontSize: 12,
        ),
      ),
    );
  }

  Widget _buildExpandedContent(bool isDarkMode) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(),
          const SizedBox(height: 8),

          // Threshold adjustment explanation
          _buildInfoRow(
            icon: Icons.tune,
            title: 'Threshold Effect',
            content: _getThresholdExplanation(),
            isDarkMode: isDarkMode,
          ),

          // Editable slider for threshold (except for Malicious)
          if (widget.level != 4 && widget.isEditable) ...[
            const SizedBox(height: 12),
            _buildThresholdSlider(isDarkMode),
          ],

          const SizedBox(height: 16),

          // How to reach this level
          _buildInfoRow(
            icon: Icons.arrow_upward,
            title: 'How to Reach',
            content: _getHowToReach(),
            isDarkMode: isDarkMode,
          ),

          const SizedBox(height: 12),

          // What happens
          _buildInfoRow(
            icon: Icons.info_outline,
            title: 'If Blocked',
            content: _getWhatHappens(),
            isDarkMode: isDarkMode,
          ),
        ],
      ),
    );
  }

  Widget _buildInfoRow({
    required IconData icon,
    required String title,
    required String content,
    required bool isDarkMode,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          icon,
          size: 18,
          color: isDarkMode ? Colors.grey.shade500 : Colors.grey.shade600,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: isDarkMode ? Colors.grey.shade500 : Colors.grey.shade600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                content,
                style: TextStyle(
                  fontSize: 13,
                  color: isDarkMode ? Colors.grey.shade300 : Colors.grey.shade800,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildThresholdSlider(bool isDarkMode) {
    // Slider range: -10 to +10
    final value = widget.thresholdAdjustment.clamp(-10, 10).toDouble();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Adjust Threshold',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: isDarkMode ? Colors.grey.shade400 : Colors.grey.shade700,
              ),
            ),
            const Spacer(),
            Text(
              'Stricter',
              style: TextStyle(
                fontSize: 10,
                color: isDarkMode ? Colors.grey.shade500 : Colors.grey.shade600,
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 160,
              child: SliderTheme(
                data: SliderThemeData(
                  activeTrackColor: widget.color,
                  inactiveTrackColor: widget.color.withValues(alpha: 0.2),
                  thumbColor: widget.color,
                  overlayColor: widget.color.withValues(alpha: 0.2),
                  trackHeight: 4,
                ),
                child: Slider(
                  value: value,
                  min: -10,
                  max: 10,
                  divisions: 20,
                  onChanged: widget.isEditable
                      ? (v) => widget.onThresholdChanged?.call(v.round())
                      : null,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              'Lenient',
              style: TextStyle(
                fontSize: 10,
                color: isDarkMode ? Colors.grey.shade500 : Colors.grey.shade600,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// A row of all trust level cards
class TrustLevelCardList extends StatefulWidget {
  final int unknownCount;
  final int establishingCount;
  final int trustedCount;
  final int suspectCount;
  final int maliciousCount;
  final int level0Adjustment;
  final int level1Adjustment;
  final int level2Adjustment;
  final int level3Adjustment;
  final bool isEditable;
  final Function(int level, int adjustment)? onThresholdChanged;

  /// Externally controlled expanded level (synced with diagram selection)
  final int? expandedLevel;

  /// Called when a card's expand state changes
  final ValueChanged<int?>? onExpandedLevelChanged;

  const TrustLevelCardList({
    super.key,
    required this.unknownCount,
    required this.establishingCount,
    required this.trustedCount,
    required this.suspectCount,
    required this.maliciousCount,
    this.level0Adjustment = 0,
    this.level1Adjustment = 0,
    this.level2Adjustment = 5,
    this.level3Adjustment = -2,
    this.isEditable = true,
    this.onThresholdChanged,
    this.expandedLevel,
    this.onExpandedLevelChanged,
  });

  @override
  State<TrustLevelCardList> createState() => _TrustLevelCardListState();
}

class _TrustLevelCardListState extends State<TrustLevelCardList> {
  int? _internalExpandedLevel;

  // Use external control if provided, otherwise use internal state
  int? get _effectiveExpandedLevel =>
      widget.expandedLevel ?? _internalExpandedLevel;

  void _handleExpandChange(int level, bool expanded) {
    final newLevel = expanded ? level : null;

    if (widget.onExpandedLevelChanged != null) {
      // External control - notify parent
      widget.onExpandedLevelChanged!(newLevel);
    } else {
      // Internal control
      setState(() {
        _internalExpandedLevel = newLevel;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final levels = [
      (0, 'Unknown', 'New visitors we haven\'t seen before', widget.unknownCount, Colors.grey, widget.level0Adjustment),
      (1, 'Establishing', 'Building trust through clean behavior', widget.establishingCount, Colors.blue, widget.level1Adjustment),
      (2, 'Trusted', 'Proven clean history, gets more leeway', widget.trustedCount, Colors.green, widget.level2Adjustment),
      (3, 'Suspect', 'Recent bad behavior, under scrutiny', widget.suspectCount, Colors.orange, widget.level3Adjustment),
      (4, 'Malicious', 'Confirmed attacker, blocked immediately', widget.maliciousCount, Colors.red, -100),
    ];

    return Column(
      children: levels.map((data) {
        final (level, name, desc, count, color, adj) = data;
        return TrustLevelCard(
          level: level,
          name: name,
          description: desc,
          count: count,
          color: color,
          thresholdAdjustment: adj,
          isExpanded: _effectiveExpandedLevel == level,
          isEditable: widget.isEditable && level != 4,
          onExpandChanged: (expanded) => _handleExpandChange(level, expanded),
          onThresholdChanged: level != 4
              ? (value) => widget.onThresholdChanged?.call(level, value)
              : null,
        );
      }).toList(),
    );
  }
}
