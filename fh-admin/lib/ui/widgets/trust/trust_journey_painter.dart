import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Data for a single trust level node in the journey diagram
class TrustLevelNode {
  final int level;
  final String name;
  final String shortName;
  final int count;
  final Color color;
  final String description;
  final int thresholdAdjustment;

  const TrustLevelNode({
    required this.level,
    required this.name,
    required this.shortName,
    required this.count,
    required this.color,
    required this.description,
    required this.thresholdAdjustment,
  });
}

/// A connection between two trust level nodes
class TrustConnection {
  final int fromLevel;
  final int toLevel;
  final String label;
  final bool isPromotion; // true = good (green arrow), false = demotion (red arrow)

  const TrustConnection({
    required this.fromLevel,
    required this.toLevel,
    required this.label,
    required this.isPromotion,
  });
}

/// Particle flowing along a connection path
class FlowParticle {
  double progress; // 0.0 to 1.0 along the path
  final int connectionIndex;
  final double speed;

  FlowParticle({
    required this.progress,
    required this.connectionIndex,
    required this.speed,
  });
}

/// The main CustomPainter for the trust journey diagram
class TrustJourneyPainter extends CustomPainter {
  final List<TrustLevelNode> nodes;
  final List<TrustConnection> connections;
  final List<FlowParticle> particles;
  final int? hoveredLevel;
  final int? selectedLevel;
  final bool isDarkMode;
  final double animationValue; // 0.0 to 1.0, loops for particle animation
  final double curveScale; // Scale factor for curve intensity (1.0 = normal, 1.5+ for fullscreen)

  // Cached layout positions
  late final Map<int, Offset> _nodePositions;
  late final Map<int, Rect> _nodeRects;
  late final double _nodeRadius;

  static const double _minNodeRadius = 32.0;
  static const double _maxNodeRadius = 48.0;
  static const double _nodeSpacing = 2.2; // Multiplier of node radius

