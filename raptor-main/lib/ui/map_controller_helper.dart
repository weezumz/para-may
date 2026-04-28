import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';
import '../models/models.dart';
import '../engine/transit_data.dart';
import '../services/routing_service.dart';

class MapControllerHelper {
  MapboxMap? mapboxMap;
  CircleAnnotationManager? circleAnnotationManager;
  PointAnnotationManager? pointAnnotationManager;
  RoutingService? routingService;
  Uint8List? originIconBytes;
  Uint8List? destinationIconBytes;

  // Stored features so we can re-colour them when the leg advances
  List<Map<String, dynamic>> _currentFeatures = [];

  /// Mapbox-fetched duration in seconds for each drawn leg (index matches leg index).
  /// Populated by [drawJourney]; used by commute_page to show accurate ETA.
  List<double> legDurationsSeconds = [];

  // ── Colour palette ─────────────────────────────────────────────────────────
  static const _colorCurrent = Color(0xFF1D6FD8); // bright blue — active leg
  static const _colorUpcoming = Color(0xFF7EB5F0); // light blue  — future legs
  static const _colorDone = Color(0xFFBDBDBD); // grey        — completed legs

  Future<void> init(MapboxMap map, String accessToken) async {
    mapboxMap = map;
    circleAnnotationManager = await map.annotations
        .createCircleAnnotationManager();
    pointAnnotationManager = await map.annotations
        .createPointAnnotationManager();
    routingService = RoutingService(accessToken);

    // Load custom marker icon bytes for PointAnnotations
    final ByteData originData = await rootBundle.load(
      'assets/images/origin_marker.png',
    );
    originIconBytes = originData.buffer.asUint8List();

    final ByteData destData = await rootBundle.load(
      'assets/images/destination_marker.png',
    );
    destinationIconBytes = destData.buffer.asUint8List();

    // Add GeoJSON source for route lines.
    // Wrapped in try/catch so a hot-reload or map recreation that already
    // has the source/layers doesn't crash init.
    try {
      await map.style.addSource(
        GeoJsonSource(
          id: 'route-source',
          data: json.encode({'type': 'FeatureCollection', 'features': []}),
        ),
      );
    } catch (_) {}

    // ── Completed / done legs ────────────────────────────────────────────────
    // Dashed grey for walking, solid grey for transit.
    try {
      await map.style.addLayer(
        LineLayer(
          id: 'route-layer-done-walking',
          sourceId: 'route-source',
          filter: [
            'all',
            [
              '==',
              ['get', 'status'],
              'done',
            ],
            [
              '==',
              ['get', 'type'],
              'walking',
            ],
          ],
          lineColor: _colorDone.toARGB32(),
          lineWidth: 3.0,
          lineDasharray: [0.01, 2.0],
          lineCap: LineCap.ROUND,
          lineJoin: LineJoin.ROUND,
        ),
      );
    } catch (_) {}

    try {
      await map.style.addLayer(
        LineLayer(
          id: 'route-layer-done-transit',
          sourceId: 'route-source',
          filter: [
            'all',
            [
              '==',
              ['get', 'status'],
              'done',
            ],
            [
              '==',
              ['get', 'type'],
              'transit',
            ],
          ],
          lineColor: _colorDone.toARGB32(),
          lineWidth: 3.0,
        ),
      );
    } catch (_) {}

    // ── Upcoming (future) legs ───────────────────────────────────────────────
    try {
      await map.style.addLayer(
        LineLayer(
          id: 'route-layer-upcoming-walking',
          sourceId: 'route-source',
          filter: [
            'all',
            [
              '==',
              ['get', 'status'],
              'upcoming',
            ],
            [
              '==',
              ['get', 'type'],
              'walking',
            ],
          ],
          lineColor: _colorUpcoming.toARGB32(),
          lineWidth: 3.5,
          lineDasharray: [0.01, 2.0],
          lineCap: LineCap.ROUND,
          lineJoin: LineJoin.ROUND,
        ),
      );
    } catch (_) {}

    try {
      await map.style.addLayer(
        LineLayer(
          id: 'route-layer-upcoming-transit',
          sourceId: 'route-source',
          filter: [
            'all',
            [
              '==',
              ['get', 'status'],
              'upcoming',
            ],
            [
              '==',
              ['get', 'type'],
              'transit',
            ],
          ],
          lineColor: _colorUpcoming.toARGB32(),
          lineWidth: 3.5,
        ),
      );
    } catch (_) {}

    // ── Current (active) leg — drawn on top, thickest + brightest ────────────
    try {
      await map.style.addLayer(
        LineLayer(
          id: 'route-layer-current-walking',
          sourceId: 'route-source',
          filter: [
            'all',
            [
              '==',
              ['get', 'status'],
              'current',
            ],
            [
              '==',
              ['get', 'type'],
              'walking',
            ],
          ],
          lineColor: _colorCurrent.toARGB32(),
          lineWidth: 5.5,
          lineDasharray: [0.01, 2.0],
          lineCap: LineCap.ROUND,
          lineJoin: LineJoin.ROUND,
        ),
      );
    } catch (_) {}

    try {
      await map.style.addLayer(
        LineLayer(
          id: 'route-layer-current-transit',
          sourceId: 'route-source',
          filter: [
            'all',
            [
              '==',
              ['get', 'status'],
              'current',
            ],
            [
              '==',
              ['get', 'type'],
              'transit',
            ],
          ],
          lineColor: _colorCurrent.toARGB32(),
          lineWidth: 5.5,
          lineCap: LineCap.ROUND,
          lineJoin: LineJoin.ROUND,
        ),
      );
    } catch (_) {}
  }

