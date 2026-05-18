import '../services/fare.dart';
import '../main.dart' show supabase;

/// Singleton that reads fare rates from Supabase `fare_config` table.
/// Falls back to the hardcoded [Fare] constants when offline or table is empty.
class FareConfigService {
  static final FareConfigService _instance = FareConfigService._();
  factory FareConfigService() => _instance;
  FareConfigService._();

  // Cached config values — start with Fare defaults
  double _jeepMinFare = Fare.jeepMinFare;
  double _jeepPerKm = Fare.jeepPerKm;
  double _jeepMinKm = Fare.jeepMinKm;
  double _busMinFare = Fare.busMinFare;
  double _busPerKm = Fare.busPerKm;
  double _busMinKm = Fare.busMinKm;
  double _lrt1BoardingFee = Fare.lrt1BoardingFee;
  double _lrt1PerKm = Fare.lrt1PerKm;
  double _lrt2Mrt3BoardingFee = Fare.lrt2Mrt3BoardingFee;
  double _lrt2Mrt3PerKm = Fare.lrt2Mrt3PerKm;
  double _mrt3BoardingFee = Fare.mrt3BoardingFee;
  double _mrt3PerKm = Fare.mrt3PerKm;
  double _tricycleBaseFare = Fare.tricycleBaseFare;
  double _tricyclePerKm = Fare.tricyclePerKm;
  double _tricycleMinKm = Fare.tricycleMinKm;
  double _uvExpressFlatFare = Fare.uvExpressFlatFare;

  bool _loaded = false;

  /// Loads fare rates from Supabase. Safe to call multiple times — only fetches once.
  Future<void> load() async {
    if (_loaded) return;
    try {
      final rows = await supabase.from('fare_config').select();
      final Map<String, double> cfg = {};
      for (final row in rows as List) {
        final key = row['key'] as String?;
        final value = row['value'];
        if (key != null && value != null) {
          cfg[key] = (value as num).toDouble();
        }
      }
      if (cfg.isEmpty) {
        _loaded = true;
        return;
      }

      _jeepMinFare = cfg['jeep_min_fare'] ?? _jeepMinFare;
      _jeepPerKm = cfg['jeep_per_km'] ?? _jeepPerKm;
      _jeepMinKm = cfg['jeep_min_km'] ?? _jeepMinKm;
      _busMinFare = cfg['bus_min_fare'] ?? _busMinFare;
      _busPerKm = cfg['bus_per_km'] ?? _busPerKm;
      _busMinKm = cfg['bus_min_km'] ?? _busMinKm;
      _lrt1BoardingFee = cfg['lrt1_boarding_fee'] ?? _lrt1BoardingFee;
      _lrt1PerKm = cfg['lrt1_per_km'] ?? _lrt1PerKm;
      _lrt2Mrt3BoardingFee =
          cfg['lrt2_mrt3_boarding_fee'] ?? _lrt2Mrt3BoardingFee;
      _lrt2Mrt3PerKm = cfg['lrt2_mrt3_per_km'] ?? _lrt2Mrt3PerKm;
      _mrt3BoardingFee = cfg['mrt3_boarding_fee'] ?? _mrt3BoardingFee;
      _mrt3PerKm = cfg['mrt3_per_km'] ?? _mrt3PerKm;
      _tricycleBaseFare = cfg['tricycle_base_fare'] ?? _tricycleBaseFare;
      _tricyclePerKm = cfg['tricycle_per_km'] ?? _tricyclePerKm;
      _tricycleMinKm = cfg['tricycle_min_km'] ?? _tricycleMinKm;
      _uvExpressFlatFare = cfg['uv_express_flat_fare'] ?? _uvExpressFlatFare;

      _loaded = true;
    } catch (_) {
      // Network error — stay with defaults, allow retry next time
    }
  }

  /// Compute fare for a single transit leg. Mirrors [Fare.computeLegFare].
  double computeLegFare({
    required String routeId,
    required double distanceKm,
    String commuterType = 'regular',
    int? routeType,
  }) {
    double fare;
    final id = routeId.toUpperCase();

    if (routeType == 4) {
      fare = _uvExpressFlatFare;
    } else if (id.startsWith('ROUTE_')) {
      if (id.contains('LRT1') || id.contains('LRT-1')) {
        fare = _lrt1BoardingFee + (distanceKm * _lrt1PerKm);
      } else if (id.contains('MRT3') || id.contains('MRT-3')) {
        fare = _mrt3BoardingFee + (distanceKm * _mrt3PerKm);
      } else {
        fare = _lrt2Mrt3BoardingFee + (distanceKm * _lrt2Mrt3PerKm);
      }
    } else if (id.contains('PUB')) {
      fare = distanceKm <= _busMinKm
          ? _busMinFare
          : _busMinFare + ((distanceKm - _busMinKm) * _busPerKm);
    } else if (id.startsWith('TODA_') || id.contains('TRIC')) {
      fare = distanceKm <= _tricycleMinKm
          ? _tricycleBaseFare
          : _tricycleBaseFare +
                ((distanceKm - _tricycleMinKm) * _tricyclePerKm);
    } else {
      fare = distanceKm <= _jeepMinKm
          ? _jeepMinFare
          : _jeepMinFare + ((distanceKm - _jeepMinKm) * _jeepPerKm);
    }

    return _roundToNearestQuarter(
      _applyDiscount(fare, commuterType, isRail: id.startsWith('ROUTE_')),
    );
  }

  double _applyDiscount(double fare, String type, {bool isRail = false}) {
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

  double _roundToNearestQuarter(double value) {
    return (value * 4).round() / 4.0;
  }
}
