import 'dart:math';

import '../models/models.dart';

class TransitData {
  final Map<String, Stop> stops;
  final Map<String, PuvRoute> routes;
  final List<Trip> trips;
  final List<StopTime> stopTimes;
  final Map<String, List<List<double>>> shapes;

  late final Map<String, List<String>> routesByStop;
  late final Map<String, List<String>> stopsByRoute;
  late final Map<String, Map<String, int>> stopIndexByRoute;
  late final Map<String, List<Trip>> tripsByRoute;
  late final Map<String, List<Transfer>> transfers;
  late final Map<String, List<double>> routeDistances;
  late final Map<String, Map<String, List<StopTime>>> stopTimesByTripStop;
  late final Map<String, List<String>> shapesByRoute;
  late final Map<String, String> baseRouteIdByVariant;

  final Map<String, List<Stop>> _grid = {};

  static const double _gridSize = 0.005;
  static const int _maxPatternsPerRoute = 4;

  TransitData({
    required this.stops,
    required Map<String, PuvRoute> routes,
    required this.trips,
    required this.stopTimes,
    this.shapes = const {},
  }) : routes = Map<String, PuvRoute>.of(routes) {
    _initialize();
  }

  void _initialize() {
    final stopTimesByTrip = <String, List<StopTime>>{};
    for (final st in stopTimes) {
      stopTimesByTrip.putIfAbsent(st.tripId, () => []).add(st);
    }
    for (final times in stopTimesByTrip.values) {
      times.sort((a, b) => a.stopSequence.compareTo(b.stopSequence));
    }

    final patternsByRoute = <String, Map<String, _RoutePattern>>{};
    for (final trip in trips) {
      final times = stopTimesByTrip[trip.id];
      if (times == null || times.length < 2) continue;

      final stopIds = <String>[];
      for (final time in times) {
        if (stopIds.isEmpty || stopIds.last != time.stopId) {
          stopIds.add(time.stopId);
        }
      }
      if (stopIds.length < 2) continue;

      final signature = stopIds.join('\u001f');
      final pattern = patternsByRoute
          .putIfAbsent(trip.routeId, () => {})
          .putIfAbsent(signature, () => _RoutePattern(stopIds));
      pattern.trips.add(trip);
      if (trip.shapeId != null) pattern.shapeIds.add(trip.shapeId!);
    }

    final tempStopsByRoute = <String, List<String>>{};
    final tempTripsByRoute = <String, List<Trip>>{};
    final tempShapesByRoute = <String, Set<String>>{};
    final tempBaseRouteByVariant = <String, String>{};
    final routeIds = patternsByRoute.keys.toList()..sort();

    for (final routeId in routeIds) {
      final selected = _selectRoutePatterns(patternsByRoute[routeId]!.values);
      for (var i = 0; i < selected.length; i++) {
        final pattern = selected[i];
        final variantId = _variantRouteId(routeId, i);

        tempStopsByRoute[variantId] = pattern.stopIds;
        tempTripsByRoute[variantId] = pattern.trips;
        tempShapesByRoute[variantId] = pattern.shapeIds;
        tempBaseRouteByVariant[variantId] = routeId;

        if (variantId != routeId) {
          final baseRoute = routes[routeId];
          if (baseRoute != null) {
            routes[variantId] = _copyRouteWithId(baseRoute, variantId);
          }
        }
      }
    }

    stopsByRoute = tempStopsByRoute;
    tripsByRoute = tempTripsByRoute;
    shapesByRoute = tempShapesByRoute.map((k, v) => MapEntry(k, v.toList()));
    baseRouteIdByVariant = tempBaseRouteByVariant;

    stopIndexByRoute = stopsByRoute.map((routeId, routeStops) {
      return MapEntry(routeId, {
        for (var i = 0; i < routeStops.length; i++) routeStops[i]: i,
      });
    });

    final tempRoutesByStop = <String, Set<String>>{};
    for (final entry in stopsByRoute.entries) {
      for (final stopId in entry.value) {
        tempRoutesByStop.putIfAbsent(stopId, () => {}).add(entry.key);
      }
    }
    routesByStop = tempRoutesByStop.map((k, v) => MapEntry(k, v.toList()));

    routeDistances = stopsByRoute.map((routeId, routeStops) {
      double cumulativeDist = 0;
      final distances = <double>[0];
      for (var i = 1; i < routeStops.length; i++) {
        final s1 = stops[routeStops[i - 1]];
        final s2 = stops[routeStops[i]];
        if (s1 != null && s2 != null) {
          cumulativeDist += distance(s1.lat, s1.lon, s2.lat, s2.lon);
        }
        distances.add(cumulativeDist);
      }
      return MapEntry(routeId, distances);
    });

    final tempStopTimes = <String, Map<String, List<StopTime>>>{};
    for (final st in stopTimes) {
      tempStopTimes
          .putIfAbsent(st.tripId, () => {})
          .putIfAbsent(st.stopId, () => [])
          .add(st);
    }
    stopTimesByTripStop = tempStopTimes;

    _calculateTransfers();
  }

  String baseRouteId(String routeId) {
    return baseRouteIdByVariant[routeId] ?? routeId;
  }

