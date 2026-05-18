import '../engine/transit_data.dart';
import '../models/models.dart';
import 'commuter_prefs_service.dart';

class TripResultFilterService {
  const TripResultFilterService._();

  static List<Journey> visibleJourneys({
    required List<Journey> source,
    required TransitData routeData,
    required Set<TripVehicle> vehicleFilters,
  }) {
    if (vehicleFilters.isEmpty) return List<Journey>.of(source);

    return source
        .where(
          (journey) => vehiclesForJourney(
            journey: journey,
            routeData: routeData,
          ).any(vehicleFilters.contains),
        )
        .toList();
  }

  static Set<TripVehicle> vehiclesForJourney({
    required Journey journey,
    required TransitData routeData,
  }) {
    final vehicles = <TripVehicle>{};
    for (final leg in journey.legs) {
      if (leg.isWalking) continue;
      vehicles.add(vehicleForRoute(routeData.routes[leg.routeId], leg.routeId));
    }
    return vehicles;
  }

  static TripVehicle vehicleForRoute(PuvRoute? route, String? routeId) {
    final routeText = [
      route?.vehicleLabel,
      route?.shortName,
      route?.longName,
      routeId,
    ].whereType<String>().join(' ').toUpperCase();

    if (route?.routeType == 4 ||
        routeText.contains('UV EXPRESS') ||
        RegExp(r'(^|[^A-Z])UV([^A-Z]|$)').hasMatch(routeText)) {
      return TripVehicle.uvExpress;
    }

    final transitType = route?.transitType ?? _fallbackTransitType(routeId);
    switch (transitType) {
      case TransitType.train:
        return TripVehicle.train;
      case TransitType.uvExpress:
        return TripVehicle.uvExpress;
      case TransitType.bus:
        return TripVehicle.bus;
      case TransitType.tricycle:
        return TripVehicle.tricycle;
      case TransitType.jeepney:
        return TripVehicle.jeepney;
    }
  }

  static TransitType _fallbackTransitType(String? routeId) {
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
}
