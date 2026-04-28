import 'dart:math';
import '../models/models.dart';

class TransitData {
  final Map<String, Stop> stops;
  final Map<String, PuvRoute> routes;
  final List<Trip> trips;
  final List<StopTime> stopTimes;
  final Map<String, List<List<double>>> shapes; // shapeId -> list of [lat, lon]

  // Pre-calculated structures for RAPTOR
  late final Map<String, List<String>>
  routesByStop; // StopID -> List of RouteIDs
  late final Map<String, List<String>>
  stopsByRoute; // RouteID -> List of StopIDs (ordered)
  late final Map<String, Map<String, int>>
  stopIndexByRoute; // RouteID -> StopID -> index
  late final Map<String, List<Trip>>
  tripsByRoute; // RouteID -> List of Trips (sorted)
  late final Map<String, List<Transfer>> transfers;
  late final Map<String, List<double>>
  routeDistances; // RouteID -> Cumulative distance at each stop
  late final Map<String, Map<String, List<StopTime>>> stopTimesByTripStop;
  late final Map<String, List<String>>
  shapesByRoute; // RouteID -> List of shapeIds
  final Map<String, List<Stop>> _grid = {};
  static const double _gridSize = 0.005;

  TransitData({
    required this.stops,
    required this.routes,
    required this.trips,
    required this.stopTimes,
    this.shapes = const {},
  }) {
    _initialize();
  }

  void _initialize() {
    // 1. Build stopsByRoute — one canonical stop sequence per route.
    //
    // Previous approach: all trips for a route wrote into the same sequence
    // map, so later trips (often the reverse direction) silently overwrote
    // earlier ones. RAPTOR then used a corrupted, direction-mixed stop list.
    //
    // Fix: collect stop times per trip, then for each route pick the trip
    // whose sequence covers the most unique stops. That trip becomes the
    // canonical stop order; every other trip is ignored for routing purposes
    // (RAPTOR only needs one ordered sequence per route to work correctly).
    // Group stop times by tripId.
    final stopTimesByTrip = <String, Map<int, String>>{};
    for (var st in stopTimes) {
      stopTimesByTrip.putIfAbsent(st.tripId, () => {})[st.stopSequence] =
          st.stopId;
    }

    // For each route pick the trip with the most stops.
    final bestTripForRoute = <String, String>{}; // routeId -> tripId
    final bestCountForRoute = <String, int>{};
    for (var trip in trips) {
      final count = stopTimesByTrip[trip.id]?.length ?? 0;
      if (count > (bestCountForRoute[trip.routeId] ?? 0)) {
        bestCountForRoute[trip.routeId] = count;
        bestTripForRoute[trip.routeId] = trip.id;
      }
    }

    // Build the canonical ordered stop list from the best trip.
    final tempStopsByRoute = <String, List<String>>{};
    for (var entry in bestTripForRoute.entries) {
      final routeId = entry.key;
      final tripId = entry.value;
      final seqMap = stopTimesByTrip[tripId];
      if (seqMap == null || seqMap.isEmpty) continue;
      final sorted = seqMap.keys.toList()..sort();
      tempStopsByRoute[routeId] = sorted.map((s) => seqMap[s]!).toList();
    }
    stopsByRoute = tempStopsByRoute;

    stopIndexByRoute = stopsByRoute.map((routeId, stops) {
      return MapEntry(routeId, {
        for (var i = 0; i < stops.length; i++) stops[i]: i,
      });
    });

    // 2. Build routesByStop
    final tempRoutesByStop = <String, Set<String>>{};
    for (var entry in stopsByRoute.entries) {
      final routeId = entry.key;
      for (var stopId in entry.value) {
        tempRoutesByStop.putIfAbsent(stopId, () => {}).add(routeId);
      }
    }
    routesByStop = tempRoutesByStop.map((k, v) => MapEntry(k, v.toList()));

    // 3. Build tripsByRoute
    final tempTripsByRoute = <String, List<Trip>>{};
    for (var trip in trips) {
      tempTripsByRoute.putIfAbsent(trip.routeId, () => []).add(trip);
    }
    tripsByRoute = tempTripsByRoute;

    // 4. Pre-calculate Route Distances
    routeDistances = stopsByRoute.map((routeId, stops) {
      double cumulativeDist = 0.0;
      final distances = <double>[0.0];
      for (int i = 1; i < stops.length; i++) {
        final s1 = this.stops[stops[i - 1]];
        final s2 = this.stops[stops[i]];
        if (s1 == null || s2 == null) {
          distances.add(cumulativeDist);
          continue;
        }
        cumulativeDist += distance(s1.lat, s1.lon, s2.lat, s2.lon);
        distances.add(cumulativeDist);
      }
      return MapEntry(routeId, distances);
    });

    // 5. Build stopTimesByTripStop
    final tempStopTimes = <String, Map<String, List<StopTime>>>{};
    for (var st in stopTimes) {
      tempStopTimes
          .putIfAbsent(st.tripId, () => {})
          .putIfAbsent(st.stopId, () => [])
          .add(st);
    }
    stopTimesByTripStop = tempStopTimes;

    // 6. Build shapesByRoute
    final tempShapesByRoute = <String, Set<String>>{};
    for (var trip in trips) {
      if (trip.shapeId != null) {
        tempShapesByRoute
            .putIfAbsent(trip.routeId, () => {})
            .add(trip.shapeId!);
      }
    }
    shapesByRoute = tempShapesByRoute.map((k, v) => MapEntry(k, v.toList()));

    // 7. Pre-calculate Walking Transfers (within 500m)
    _calculateTransfers();
  }

