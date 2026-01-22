import 'package:flutter/material.dart';

import '../../../providers/trust_provider.dart';

/// Enhanced activity feed showing real-time trust level changes
///
/// Features:
/// - Direction indicators (promotion vs demotion)
/// - Color-coded level transitions
/// - Relative timestamps
/// - Expandable details
class TrustActivityFeed extends StatelessWidget {
  final List<TrustEvent> events;
  final bool showHeader;
  final int? maxItems;

  const TrustActivityFeed({
    super.key,
    required this.events,
    this.showHeader = true,
    this.maxItems,
  });

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final displayEvents = maxItems != null ? events.take(maxItems!).toList() : events;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showHeader) ...[
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.purple.withAlpha(25),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Icon(Icons.stream, color: Colors.purple, size: 16),
              ),
              const SizedBox(width: 8),
              Text(
                'Activity Feed',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const Spacer(),
              if (events.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.purple.withAlpha(20),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${events.length} events',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.purple.shade600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Real-time trust level changes',
            style: TextStyle(
              fontSize: 11,
              color: isDarkMode ? Colors.grey.shade500 : Colors.grey.shade600,
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (displayEvents.isEmpty)
          _buildEmptyState(isDarkMode)
        else
          Expanded(
            child: ListView.builder(
              itemCount: displayEvents.length,
              itemBuilder: (context, index) {
                return TrustEventTile(
                  event: displayEvents[index],
                  isFirst: index == 0,
                  isLast: index == displayEvents.length - 1,
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildEmptyState(bool isDarkMode) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.hourglass_empty,
            size: 40,
            color: isDarkMode ? Colors.grey.shade700 : Colors.grey.shade400,
          ),
          const SizedBox(height: 12),
          Text(
            'No events yet',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: isDarkMode ? Colors.grey.shade500 : Colors.grey.shade600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Events appear as IPs change trust levels',
            style: TextStyle(
              fontSize: 12,
              color: isDarkMode ? Colors.grey.shade600 : Colors.grey.shade500,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

/// Individual event tile with timeline styling
class TrustEventTile extends StatefulWidget {
  final TrustEvent event;
  final bool isFirst;
  final bool isLast;

  const TrustEventTile({
    super.key,
    required this.event,
    this.isFirst = false,
    this.isLast = false,
  });

  @override
  State<TrustEventTile> createState() => _TrustEventTileState();
}

class _TrustEventTileState extends State<TrustEventTile> {
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final event = widget.event;

    // Determine if this is a promotion or demotion
    final isPromotion = _isPromotionEvent(event);
    final fromColor = Color(getTrustLevelColorValue(event.previousLevel));
    final toColor = Color(getTrustLevelColorValue(event.newLevel));
    final transitionColor = isPromotion ? Colors.green : Colors.orange;
    final timeAgo = _formatTimeAgo(event.timestamp);

    return InkWell(
      onTap: () {
        setState(() {
          _isExpanded = !_isExpanded;
        });
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Timeline
            SizedBox(
              width: 32,
              child: Column(
                children: [
                  // Top connector
                  if (!widget.isFirst)
                    Container(
                      width: 2,
                      height: 8,
                      color: isDarkMode ? Colors.grey.shade700 : Colors.grey.shade300,
                    ),
                  // Dot
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: transitionColor.withAlpha(25),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: transitionColor,
                        width: 2,
                      ),
                    ),
                    child: Icon(
                      isPromotion ? Icons.arrow_upward : Icons.arrow_downward,
                      size: 12,
                      color: transitionColor,
                    ),
                  ),
                  // Bottom connector
                  if (!widget.isLast)
                    Container(
                      width: 2,
                      height: _isExpanded ? 60 : 20,
                      color: isDarkMode ? Colors.grey.shade700 : Colors.grey.shade300,
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),

            // Content
            Expanded(
              child: Container(
                margin: const EdgeInsets.only(bottom: 4),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDarkMode ? Colors.grey.shade900 : Colors.grey.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: _isExpanded
                        ? transitionColor.withAlpha(100)
                        : (isDarkMode ? Colors.grey.shade800 : Colors.grey.shade200),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Main row
                    Row(
                      children: [
                        // IP address
                        Expanded(
                          child: Text(
                            event.ipMasked,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                              color: isDarkMode ? Colors.grey.shade200 : Colors.grey.shade800,
                            ),
                          ),
                        ),
                        // Time
                        Text(
                          timeAgo,
                          style: TextStyle(
                            fontSize: 11,
                            color: isDarkMode ? Colors.grey.shade500 : Colors.grey.shade600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),

                    // Level transition
                    Row(
                      children: [
                        _buildLevelBadge(event.previousLevelName, fromColor),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Icon(
                            Icons.arrow_forward,
                            size: 14,
                            color: transitionColor,
                          ),
                        ),
                        _buildLevelBadge(event.newLevelName, toColor),
                        const Spacer(),
                        Icon(
                          _isExpanded ? Icons.expand_less : Icons.expand_more,
                          size: 18,
                          color: isDarkMode ? Colors.grey.shade500 : Colors.grey.shade600,
                        ),
                      ],
                    ),

                    // Expanded details
                    if (_isExpanded) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: isDarkMode
                              ? Colors.grey.shade800.withAlpha(100)
                              : Colors.grey.shade100,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildDetailRow('Trigger', event.trigger, isDarkMode),
                            const SizedBox(height: 6),
                            _buildDetailRow('IP Hash', '${event.ipHash.substring(0, 16)}...', isDarkMode),
                            const SizedBox(height: 6),
                            _buildDetailRow(
                              'Time',
                              _formatFullTime(event.timestamp),
                              isDarkMode,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLevelBadge(String levelName, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withAlpha(30),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        levelName,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  Widget _buildDetailRow(String label, String value, bool isDarkMode) {
    return Row(
      children: [
        SizedBox(
          width: 70,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: isDarkMode ? Colors.grey.shade500 : Colors.grey.shade600,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: isDarkMode ? Colors.grey.shade300 : Colors.grey.shade800,
            ),
          ),
        ),
      ],
    );
  }

  bool _isPromotionEvent(TrustEvent event) {
    // Level 0 -> 1 is a promotion (starting to establish trust)
    // Level 1 -> 2 is a promotion (becoming trusted)
    // Level 3 -> 1 is a promotion (recovering from suspect)
    // Everything else going to 3 or 4 is a demotion

    if (event.newLevel == 3 || event.newLevel == 4) return false;
    if (event.previousLevel == 0 && event.newLevel == 1) return true;
    if (event.previousLevel == 1 && event.newLevel == 2) return true;
    if (event.previousLevel == 3 && event.newLevel == 1) return true;
    return event.newLevel < event.previousLevel;
  }

  String _formatTimeAgo(int timestamp) {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final diff = now - timestamp;

    if (diff < 60) return '${diff}s ago';
    if (diff < 3600) return '${diff ~/ 60}m ago';
    if (diff < 86400) return '${diff ~/ 3600}h ago';
    return '${diff ~/ 86400}d ago';
  }

  String _formatFullTime(int timestamp) {
    final date = DateTime.fromMillisecondsSinceEpoch(timestamp * 1000);
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')} '
        '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}:${date.second.toString().padLeft(2, '0')}';
  }
}

/// Compact summary of recent activity
class TrustActivitySummary extends StatelessWidget {
  final List<TrustEvent> events;

  const TrustActivitySummary({
    super.key,
    required this.events,
  });

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;

    if (events.isEmpty) {
      return Text(
        'No recent activity',
        style: TextStyle(
          fontSize: 12,
          color: isDarkMode ? Colors.grey.shade500 : Colors.grey.shade600,
        ),
      );
    }

    // Count promotions and demotions
    int promotions = 0;
    int demotions = 0;
    for (final event in events) {
      if (event.newLevel == 3 || event.newLevel == 4) {
        demotions++;
      } else {
        promotions++;
      }
    }

    return Row(
      children: [
        if (promotions > 0) ...[
          Icon(Icons.trending_up, size: 14, color: Colors.green),
          const SizedBox(width: 4),
          Text(
            '$promotions',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Colors.green,
            ),
          ),
        ],
        if (promotions > 0 && demotions > 0) const SizedBox(width: 12),
        if (demotions > 0) ...[
          Icon(Icons.trending_down, size: 14, color: Colors.orange),
          const SizedBox(width: 4),
          Text(
            '$demotions',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Colors.orange,
            ),
          ),
        ],
        const SizedBox(width: 8),
        Text(
          'in last hour',
          style: TextStyle(
            fontSize: 11,
            color: isDarkMode ? Colors.grey.shade500 : Colors.grey.shade600,
          ),
        ),
      ],
    );
  }
}
