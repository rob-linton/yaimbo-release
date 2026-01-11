import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

/// Color palette for attack map matching Yaimbo theme
class MapColors {
  // Yaimbo brand colors
  static const primary = Color(0xFF8B5CF6); // Yaimbo purple
  static const primaryLight = Color(0xFFA78BFA); // Lighter purple

  // Attack type colors (complementary to purple theme)
  static const botProtection = Color(0xFFF59E0B); // Amber (warm, distinct)
  static const wafCrs = Color(0xFF3B82F6); // Blue (cool, security)
  static const dosProtection = Color(0xFFA855F7); // Purple (on-brand)

  // Status colors
  static const attackOrigin = Color(0xFFEF4444); // Red (danger)
  static const destination = primary; // Purple (protected)
  static const city = Color(0xFF22C55E); // Green (reference point)

  // UI colors
  static const darkBg = Color(0xFF1A1A2E);
  static const darkSurface = Color(0xFF1E293B);
}

/// Configuration for the attack map widget
class AttackMapConfig {
  /// CartoDB Dark Matter tile URL (free with attribution)
  static const tileUrl =
      'https://cartodb-basemaps-{s}.global.ssl.fastly.net/dark_all/{z}/{x}/{y}.png';

  /// Attribution text (required for CartoDB/OSM)
  static const attribution = '© CartoDB © OpenStreetMap contributors';

  /// Minimum zoom level - set high enough to prevent world duplication
  /// At zoom 2.5, world width is ~1448px which prevents duplication on most screens
  static const double minZoom = 2.5;

  /// Maximum zoom level
  static const double maxZoom = 8.0;

  /// Default map center (slightly north to center landmasses better)
  static final defaultCenter = const LatLng(30.0, 0.0);

  /// Default zoom level - shows the world nicely centered
  static const double defaultZoom = 2.5;

  /// Tile subdomains for load balancing
  static const subdomains = ['a', 'b', 'c', 'd'];

  /// Map bounds for camera constraints
  static final mapBounds = LatLngBounds(
    const LatLng(-60.0, -170.0), // Southwest corner (tighter bounds)
    const LatLng(75.0, 170.0), // Northeast corner
  );

  /// Camera constraint - containCenter keeps the center point within bounds
  /// This prevents panning to see duplicated world edges
  static final cameraConstraint =
      CameraConstraint.containCenter(bounds: mapBounds);

  /// Major world cities for display on the map
  static const List<MajorCity> majorCities = [
    // North America
    MajorCity('New York', 40.7128, -74.0060),
    MajorCity('Los Angeles', 34.0522, -118.2437),
    MajorCity('Chicago', 41.8781, -87.6298),
    MajorCity('Toronto', 43.6532, -79.3832),
    MajorCity('Mexico City', 19.4326, -99.1332),
    MajorCity('Miami', 25.7617, -80.1918),
    MajorCity('San Francisco', 37.7749, -122.4194),
    MajorCity('Vancouver', 49.2827, -123.1207),

    // South America
    MajorCity('São Paulo', -23.5505, -46.6333),
    MajorCity('Buenos Aires', -34.6037, -58.3816),
    MajorCity('Rio de Janeiro', -22.9068, -43.1729),
    MajorCity('Lima', -12.0464, -77.0428),
    MajorCity('Bogotá', 4.7110, -74.0721),

    // Europe
    MajorCity('London', 51.5074, -0.1278),
    MajorCity('Paris', 48.8566, 2.3522),
    MajorCity('Berlin', 52.5200, 13.4050),
    MajorCity('Madrid', 40.4168, -3.7038),
    MajorCity('Rome', 41.9028, 12.4964),
    MajorCity('Amsterdam', 52.3676, 4.9041),
    MajorCity('Moscow', 55.7558, 37.6173),
    MajorCity('Istanbul', 41.0082, 28.9784),
    MajorCity('Warsaw', 52.2297, 21.0122),
    MajorCity('Stockholm', 59.3293, 18.0686),

    // Asia
    MajorCity('Tokyo', 35.6762, 139.6503),
    MajorCity('Beijing', 39.9042, 116.4074),
    MajorCity('Shanghai', 31.2304, 121.4737),
    MajorCity('Hong Kong', 22.3193, 114.1694),
    MajorCity('Singapore', 1.3521, 103.8198),
    MajorCity('Seoul', 37.5665, 126.9780),
    MajorCity('Mumbai', 19.0760, 72.8777),
    MajorCity('Delhi', 28.6139, 77.2090),
    MajorCity('Bangkok', 13.7563, 100.5018),
    MajorCity('Dubai', 25.2048, 55.2708),
    MajorCity('Jakarta', -6.2088, 106.8456),
    MajorCity('Taipei', 25.0330, 121.5654),
    MajorCity('Manila', 14.5995, 120.9842),

    // Africa
    MajorCity('Cairo', 30.0444, 31.2357),
    MajorCity('Lagos', 6.5244, 3.3792),
    MajorCity('Johannesburg', -26.2041, 28.0473),
    MajorCity('Nairobi', -1.2921, 36.8219),
    MajorCity('Cape Town', -33.9249, 18.4241),

    // Oceania
    MajorCity('Sydney', -33.8688, 151.2093),
    MajorCity('Melbourne', -37.8136, 144.9631),
    MajorCity('Auckland', -36.8509, 174.7645),
  ];
}

/// Represents a major city with coordinates
class MajorCity {
  final String name;
  final double lat;
  final double lon;

  const MajorCity(this.name, this.lat, this.lon);

  LatLng get latLng => LatLng(lat, lon);
}
