import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import '../../../services/api_service.dart';
import 'attack_flow_layer.dart';
import 'attack_markers.dart';
import 'map_config.dart';

/// Interactive attack map widget using flutter_map
class AttackMapWidget extends StatelessWidget {
  final AttackMapData? mapData;
  final String? selectedAttackType;

  const AttackMapWidget({
    super.key,
    this.mapData,
    this.selectedAttackType,
  });

  @override
  Widget build(BuildContext context) {
    // Calculate max values for scaling
    final maxOriginTotal = mapData?.origins.fold<int>(
          0,
          (max, o) => o.total > max ? o.total : max,
        ) ??
        1;
    final maxDestTotal = mapData?.destinations.fold<int>(
          0,
          (max, d) => d.total > max ? d.total : max,
        ) ??
        1;
    final maxFlowVolume = mapData?.flows.fold<int>(
          0,
          (max, f) => f.volume > max ? f.volume : max,
        ) ??
        1;

    return FlutterMap(
      options: MapOptions(
        initialCenter: AttackMapConfig.defaultCenter,
        initialZoom: AttackMapConfig.defaultZoom,
        minZoom: AttackMapConfig.minZoom,
        maxZoom: AttackMapConfig.maxZoom,
        // Constrain camera center to prevent panning to duplicated areas
        cameraConstraint: AttackMapConfig.cameraConstraint,
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
        ),
        backgroundColor: MapColors.darkBg,
      ),
      children: [
        // Base tile layer (CartoDB Dark Matter with purple tint)
        TileLayer(
          urlTemplate: AttackMapConfig.tileUrl,
          subdomains: AttackMapConfig.subdomains,
          userAgentPackageName: 'com.yaimbo.web',
          // Apply purple tint to match Yaimbo theme
          tileBuilder: (context, tileWidget, tile) {
            return ColorFiltered(
              // Color matrix to add purple tint while keeping contrast
              colorFilter: const ColorFilter.matrix(<double>[
                0.9, 0.0, 0.1, 0.0, 0.0, // Red
                0.0, 0.85, 0.1, 0.0, 0.0, // Green (reduced)
                0.1, 0.0, 1.0, 0.0, 8.0, // Blue (boosted)
                0.0, 0.0, 0.0, 1.0, 0.0, // Alpha
              ]),
              child: tileWidget,
            );
          },
        ),

        // Major cities layer (green dots)
        MarkerLayer(
          markers: _buildCityMarkers(),
        ),

        // Attack flow arcs (Bezier curves)
        if (mapData != null && mapData!.flows.isNotEmpty)
          AttackFlowLayer(
            flows: mapData!.flows,
            selectedAttackType: selectedAttackType,
            maxVolume: maxFlowVolume,
          ),

        // Origin markers (attack sources - red)
        if (mapData != null && mapData!.origins.isNotEmpty)
          MarkerLayer(
            markers: buildOriginMarkers(mapData!.origins, maxOriginTotal),
          ),

        // Destination markers (protected regions - primary color)
        if (mapData != null && mapData!.destinations.isNotEmpty)
          MarkerLayer(
            markers: buildDestinationMarkers(
              mapData!.destinations,
              maxDestTotal,
            ),
          ),

        // Attribution (required for CartoDB/OSM)
        const RichAttributionWidget(
          alignment: AttributionAlignment.bottomLeft,
          attributions: [
            TextSourceAttribution(
              'CartoDB',
              onTap: null,
            ),
            TextSourceAttribution(
              'OpenStreetMap contributors',
              onTap: null,
            ),
          ],
        ),
      ],
    );
  }

  /// Build markers for major world cities (green dots)
  List<Marker> _buildCityMarkers() {
    return AttackMapConfig.majorCities.map((city) {
      return Marker(
        point: city.latLng,
        width: 8,
        height: 8,
        child: Container(
          decoration: BoxDecoration(
            color: MapColors.city.withAlpha(180),
            shape: BoxShape.circle,
            border: Border.all(
              color: MapColors.city.withAlpha(220),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: MapColors.city.withAlpha(100),
                blurRadius: 4,
                spreadRadius: 1,
              ),
            ],
          ),
        ),
      );
    }).toList();
  }
}
