import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';
import '../models/models.dart';
import '../ui/shared_map_widget.dart';
import '../ui/para_colors.dart';
import 'package:raptor/main.dart' show mapboxAccessToken;
import 'reports_page.dart';

class RouteMapScreen extends StatefulWidget {
  final PuvRoute route;
  final List<Stop> stops;
  final List<List<double>>? shapePoints;
  final List<Trip> trips;
  final Map<String, List<StopTime>> sortedStopTimesByTrip;
  final Map<String, Stop> stopsMap;

  const RouteMapScreen({
    super.key,
    required this.route,
    required this.stops,
    this.shapePoints,
    required this.trips,
    required this.sortedStopTimesByTrip,
    required this.stopsMap,
  });

  @override
  State<RouteMapScreen> createState() => _RouteMapScreenState();
}

class _RouteMapScreenState extends State<RouteMapScreen> {
  MapboxMap? _mapboxMap;
  double? _routeDistanceKm;

  Widget _vehicleIcon(TransitType type, double size) {
    if (type == TransitType.tricycle) {
      return Image.asset(
        type.assetPath,
        width: size,
        height: size,
        fit: BoxFit.contain,
      );
    }
    final icon = switch (type) {
      TransitType.train => Icons.train,
      TransitType.jeepney => Icons.airport_shuttle,
      TransitType.bus => Icons.directions_bus,
      TransitType.tricycle => Icons.directions_transit,
    };
    return Icon(icon, color: _vehicleColor(type), size: size);
  }

  Color _vehicleColor(TransitType type) {
    switch (type) {
      case TransitType.train:
        return ParaColors.primary;
      case TransitType.jeepney:
        return ParaColors.gold;
      case TransitType.bus:
        return ParaColors.red;
      case TransitType.tricycle:
        return ParaColors.green;
    }
  }

  /// Sum the length of a polyline from GeoJSON coordinates [[lon, lat], ...]
  double _polylineDistanceKm(List<dynamic> coords) {
    double total = 0;
    for (int i = 0; i < coords.length - 1; i++) {
      final a = coords[i] as List;
      final b = coords[i + 1] as List;
      final lon1 = (a[0] as num).toDouble();
      final lat1 = (a[1] as num).toDouble();
      final lon2 = (b[0] as num).toDouble();
      final lat2 = (b[1] as num).toDouble();

      const latScale = 111132.0;
      const lonScale = 111132.0 * 0.9677; // cos(14.6°N)
      final dy = (lat2 - lat1) * latScale;
      final dx = (lon2 - lon1) * lonScale;
      total += sqrt(dx * dx + dy * dy);
    }
    return total / 1000.0;
  }

  Future<void> _drawStops() async {
    if (_mapboxMap == null || widget.stops.isEmpty) return;

    final stops = widget.stops;

    final geoJson = jsonEncode({
      'type': 'FeatureCollection',
      'features': stops
          .asMap()
          .entries
          .map(
            (e) => {
              'type': 'Feature',
              'geometry': {
                'type': 'Point',
                'coordinates': [e.value.lon, e.value.lat],
              },
              'properties': {
                'name': e.value.name,
                'sequence': e.key + 1,
              },
            },
          )
          .toList(),
    });

    await _mapboxMap!.style.addSource(
      GeoJsonSource(id: 'stops-source', data: geoJson),
    );

    await _mapboxMap!.style.addLayer(
      CircleLayer(
        id: 'stops-layer-bg',
        sourceId: 'stops-source',
        circleRadius: 8.0,
        circleColor: ParaColors.primary.toARGB32(),
        circleStrokeWidth: 1.5,
        circleStrokeColor: 0xFF9EC4F4,
      ),
    );

    await _mapboxMap!.style.addLayer(
      CircleLayer(
        id: 'stops-layer',
        sourceId: 'stops-source',
        circleRadius: 5.0,
        circleColor: 0xFFFFFFFF,
      ),
    );

    final lats = stops.map((s) => s.lat);
    final lons = stops.map((s) => s.lon);

    await _mapboxMap!.flyTo(
      CameraOptions(
        center: Point(
          coordinates: Position(
            lons.reduce((a, b) => a + b) / lons.length,
            lats.reduce((a, b) => a + b) / lats.length,
          ),
        ),
        zoom: 13.0,
        padding: MbxEdgeInsets(top: 48, left: 48, bottom: 200, right: 48),
      ),
      MapAnimationOptions(duration: 800),
    );
  }

