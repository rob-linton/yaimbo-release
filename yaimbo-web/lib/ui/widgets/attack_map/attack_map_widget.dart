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
    final theme = Theme.of(context);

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
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
        ),
        backgroundColor: theme.colorScheme.surface,
      ),
      children: [
        // Base tile layer (CartoDB Dark Matter)
        TileLayer(
          urlTemplate: AttackMapConfig.tileUrl,
          subdomains: AttackMapConfig.subdomains,
          userAgentPackageName: 'com.yaimbo.web',
          // Add tile opacity for better attack visibility
          tileBuilder: (context, tileWidget, tile) {
            return ColorFiltered(
              colorFilter: ColorFilter.mode(
                Colors.black.withAlpha(30),
                BlendMode.darken,
              ),
              child: tileWidget,
            );
          },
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
              theme,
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
}
