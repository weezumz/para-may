import 'package:flutter_test/flutter_test.dart';
import 'package:raptor/engine/journey_labeler.dart';
import 'package:raptor/engine/transit_data.dart';
import 'package:raptor/models/models.dart';
import 'package:raptor/services/journey_display_service.dart';

void main() {
  test('returns every label for a single journey', () {
    final data = _sampleTransitData();
    final journey = Journey([
      Leg(
        fromStopId: 'a',
        toStopId: 'b',
        startTime: 0,
        endTime: 600,
        routeId: 'PUJ_SHORT',
      ),
    ]);

    final labels = labelJourneys([journey], data);

    expect(labels[0], containsAll(JourneyLabel.values));
  });

  test('uses absolute route distance for reverse-direction legs', () {
    final data = _sampleTransitData();
    final reverseLongJourney = Journey([
      Leg(
        fromStopId: 'c',
        toStopId: 'a',
        startTime: 0,
        endTime: 600,
        routeId: 'PUJ_LONG',
      ),
    ]);
    final shortJourney = Journey([
      Leg(
        fromStopId: 'a',
        toStopId: 'b',
        startTime: 0,
        endTime: 600,
        routeId: 'PUJ_SHORT',
      ),
    ]);

    final labels = labelJourneys([reverseLongJourney, shortJourney], data);

    expect(labels[0], isNot(contains(JourneyLabel.fastest)));
    expect(labels[1], contains(JourneyLabel.fastest));
  });

  test('fastest label uses displayed ETA overrides', () {
    final data = _sampleTransitData();
    final longJourney = Journey([
      Leg(
        fromStopId: 'a',
        toStopId: 'c',
        startTime: 0,
        endTime: 600,
        routeId: 'PUJ_LONG',
      ),
    ]);
    final shortJourney = Journey([
      Leg(
        fromStopId: 'a',
        toStopId: 'b',
        startTime: 0,
        endTime: 600,
        routeId: 'PUJ_SHORT',
      ),
    ]);

    final labels = labelJourneys(
      [longJourney, shortJourney],
      data,
      displayedEtaMinutes: const {0: 5, 1: 30},
    );

    expect(labels[0], contains(JourneyLabel.fastest));
    expect(labels[1], isNot(contains(JourneyLabel.fastest)));
  });

  test('journey enricher does not invent transfer walks', () {
    final data = _sampleTransitData();
    final journey = Journey([
      Leg(
        fromStopId: 'a',
        toStopId: 'b',
        startTime: 0,
        endTime: 600,
        routeId: 'PUJ_SHORT',
      ),
      Leg(
        fromStopId: 'c',
        toStopId: 'x',
        startTime: 0,
        endTime: 600,
        routeId: 'PUJ_LONG',
      ),
    ]);

    final legs = JourneyLegEnricher().enrich(journey, data);

    expect(legs, hasLength(2));
    expect(legs.any((leg) => leg.isWalking), isFalse);
  });
}

TransitData _sampleTransitData() {
  final stops = {
    'a': Stop(id: 'a', name: 'A', lat: 14.50, lon: 121.00),
    'b': Stop(id: 'b', name: 'B', lat: 14.51, lon: 121.00),
    'c': Stop(id: 'c', name: 'C', lat: 14.52, lon: 121.00),
    'x': Stop(id: 'x', name: 'X', lat: 14.90, lon: 121.00),
  };
  final routes = {
    'PUJ_SHORT': PuvRoute(id: 'PUJ_SHORT', routeType: 1),
    'PUJ_LONG': PuvRoute(id: 'PUJ_LONG', routeType: 1),
  };
  final trips = [
    Trip(id: 'short_trip', routeId: 'PUJ_SHORT', serviceId: 'weekday'),
    Trip(id: 'long_trip', routeId: 'PUJ_LONG', serviceId: 'weekday'),
  ];
  final stopTimes = [
    StopTime(
      tripId: 'short_trip',
      stopId: 'a',
      arrivalTime: 0,
      departureTime: 0,
      stopSequence: 1,
    ),
    StopTime(
      tripId: 'short_trip',
      stopId: 'b',
      arrivalTime: 60,
      departureTime: 60,
      stopSequence: 2,
    ),
    StopTime(
      tripId: 'long_trip',
      stopId: 'a',
      arrivalTime: 0,
      departureTime: 0,
      stopSequence: 1,
    ),
    StopTime(
      tripId: 'long_trip',
      stopId: 'x',
      arrivalTime: 60,
      departureTime: 60,
      stopSequence: 2,
    ),
    StopTime(
      tripId: 'long_trip',
      stopId: 'c',
      arrivalTime: 120,
      departureTime: 120,
      stopSequence: 3,
    ),
  ];

  return TransitData(
    stops: stops,
    routes: routes,
    trips: trips,
    stopTimes: stopTimes,
  );
}