  List<_RoutePattern> _selectRoutePatterns(Iterable<_RoutePattern> patterns) {
    final ordered = patterns.toList()
      ..sort((a, b) {
        final lengthCompare = b.stopIds.length.compareTo(a.stopIds.length);
        if (lengthCompare != 0) return lengthCompare;
        return a.signature.compareTo(b.signature);
      });

    final selected = <_RoutePattern>[];
    for (final pattern in ordered) {
      final covered = selected.any(
        (chosen) => _isSubsequence(pattern.stopIds, chosen.stopIds),
      );
      if (!covered) selected.add(pattern);
      if (selected.length >= _maxPatternsPerRoute) break;
    }
    return selected;
  }

  bool _isSubsequence(List<String> shorter, List<String> longer) {
    if (shorter.length > longer.length) return false;
    var pos = 0;
    for (final stopId in longer) {
      if (stopId == shorter[pos]) {
        pos++;
        if (pos == shorter.length) return true;
      }
    }
    return false;
  }

  String _variantRouteId(String routeId, int index) {
    return index == 0 ? routeId : '${routeId}__pattern_${index + 1}';
  }

  PuvRoute _copyRouteWithId(PuvRoute route, String id) {
    return PuvRoute(
      id: id,
      shortName: route.shortName,
      longName: route.longName,
      routeType: route.routeType,
      baseFare: route.baseFare,
      farePerKm: route.farePerKm,
      minKm: route.minKm,
    );
  }

  void _calculateTransfers() {
    const maxDist = 750.0;
    final stopList = stops.values.toList();

    for (final stop in stopList) {
      final key =
          '${(stop.lat / _gridSize).floor()},${(stop.lon / _gridSize).floor()}';
      _grid.putIfAbsent(key, () => []).add(stop);
    }

    final tempTransfers = <String, List<Transfer>>{};
    for (final stop in stopList) {
      final filtered = findNearbyStops(
        stop.lat,
        stop.lon,
        maxDist,
      ).where((t) => t.toStopId != stop.id).toList();
      if (filtered.isNotEmpty) tempTransfers[stop.id] = filtered;
    }
    transfers = tempTransfers;
  }

  double distance(double lat1, double lon1, double lat2, double lon2) {
    const double latScale = 111132.0;
    const double lonScale = 111132.0 * 0.9677;

    final dy = (lat2 - lat1) * latScale;
    final dx = (lon2 - lon1) * lonScale;
    return sqrt(dx * dx + dy * dy);
  }

  List<Transfer> findNearbyStops(
    double lat,
    double lon,
    double maxDistanceMeters,
  ) {
    final gx = (lat / _gridSize).floor();
    final gy = (lon / _gridSize).floor();
    final nearby = <Transfer>[];
    final cellRadius = max(
      1,
      (maxDistanceMeters / (_gridSize * 111132.0)).ceil(),
    );

    for (var dx = -cellRadius; dx <= cellRadius; dx++) {
      for (var dy = -cellRadius; dy <= cellRadius; dy++) {
        final neighborStops = _grid['${gx + dx},${gy + dy}'];
        if (neighborStops == null) continue;

        for (final neighbor in neighborStops) {
          final d = distance(lat, lon, neighbor.lat, neighbor.lon);
          if (d <= maxDistanceMeters) {
            nearby.add(Transfer(toStopId: neighbor.id, distance: d));
          }
        }
      }
    }
    return nearby;
  }

  List<List<double>>? getShapeSegment(
    String routeId,
    String fromStopId,
    String toStopId,
  ) {
    final shapeIds = shapesByRoute[routeId];
    if (shapeIds == null || shapeIds.isEmpty) return null;

    final fromStop = stops[fromStopId];
    final toStop = stops[toStopId];
    if (fromStop == null || toStop == null) return null;

    List<List<double>>? bestSegment;
    double bestMatchDist = double.infinity;

    for (final shapeId in shapeIds) {
      final points = shapes[shapeId];
      if (points == null || points.isEmpty) continue;

      var fromIdx = 0;
      var toIdx = 0;
      var minFromDist = double.infinity;
      var minToDist = double.infinity;

      for (var i = 0; i < points.length; i++) {
        final dFrom = distance(
          fromStop.lat,
          fromStop.lon,
          points[i][0],
          points[i][1],
        );
        if (dFrom < minFromDist) {
          minFromDist = dFrom;
          fromIdx = i;
        }

        final dTo = distance(
          toStop.lat,
          toStop.lon,
          points[i][0],
          points[i][1],
        );
        if (dTo < minToDist) {
          minToDist = dTo;
          toIdx = i;
        }
      }

      if (minFromDist >= 2000 || minToDist >= 2000) continue;

      final currentMatchDist = minFromDist + minToDist;
      if (currentMatchDist >= bestMatchDist) continue;

      bestMatchDist = currentMatchDist;
      bestSegment = fromIdx <= toIdx
          ? points.sublist(fromIdx, toIdx + 1)
          : points.sublist(toIdx, fromIdx + 1).reversed.toList();
    }

    return bestSegment;
  }
}

class _RoutePattern {
  final List<String> stopIds;
  final List<Trip> trips = [];
  final Set<String> shapeIds = {};

  _RoutePattern(List<String> stopIds) : stopIds = List.unmodifiable(stopIds);

  String get signature => stopIds.join('\u001f');
}
