import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../services/api_service.dart';
import 'map_config.dart';

/// Custom layer for drawing Bezier curve attack flows
class AttackFlowLayer extends StatelessWidget {
  final List<AttackFlow> flows;
  final String? selectedAttackType;
  final int maxVolume;

  const AttackFlowLayer({
    super.key,
    required this.flows,
    this.selectedAttackType,
    this.maxVolume = 1,
  });

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);

    return CustomPaint(
      painter: _AttackFlowPainter(
        flows: flows,
        camera: camera,
        selectedAttackType: selectedAttackType,
        maxVolume: maxVolume,
      ),
      size: Size.infinite,
    );
  }
}

/// Painter for attack flow Bezier curves
class _AttackFlowPainter extends CustomPainter {
  final List<AttackFlow> flows;
  final MapCamera camera;
  final String? selectedAttackType;
  final int maxVolume;

  _AttackFlowPainter({
    required this.flows,
    required this.camera,
    this.selectedAttackType,
    required this.maxVolume,
  });

  @override
  void paint(Canvas canvas, Size size) {
    for (final flow in flows) {
      // Filter by attack type if selected
      if (selectedAttackType != null) {
        final typeCount = switch (selectedAttackType) {
          'bot' => flow.bot,
          'waf' => flow.waf,
          'dos' => flow.dos,
          _ => flow.volume,
        };
        if (typeCount == 0) continue;
      }

      // Project lat/lng to screen coordinates
      final originLatLng = LatLng(flow.origin.lat, flow.origin.lon);
      final destLatLng = LatLng(flow.destination.lat, flow.destination.lon);

      final originOffset = camera.latLngToScreenOffset(originLatLng);
      final destOffset = camera.latLngToScreenOffset(destLatLng);

      final originX = originOffset.dx;
      final originY = originOffset.dy;
      final destX = destOffset.dx;
      final destY = destOffset.dy;

      // Calculate control point for Bezier curve (arc upward)
      final midX = (originX + destX) / 2;
      final midY = (originY + destY) / 2;
      final distance = sqrt(pow(destX - originX, 2) + pow(destY - originY, 2));
      final controlY = midY - (distance * 0.2); // Arc height = 20% of distance

      // Determine color based on dominant attack type
      final color = _getFlowColor(flow);

      // Stroke width based on volume (1-4 pixels)
      final effectiveMax = maxVolume > 0 ? maxVolume : 1;
      final strokeWidth = 1.0 + (flow.volume / effectiveMax) * 3.0;

      // Create gradient paint for the flow
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..shader = ui.Gradient.linear(
          Offset(originX, originY),
          Offset(destX, destY),
          [
            color.withAlpha(50),
            color.withAlpha(150),
          ],
        );

      // Draw the Bezier curve
      final path = ui.Path()
        ..moveTo(originX, originY)
        ..quadraticBezierTo(midX, controlY, destX, destY);

      canvas.drawPath(path, paint);
    }
  }

  Color _getFlowColor(AttackFlow flow) {
    // If filtering by type, use that type's color
    if (selectedAttackType != null) {
      return switch (selectedAttackType) {
        'bot' => MapColors.botProtection,
        'waf' => MapColors.wafCrs,
        'dos' => MapColors.dosProtection,
        _ => MapColors.attackOrigin,
      };
    }

    // Otherwise, use dominant type's color
    if (flow.bot >= flow.waf && flow.bot >= flow.dos) {
      return MapColors.botProtection;
    } else if (flow.waf >= flow.dos) {
      return MapColors.wafCrs;
    } else {
      return MapColors.dosProtection;
    }
  }

  @override
  bool shouldRepaint(_AttackFlowPainter oldDelegate) {
    return oldDelegate.flows != flows ||
        oldDelegate.selectedAttackType != selectedAttackType ||
        oldDelegate.camera != camera ||
        oldDelegate.maxVolume != maxVolume;
  }
}