  void _calculateTransfers() {
    const maxDist = 750.0;
    final stopList = stops.values.toList();

    for (var stop in stopList) {
      final key =
          "${(stop.lat / _gridSize).floor()},${(stop.lon / _gridSize).floor()}";
      _grid.putIfAbsent(key, () => []).add(stop);
    }

    final tempTransfers = <String, List<Transfer>>{};
    for (var stop in stopList) {
      final stopTransfers = findNearbyStops(stop.lat, stop.lon, maxDist);
      // Filter out self
      final filtered = stopTransfers
          .where((t) => t.toStopId != stop.id)
          .toList();
      if (filtered.isNotEmpty) {
        tempTransfers[stop.id] = filtered;
      }
    }
    transfers = tempTransfers;
  }

  /// High-performance distance approximation for Metro Manila.
  /// Accurate within ~1% for distances up to 50km at 14.6° N.
  double distance(double lat1, double lon1, double lat2, double lon2) {
    // 1 degree latitude ~= 111,132 meters
    // 1 degree longitude ~= 111,132 * cos(lat) meters
    // At 14.6 N (Metro Manila), cos(14.6) ~= 0.9677
    const double latScale = 111132.0;
    const double lonScale = 111132.0 * 0.9677;

    final dy = (lat2 - lat1) * latScale;
    final dx = (lon2 - lon1) * lonScale;

    return sqrt(dx * dx + dy * dy);
  }

  /// Finds all stops within [maxDistanceMeters] of [lat], [lon] using the spatial grid.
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

    for (int dx = -cellRadius; dx <= cellRadius; dx++) {
      for (int dy = -cellRadius; dy <= cellRadius; dy++) {
        final neighborStops = _grid["${gx + dx},${gy + dy}"];
        if (neighborStops == null) continue;

        for (var neighbor in neighborStops) {
          final d = distance(lat, lon, neighbor.lat, neighbor.lon);
          if (d <= maxDistanceMeters) {
            nearby.add(Transfer(toStopId: neighbor.id, distance: d));
          }
        }
      }
    }
    return nearby;
  }

  /// Returns the shape segment between two stops for a ROUTE_ route.
  /// Returns null if no matching shape is found.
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

    for (var shapeId in shapeIds) {
      final points = shapes[shapeId];
      if (points == null || points.isEmpty) continue;

      int fromIdx = 0;
      double minFromDist = double.infinity;
      int toIdx = 0;
      double minToDist = double.infinity;

      for (int i = 0; i < points.length; i++) {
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

      // Check if stops are reasonably close to this shape
      if (minFromDist < 2000 && minToDist < 2000) {
        double currentMatchDist = minFromDist + minToDist;
        if (currentMatchDist < bestMatchDist) {
          bestMatchDist = currentMatchDist;
          if (fromIdx <= toIdx) {
            bestSegment = points.sublist(fromIdx, toIdx + 1);
          } else {
            bestSegment = points.sublist(toIdx, fromIdx + 1).reversed.toList();
          }
        }
      }
    }

    return bestSegment;
  }
}
