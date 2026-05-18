import '../models/models.dart';

/// Philippine public transport fare rates.
///
/// Sources:
///   Jeepney and bus - LTFRB provisional fare adjustment effective March 19, 2026.
///   Rail - DOTr/LRTA distance fare formula.
///   Tricycle - LGU/TODA-regulated; values here are fallback estimates only.
///
/// Discounts: 20% for Senior Citizens/PWDs and road PUV students.
/// Student rail discount is 50%.
class Fare {
  static const double jeepMinFare = 14.0;
  static const double jeepPerKm = 2.00;
  static const double jeepMinKm = 4.0;

  static const double modernJeepMinFare = 17.0;
  static const double modernJeepPerKm = 2.40;
  static const double modernJeepMinKm = 4.0;

  static const double busMinFare = 15.0;
  static const double busPerKm = 2.49;
  static const double busMinKm = 5.0;

  static const double busAcMinFare = 18.0;
  static const double busAcPerKm = 2.98;
  static const double busAcMinKm = 5.0;

  static const double lrt1BoardingFee = 16.25;
  static const double lrt1PerKm = 1.47;

  static const double lrt2Mrt3BoardingFee = 13.29;
  static const double lrt2Mrt3PerKm = 1.21;

  static const double mrt3BoardingFee = 11.0;
  static const double mrt3PerKm = 1.0;

  static const double tricycleBaseFare = 20.0;
  static const double tricyclePerKm = 2.0;
  static const double tricycleMinKm = 2.0;

  static const double uvExpressFlatFare = 100.0;

  /// Compute fare for a single transit leg.
  static double computeLegFare({
    required String routeId,
    required double distanceKm,
    String commuterType = 'regular',
    TransitType? transitType,
    int? routeType,
    double? routeBaseFare,
    double? routeFarePerKm,
    double? routeMinKm,
  }) {
    double fare;
    final id = routeId.toUpperCase();
    final type = transitType ?? _typeFromRouteId(id);

    if (routeType == 4 || type == TransitType.uvExpress) {
      // UV Express: flat rate. Use per-route base_fare if set, else default.
      fare = routeBaseFare ?? uvExpressFlatFare;
    } else if (routeBaseFare != null) {
      // Per-route fare from Supabase routes table.
      final perKm = routeFarePerKm ?? 0;
      final minK = routeMinKm ?? 0;
      fare = distanceKm <= minK
          ? routeBaseFare
          : routeBaseFare + ((distanceKm - minK) * perKm);
    } else if (type == TransitType.train) {
      if (id.contains('LRT1') || id.contains('LRT-1')) {
        fare = lrt1BoardingFee + (distanceKm * lrt1PerKm);
      } else if (id.contains('MRT3') || id.contains('MRT-3')) {
        fare = mrt3BoardingFee + (distanceKm * mrt3PerKm);
      } else {
        fare = lrt2Mrt3BoardingFee + (distanceKm * lrt2Mrt3PerKm);
      }
    } else if (type == TransitType.bus) {
      if (distanceKm <= busMinKm) {
        fare = busMinFare;
      } else {
        fare = busMinFare + ((distanceKm - busMinKm) * busPerKm);
      }
    } else if (type == TransitType.tricycle) {
      if (distanceKm <= tricycleMinKm) {
        fare = tricycleBaseFare;
      } else {
        fare =
            tricycleBaseFare + ((distanceKm - tricycleMinKm) * tricyclePerKm);
      }
    } else if (routeType == 2 || _isModernJeepId(id)) {
      if (distanceKm <= modernJeepMinKm) {
        fare = modernJeepMinFare;
      } else {
        fare =
            modernJeepMinFare +
            ((distanceKm - modernJeepMinKm) * modernJeepPerKm);
      }
    } else {
      if (distanceKm <= jeepMinKm) {
        fare = jeepMinFare;
      } else {
        fare = jeepMinFare + ((distanceKm - jeepMinKm) * jeepPerKm);
      }
    }

    fare = _applyDiscount(
      fare,
      commuterType,
      isRail: type == TransitType.train,
    );
    return _roundToNearestQuarter(fare);
  }

  /// Compute total fare for a full journey (sum of all transit legs).
  static double computeJourneyFare({
    required List<({String routeId, double distanceKm})> legs,
    String commuterType = 'regular',
  }) {
    double total = 0;
    for (final leg in legs) {
      total += computeLegFare(
        routeId: leg.routeId,
        distanceKm: leg.distanceKm,
        commuterType: commuterType,
      );
    }
    return total;
  }

  static double _applyDiscount(
    double fare,
    String type, {
    bool isRail = false,
  }) {
    switch (type) {
      case 'student':
        return isRail ? fare * 0.50 : fare * 0.80;
      case 'senior':
      case 'pwd':
        return fare * 0.80;
      default:
        return fare;
    }
  }

  static TransitType _typeFromRouteId(String id) {
    if (id.startsWith('ROUTE_') || id.startsWith('ROUTE')) {
      return TransitType.train;
    }
    if (id.contains('UVE') || RegExp(r'(^|[^A-Z])UV([^A-Z]|$)').hasMatch(id)) {
      return TransitType.uvExpress;
    }
    if (id.contains('PUB')) return TransitType.bus;
    if (id.startsWith('TODA_') || id.contains('TRIC')) {
      return TransitType.tricycle;
    }
    return TransitType.jeepney;
  }

  static bool _isModernJeepId(String id) {
    return id.contains('MODERN') ||
        id.contains('MPUJ') ||
        id.contains('EJEEP') ||
        id.contains('E-JEEP');
  }

  static double _roundToNearestQuarter(double value) {
    return (value * 4).round() / 4.0;
  }
}
