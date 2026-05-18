import 'dart:convert';
import 'dart:ui' as ui;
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
  Uint8List? _paraFlagBytes;
  Uint8List? _boardFlagBytes;

  // Stored so _updateStopMarkers can redraw on leg advance
  Journey? _lastJourney;
  TransitData? _lastTransitData;
  double _oLat = 0, _oLon = 0, _dLat = 0, _dLon = 0;

  // Stored features so we can re-colour them when the leg advances
  List<Map<String, dynamic>> _currentFeatures = [];

  /// Duration in seconds for each drawn leg (index matches leg index).
  /// Populated by [drawJourney]; used by commute_page to show ETA.
  List<double> legDurationsSeconds = [];

  // ── Colour palette ─────────────────────────────────────────────────────────
  static const _transitCurrent = Color(0xFF1D6FD8);
  static const _transitUpcoming = Color(0xFF7EB5F0);
  static const _transitDone = Color(0xFFBDBDBD);
  static const _walkCurrent = Color(
    0xFF1D6FD8,
  ); // blue — matches transit for visual continuity
  static const _walkUpcoming = Color(
    0xFF7EB5F0,
  ); // light blue — future walk legs
  static const _walkDone = Color(0xFFBDBDBD); // gray — already-walked segments
  static const List<double> _walkingDash = [2.0, 1.4];
  static const double _trainMetersPerMinute = 667.0;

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

    _paraFlagBytes = await _makeFlagBytes(
      flagColor: const Color(0xFFD32F2F),
      label: 'Para',
    );
    _boardFlagBytes = await _makeFlagBytes(
      flagColor: const Color(0xFF1565C0),
      label: 'Sakay',
    );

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
          lineColor: _walkDone.toARGB32(),
          lineWidth: 5.0,
          lineDasharray: _walkingDash,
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
          lineColor: _transitDone.toARGB32(),
          lineWidth: 4.0,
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
          lineColor: _walkUpcoming.toARGB32(),
          lineWidth: 6.0,
          lineDasharray: _walkingDash,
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
          lineColor: _transitUpcoming.toARGB32(),
          lineWidth: 4.5,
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
          lineColor: _walkCurrent.toARGB32(),
          lineWidth: 7.0,
          lineDasharray: _walkingDash,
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
          lineColor: _transitCurrent.toARGB32(),
          lineWidth: 5.5,
          lineCap: LineCap.ROUND,
          lineJoin: LineJoin.ROUND,
        ),
      );
    } catch (_) {}
  }

  Future<void> _ensureRouteStyle() async {
    final map = mapboxMap;
    if (map == null) return;

    try {
      final source = await map.style.getSource('route-source');
      if (source == null) {
        await map.style.addSource(
          GeoJsonSource(
            id: 'route-source',
            data: json.encode({'type': 'FeatureCollection', 'features': []}),
          ),
        );
      }
    } catch (_) {
      try {
        await map.style.addSource(
          GeoJsonSource(
            id: 'route-source',
            data: json.encode({'type': 'FeatureCollection', 'features': []}),
          ),
        );
      } catch (_) {}
    }

    Future<void> addRouteLayer(LineLayer layer) async {
      try {
        await map.style.addLayer(layer);
      } catch (_) {}
    }

    await addRouteLayer(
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
        lineColor: _walkDone.toARGB32(),
        lineWidth: 4.5,
        lineDasharray: _walkingDash,
        lineCap: LineCap.ROUND,
        lineJoin: LineJoin.ROUND,
      ),
    );
    await addRouteLayer(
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
        lineColor: _transitDone.toARGB32(),
        lineWidth: 4.0,
        lineCap: LineCap.ROUND,
        lineJoin: LineJoin.ROUND,
      ),
    );
    await addRouteLayer(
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
        lineColor: _walkUpcoming.toARGB32(),
        lineWidth: 5.0,
        lineDasharray: _walkingDash,
        lineCap: LineCap.ROUND,
        lineJoin: LineJoin.ROUND,
      ),
    );
    await addRouteLayer(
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
        lineColor: _transitUpcoming.toARGB32(),
        lineWidth: 4.5,
        lineCap: LineCap.ROUND,
        lineJoin: LineJoin.ROUND,
      ),
    );
    await addRouteLayer(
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
        lineColor: _walkCurrent.toARGB32(),
        lineWidth: 5.5,
        lineDasharray: _walkingDash,
        lineCap: LineCap.ROUND,
        lineJoin: LineJoin.ROUND,
      ),
    );
    await addRouteLayer(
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
        lineColor: _transitCurrent.toARGB32(),
        lineWidth: 5.5,
        lineCap: LineCap.ROUND,
        lineJoin: LineJoin.ROUND,
      ),
    );
  }

  /// Draws all legs of [journey] on the map and returns the total estimated
  /// travel duration in seconds. Road and walking legs use Mapbox durations;
  /// train legs use GTFS shape geometry plus a train-speed estimate.
  /// Returns `null` if the map is not yet ready.
  Future<double?> drawJourney(
    Journey journey,
    TransitData data,
    double oLat,
    double oLon,
    double dLat,
    double dLon,
  ) async {
    if (routingService == null || mapboxMap == null) return null;
    await _ensureRouteStyle();
    await clear();

    _lastJourney = journey;
    _lastTransitData = data;
    _oLat = oLat;
    _oLon = oLon;
    _dLat = dLat;
    _dLon = dLon;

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

      // Fetch route geometry and duration for non-train legs.
      List<Position> path;
      double? legDuration;

      if (_isTrainLeg(leg, data)) {
        final segment = data.getShapeSegment(
          leg.routeId!,
          leg.fromStopId,
          leg.toStopId,
        );
        final fallbackDistance = data.distance(s1Lat, s1Lon, s2Lat, s2Lon);
        legDuration = _estimateTrainDurationSeconds(
          leg,
          data,
          fallbackDistance,
        );
        path = segment != null
            ? segment.map((pt) => Position(pt[1], pt[0])).toList()
            : [startPos, endPos];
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
      if (path.length < 2) {
        path = [startPos, endPos];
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
    }

    _currentFeatures = features;
    await _applyLegStatuses(currentLegIndex: 0);
    await _updateStopMarkers(currentLegIndex: 0);

    if (allPoints.isNotEmpty) {
      await _fitPoints(allPoints);
    }

    return totalDurationSec > 0 ? totalDurationSec : null;
  }

  bool _isTrainLeg(Leg leg, TransitData data) {
    if (leg.isWalking || leg.routeId == null) return false;
    final transitType = data.routes[leg.routeId]?.transitType;
    if (transitType != null) return transitType == TransitType.train;
    return leg.routeId!.toUpperCase().startsWith('ROUTE');
  }

  double _estimateTrainDurationSeconds(
    Leg leg,
    TransitData data,
    double fallbackDistanceMeters,
  ) {
    final routeStops = data.stopIndexByRoute[leg.routeId] ?? {};
    final routeDists = data.routeDistances[leg.routeId] ?? [];
    final fromIdx = routeStops[leg.fromStopId] ?? -1;
    final toIdx = routeStops[leg.toStopId] ?? -1;

    var distanceMeters = fallbackDistanceMeters;
    if (fromIdx >= 0 &&
        toIdx >= 0 &&
        fromIdx < routeDists.length &&
        toIdx < routeDists.length) {
      distanceMeters = (routeDists[toIdx] - routeDists[fromIdx]).abs();
    }

    return (distanceMeters / _trainMetersPerMinute) * 60.0;
  }

  /// Call this whenever the commute advances to a new leg.
  /// Updates line colours and swaps flags to the new active leg's stops.
  Future<void> highlightCurrentLeg(int currentLegIndex) async {
    if (_currentFeatures.isEmpty) return;
    await _applyLegStatuses(currentLegIndex: currentLegIndex);
    await _updateStopMarkers(currentLegIndex: currentLegIndex);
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

    var path = await routingService!.fetchRouteWithWaypoints([
      Position(first.lon, first.lat),
      Position(mid.lon, mid.lat),
      Position(last.lon, last.lat),
    ], 'driving');
    if (path.length < 2) {
      path = stops.map((s) => Position(s.lon, s.lat)).toList();
    }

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
        CameraOptions(center: Point(coordinates: points.first), zoom: 14.0),
        MapAnimationOptions(duration: 1000),
      );
    }
  }

  // Updates the GeoJSON source data using setStyleSourceProperty, which is
  // more reliable than getSource().updateGeoJSON() across SDK versions.
  Future<void> _updateSource(List<Map<String, dynamic>> features) async {
    if (mapboxMap == null) return;
    await _ensureRouteStyle();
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
    } catch (_) {
      await _ensureRouteStyle();
      try {
        await mapboxMap!.style.setStyleSourceProperty(
          'route-source',
          'data',
          geojson,
        );
      } catch (_) {}
    }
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

  // ── Flag image generation ──────────────────────────────────────────────────

  static Future<Uint8List> _makeFlagBytes({
    required Color flagColor,
    required String label,
  }) async {
    const double w = 112;
    const double h = 144;
    const double poleX = 12.0;
    const double flagTopY = 8.0;
    const double flagBottomY = 76.0;
    const double flagTipX = 100.0;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, w, h),
    );

    // Pole
    canvas.drawLine(
      Offset(poleX, flagTopY),
      Offset(poleX, h),
      Paint()
        ..color = const Color(0xFF616161)
        ..strokeWidth = 5.0
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );

    // Pennant flag body
    final flagPath = Path()
      ..moveTo(poleX, flagTopY)
      ..lineTo(flagTipX, (flagTopY + flagBottomY) / 2)
      ..lineTo(poleX, flagBottomY)
      ..close();
    canvas.drawPath(
      flagPath,
      Paint()
        ..color = flagColor
        ..style = PaintingStyle.fill,
    );

    // White text label centred in the flag body
    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 20,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    tp.layout(maxWidth: flagTipX - poleX - 16);
    tp.paint(
      canvas,
      Offset(
        poleX + 8,
        (flagTopY + flagBottomY) / 2 - tp.height / 2,
      ),
    );

    final picture = recorder.endRecording();
    final image = await picture.toImage(w.toInt(), h.toInt());
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData!.buffer.asUint8List();
  }

  // ── Stop marker management ─────────────────────────────────────────────────

  /// Redraws all stop markers with flags only on the current leg's action points.
  Future<void> _updateStopMarkers({required int currentLegIndex}) async {
    final journey = _lastJourney;
    final data = _lastTransitData;
    if (journey == null || data == null) return;

    await circleAnnotationManager?.deleteAll();
    await pointAnnotationManager?.deleteAll();

    for (int legIdx = 0; legIdx < journey.legs.length; legIdx++) {
      final leg = journey.legs[legIdx];
      final isCurrentLeg = legIdx == currentLegIndex;
      final nextLeg = legIdx + 1 < journey.legs.length
          ? journey.legs[legIdx + 1]
          : null;

      double s1Lat, s1Lon, s2Lat, s2Lon;
      if (leg.fromStopId == '__ORIGIN__') {
        s1Lat = _oLat;
        s1Lon = _oLon;
      } else {
        final c = _resolveStop(leg.fromStopId, data);
        if (c == null) continue;
        (s1Lat, s1Lon) = c;
      }
      if (leg.toStopId == '__DESTINATION__') {
        s2Lat = _dLat;
        s2Lon = _dLon;
      } else {
        final c = _resolveStop(leg.toStopId, data);
        if (c == null) continue;
        (s2Lat, s2Lon) = c;
      }

      // From-stop: origin marker or plain dot
      await _addMarker(
        s1Lat,
        s1Lon,
        leg.fromStopId == '__ORIGIN__'
            ? Colors.green
            : _dotColor(legIdx, currentLegIndex, leg.isWalking),
        isOrigin: leg.fromStopId == '__ORIGIN__',
      );

      // To-stop: destination marker, flag, or plain dot
      if (leg.toStopId == '__DESTINATION__') {
        await _addMarker(s2Lat, s2Lon, Colors.red, isDestination: true);
      } else if (isCurrentLeg && !leg.isWalking && _paraFlagBytes != null) {
        // Active transit leg → Para flag at alight stop
        await _addFlagMarker(s2Lat, s2Lon, _paraFlagBytes!);
      } else if (isCurrentLeg &&
          leg.isWalking &&
          nextLeg != null &&
          !nextLeg.isWalking &&
          _boardFlagBytes != null) {
        // Active walking leg leading into transit → Sakay flag at board stop
        await _addFlagMarker(s2Lat, s2Lon, _boardFlagBytes!);
      } else {
        await _addMarker(
          s2Lat,
          s2Lon,
          _dotColor(legIdx, currentLegIndex, leg.isWalking),
        );
      }
    }
  }

  (double, double)? _resolveStop(String stopId, TransitData data) {
    final s = data.stops[stopId];
    return s != null ? (s.lat, s.lon) : null;
  }

  Color _dotColor(int legIdx, int currentLegIndex, bool isWalking) {
    if (legIdx < currentLegIndex) {
      return isWalking ? _walkDone : _transitDone;
    }
    if (legIdx == currentLegIndex) {
      return isWalking ? _walkCurrent : _transitCurrent;
    }
    return isWalking ? _walkUpcoming : _transitUpcoming;
  }

  Future<void> _addFlagMarker(double lat, double lon, Uint8List bytes) async {
    await pointAnnotationManager?.create(
      PointAnnotationOptions(
        geometry: Point(coordinates: Position(lon, lat)),
        image: bytes,
        iconSize: 0.5,
        iconAnchor: IconAnchor.BOTTOM,
      ),
    );
  }

  Future<void> clear() async {
    _currentFeatures = [];
    _lastJourney = null;
    _lastTransitData = null;
    await circleAnnotationManager?.deleteAll();
    await pointAnnotationManager?.deleteAll();
    await _updateSource([]);
  }
}