  /// Draws all legs of [journey] on the map and returns the total Mapbox
  /// travel duration in seconds (sum of all leg durations from the
  /// Directions API, so it reflects real road distances and live traffic).
  /// Returns `null` if the map is not yet ready.
  Future<double?> drawJourney(
    Journey journey,
    TransitData data,
    double oLat,
    double oLon,
    double dLat,
    double dLon,
  ) async {
    await clear();
    if (routingService == null || mapboxMap == null) return null;

    final stops = data.stops;
    final allPoints = <Position>[];
    final features = <Map<String, dynamic>>[];
    legDurationsSeconds = [];
    double totalDurationSec = 0;

    for (int legIdx = 0; legIdx < journey.legs.length; legIdx++) {
      final leg = journey.legs[legIdx];
      double s1Lat, s1Lon, s2Lat, s2Lon;

      if (leg.fromStopId == '__ORIGIN__') {
        s1Lat = oLat;
        s1Lon = oLon;
      } else {
        final s1 = stops[leg.fromStopId];
        if (s1 == null) continue;
        s1Lat = s1.lat;
        s1Lon = s1.lon;
      }

      if (leg.toStopId == '__DESTINATION__') {
        s2Lat = dLat;
        s2Lon = dLon;
      } else {
        final s2 = stops[leg.toStopId];
        if (s2 == null) continue;
        s2Lat = s2.lat;
        s2Lon = s2.lon;
      }

      final startPos = Position(s1Lon, s1Lat);
      final endPos = Position(s2Lon, s2Lat);

      // Fetch route — use new fetchRouteResult to capture Mapbox duration
      List<Position> path;
      double? legDuration;

      if (!leg.isWalking &&
          leg.routeId != null &&
          leg.routeId!.startsWith('ROUTE')) {
        // GTFS-shaped LRT/MRT legs: use shape for drawing but still get
        // driving duration for ETA (shapes don't carry timing info)
        final segment = data.getShapeSegment(
          leg.routeId!,
          leg.fromStopId,
          leg.toStopId,
        );
        final result = await routingService!.fetchRouteResult(
          startPos,
          endPos,
          'driving-traffic',
        );
        legDuration = result.durationSeconds;
        path = segment != null
            ? segment.map((pt) => Position(pt[1], pt[0])).toList()
            : result.coordinates;
      } else {
        final profile = leg.isWalking ? 'walking' : 'driving-traffic';
        final result = await routingService!.fetchRouteResult(
          startPos,
          endPos,
          profile,
        );
        path = result.coordinates;
        legDuration = result.durationSeconds;
      }

      legDurationsSeconds.add(legDuration ?? 0);
      totalDurationSec += legDuration ?? 0;
      allPoints.addAll(path);

      features.add({
        'type': 'Feature',
        'properties': {
          'type': leg.isWalking ? 'walking' : 'transit',
          'status': 'upcoming',
          'legIndex': legIdx,
        },
        'geometry': {
          'type': 'LineString',
          'coordinates': path.map((p) => [p.lng, p.lat]).toList(),
        },
      });

      await _addMarker(
        s1Lat,
        s1Lon,
        leg.fromStopId == '__ORIGIN__'
            ? Colors.green
            : (leg.isWalking ? Colors.grey : const Color(0xFF1D6FD8)),
        isDestination: leg.fromStopId == '__DESTINATION__',
        isOrigin: leg.fromStopId == '__ORIGIN__',
      );
      await _addMarker(
        s2Lat,
        s2Lon,
        leg.toStopId == '__DESTINATION__'
            ? Colors.red
            : (leg.isWalking ? Colors.grey : const Color(0xFF1D6FD8)),
        isDestination: leg.toStopId == '__DESTINATION__',
        isOrigin: leg.toStopId == '__ORIGIN__',
      );
    }

    _currentFeatures = features;
    // Highlight the first leg immediately
    await _applyLegStatuses(currentLegIndex: 0);

    if (allPoints.isNotEmpty) {
      await _fitPoints(allPoints);
    }

    return totalDurationSec > 0 ? totalDurationSec : null;
  }

