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

  test('fastest search prefers an available train over an equivalent bus', () {
    final data = TransitData(
      stops: {
        'train_a': Stop(
          id: 'train_a',
          name: 'Train A',
          lat: 14.500,
          lon: 121.000,
        ),
        'train_b': Stop(
          id: 'train_b',
          name: 'Train B',
          lat: 14.500,
          lon: 121.030,
        ),
        'bus_a': Stop(id: 'bus_a', name: 'Bus A', lat: 14.500, lon: 121.000),
        'bus_b': Stop(id: 'bus_b', name: 'Bus B', lat: 14.500, lon: 121.030),
      },
      routes: {
        'ROUTE_TEST_TRAIN': PuvRoute(id: 'ROUTE_TEST_TRAIN', routeType: 5),
        'PUB_TEST_BUS': PuvRoute(id: 'PUB_TEST_BUS', routeType: 3),
      },
      trips: [
        Trip(
          id: 'train_trip',
          routeId: 'ROUTE_TEST_TRAIN',
          serviceId: 'daily',
        ),
        Trip(id: 'bus_trip', routeId: 'PUB_TEST_BUS', serviceId: 'daily'),
      ],
      stopTimes: [
        StopTime(
          tripId: 'train_trip',
          stopId: 'train_a',
          arrivalTime: 0,
          departureTime: 0,
          stopSequence: 1,
        ),
        StopTime(
          tripId: 'train_trip',
          stopId: 'train_b',
          arrivalTime: 60,
          departureTime: 60,
          stopSequence: 2,
        ),
        StopTime(
          tripId: 'bus_trip',
          stopId: 'bus_a',
          arrivalTime: 0,
          departureTime: 0,
          stopSequence: 1,
        ),
        StopTime(
          tripId: 'bus_trip',
          stopId: 'bus_b',
          arrivalTime: 60,
          departureTime: 60,
          stopSequence: 2,
        ),
      ],
    );

    final journeys = Raptor(data).searchFastest(
      14.500,
      121.000,
      14.500,
      121.030,
    );

    expect(journeys, isNotEmpty);
    expect(
      journeys.first.legs.where((l) => l.routeId == 'ROUTE_TEST_TRAIN'),
      isNotEmpty,
    );
  });

  test('fastest search can use the reverse trip for one train route id', () {
    final data = TransitData(
      stops: {
        'a': Stop(id: 'a', name: 'A', lat: 14.500, lon: 121.000),
        'b': Stop(id: 'b', name: 'B', lat: 14.500, lon: 121.020),
        'c': Stop(id: 'c', name: 'C', lat: 14.500, lon: 121.040),
      },
      routes: {
        'ROUTE_BIDIR': PuvRoute(id: 'ROUTE_BIDIR', routeType: 5),
      },
      trips: [
        Trip(id: 'northbound', routeId: 'ROUTE_BIDIR', serviceId: 'daily'),
        Trip(id: 'southbound', routeId: 'ROUTE_BIDIR', serviceId: 'daily'),
      ],
      stopTimes: [
        StopTime(
          tripId: 'northbound',
          stopId: 'a',
          arrivalTime: 0,
          departureTime: 0,
          stopSequence: 1,
        ),
        StopTime(
          tripId: 'northbound',
          stopId: 'b',
          arrivalTime: 60,
          departureTime: 60,
          stopSequence: 2,
        ),
        StopTime(
          tripId: 'northbound',
          stopId: 'c',
          arrivalTime: 120,
          departureTime: 120,
          stopSequence: 3,
        ),
        StopTime(
          tripId: 'southbound',
          stopId: 'c',
          arrivalTime: 0,
          departureTime: 0,
          stopSequence: 1,
        ),
        StopTime(
          tripId: 'southbound',
          stopId: 'b',
          arrivalTime: 60,
          departureTime: 60,
          stopSequence: 2,
        ),
        StopTime(
          tripId: 'southbound',
          stopId: 'a',
          arrivalTime: 120,
          departureTime: 120,
          stopSequence: 3,
        ),
      ],
    );

    final journeys = Raptor(data).searchFastest(
      14.500,
      121.040,
      14.500,
      121.000,
    );

    expect(journeys, isNotEmpty);

    final routeIds = journeys.first.legs
        .where((leg) => leg.routeId != null)
        .map((leg) => data.baseRouteId(leg.routeId!));

    expect(routeIds, contains('ROUTE_BIDIR'));
  });

  test('fastest search caps journeys at five transit boardings', () {
    final data = _chainTransitData(6);
    final raptor = Raptor(data);

    final fiveBoardingJourneys = raptor.searchFastest(
      14.500,
      121.000,
      14.500,
      121.045,
    );
    final sixBoardingJourneys = raptor.searchFastest(
      14.500,
      121.000,
      14.500,
      121.054,
    );

    expect(fiveBoardingJourneys, isNotEmpty);
    expect(
      fiveBoardingJourneys.first.legs.where((l) => !l.isWalking).length,
      lessThanOrEqualTo(5),
    );
    expect(sixBoardingJourneys, isEmpty);
  });
}

TransitData _chainTransitData(int routeCount) {
  final stops = <String, Stop>{};
  final routes = <String, PuvRoute>{};
  final trips = <Trip>[];
  final stopTimes = <StopTime>[];

  for (var i = 0; i <= routeCount; i++) {
    final stopId = 's$i';
    stops[stopId] = Stop(
      id: stopId,
      name: 'Stop $i',
      lat: 14.500,
      lon: 121.000 + (i * 0.009),
    );
  }

  for (var i = 0; i < routeCount; i++) {
    final routeId = 'PUJ_CHAIN_$i';
    final tripId = 'trip_$i';
    routes[routeId] = PuvRoute(id: routeId, routeType: 1);
    trips.add(Trip(id: tripId, routeId: routeId, serviceId: 'daily'));
    stopTimes.addAll([
      StopTime(
        tripId: tripId,
        stopId: 's$i',
        arrivalTime: 0,
        departureTime: 0,
        stopSequence: 1,
      ),
      StopTime(
        tripId: tripId,
        stopId: 's${i + 1}',
        arrivalTime: 60,
        departureTime: 60,
        stopSequence: 2,
      ),
    ]);
  }

  return TransitData(
    stops: stops,
    routes: routes,
    trips: trips,
    stopTimes: stopTimes,
  );
}
