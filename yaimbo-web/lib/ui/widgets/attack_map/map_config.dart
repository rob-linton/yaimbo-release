import 'package:latlong2/latlong.dart';

/// Configuration for the attack map widget
class AttackMapConfig {
  /// CartoDB Dark Matter tile URL (free with attribution)
  static const tileUrl =
      'https://cartodb-basemaps-{s}.global.ssl.fastly.net/dark_all/{z}/{x}/{y}.png';

  /// Attribution text (required for CartoDB/OSM)
  static const attribution = '© CartoDB © OpenStreetMap contributors';

  /// Minimum zoom level
  static const double minZoom = 1.5;

  /// Maximum zoom level
  static const double maxZoom = 8.0;

  /// Default map center (slightly north to center landmasses better)
  static final defaultCenter = const LatLng(20.0, 0.0);

  /// Default zoom level to show full world
  static const double defaultZoom = 1.8;

  /// Tile subdomains for load balancing
  static const subdomains = ['a', 'b', 'c', 'd'];
}
