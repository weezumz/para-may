import '../models/models.dart';
import 'fare.dart';

/// Backward-compatible wrapper around [Fare].
class FareCalculator {
  FareCalculator._();

  static double calculate(TransitType type, double distKm) {
    final routeId = switch (type) {
      TransitType.train => 'ROUTE_RAIL',
      TransitType.bus => 'PUB_BUS',
      TransitType.tricycle => 'TODA_ESTIMATE',
      TransitType.jeepney => 'PUJ_JEEP',
    };

    return Fare.computeLegFare(
      routeId: routeId,
      distanceKm: distKm,
      transitType: type,
    );
  }
}
