import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'trust_journey_diagram.dart';
import 'trust_level_card.dart';

/// Fullscreen overlay for the Trust Journey diagram
///
/// Shows the diagram expanded to fill the screen with the trust level
/// cards below it. Supports:
/// - Larger diagram with bigger circles
/// - Trust level cards (scrollable if needed)
/// - Click node to expand corresponding card
/// - Close button and Escape to dismiss
class TrustJourneyFullscreen extends StatefulWidget {
  final int unknownCount;
  final int establishingCount;
  final int trustedCount;
  final int suspectCount;
  final int maliciousCount;
  final int level0Adjustment;
  final int level1Adjustment;
  final int level2Adjustment;
  final int level3Adjustment;
  final bool showParticles;
  final int? initialSelectedLevel;
  final ValueChanged<int?>? onSelectedLevelChanged;

  const TrustJourneyFullscreen({
    super.key,
    required this.unknownCount,
    required this.establishingCount,
    required this.trustedCount,
    required this.suspectCount,
    required this.maliciousCount,
    this.level0Adjustment = 3,
    this.level1Adjustment = 0,
    this.level2Adjustment = 5,
    this.level3Adjustment = -2,
    this.showParticles = true,
    this.initialSelectedLevel,
    this.onSelectedLevelChanged,
  });

  @override
  State<TrustJourneyFullscreen> createState() => _TrustJourneyFullscreenState();
}

class _TrustJourneyFullscreenState extends State<TrustJourneyFullscreen> {
  late int? _selectedLevel;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _selectedLevel = widget.initialSelectedLevel;
    // Request focus to capture keyboard events
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _handleKeyEvent(KeyEvent event) {
    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
    }
  }

  void _handleNodeTap(int level) {
    setState(() {
      _selectedLevel = _selectedLevel == level ? null : level;
    });
    widget.onSelectedLevelChanged?.call(_selectedLevel);
  }

  void _handleCardExpandChange(int? level) {
    setState(() {
      _selectedLevel = level;
    });
    widget.onSelectedLevelChanged?.call(_selectedLevel);
  }

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final screenSize = MediaQuery.of(context).size;

    return KeyboardListener(
      focusNode: _focusNode,
      onKeyEvent: _handleKeyEvent,
      child: Material(
        color: Colors.transparent,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              children: [
                // Header with title and close button
                _buildHeader(isDarkMode),
                const SizedBox(height: 24),

                // Diagram (expanded)
                Expanded(
                  flex: 3,
                  child: Container(
                    decoration: BoxDecoration(
                      color: isDarkMode
                          ? Colors.grey.shade900.withAlpha(150)
                          : Colors.white.withAlpha(240),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isDarkMode
                            ? Colors.grey.shade700
                            : Colors.grey.shade300,
                      ),
                    ),
                    padding: const EdgeInsets.all(24),
                    child: TrustJourneyDiagram(
                      unknownCount: widget.unknownCount,
                      establishingCount: widget.establishingCount,
                      trustedCount: widget.trustedCount,
                      suspectCount: widget.suspectCount,
                      maliciousCount: widget.maliciousCount,
                      level0Adjustment: widget.level0Adjustment,
                      level1Adjustment: widget.level1Adjustment,
                      level2Adjustment: widget.level2Adjustment,
                      level3Adjustment: widget.level3Adjustment,
                      selectedLevel: _selectedLevel,
                      showParticles: widget.showParticles,
                      onNodeTap: _handleNodeTap,
                      minHeight: screenSize.height * 0.4,
                      curveScale: 1.8, // More pronounced curves in fullscreen
                    ),
                  ),
                ),
                const SizedBox(height: 24),

                // Trust level cards (scrollable)
                Expanded(
                  flex: 2,
                  child: Container(
                    decoration: BoxDecoration(
                      color: isDarkMode
                          ? Colors.grey.shade900.withAlpha(150)
                          : Colors.white.withAlpha(240),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isDarkMode
                            ? Colors.grey.shade700
                            : Colors.grey.shade300,
                      ),
                    ),
                    padding: const EdgeInsets.all(16),
                    child: SingleChildScrollView(
                      child: TrustLevelCardList(
                        unknownCount: widget.unknownCount,
                        establishingCount: widget.establishingCount,
                        trustedCount: widget.trustedCount,
                        suspectCount: widget.suspectCount,
                        maliciousCount: widget.maliciousCount,
                        level0Adjustment: widget.level0Adjustment,
                        level1Adjustment: widget.level1Adjustment,
                        level2Adjustment: widget.level2Adjustment,
                        level3Adjustment: widget.level3Adjustment,
                        isEditable: false, // Read-only in fullscreen
                        expandedLevel: _selectedLevel,
                        onExpandedLevelChanged: _handleCardExpandChange,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(bool isDarkMode) {
    final total = widget.unknownCount +
        widget.establishingCount +
        widget.trustedCount +
        widget.suspectCount +
        widget.maliciousCount;

    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.purple.withAlpha(30),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(Icons.route, color: Colors.purple, size: 28),
        ),
        const SizedBox(width: 16),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'The Trust Journey',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: isDarkMode ? Colors.white : Colors.grey.shade900,
              ),
            ),
            Text(
              '$total IPs tracked across all trust levels',
              style: TextStyle(
                fontSize: 14,
                color: isDarkMode ? Colors.grey.shade400 : Colors.grey.shade600,
              ),
            ),
          ],
        ),
        const Spacer(),
        // Legend
        _buildLegendItem('Promotion', Colors.green, isDarkMode),
        const SizedBox(width: 16),
        _buildLegendItem('Demotion', Colors.orange, isDarkMode),
        const SizedBox(width: 24),
        // Close button
        IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close),
          iconSize: 28,
          style: IconButton.styleFrom(
            backgroundColor: isDarkMode
                ? Colors.grey.shade800
                : Colors.grey.shade200,
            foregroundColor: isDarkMode
                ? Colors.grey.shade300
                : Colors.grey.shade700,
          ),
          tooltip: 'Close (Esc)',
        ),
      ],
    );
  }

  Widget _buildLegendItem(String label, Color color, bool isDarkMode) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: color.withAlpha(40),
            shape: BoxShape.circle,
            border: Border.all(color: color, width: 2),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            color: isDarkMode ? Colors.grey.shade400 : Colors.grey.shade600,
          ),
        ),
      ],
    );
  }
}
