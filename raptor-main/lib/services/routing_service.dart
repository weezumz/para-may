import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';
import '../models/nav_step.dart';

/// Result of a single Mapbox Directions fetch — road-snapped coordinates
/// plus the real-world travel duration in seconds (with live traffic).
class RouteResult {
  final List<Position> coordinates;

  /// Travel time in seconds from Mapbox (traffic-aware).
  /// `null` if the request failed and coordinates are a straight-line fallback.
  final double? durationSeconds;

  /// Turn-by-turn steps (populated only when [withSteps] is true).
  final List<NavStep> steps;

  const RouteResult({
    required this.coordinates,
    this.durationSeconds,
    this.steps = const [],
  });
}

class RoutingService {
  final String accessToken;

  RoutingService(this.accessToken);

  Future<RouteResult?> _request(String url, {bool withSteps = false}) async {
    try {
      final fullUrl = withSteps ? '$url&steps=true' : url;
      final response = await http.get(Uri.parse(fullUrl));
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final routes = data['routes'] as List;
        if (routes.isNotEmpty) {
          final route = routes[0];
          final coordinates = (route['geometry']['coordinates'] as List)
              .map((c) => Position(c[0] as num, c[1] as num))
              .toList();
          final duration = (route['duration'] as num?)?.toDouble();

          // Parse steps if requested
          List<NavStep> steps = const [];
          if (withSteps) {
            final legs = route['legs'] as List?;
            if (legs != null && legs.isNotEmpty) {
              final rawSteps = legs[0]['steps'] as List? ?? [];
              steps = rawSteps.map((s) {
                final maneuver = s['maneuver'] as Map<String, dynamic>? ?? {};
                final loc = maneuver['location'] as List?;
                final type = maneuver['type'] as String? ?? 'continue';
                final modifier = maneuver['modifier'] as String?;
                return NavStep(
                  instruction: maneuver['instruction'] as String? ?? 'Continue',
                  maneuverType: modifier == null ? type : '$type $modifier',
                  distanceMeters: (s['distance'] as num?)?.toDouble() ?? 0,
                  durationSeconds: (s['duration'] as num?)?.toDouble() ?? 0,
                  bearingDegrees:
                      (maneuver['bearing_after'] as num?)?.toDouble() ?? 0,
                  lat: loc != null ? (loc[1] as num).toDouble() : 0,
                  lon: loc != null ? (loc[0] as num).toDouble() : 0,
                );
              }).toList();
            }
          }
          return RouteResult(
            coordinates: coordinates,
            durationSeconds: duration,
            steps: steps,
          );
        }
      }
    } catch (e) {
      debugPrint('Error fetching route from Mapbox: $e');
    }
    return null;
  }

  String _directionsUrl(String profile, String coords) =>
      'https://api.mapbox.com/directions/v5/mapbox/$profile/$coords'
      '?geometries=geojson&access_token=$accessToken';

  Future<RouteResult?> _requestDirections(
    String profile,
    String coords, {
    bool withSteps = false,
  }) async {
    final result = await _request(
      _directionsUrl(profile, coords),
      withSteps: withSteps,
    );
    if (result != null || profile != 'driving-traffic') return result;

    // Keep routing usable if the token/plan cannot access traffic-aware
    // directions. The caller still receives road-snapped coordinates.
    return _request(_directionsUrl('driving', coords), withSteps: withSteps);
  }

  /// Fetches a route through [waypoints] using [profile] (e.g. 'driving', 'walking').
  /// Returns a [RouteResult] with real road coordinates and Mapbox duration.
  Future<RouteResult> fetchRouteWithWaypointsResult(
    List<Position> waypoints,
    String profile, {
    bool withSteps = false,
  }) async {
    final coords = waypoints.map((p) => '${p.lng},${p.lat}').join(';');
    return await _requestDirections(profile, coords, withSteps: withSteps) ??
        RouteResult(coordinates: [waypoints.first, waypoints.last]);
  }

  /// Fetches a point-to-point route. Returns [RouteResult] with duration.
  /// Set [withSteps] to true to also get turn-by-turn [NavStep] instructions.
  Future<RouteResult> fetchRouteResult(
    Position start,
    Position end,
    String profile, {
    bool withSteps = false,
  }) async {
    final coords = '${start.lng},${start.lat};${end.lng},${end.lat}';
    return await _requestDirections(profile, coords, withSteps: withSteps) ??
        RouteResult(coordinates: [start, end]);
  }

  // ── Legacy helpers (kept for callers that only need coordinates) ─────────

  Future<List<Position>> fetchRouteWithWaypoints(
    List<Position> waypoints,
    String profile,
  ) async {
    final result = await fetchRouteWithWaypointsResult(waypoints, profile);
    return result.coordinates;
  }

  Future<List<Position>> fetchRoute(
    Position start,
    Position end,
    String profile,
  ) async {
    final result = await fetchRouteResult(start, end, profile);
    return result.coordinates;
  }
}
