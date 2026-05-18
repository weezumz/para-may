import '../models/models.dart';
import '../services/fare.dart';
import 'transit_data.dart';

enum JourneyLabel { fastest, cheapest, conventional }

Map<int, Set<JourneyLabel>> labelJourneys(
  List<Journey> journeys,
  TransitData data, {
  String commuterType = 'regular',
  Map<int, int> displayedEtaMinutes = const {},
}) {
  final labels = <int, Set<JourneyLabel>>{};
  for (var i = 0; i < journeys.length; i++) {
    labels[i] = <JourneyLabel>{};
  }

  if (journeys.isEmpty) return labels;

  final stats = <_JourneyStats>[
    for (var i = 0; i < journeys.length; i++)
      _measureJourney(
        i,
        journeys[i],
        data,
        commuterType,
        displayedEtaMinutes[i],
      ),
  ];

  final transitStats = stats.where((s) => s.transitLegs > 0).toList();
  if (transitStats.isEmpty) return labels;

  final fastest = stats.reduce(
    (a, b) => a.timeMinutes <= b.timeMinutes ? a : b,
  );
  if (fastest.transitLegs > 0) {
    labels[fastest.index]!.add(JourneyLabel.fastest);
  }

  final cheapestOverall = stats.reduce((a, b) {
    final fareCompare = a.fare.compareTo(b.fare);
    if (fareCompare != 0) return fareCompare <= 0 ? a : b;

    final timeCompare = a.timeMinutes.compareTo(b.timeMinutes);
    if (timeCompare != 0) return timeCompare <= 0 ? a : b;

    return a.transfers <= b.transfers ? a : b;
  });
  if (cheapestOverall.transitLegs > 0) {
    labels[cheapestOverall.index]!.add(JourneyLabel.cheapest);
  }

  final conventional = transitStats.reduce((a, b) {
    final transferCompare = a.transfers.compareTo(b.transfers);
    if (transferCompare != 0) return transferCompare <= 0 ? a : b;

    final walkCompare = a.walkMeters.compareTo(b.walkMeters);
    if (walkCompare != 0) return walkCompare <= 0 ? a : b;

    return a.timeMinutes <= b.timeMinutes ? a : b;
  });
  labels[conventional.index]!.add(JourneyLabel.conventional);

  return labels;
}

_JourneyStats _measureJourney(
  int index,
  Journey journey,
  TransitData data,
  String commuterType,
  int? displayedEtaMinutes,
) {
  double timeMinutes = 0;
  double fare = 0;
  double walkMeters = 0;
  int transitLegs = 0;

  for (final leg in journey.legs) {
    if (leg.isWalking) {
      final dist = leg.distance ?? 0;
      walkMeters += dist;
      timeMinutes += dist / 80.0;
      continue;
    }

    final route = data.routes[leg.routeId];
    final routeType = route?.transitType ?? _typeFromRouteId(leg.routeId);
    final dist = _legDistanceMeters(leg, data);

    transitLegs++;
    timeMinutes += dist / _speedMetersPerMinute(routeType);

    if (route != null) {
      fare += Fare.computeLegFare(
        routeId: leg.routeId ?? '',
        distanceKm: dist / 1000,
        commuterType: commuterType,
        transitType: route.transitType,
        routeType: route.routeType,
        routeBaseFare: route.baseFare,
        routeFarePerKm: route.farePerKm,
        routeMinKm: route.minKm,
      );
    }
  }

  return _JourneyStats(
    index: index,
    timeMinutes: displayedEtaMinutes?.toDouble() ?? timeMinutes,
    fare: fare,
    walkMeters: walkMeters,
    transitLegs: transitLegs,
    transfers: transitLegs > 0 ? transitLegs - 1 : 0,
  );
}

double _legDistanceMeters(Leg leg, TransitData data) {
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

double _speedMetersPerMinute(TransitType type) {
  return switch (type) {
    TransitType.train => 667.0,
    TransitType.uvExpress => 233.0,
    TransitType.bus => 200.0,
    TransitType.tricycle => 200.0,
    TransitType.jeepney => 167.0,
  };
}

TransitType _typeFromRouteId(String? routeId) {
  final upper = (routeId ?? '').toUpperCase();
  if (upper.startsWith('ROUTE')) return TransitType.train;
  if (upper.contains('UVE') ||
      RegExp(r'(^|[^A-Z])UV([^A-Z]|$)').hasMatch(upper)) {
    return TransitType.uvExpress;
  }
  if (upper.contains('PUB')) return TransitType.bus;
  if (upper.startsWith('TODA_') || upper.contains('TRIC')) {
    return TransitType.tricycle;
  }
  return TransitType.jeepney;
}

class _JourneyStats {
  final int index;
  final double timeMinutes;
  final double fare;
  final double walkMeters;
  final int transitLegs;
  final int transfers;

  const _JourneyStats({
    required this.index,
    required this.timeMinutes,
    required this.fare,
    required this.walkMeters,
    required this.transitLegs,
    required this.transfers,
  });
}