  Future<void> _drawRoute() async {
    if (_mapboxMap == null || widget.stops.isEmpty) return;
    try {
      final stops = widget.stops;
      final first = stops.first;
      final middle = stops[stops.length ~/ 2];
      final last = stops.last;

      final url = Uri.parse(
        'https://api.mapbox.com/directions/v5/mapbox/driving'
        '/${first.lon},${first.lat}'
        ';${middle.lon},${middle.lat}'
        ';${last.lon},${last.lat}'
        '?geometries=geojson'
        '&overview=full'
        '&access_token=$mapboxAccessToken',
      );

      final response = await http.get(url);
      if (response.statusCode != 200) return;

      final data = jsonDecode(response.body);
      final routes = data['routes'] as List<dynamic>;
      if (routes.isEmpty) return;

      final coordinates = routes[0]['geometry']['coordinates'] as List<dynamic>;

      // Compute and store route distance
      setState(() => _routeDistanceKm = _polylineDistanceKm(coordinates));

      final geoJson = jsonEncode({
        'type': 'FeatureCollection',
        'features': [
          {
            'type': 'Feature',
            'geometry': {
              'type': 'LineString',
              'coordinates': coordinates,
            },
            'properties': {},
          },
        ],
      });

      await _mapboxMap!.style.addSource(
        GeoJsonSource(id: 'route-source', data: geoJson),
      );

      await _mapboxMap!.style.addLayer(
        LineLayer(
          id: 'route-layer',
          sourceId: 'route-source',
          lineColor: ParaColors.primary.toARGB32(),
          lineWidth: 4.0,
          lineCap: LineCap.ROUND,
          lineJoin: LineJoin.ROUND,
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not draw route. Check your connection.'),
          ),
        );
      }
    }
  }

  Future<void> _drawShapes() async {
    if (_mapboxMap == null || widget.shapePoints == null) return;

    // shapePoints are [lat, lon] — convert to GeoJSON [lon, lat]
    final coordinates = widget.shapePoints!
        .map((pt) => [pt[1], pt[0]])
        .toList();

    // Compute and store route distance from shape polyline
    setState(() => _routeDistanceKm = _polylineDistanceKm(coordinates));

    final geoJson = jsonEncode({
      'type': 'FeatureCollection',
      'features': [
        {
          'type': 'Feature',
          'geometry': {
            'type': 'LineString',
            'coordinates': coordinates,
          },
          'properties': {},
        },
      ],
    });

    await _mapboxMap!.style.addSource(
      GeoJsonSource(id: 'route-source', data: geoJson),
    );

    await _mapboxMap!.style.addLayer(
      LineLayer(
        id: 'route-layer',
        sourceId: 'route-source',
        lineColor: ParaColors.primary.toARGB32(),
        lineWidth: 4.0,
        lineCap: LineCap.ROUND,
        lineJoin: LineJoin.ROUND,
      ),
    );
  }

  Future<void> _onMapTap(MapContentGestureContext context) async {
    if (_mapboxMap == null) return;

    final features = await _mapboxMap!.queryRenderedFeatures(
      RenderedQueryGeometry.fromScreenCoordinate(context.touchPosition),
      RenderedQueryOptions(layerIds: ['stops-layer', 'stops-layer-bg']),
    );

    if (features.isEmpty) return;

    final props = features.first?.queriedFeature.feature['properties'];
    if (props == null) return;

    final propsMap = Map<String, dynamic>.from(props as Map);
    final stopName = propsMap['name']?.toString() ?? 'Unknown Stop';
    final sequence = propsMap['sequence']?.toString() ?? '';

    if (!mounted) return;

    showModalBottomSheet(
      constraints: const BoxConstraints(maxWidth: double.infinity),
      context: this.context,
      builder: (_) => Padding(
        padding: const EdgeInsets.all(24.0),
        child: Row(
          children: [
            _vehicleIcon(widget.route.transitType, 32),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    stopName,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (sequence.isNotEmpty)
                    Text(
                      'Stop #$sequence',
                      style: const TextStyle(color: ParaColors.textSecondary),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openReportPage(BuildContext context) {
    final routeName =
        widget.route.longName ?? widget.route.shortName ?? widget.route.id;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ReportsPage(prefilledRoute: routeName),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          widget.route.longName ?? widget.route.shortName ?? widget.route.id,
          style: const TextStyle(color: Colors.white),
        ),
        backgroundColor: ParaColors.primary,
        foregroundColor: Colors.white,
      ),
      body: Stack(
        children: [
          SharedMapWidget(
            showTraffic: true,
            onMapCreated: (map) async {
              _mapboxMap = map;
              await _drawStops();
              if (widget.shapePoints != null) {
                await _drawShapes();
              } else {
                await _drawRoute();
              }
            },
            onTapListener: _onMapTap,
          ),
          DraggableScrollableSheet(
            initialChildSize: 0.25,
            minChildSize: 0.1,
            maxChildSize: 0.6,
            builder: (context, scrollController) {
              return Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(16),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.12),
                      blurRadius: 8,
                      offset: const Offset(0, -2),
                    ),
                  ],
                ),
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: [
                    const Center(child: Icon(Icons.drag_handle)),
                    const SizedBox(height: 8),
                    // Transit type + route name + distance
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        _vehicleIcon(widget.route.transitType, 40),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.route.longName ??
                                    widget.route.shortName ??
                                    widget.route.id,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: ParaColors.textPrimary,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                _routeDistanceKm != null
                                    ? '${widget.route.vehicleLabel} · ${_routeDistanceKm!.toStringAsFixed(1)} km'
                                    : widget.route.vehicleLabel,
                                style: const TextStyle(
                                  fontSize: 15,
                                  color: ParaColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        const Text(
                          'Trips',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        GestureDetector(
                          onTap: () => _openReportPage(context),
                          child: const Text(
                            'Report a problem',
                            style: TextStyle(
                              fontSize: 13,
                              color: ParaColors.red,
                              decoration: TextDecoration.underline,
                              decorationColor: ParaColors.red,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ...widget.trips.indexed.map((entry) {
                      final (index, trip) = entry;
                      final stopTimes =
                          widget.sortedStopTimesByTrip[trip.id] ?? [];
                      if (stopTimes.isEmpty) return const SizedBox.shrink();

                      final firstStop = widget.stopsMap[stopTimes.first.stopId];
                      final lastStop = widget.stopsMap[stopTimes.last.stopId];

                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: const BorderSide(color: ParaColors.border),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Trip ${index + 1}',
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  const Icon(
                                    Icons.circle_outlined,
                                    size: 16,
                                    color: ParaColors.green,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      firstStop?.name ?? stopTimes.first.stopId,
                                      style: const TextStyle(fontSize: 15),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                              Padding(
                                padding: const EdgeInsets.only(
                                  left: 7,
                                  top: 2,
                                  bottom: 2,
                                ),
                                child: Column(
                                  children: List.generate(
                                    3,
                                    (_) => Container(
                                      width: 2,
                                      height: 4,
                                      margin: const EdgeInsets.symmetric(
                                        vertical: 1,
                                      ),
                                      color: ParaColors.textTertiary,
                                    ),
                                  ),
                                ),
                              ),
                              Row(
                                children: [
                                  const Icon(
                                    Icons.location_on,
                                    size: 16,
                                    color: ParaColors.red,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      lastStop?.name ?? stopTimes.last.stopId,
                                      style: const TextStyle(fontSize: 15),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  Text(
                                    '${stopTimes.length} stops',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: ParaColors.textTertiary,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
