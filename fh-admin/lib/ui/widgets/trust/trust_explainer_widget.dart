import 'package:flutter/material.dart';

import 'trust_threshold_bar.dart';

/// Interactive widget that demonstrates how trust thresholds work
///
/// Users can adjust a simulated WAF score and see how it would be
/// handled differently based on trust level
class TrustExplainerWidget extends StatefulWidget {
  final int baseThreshold;
  final int level0Adjustment;
  final int level1Adjustment;
  final int level2Adjustment;
  final int level3Adjustment;

  const TrustExplainerWidget({
    super.key,
    this.baseThreshold = 5,
    this.level0Adjustment = 3,
    this.level1Adjustment = 0,
    this.level2Adjustment = 5,
    this.level3Adjustment = -2,
  });

  @override
  State<TrustExplainerWidget> createState() => _TrustExplainerWidgetState();
}

class _TrustExplainerWidgetState extends State<TrustExplainerWidget> {
  double _simulatedScore = 4.0;

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.amber.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.science, color: Colors.amber, size: 20),
                ),
                const SizedBox(width: 12),
                Text(
                  'How Thresholds Work',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Explanation
            Text(
              'When a request triggers WAF rules, it gets a score. '
              'The Trust System adjusts the threshold based on the visitor\'s history:',
              style: TextStyle(
                color: isDarkMode ? Colors.grey.shade400 : Colors.grey.shade700,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 20),

            // Score slider
            Row(
              children: [
                Text(
                  'Simulated Score:',
                  style: TextStyle(
                    fontWeight: FontWeight.w500,
                    color: isDarkMode ? Colors.grey.shade300 : Colors.grey.shade700,
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: _getScoreColor().withAlpha(25),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: _getScoreColor().withAlpha(80)),
                  ),
                  child: Text(
                    _simulatedScore.round().toString(),
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: _getScoreColor(),
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  'Low',
                  style: TextStyle(
                    fontSize: 11,
                    color: isDarkMode ? Colors.grey.shade500 : Colors.grey.shade600,
                  ),
                ),
              ],
            ),
            SliderTheme(
              data: SliderThemeData(
                activeTrackColor: _getScoreColor(),
                inactiveTrackColor: _getScoreColor().withAlpha(30),
                thumbColor: _getScoreColor(),
                overlayColor: _getScoreColor().withAlpha(30),
              ),
              child: Slider(
                value: _simulatedScore,
                min: 0,
                max: 15,
                divisions: 15,
                onChanged: (value) {
                  setState(() {
                    _simulatedScore = value;
                  });
                },
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  'High',
                  style: TextStyle(
                    fontSize: 11,
                    color: isDarkMode ? Colors.grey.shade500 : Colors.grey.shade600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Results table
            Container(
              decoration: BoxDecoration(
                color: isDarkMode ? Colors.grey.shade900 : Colors.grey.shade50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isDarkMode ? Colors.grey.shade800 : Colors.grey.shade200,
                ),
              ),
              child: Column(
                children: [
                  // Header row
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    decoration: BoxDecoration(
                      color: isDarkMode ? Colors.grey.shade800 : Colors.grey.shade200,
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(11)),
                    ),
                    child: Row(
                      children: [
                        const Expanded(
                          flex: 2,
                          child: Text(
                            'Trust Level',
                            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                          ),
                        ),
                        const Expanded(
                          child: Text(
                            'Threshold',
                            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        const Expanded(
                          child: Text(
                            'Result',
                            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Data rows
                  _buildResultRow('Unknown', Colors.grey, widget.level0Adjustment, isDarkMode),
                  _buildResultRow('Establishing', Colors.blue, widget.level1Adjustment, isDarkMode),
                  _buildResultRow('Trusted', Colors.green, widget.level2Adjustment, isDarkMode),
                  _buildResultRow('Suspect', Colors.orange, widget.level3Adjustment, isDarkMode),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Visual threshold bar for selected level
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isDarkMode ? Colors.grey.shade900 : Colors.grey.shade50,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Threshold Visualization (Trusted Level)',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: isDarkMode ? Colors.grey.shade400 : Colors.grey.shade600,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TrustThresholdBar(
                    baseThreshold: widget.baseThreshold,
                    adjustment: widget.level2Adjustment,
                    currentScore: _simulatedScore.round(),
                    showLabels: true,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Key insight callout
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.blue.withAlpha(15),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.blue.withAlpha(40)),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.info_outline,
                    color: Colors.blue.shade600,
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Same request, different treatment based on trust. '
                      'Legitimate users get more leeway while suspicious IPs face stricter scrutiny.',
                      style: TextStyle(
                        color: isDarkMode ? Colors.blue.shade300 : Colors.blue.shade800,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Color _getScoreColor() {
    if (_simulatedScore <= 3) return Colors.green;
    if (_simulatedScore <= 6) return Colors.amber;
    if (_simulatedScore <= 10) return Colors.orange;
    return Colors.red;
  }

  Widget _buildResultRow(String levelName, Color color, int adjustment, bool isDarkMode) {
    final effectiveThreshold = widget.baseThreshold + adjustment;
    final score = _simulatedScore.round();
    final isBlocked = score >= effectiveThreshold;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: isDarkMode ? Colors.grey.shade800 : Colors.grey.shade200,
          ),
        ),
      ),
      child: Row(
        children: [
          // Level name with color
          Expanded(
            flex: 2,
            child: Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  levelName,
                  style: TextStyle(
                    fontSize: 13,
                    color: isDarkMode ? Colors.grey.shade300 : Colors.grey.shade800,
                  ),
                ),
              ],
            ),
          ),
          // Threshold
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '$effectiveThreshold',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: isDarkMode ? Colors.grey.shade300 : Colors.grey.shade700,
                  ),
                ),
                if (adjustment != 0)
                  Text(
                    ' (${adjustment > 0 ? '+' : ''}$adjustment)',
                    style: TextStyle(
                      fontSize: 10,
                      color: adjustment > 0 ? Colors.green : Colors.orange,
                    ),
                  ),
              ],
            ),
          ),
          // Result
          Expanded(
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: isBlocked
                      ? Colors.red.withAlpha(25)
                      : Colors.green.withAlpha(25),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isBlocked ? Icons.block : Icons.check_circle,
                      size: 14,
                      color: isBlocked ? Colors.red : Colors.green,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      isBlocked ? 'Blocked' : 'Allowed',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: isBlocked ? Colors.red : Colors.green,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A compact version showing just the key concept
class TrustExplainerCompact extends StatelessWidget {
  const TrustExplainerCompact({super.key});

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDarkMode ? Colors.grey.shade900 : Colors.grey.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDarkMode ? Colors.grey.shade800 : Colors.grey.shade200,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.auto_fix_high,
                color: Colors.amber.shade600,
                size: 18,
              ),
              const SizedBox(width: 8),
              Text(
                'Adaptive Thresholds',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: isDarkMode ? Colors.grey.shade200 : Colors.grey.shade800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildCompactRow(Icons.person_outline, 'New visitors', 'Base + 3', Colors.grey),
          _buildCompactRow(Icons.trending_up, 'Establishing trust', 'Base', Colors.blue),
          _buildCompactRow(Icons.verified, 'Proven clean', 'Base + 5', Colors.green),
          _buildCompactRow(Icons.warning_amber, 'Under scrutiny', 'Base - 2', Colors.orange),
        ],
      ),
    );
  }

  Widget _buildCompactRow(IconData icon, String label, String threshold, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 12),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: color.withAlpha(20),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              threshold,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
