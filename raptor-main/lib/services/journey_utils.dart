import '../engine/transit_data.dart';
import '../models/models.dart';
import '../pages/address_search_page.dart';
import 'fare.dart';

/// Pure utility methods for journey data — no widget dependencies.
/// Extracted from CommutePage so they can be shared with JourneyCard
/// and CommutePanel without touching widget state.
class JourneyUtils {
  JourneyUtils._();

  /// Injects a synthetic walk leg between any two back-to-back transit legs
  /// that the RAPTOR engine did not already bridge with a walk.
  static List<Leg> enrichLegs(Journey journey, TransitData data) {
    final result = <Leg>[];
    for (int i = 0; i < journey.legs.length; i++) {
      result.add(journey.legs[i]);
      if (!journey.legs[i].isWalking &&
          i + 1 < journey.legs.length &&
          !journey.legs[i + 1].isWalking) {
        final fromId = journey.legs[i].toStopId;
        final toId = journey.legs[i + 1].fromStopId;
        double walkDist = 0;
        if (fromId != toId) {
          final a = data.stops[fromId];
          final b = data.stops[toId];
          if (a != null && b != null) {
            walkDist = data.distance(a.lat, a.lon, b.lat, b.lon);
          }
        }
        result.add(
          Leg(
            fromStopId: fromId,
            toStopId: toId,
            startTime: 0,
            endTime: 0,
            isWalking: true,
            distance: walkDist,
          ),
        );
      }
    }
    return result;
  }

  /// Returns the distance in metres for a single leg.
  /// Walk legs use [Leg.distance]; transit legs sum stop-to-stop distances.
  static double legDistanceMeters(Leg leg, TransitData data) {
    if (leg.isWalking) return leg.distance ?? 0;
    final routeStops = data.stopsByRoute[leg.routeId] ?? [];
    final routeStopIndices = data.stopIndexByRoute[leg.routeId] ?? {};
    final fromIdx = routeStopIndices[leg.fromStopId] ?? -1;
    final toIdx = routeStopIndices[leg.toStopId] ?? -1;
    if (fromIdx == -1 || toIdx == -1 || fromIdx == toIdx) return 0;

    final routeDists = data.routeDistances[leg.routeId] ?? [];
    if (fromIdx < routeDists.length && toIdx < routeDists.length) {
      return (routeDists[toIdx] - routeDists[fromIdx]).abs();
    }

    double dist = 0;
    final startIdx = fromIdx < toIdx ? fromIdx : toIdx;
    final endIdx = fromIdx < toIdx ? toIdx : fromIdx;
    for (int k = startIdx; k < endIdx; k++) {
      final a = data.stops[routeStops[k]];
      final b = data.stops[routeStops[k + 1]];
      if (a != null && b != null) {
        dist += data.distance(a.lat, a.lon, b.lat, b.lon);
      }
    }
    return dist;
  }

  /// Returns the total fare in PHP across all transit legs of a journey.
  static double journeyFare(Journey journey, TransitData data) {
    double total = 0;
    for (final leg in journey.legs) {
      if (leg.isWalking) continue;
      final route = data.routes[leg.routeId];
      if (route == null) continue;
      total += Fare.computeLegFare(
        routeId: leg.routeId ?? '',
        distanceKm: legDistanceMeters(leg, data) / 1000,
        transitType: route.transitType,
        routeType: route.routeType,
      );
    }
    return total;
  }

  /// Resolves a stop ID to a human-readable name.
  /// Handles the virtual __ORIGIN__ and __DESTINATION__ sentinel values.
  static String resolveStopName(
    String stopId,
    TransitData data, {
    AddressResult? origin,
    AddressResult? destination,
  }) {
    if (stopId == '__ORIGIN__') return origin?.name ?? 'Origin';
    if (stopId == '__DESTINATION__') return destination?.name ?? 'Destination';
    return data.stops[stopId]?.name ?? 'Stop';
  }
}
