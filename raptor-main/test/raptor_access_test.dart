import 'package:flutter_test/flutter_test.dart';
import 'package:raptor/engine/raptor.dart';
import 'package:raptor/engine/transit_data.dart';
import 'package:raptor/models/models.dart';

void main() {
  test('nearby stop search honors radii larger than one grid cell', () {
    final data = TransitData(
      stops: {
        'a': Stop(id: 'a', name: 'A', lat: 14.500, lon: 121.000),
        'b': Stop(id: 'b', name: 'B', lat: 14.520, lon: 121.000),
      },
      routes: const {},
      trips: const [],
      stopTimes: const [],
    );

    final nearby = data.findNearbyStops(14.500, 121.000, 2500);

    expect(nearby.map((t) => t.toStopId), contains('b'));
  });

  test('fastest search can return a point-to-point tricycle route', () {
    final data = TransitData(
      stops: {
        'a': Stop(id: 'a', name: 'A', lat: 14.500, lon: 121.000),
        'b': Stop(id: 'b', name: 'B', lat: 14.520, lon: 121.000),
      },
      routes: {
        'TODA_AB': PuvRoute(id: 'TODA_AB', routeType: 6),
      },
      trips: [
        Trip(id: 'toda_trip', routeId: 'TODA_AB', serviceId: 'daily'),
      ],
      stopTimes: [
        StopTime(
          tripId: 'toda_trip',
          stopId: 'a',
          arrivalTime: 0,
          departureTime: 0,
          stopSequence: 1,
        ),
        StopTime(
          tripId: 'toda_trip',
          stopId: 'b',
          arrivalTime: 60,
          departureTime: 60,
          stopSequence: 2,
        ),
      ],
    );

    final journeys = Raptor(data).searchFastest(
      14.500,
      121.000,
      14.520,
      121.000,
    );

    expect(journeys, isNotEmpty);
    expect(
      journeys.first.legs.where((l) => l.routeId == 'TODA_AB'),
      isNotEmpty,
    );
  });

  test(
    'fastest search collapses repeated boardings on the same tricycle route',
    () {
      final data = TransitData(
        stops: {
          'a': Stop(id: 'a', name: 'A', lat: 14.500, lon: 121.000),
          'b': Stop(id: 'b', name: 'B', lat: 14.500, lon: 121.001),
          'x': Stop(id: 'x', name: 'X', lat: 14.510, lon: 121.010),
          'c': Stop(id: 'c', name: 'C', lat: 14.500, lon: 121.002),
          'd': Stop(id: 'd', name: 'D', lat: 14.500, lon: 121.012),
        },
        routes: {
          'TODA_DETOUR': PuvRoute(id: 'TODA_DETOUR', routeType: 6),
        },
        trips: [
          Trip(
            id: 'toda_detour_trip',
            routeId: 'TODA_DETOUR',
            serviceId: 'daily',
          ),
        ],
        stopTimes: [
          StopTime(
            tripId: 'toda_detour_trip',
            stopId: 'a',
            arrivalTime: 0,
            departureTime: 0,
            stopSequence: 1,
          ),
          StopTime(
            tripId: 'toda_detour_trip',
            stopId: 'b',
            arrivalTime: 60,
            departureTime: 60,
            stopSequence: 2,
          ),
          StopTime(
            tripId: 'toda_detour_trip',
            stopId: 'x',
            arrivalTime: 120,
            departureTime: 120,
            stopSequence: 3,
          ),
          StopTime(
            tripId: 'toda_detour_trip',
            stopId: 'c',
            arrivalTime: 180,
            departureTime: 180,
            stopSequence: 4,
          ),
          StopTime(
            tripId: 'toda_detour_trip',
            stopId: 'd',
            arrivalTime: 240,
            departureTime: 240,
            stopSequence: 5,
          ),
        ],
      );

      final journeys = Raptor(data).searchFastest(
        14.500,
        121.000,
        14.500,
        121.012,
      );

      expect(journeys, isNotEmpty);
      final tricycleLegs = journeys.first.legs
          .where((l) => l.routeId == 'TODA_DETOUR')
          .toList();
      expect(tricycleLegs, hasLength(1));
      expect(tricycleLegs.single.fromStopId, 'a');
      expect(tricycleLegs.single.toStopId, 'd');
    },
  );
}
