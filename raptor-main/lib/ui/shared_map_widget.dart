import 'package:flutter/material.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';

class SharedMapWidget extends StatelessWidget {
  final MapCreatedCallback onMapCreated;
  final OnMapTapListener? onTapListener;
  final OnMapLongTapListener? onLongTapListener;
  final CameraOptions? cameraOptions;
  final bool showTraffic;

  const SharedMapWidget({
    super.key,
    required this.onMapCreated,
    this.onTapListener,
    this.onLongTapListener,
    this.cameraOptions,
    this.showTraffic = false,
  });

  static const _minZoom = 10.0;
  static const _maxZoom = 18.0;

  @override
  Widget build(BuildContext context) {
    return MapWidget(
      onMapCreated: (map) async {
        final topInset = MediaQuery.of(context).padding.top;
        // Hide the scale bar entirely
        map.scaleBar.updateSettings(
          ScaleBarSettings(enabled: false),
        );
        // Keep Mapbox ornaments out of the bottom controls.
        map.logo.updateSettings(
          LogoSettings(
            position: OrnamentPosition.TOP_LEFT,
            marginTop: topInset + 10,
            marginLeft: 12,
          ),
        );
        // Move compass to top-right, below the traffic/share buttons
        map.compass.updateSettings(
          CompassSettings(
            position: OrnamentPosition.TOP_RIGHT,
            marginTop: 150,
            marginRight: 16,
          ),
        );
        map.attribution.updateSettings(
          AttributionSettings(
            position: OrnamentPosition.TOP_LEFT,
            marginTop: topInset + 36,
            marginLeft: 12,
          ),
        );
        await map.setBounds(
          CameraBoundsOptions(
            bounds: CoordinateBounds(
              southwest: Point(coordinates: Position(120.799637, 14.277298)),
              northeast: Point(coordinates: Position(121.233702, 14.853426)),
              infiniteBounds: false,
            ),
            minZoom: _minZoom,
            maxZoom: _maxZoom,
          ),
        );
        map.location.updateSettings(
          LocationComponentSettings(
            enabled: true,
            pulsingEnabled: true,
            puckBearingEnabled: true,
            puckBearing: PuckBearing.HEADING,
          ),
        );

        // Add real-time traffic layer using Mapbox Traffic v1 tileset
        if (showTraffic) {
          await addTrafficLayer(map);
        }

        onMapCreated(map);
      },
      onTapListener: onTapListener,
      onLongTapListener: onLongTapListener,
      cameraOptions:
          cameraOptions ??
          CameraOptions(
            center: Point(coordinates: Position(120.98, 14.58)),
            zoom: 11.0,
          ),
    );
  }

  // ---------------------------------------------------------------------------
  // Traffic layer — uses Mapbox Traffic v1 vector tileset with congestion-
  // based coloring (green → yellow → orange → red) like Google Maps.
  // ---------------------------------------------------------------------------

  /// Adds the Mapbox real-time traffic layer to [map].
  /// Can also be called externally to toggle traffic on after map creation.
  static Future<void> addTrafficLayer(MapboxMap map) async {
    try {
      // Check if we already added it (idempotent)
      final existingSource = await map.style.getSource('mapbox-traffic-source');
      if (existingSource != null) return;
    } catch (_) {
      // Source doesn't exist yet — that's expected, continue
    }

    try {
      // 1. Add the traffic vector source
      await map.style.addSource(
        VectorSource(
          id: 'mapbox-traffic-source',
          url: 'mapbox://mapbox.mapbox-traffic-v1',
        ),
      );

      // 2. Add a line layer colored by congestion level
      await map.style.addLayer(
        LineLayer(
          id: 'mapbox-traffic-layer',
          sourceId: 'mapbox-traffic-source',
          sourceLayer: 'traffic',
          // Color by congestion: green (low) → yellow (moderate) → orange (heavy) → red (severe)
          lineColorExpression: [
            'match',
            ['get', 'congestion'],
            'low', '#4CAF50', // green
            'moderate', '#FFEB3B', // yellow
            'heavy', '#FF9800', // orange
            'severe', '#F44336', // red
            '#9E9E9E', // default: gray (unknown)
          ],
          lineWidthExpression: [
            'interpolate', ['linear'], ['zoom'],
            10, 1.5, // thin at zoom 10
            14, 3.5, // medium at zoom 14
            18, 6.0, // thick at zoom 18
          ],
          lineOpacity: 0.75,
          lineCap: LineCap.ROUND,
          lineJoin: LineJoin.ROUND,
        ),
      );
    } catch (e) {
      debugPrint('Failed to add traffic layer: $e');
    }
  }

  /// Removes the traffic layer from [map].
  static Future<void> removeTrafficLayer(MapboxMap map) async {
    try {
      await map.style.removeStyleLayer('mapbox-traffic-layer');
    } catch (_) {}
    try {
      await map.style.removeStyleSource('mapbox-traffic-source');
    } catch (_) {}
  }

  /// Toggles traffic layer visibility on [map].
  static Future<void> setTrafficVisible(MapboxMap map, bool visible) async {
    if (visible) {
      // Try to add if not already present
      await addTrafficLayer(map);
      try {
        await map.style.setStyleLayerProperty(
          'mapbox-traffic-layer',
          'visibility',
          visible ? 'visible' : 'none',
        );
      } catch (_) {}
    } else {
      try {
        await map.style.setStyleLayerProperty(
          'mapbox-traffic-layer',
          'visibility',
          'none',
        );
      } catch (_) {}
    }
  }
}