  /// Call this whenever the commute advances to a new leg.
  /// Updates the GeoJSON `status` field so the map re-colours instantly.
  Future<void> highlightCurrentLeg(int currentLegIndex) async {
    if (_currentFeatures.isEmpty) return;
    await _applyLegStatuses(currentLegIndex: currentLegIndex);
  }

  Future<void> _applyLegStatuses({required int currentLegIndex}) async {
    for (final feature in _currentFeatures) {
      final props = feature['properties'] as Map<String, dynamic>;
      final legIndex = props['legIndex'] as int? ?? 0;
      if (legIndex < currentLegIndex) {
        props['status'] = 'done';
      } else if (legIndex == currentLegIndex) {
        props['status'] = 'current';
      } else {
        props['status'] = 'upcoming';
      }
    }
    await _updateSource(_currentFeatures);
  }

  Future<void> drawRouteStops(List<Stop> stops) async {
    await clear();
    if (routingService == null || mapboxMap == null || stops.isEmpty) return;

    for (int i = 0; i < stops.length; i++) {
      final s = stops[i];
      Color color;
      if (i == 0) {
        color = Colors.green;
      } else if (i == stops.length - 1) {
        color = Colors.red;
      } else {
        color = const Color(0xFF1D6FD8);
      }
      await _addMarker(
        s.lat,
        s.lon,
        color,
        isDestination: i == stops.length - 1,
        isOrigin: i == 0,
      );
    }

    final first = stops.first;
    final mid = stops[stops.length ~/ 2];
    final last = stops.last;

    final path = await routingService!.fetchRouteWithWaypoints(
      [
        Position(first.lon, first.lat),
        Position(mid.lon, mid.lat),
        Position(last.lon, last.lat),
      ],
      'driving',
    );

    await _updateSource([
      {
        'type': 'Feature',
        'properties': {'type': 'transit', 'status': 'current', 'legIndex': 0},
        'geometry': {
          'type': 'LineString',
          'coordinates': path.map((p) => [p.lng, p.lat]).toList(),
        },
      },
    ]);

    await _fitPoints(stops.map((s) => Position(s.lon, s.lat)).toList());
  }

