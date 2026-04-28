import '../engine/transit_data.dart';
import '../models/models.dart';
import 'fare.dart';

class JourneyLegEnricher {
  final _cache = <(int, int), List<Leg>>{};

  void clear() => _cache.clear();

  /// Injects a synthetic walk leg between consecutive transit legs when RAPTOR
  /// did not already bridge them.
  List<Leg> enrich(Journey journey, TransitData routeData) {
    final cacheKey = (identityHashCode(journey), identityHashCode(routeData));
    final cached = _cache[cacheKey];
    if (cached != null) return cached;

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
          final a = routeData.stops[fromId];
          final b = routeData.stops[toId];
          if (a != null && b != null) {
            walkDist = routeData.distance(a.lat, a.lon, b.lat, b.lon);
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

    _cache[cacheKey] = result;
    return result;
  }
}

class JourneyDisplay {
  const JourneyDisplay._();

  static double legDistanceMeters(Leg leg, TransitData routeData) {
    if (leg.isWalking) return leg.distance ?? 0;

    final routeStops = routeData.stopsByRoute[leg.routeId] ?? [];
    final routeStopIndices = routeData.stopIndexByRoute[leg.routeId] ?? {};
    final fromIdx = routeStopIndices[leg.fromStopId] ?? -1;
    final toIdx = routeStopIndices[leg.toStopId] ?? -1;
    if (fromIdx == -1 || toIdx == -1 || fromIdx == toIdx) return 0;

    final routeDists = routeData.routeDistances[leg.routeId] ?? [];
    if (fromIdx < routeDists.length && toIdx < routeDists.length) {
      return (routeDists[toIdx] - routeDists[fromIdx]).abs();
    }

    double dist = 0;
    final startIdx = fromIdx < toIdx ? fromIdx : toIdx;
    final endIdx = fromIdx < toIdx ? toIdx : fromIdx;
    for (int k = startIdx; k < endIdx; k++) {
      final a = routeData.stops[routeStops[k]];
      final b = routeData.stops[routeStops[k + 1]];
      if (a != null && b != null) {
        dist += routeData.distance(a.lat, a.lon, b.lat, b.lon);
      }
    }
    return dist;
  }

  static String formatDistance(double meters) => meters >= 1000
      ? '${(meters / 1000).toStringAsFixed(1)} km'
      : '${meters.toStringAsFixed(0)} m';

  static double calcJourneyFare({
    required Journey journey,
    required TransitData routeData,
    required String commuterType,
  }) {
    double total = 0;
    for (final leg in journey.legs) {
      if (leg.isWalking) continue;
      final route = routeData.routes[leg.routeId];
      final distKm = legDistanceMeters(leg, routeData) / 1000;
      total += Fare.computeLegFare(
        routeId: leg.routeId ?? '',
        distanceKm: distKm,
        commuterType: commuterType,
        transitType: route?.transitType,
        routeType: route?.routeType,
      );
    }
    return total;
  }

  /// Returns the best short label for a route chip.
  static String routeTag(PuvRoute? route) {
    if (route == null) return '';
    if (route.shortName != null && route.shortName!.isNotEmpty) {
      return route.shortName!;
    }
    if (route.longName != null && route.longName!.isNotEmpty) {
      final name = route.longName!;
      final dash = name.indexOf(' - ');
      final via = name.toLowerCase().indexOf(' via ');
      final cut = [
        if (dash > 0) dash,
        if (via > 0) via,
      ].fold<int>(name.length, (a, b) => b < a ? b : a);
      return name.substring(0, cut).trim();
    }
    return '';
  }

  static String transitTypeLabel(PuvRoute? route) {
    switch (route?.transitType) {
      case TransitType.train:
        return 'Train';
      case TransitType.bus:
        return 'Bus';
      case TransitType.tricycle:
        return 'Tricycle';
      default:
        return 'Jeepney';
    }
  }
}
