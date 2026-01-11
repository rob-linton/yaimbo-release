import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../services/api_service.dart';
import 'map_config.dart';

/// Builds markers for attack origins (red circles with glow)
List<Marker> buildOriginMarkers(List<AttackOrigin> origins, int maxTotal) {
  if (origins.isEmpty || maxTotal == 0) return [];

  return origins.map((origin) {
    // Size based on volume (8-24px)
    final sizeFactor = origin.total / maxTotal;
    final size = 8.0 + (sizeFactor * 16.0);

    return Marker(
      point: LatLng(origin.lat, origin.lon),
      width: size + 8, // Extra for glow
      height: size + 8,
      child: _OriginMarker(
        size: size,
        city: origin.city,
        country: origin.country,
        total: origin.total,
      ),
    );
  }).toList();
}

/// Builds markers for attack destinations (primary circles with labels)
List<Marker> buildDestinationMarkers(
  List<AttackDestination> destinations,
  int maxTotal,
) {
  if (destinations.isEmpty || maxTotal == 0) return [];

  return destinations.map((dest) {
    // Size based on volume (12-30px)
    final sizeFactor = dest.total / maxTotal;
    final size = 12.0 + (sizeFactor * 18.0);

    return Marker(
      point: LatLng(dest.lat, dest.lon),
      width: max(size + 8, 100), // Wide enough for label
      height: size + 24, // Extra for label
      child: _DestinationMarker(
        size: size,
        name: dest.name,
        region: dest.region,
        total: dest.total,
      ),
    );
  }).toList();
}

/// Origin marker widget (red circle with glow)
class _OriginMarker extends StatelessWidget {
  final double size;
  final String city;
  final String country;
  final int total;

  const _OriginMarker({
    required this.size,
    required this.city,
    required this.country,
    required this.total,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '$city, $country\n$total attacks',
      child: Center(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: MapColors.attackOrigin.withAlpha(180),
            boxShadow: [
              BoxShadow(
                color: MapColors.attackOrigin.withAlpha(100),
                blurRadius: 8,
                spreadRadius: 2,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Destination marker widget (primary circle with label)
class _DestinationMarker extends StatelessWidget {
  final double size;
  final String name;
  final String region;
  final int total;

  const _DestinationMarker({
    required this.size,
    required this.name,
    required this.region,
    required this.total,
  });

  @override
  Widget build(BuildContext context) {
    const color = MapColors.destination;
    return Tooltip(
      message: '$name ($region)\n$total attacks blocked',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withAlpha(180),
              border: Border.all(color: color, width: 2),
              boxShadow: [
                BoxShadow(
                  color: color.withAlpha(80),
                  blurRadius: 8,
                  spreadRadius: 2,
                ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: MapColors.darkBg.withAlpha(200),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              region,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 9,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