  Future<void> drawSelectionMarkers(
    double? oLat,
    double? oLon,
    double? dLat,
    double? dLon,
  ) async {
    final points = <Position>[];
    if (oLat != null && oLon != null) {
      await _addMarker(oLat, oLon, Colors.green, isOrigin: true);
      points.add(Position(oLon, oLat));
    }
    if (dLat != null && dLon != null) {
      await _addMarker(dLat, dLon, Colors.red, isDestination: true);
      points.add(Position(dLon, dLat));
    }

    if (points.length >= 2) {
      await _fitPoints(points);
    } else if (points.length == 1) {
      await mapboxMap?.flyTo(
        CameraOptions(
          center: Point(coordinates: points.first),
          zoom: 14.0,
        ),
        MapAnimationOptions(duration: 1000),
      );
    }
  }

  // Updates the GeoJSON source data using setStyleSourceProperty, which is
  // more reliable than getSource().updateGeoJSON() across SDK versions.
  Future<void> _updateSource(List<Map<String, dynamic>> features) async {
    if (mapboxMap == null) return;
    final geojson = json.encode({
      'type': 'FeatureCollection',
      'features': features,
    });
    try {
      await mapboxMap!.style.setStyleSourceProperty(
        'route-source',
        'data',
        geojson,
      );
    } catch (_) {}
  }

  Future<void> _fitPoints(List<Position> points) async {
    await _fitPointsWithPadding(points, bottomPadding: 350);
  }

  Future<void> focusLeg(Position start, Position end) async {
    await _fitPointsWithPadding([start, end], bottomPadding: 220);
  }

  Future<void> _fitPointsWithPadding(
    List<Position> points, {
    required double bottomPadding,
  }) async {
    if (mapboxMap == null || points.isEmpty) return;

    final lngs = points.map((p) => p.lng).toList()..sort();
    final lats = points.map((p) => p.lat).toList()..sort();

    final camera = await mapboxMap!.cameraForCoordinateBounds(
      CoordinateBounds(
        southwest: Point(coordinates: Position(lngs.first, lats.first)),
        northeast: Point(coordinates: Position(lngs.last, lats.last)),
        infiniteBounds: false,
      ),
      MbxEdgeInsets(top: 80, left: 50, bottom: bottomPadding, right: 50),
      null,
      null,
      null,
      null,
    );

    await mapboxMap?.flyTo(camera, MapAnimationOptions(duration: 1200));
  }

  Future<void> _addMarker(
    double lat,
    double lon,
    Color color, {
    bool isDestination = false,
    bool isOrigin = false,
  }) async {
    if (isDestination && destinationIconBytes != null) {
      await pointAnnotationManager?.create(
        PointAnnotationOptions(
          geometry: Point(coordinates: Position(lon, lat)),
          image: destinationIconBytes,
          iconSize: 0.2,
          iconAnchor: IconAnchor.BOTTOM,
        ),
      );
    } else if (isOrigin && originIconBytes != null) {
      await pointAnnotationManager?.create(
        PointAnnotationOptions(
          geometry: Point(coordinates: Position(lon, lat)),
          image: originIconBytes,
          iconSize: 0.2,
          iconAnchor: IconAnchor.BOTTOM,
        ),
      );
    } else {
      await circleAnnotationManager?.create(
        CircleAnnotationOptions(
          geometry: Point(coordinates: Position(lon, lat)),
          circleRadius: 5.0,
          circleColor: Colors.white.toARGB32(),
          circleStrokeWidth: 2.0,
          circleStrokeColor: color.toARGB32(),
        ),
      );
    }
  }

  Future<void> clear() async {
    _currentFeatures = [];
    await circleAnnotationManager?.deleteAll();
    await pointAnnotationManager?.deleteAll();
    await _updateSource([]);
  }
}
