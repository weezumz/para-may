import 'package:flutter_test/flutter_test.dart';
import 'package:raptor/models/models.dart';
import 'package:raptor/services/fare.dart';

void main() {
  test('uses 2026 traditional jeepney fares', () {
    expect(
      Fare.computeLegFare(routeId: 'PUJ_SAMPLE', distanceKm: 4),
      14.0,
    );
    expect(
      Fare.computeLegFare(routeId: 'PUJ_SAMPLE', distanceKm: 5),
      16.0,
    );
  });

  test('uses modern jeepney fares when route type identifies e-jeepney', () {
    expect(
      Fare.computeLegFare(
        routeId: 'PUJ_MODERN_SAMPLE',
        distanceKm: 5,
        transitType: TransitType.jeepney,
        routeType: 2,
      ),
      19.5,
    );
  });

  test('does not price TODA tricycle routes as jeepneys', () {
    expect(
      Fare.computeLegFare(
        routeId: 'TODA_SAMPLE',
        distanceKm: 1,
        transitType: TransitType.tricycle,
      ),
      20.0,
    );
    expect(
      Fare.computeLegFare(
        routeId: 'TODA_SAMPLE',
        distanceKm: 3,
        transitType: TransitType.tricycle,
      ),
      22.0,
    );
  });

  test('uses separate formulas for LRT-1, LRT-2, and MRT-3', () {
    expect(
      Fare.computeLegFare(
        routeId: 'ROUTE_LRT1',
        distanceKm: 10,
        transitType: TransitType.train,
      ),
      31.0,
    );
    expect(
      Fare.computeLegFare(
        routeId: 'ROUTE_LRT2',
        distanceKm: 10,
        transitType: TransitType.train,
      ),
      25.5,
    );
    expect(
      Fare.computeLegFare(
        routeId: 'ROUTE_MRT3',
        distanceKm: 10,
        transitType: TransitType.train,
      ),
      21.0,
    );
  });
}