  TrustJourneyPainter({
    required this.nodes,
    required this.connections,
    this.particles = const [],
    this.hoveredLevel,
    this.selectedLevel,
    this.isDarkMode = false,
    this.animationValue = 0.0,
    this.curveScale = 1.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    _calculateLayout(size);

    // Draw in layers: connections first, then nodes, then labels
    _drawConnections(canvas, size);
    _drawParticles(canvas);
    _drawNodes(canvas, size);
    _drawLabels(canvas, size);
  }

  void _calculateLayout(Size size) {
    _nodePositions = {};
    _nodeRects = {};

    // Calculate node radius based on available space
    final availableWidth = size.width * 0.85;
    final maxRadiusForWidth = availableWidth / (3 * _nodeSpacing * 2);
    _nodeRadius = maxRadiusForWidth.clamp(_minNodeRadius, _maxNodeRadius);

    // Layout: Main flow (Unknown -> Establishing -> Trusted) on top row
    // Suspect and Malicious below, showing the "fall from grace"
    //
    //    [Unknown] -----> [Establishing] -----> [Trusted]
    //         \                |                    |
    //          \               |                    |
    //           \              v                    v
    //            `-------> [Suspect] ---------> [Malicious]

    final centerX = size.width / 2;
    final topRowY = size.height * 0.28;
    final bottomRowY = size.height * 0.72;
    // Use more of the available width for horizontal spacing
    final horizontalSpacing = (size.width * 0.38).clamp(_nodeRadius * 2.5, size.width * 0.4);

    // Top row: Unknown (0), Establishing (1), Trusted (2)
    _nodePositions[0] = Offset(centerX - horizontalSpacing, topRowY);
    _nodePositions[1] = Offset(centerX, topRowY);
    _nodePositions[2] = Offset(centerX + horizontalSpacing, topRowY);

    // Bottom row: Suspect (3), Malicious (4) - spread wider apart
    _nodePositions[3] = Offset(centerX - horizontalSpacing * 0.55, bottomRowY);
    _nodePositions[4] = Offset(centerX + horizontalSpacing * 0.55, bottomRowY);

    // Calculate node rects for hit testing
    for (final entry in _nodePositions.entries) {
      _nodeRects[entry.key] = Rect.fromCircle(
        center: entry.value,
        radius: _nodeRadius,
      );
    }
  }

  void _drawConnections(Canvas canvas, Size size) {
    for (int i = 0; i < connections.length; i++) {
      final conn = connections[i];
      final from = _nodePositions[conn.fromLevel];
      final to = _nodePositions[conn.toLevel];

      if (from == null || to == null) continue;

      // Calculate control points for curved paths
      final path = _createConnectionPath(from, to, conn);

      // Draw the connection line
      final isHighlighted =
          hoveredLevel == conn.fromLevel || hoveredLevel == conn.toLevel;
      final baseColor = conn.isPromotion
          ? (isDarkMode ? Colors.green.shade400 : Colors.green.shade600)
          : (isDarkMode ? Colors.orange.shade400 : Colors.orange.shade700);

      final paint = Paint()
        ..color = baseColor.withValues(alpha: isHighlighted ? 0.9 : 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = isHighlighted ? 3.0 : 2.0;

      canvas.drawPath(path, paint);

      // Draw arrowhead
      _drawArrowhead(canvas, path, paint.color, conn.isPromotion);

      // Connection labels removed - rules are shown in the cards below
    }
  }

  Path _createConnectionPath(Offset from, Offset to, TrustConnection conn) {
    final path = Path();

    // Adjust start and end points to be at node edge, not center
    final direction = (to - from).direction;
    final adjustedFrom = from + Offset.fromDirection(direction, _nodeRadius);
    final adjustedTo = to - Offset.fromDirection(direction, _nodeRadius);

    // Determine if this is a diagonal connection (top to bottom)
    final isVertical = (from.dy - to.dy).abs() > _nodeRadius;
    final isBackward = to.dx < from.dx;

    if (isVertical) {
      // Curved path for vertical connections
      final midX = (adjustedFrom.dx + adjustedTo.dx) / 2;
      final midY = (adjustedFrom.dy + adjustedTo.dy) / 2;

      // Determine curve offset based on connection type for better separation
      double curveOffset;

      // Specific curve offsets for different connections to avoid overlap
      // Apply curveScale for fullscreen mode (more pronounced curves)
      if (conn.fromLevel == 0 && conn.toLevel == 3) {
        // Unknown -> Suspect: curve left (outward)
        curveOffset = 60.0 * curveScale;
      } else if (conn.fromLevel == 1 && conn.toLevel == 3) {
        // Establishing -> Suspect: curve right (inward, less curve)
        curveOffset = -25.0 * curveScale;
      } else if (conn.fromLevel == 2 && conn.toLevel == 3) {
        // Trusted -> Suspect: curve right (outward)
        curveOffset = -60.0 * curveScale;
      } else if (conn.fromLevel == 3 && conn.toLevel == 1) {
        // Suspect -> Establishing (recovery): curve left more
        curveOffset = 55.0 * curveScale;
      } else {
        // Default: use direction-based offset
        curveOffset = (isBackward ? 45.0 : -45.0) * curveScale;
      }

      path.moveTo(adjustedFrom.dx, adjustedFrom.dy);
      path.quadraticBezierTo(
        midX + curveOffset,
        midY,
        adjustedTo.dx,
        adjustedTo.dy,
      );
    } else {
      // Straight horizontal connections with slight curve
      path.moveTo(adjustedFrom.dx, adjustedFrom.dy);

      final midX = (adjustedFrom.dx + adjustedTo.dx) / 2;
      final curveY = adjustedFrom.dy - 15; // Slight upward curve

      path.quadraticBezierTo(
        midX,
        curveY,
        adjustedTo.dx,
        adjustedTo.dy,
      );
    }

    return path;
  }

  void _drawArrowhead(Canvas canvas, Path path, Color color, bool isPromotion) {
    // Get the end point and direction of the path
    final metrics = path.computeMetrics().toList();
    if (metrics.isEmpty) return;

    final metric = metrics.last;

    // Sample two points near the end to calculate direction
    final endOffset = metric.length;
    final nearEndOffset = (metric.length - 15).clamp(0.0, metric.length);

    final endTangent = metric.getTangentForOffset(endOffset);
    final nearEndTangent = metric.getTangentForOffset(nearEndOffset);
    if (endTangent == null || nearEndTangent == null) return;

    final end = endTangent.position;
    final nearEnd = nearEndTangent.position;

    // Calculate angle from the direction between the two sampled points
    final angle = math.atan2(end.dy - nearEnd.dy, end.dx - nearEnd.dx);

    // Draw arrowhead
    final arrowSize = 10.0;
    final arrowPath = Path();
    arrowPath.moveTo(end.dx, end.dy);
    arrowPath.lineTo(
      end.dx - arrowSize * math.cos(angle - math.pi / 6),
      end.dy - arrowSize * math.sin(angle - math.pi / 6),
    );
    arrowPath.moveTo(end.dx, end.dy);
    arrowPath.lineTo(
      end.dx - arrowSize * math.cos(angle + math.pi / 6),
      end.dy - arrowSize * math.sin(angle + math.pi / 6),
    );

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;

    canvas.drawPath(arrowPath, paint);
  }

  void _drawParticles(Canvas canvas) {
    for (final particle in particles) {
      if (particle.connectionIndex >= connections.length) continue;

      final conn = connections[particle.connectionIndex];
      final from = _nodePositions[conn.fromLevel];
      final to = _nodePositions[conn.toLevel];

      if (from == null || to == null) continue;

      // Create path and get position at progress
      final path = _createConnectionPath(from, to, conn);
      final metrics = path.computeMetrics().toList();
      if (metrics.isEmpty) continue;

      final metric = metrics.first;
      final tangent =
          metric.getTangentForOffset(metric.length * particle.progress);
      if (tangent == null) continue;

      // Draw particle as a glowing dot
      final particleColor = conn.isPromotion
          ? Colors.green.shade400
          : Colors.orange.shade400;

      // Outer glow
      canvas.drawCircle(
        tangent.position,
        6,
        Paint()
          ..color = particleColor.withValues(alpha: 0.3)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );

      // Inner dot
      canvas.drawCircle(
        tangent.position,
        3,
        Paint()..color = particleColor,
      );
    }
  }

  void _drawNodes(Canvas canvas, Size size) {
    for (final node in nodes) {
      final position = _nodePositions[node.level];
      if (position == null) continue;

      final isHovered = hoveredLevel == node.level;
      final isSelected = selectedLevel == node.level;

      // Draw node shadow
      if (isHovered || isSelected) {
        canvas.drawCircle(
          position + const Offset(0, 2),
          _nodeRadius + 4,
          Paint()
            ..color = node.color.withValues(alpha: 0.3)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
        );
      }

      // Draw node background
      final bgPaint = Paint()
        ..color = isSelected
            ? node.color.withValues(alpha: 0.2)
            : (isDarkMode ? Colors.grey.shade800 : Colors.grey.shade100);
      canvas.drawCircle(position, _nodeRadius, bgPaint);

      // Draw node border
      final borderPaint = Paint()
        ..color = node.color.withValues(alpha: isHovered || isSelected ? 1.0 : 0.7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = isHovered || isSelected ? 3.0 : 2.0;
      canvas.drawCircle(position, _nodeRadius, borderPaint);

      // Draw count in center
      final countText = TextSpan(
        text: '${node.count}',
        style: TextStyle(
          color: node.color,
          fontSize: _nodeRadius * 0.5,
          fontWeight: FontWeight.bold,
        ),
      );
      final countPainter = TextPainter(
        text: countText,
        textDirection: TextDirection.ltr,
      );
      countPainter.layout();
      countPainter.paint(
        canvas,
        position - Offset(countPainter.width / 2, countPainter.height / 2),
      );
    }
  }

  void _drawLabels(Canvas canvas, Size size) {
    for (final node in nodes) {
      final position = _nodePositions[node.level];
      if (position == null) continue;

      // Prepare text painters
      final nameText = TextSpan(
        text: node.shortName,
        style: TextStyle(
          color: isDarkMode ? Colors.grey.shade200 : Colors.grey.shade800,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      );
      final namePainter = TextPainter(
        text: nameText,
        textDirection: TextDirection.ltr,
      );
      namePainter.layout();

      // Threshold adjustment text
      final adj = node.thresholdAdjustment;
      final adjText = adj > 0 ? '+$adj' : '$adj';
      final adjColor = adj > 0
          ? Colors.green
          : (adj < 0 ? Colors.orange : Colors.grey);

      final adjSpan = TextSpan(
        text: adjText,
        style: TextStyle(
          color: adjColor,
          fontSize: 10,
          fontWeight: FontWeight.w600,
        ),
      );
      final adjPainter = TextPainter(
        text: adjSpan,
        textDirection: TextDirection.ltr,
      );
      adjPainter.layout();

      // Calculate badge dimensions
      final badgeWidth = math.max(namePainter.width, adjPainter.width) + 16;
      final badgeHeight = namePainter.height + adjPainter.height + 10;
      final badgeTop = position.dy + _nodeRadius + 8;
      final badgeLeft = position.dx - badgeWidth / 2;

      final badgeRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(badgeLeft, badgeTop, badgeWidth, badgeHeight),
        const Radius.circular(6),
      );

      // Draw badge fill
      final fillPaint = Paint()
        ..color = node.color.withValues(alpha: isDarkMode ? 0.15 : 0.1);
      canvas.drawRRect(badgeRect, fillPaint);

      // Draw badge border
      final borderPaint = Paint()
        ..color = node.color.withValues(alpha: 0.7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;
      canvas.drawRRect(badgeRect, borderPaint);

      // Draw name text (centered in badge)
      namePainter.paint(
        canvas,
        Offset(
          position.dx - namePainter.width / 2,
          badgeTop + 4,
        ),
      );

      // Draw adjustment text (centered below name)
      adjPainter.paint(
        canvas,
        Offset(
          position.dx - adjPainter.width / 2,
          badgeTop + namePainter.height + 6,
        ),
      );
    }
  }

  @override
  bool shouldRepaint(covariant TrustJourneyPainter oldDelegate) {
    return oldDelegate.nodes != nodes ||
        oldDelegate.connections != connections ||
        oldDelegate.particles != particles ||
        oldDelegate.hoveredLevel != hoveredLevel ||
        oldDelegate.selectedLevel != selectedLevel ||
        oldDelegate.isDarkMode != isDarkMode ||
        oldDelegate.animationValue != animationValue;
  }

  /// Hit test to determine which node (if any) was tapped
  int? hitTestNode(Offset position) {
    for (final entry in _nodeRects.entries) {
      // Use slightly larger hit area for better touch targets
      final expandedRect = entry.value.inflate(8);
      if (expandedRect.contains(position)) {
        return entry.key;
      }
    }
    return null;
  }

  /// Get the rect for a specific node (for overlay positioning)
  Rect? getNodeRect(int level) => _nodeRects[level];

  /// Get all node rects (for layout calculations)
  Map<int, Rect> get nodeRects => Map.unmodifiable(_nodeRects);
}

/// Helper to create the standard trust level nodes
List<TrustLevelNode> createTrustNodes({
  required int unknownCount,
  required int establishingCount,
  required int trustedCount,
  required int suspectCount,
  required int maliciousCount,
  required int level0Adjustment,
  required int level1Adjustment,
  required int level2Adjustment,
  required int level3Adjustment,
}) {
  return [
    TrustLevelNode(
      level: 0,
      name: 'Unknown',
      shortName: 'Unknown',
      count: unknownCount,
      color: Colors.grey,
      description: 'New visitors we haven\'t seen before',
      thresholdAdjustment: level0Adjustment,
    ),
    TrustLevelNode(
      level: 1,
      name: 'Establishing',
      shortName: 'Establishing',
      count: establishingCount,
      color: Colors.blue,
      description: 'Building trust through clean behavior',
      thresholdAdjustment: level1Adjustment,
    ),
    TrustLevelNode(
      level: 2,
      name: 'Trusted',
      shortName: 'Trusted',
      count: trustedCount,
      color: Colors.green,
      description: 'Proven clean history, gets more leeway',
      thresholdAdjustment: level2Adjustment,
    ),
    TrustLevelNode(
      level: 3,
      name: 'Suspect',
      shortName: 'Suspect',
      count: suspectCount,
      color: Colors.orange,
      description: 'Recent bad behavior, under scrutiny',
      thresholdAdjustment: level3Adjustment,
    ),
    TrustLevelNode(
      level: 4,
      name: 'Malicious',
      shortName: 'Malicious',
      count: maliciousCount,
      color: Colors.red,
      description: 'Confirmed attacker, blocked immediately',
      thresholdAdjustment: -100,
    ),
  ];
}

/// Helper to create the standard trust connections
List<TrustConnection> createTrustConnections() {
  return const [
    // Promotions (good path)
    TrustConnection(
      fromLevel: 0,
      toLevel: 1,
      label: '10 clean',
      isPromotion: true,
    ),
    TrustConnection(
      fromLevel: 1,
      toLevel: 2,
      label: '100 clean',
      isPromotion: true,
    ),

    // Demotions (bad path) - arrows speak for themselves, minimal labels
    TrustConnection(
      fromLevel: 0,
      toLevel: 3,
      label: '', // Orange arrow is self-explanatory
      isPromotion: false,
    ),
    TrustConnection(
      fromLevel: 1,
      toLevel: 3,
      label: '', // Orange arrow is self-explanatory
      isPromotion: false,
    ),
    TrustConnection(
      fromLevel: 2,
      toLevel: 3,
      label: '', // Orange arrow is self-explanatory
      isPromotion: false,
    ),
    TrustConnection(
      fromLevel: 3,
      toLevel: 4,
      label: '5 blocks', // Keep this one - it's important info
      isPromotion: false,
    ),

    // Recovery (redemption path)
    TrustConnection(
      fromLevel: 3,
      toLevel: 1,
      label: '30min + 50 clean',
      isPromotion: true,
    ),
  ];
}
