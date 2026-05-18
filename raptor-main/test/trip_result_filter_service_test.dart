import 'package:flutter_test/flutter_test.dart';
import 'package:raptor/engine/transit_data.dart';
import 'package:raptor/models/models.dart';
import 'package:raptor/services/commuter_prefs_service.dart';
import 'package:raptor/services/trip_result_filter_service.dart';

void main() {
  test('filters commute results by selected vehicle type', () {
    final data = _sampleTransitData();
    final jeep = _journey('PUJ_1');
    final uv = _journey('UVE_1');
    final tricycle = _journey('TODA_1');

    expect(data.routes['UVE_1']!.transitType, TransitType.uvExpress);

    final visible = TripResultFilterService.visibleJourneys(
      source: [jeep, uv, tricycle],
      routeData: data,
      vehicleFilters: {TripVehicle.uvExpress, TripVehicle.tricycle},
    );

    expect(visible, [uv, tricycle]);
  });
}

Journey _journey(String routeId) {
  return Journey([
    Leg(
      fromStopId: 'a',
      toStopId: 'b',
      startTime: 0,
      endTime: 60,
      routeId: routeId,
    ),
  ]);
}

TransitData _sampleTransitData() {
  final stops = {
    'a': Stop(id: 'a', name: 'A', lat: 14.50, lon: 121.00),
    'b': Stop(id: 'b', name: 'B', lat: 14.51, lon: 121.00),
  };
  final routes = {
    'PUJ_1': PuvRoute(id: 'PUJ_1', routeType: 1),
    'UVE_1': PuvRoute(id: 'UVE_1', routeType: 4),
    'TODA_1': PuvRoute(id: 'TODA_1', routeType: 6),
  };
  final trips = [
    for (final routeId in routes.keys)
      Trip(id: '${routeId}_trip', routeId: routeId, serviceId: 'daily'),
  ];
  final stopTimes = [
    for (final routeId in routes.keys) ...[
      StopTime(
        tripId: '${routeId}_trip',
        stopId: 'a',
        arrivalTime: 0,
        departureTime: 0,
        stopSequence: 1,
      ),
      StopTime(
        tripId: '${routeId}_trip',
        stopId: 'b',
        arrivalTime: 60,
        departureTime: 60,
        stopSequence: 2,
      ),
    ],
  ];

  return TransitData(
    stops: stops,
    routes: routes,
    trips: trips,
    stopTimes: stopTimes,
  );
}
