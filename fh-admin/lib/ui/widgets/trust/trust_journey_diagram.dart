import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'trust_journey_painter.dart';

/// Interactive trust journey diagram widget
///
/// Shows the 5 trust levels as nodes connected by arrows, with:
/// - Particle flow animation showing traffic movement
/// - Click-to-select nodes for detailed view
/// - Hover highlighting
/// - Real-time count updates with animation
class TrustJourneyDiagram extends StatefulWidget {
  /// Counts for each trust level
  final int unknownCount;
  final int establishingCount;
  final int trustedCount;
  final int suspectCount;
  final int maliciousCount;

  /// Threshold adjustments for each level
  final int level0Adjustment;
  final int level1Adjustment;
  final int level2Adjustment;
  final int level3Adjustment;

  /// Currently selected level (if any)
  final int? selectedLevel;

  /// Called when a node is tapped
  final ValueChanged<int>? onNodeTap;

  /// Whether to show particle animation
  final bool showParticles;

  /// Minimum height for the diagram
  final double minHeight;

  /// Scale factor for curve intensity (1.0 = normal, 1.5 = more curved for fullscreen)
  final double curveScale;

  const TrustJourneyDiagram({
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
    this.selectedLevel,
    this.onNodeTap,
    this.showParticles = true,
    this.minHeight = 280,
    this.curveScale = 1.0,
  });

  @override
  State<TrustJourneyDiagram> createState() => _TrustJourneyDiagramState();
}

class _TrustJourneyDiagramState extends State<TrustJourneyDiagram>
    with SingleTickerProviderStateMixin {
  late AnimationController _animationController;
  int? _hoveredLevel;
  List<FlowParticle> _particles = [];
  final math.Random _random = math.Random();

  // Cache for painter to enable hit testing
  TrustJourneyPainter? _currentPainter;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 10),
    );

    if (widget.showParticles) {
      _initializeParticles();
      _animationController.addListener(_updateParticles);
      _animationController.repeat();
    }
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(TrustJourneyDiagram oldWidget) {
    super.didUpdateWidget(oldWidget);

    // Toggle particle animation based on showParticles flag
    if (widget.showParticles != oldWidget.showParticles) {
      if (widget.showParticles) {
        _initializeParticles();
        _animationController.addListener(_updateParticles);
        _animationController.repeat();
      } else {
        _animationController.removeListener(_updateParticles);
        _animationController.stop();
        _particles = [];
      }
    }
  }

  void _initializeParticles() {
    // Create particles for each connection path
    final connections = createTrustConnections();
    _particles = [];

    for (int i = 0; i < connections.length; i++) {
      // More particles on promotion paths (more traffic)
      final count = connections[i].isPromotion ? 3 : 1;
      for (int j = 0; j < count; j++) {
        _particles.add(FlowParticle(
          progress: _random.nextDouble(),
          connectionIndex: i,
          speed: 0.2 + _random.nextDouble() * 0.3, // Variable speeds
        ));
      }
    }
  }

  void _updateParticles() {
    if (!mounted) return;

    setState(() {
      for (final particle in _particles) {
        // Move particle along path
        particle.progress += particle.speed * 0.016; // ~60fps
        if (particle.progress > 1.0) {
          particle.progress = 0.0;
        }
      }
    });
  }

  void _handleTapDown(TapDownDetails details) {
    if (_currentPainter == null) return;

    final level = _currentPainter!.hitTestNode(details.localPosition);
    if (level != null) {
      widget.onNodeTap?.call(level);
    }
  }

  void _handleHover(PointerEvent event) {
    if (_currentPainter == null) return;

    final level = _currentPainter!.hitTestNode(event.localPosition);
    if (level != _hoveredLevel) {
      setState(() {
        _hoveredLevel = level;
      });
    }
  }

  void _handleHoverExit(PointerExitEvent event) {
    if (_hoveredLevel != null) {
      setState(() {
        _hoveredLevel = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;

    final nodes = createTrustNodes(
      unknownCount: widget.unknownCount,
      establishingCount: widget.establishingCount,
      trustedCount: widget.trustedCount,
      suspectCount: widget.suspectCount,
      maliciousCount: widget.maliciousCount,
      level0Adjustment: widget.level0Adjustment,
      level1Adjustment: widget.level1Adjustment,
      level2Adjustment: widget.level2Adjustment,
      level3Adjustment: widget.level3Adjustment,
    );

    final connections = createTrustConnections();

    return Container(
      constraints: BoxConstraints(minHeight: widget.minHeight),
      child: MouseRegion(
        onHover: _handleHover,
        onExit: _handleHoverExit,
        cursor: _hoveredLevel != null
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        child: GestureDetector(
          onTapDown: _handleTapDown,
          child: CustomPaint(
            painter: _currentPainter = TrustJourneyPainter(
              nodes: nodes,
              connections: connections,
              particles: widget.showParticles ? _particles : const [],
              hoveredLevel: _hoveredLevel,
              selectedLevel: widget.selectedLevel,
              isDarkMode: isDarkMode,
              animationValue: _animationController.value,
              curveScale: widget.curveScale,
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

/// A compact version of the journey diagram for smaller spaces
class TrustJourneyDiagramCompact extends StatelessWidget {
  final int unknownCount;
  final int establishingCount;
  final int trustedCount;
  final int suspectCount;
  final int maliciousCount;

  const TrustJourneyDiagramCompact({
    super.key,
    required this.unknownCount,
    required this.establishingCount,
    required this.trustedCount,
    required this.suspectCount,
    required this.maliciousCount,
  });

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final total = unknownCount +
        establishingCount +
        trustedCount +
        suspectCount +
        maliciousCount;

    if (total == 0) {
      return Center(
        child: Text(
          'No tracked IPs yet',
          style: TextStyle(
            color: isDarkMode ? Colors.grey.shade400 : Colors.grey.shade600,
          ),
        ),
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _buildCompactNode('Unknown', unknownCount, Colors.grey, total),
        _buildArrow(true),
        _buildCompactNode('Establishing', establishingCount, Colors.blue, total),
        _buildArrow(true),
        _buildCompactNode('Trusted', trustedCount, Colors.green, total),
        const SizedBox(width: 16),
        _buildCompactNode('Suspect', suspectCount, Colors.orange, total),
        _buildArrow(false),
        _buildCompactNode('Malicious', maliciousCount, Colors.red, total),
      ],
    );
  }

  Widget _buildCompactNode(String label, int count, Color color, int total) {
    final percentage = total > 0 ? (count / total * 100).round() : 0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: color, width: 2),
            color: color.withValues(alpha: 0.1),
          ),
          alignment: Alignment.center,
          child: Text(
            count > 999 ? '${(count / 1000).toStringAsFixed(1)}k' : '$count',
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: const TextStyle(fontSize: 9),
        ),
        Text(
          '$percentage%',
          style: TextStyle(
            fontSize: 8,
            color: Colors.grey.shade600,
          ),
        ),
      ],
    );
  }

  Widget _buildArrow(bool isPromotion) {
    return Icon(
      Icons.arrow_forward,
      size: 14,
      color: isPromotion ? Colors.green.shade400 : Colors.orange.shade400,
    );
  }
}
