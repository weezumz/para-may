import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raptor/services/commuter_prefs_service.dart';
import 'package:raptor/widgets/trip_result_controls.dart';

void main() {
  testWidgets('shows only vehicle filter chips', (tester) async {
    await tester.pumpWidget(
      _wrapControls(
        TripResultControls(
          vehicleFilters: const {},
          onVehicleFiltersChanged: (_) {},
        ),
      ),
    );

    expect(find.text('All'), findsOneWidget);
    expect(find.text('Jeepney'), findsOneWidget);
    expect(find.text('UV'), findsOneWidget);
    expect(find.text('Bus'), findsOneWidget);
    expect(find.text('Train'), findsOneWidget);
    expect(find.text('Tricycle'), findsOneWidget);
    expect(find.text('Trip options'), findsNothing);
  });

  testWidgets('vehicle filter chips send selected vehicle', (tester) async {
    Set<TripVehicle> selectedVehicles = const {};
    await tester.pumpWidget(
      _wrapControls(
        TripResultControls(
          vehicleFilters: const {},
          onVehicleFiltersChanged: (vehicles) => selectedVehicles = vehicles,
        ),
      ),
    );

    await tester.tap(
      find.ancestor(of: find.text('Bus'), matching: find.byType(ChoiceChip)),
    );
    await tester.pump();

    expect(selectedVehicles, {TripVehicle.bus});
  });

  testWidgets('vehicle filter chips can select multiple vehicles', (
    tester,
  ) async {
    Set<TripVehicle> selectedVehicles = const {};
    await tester.pumpWidget(
      _wrapControls(
        StatefulBuilder(
          builder: (context, setState) {
            return TripResultControls(
              vehicleFilters: selectedVehicles,
              onVehicleFiltersChanged: (vehicles) {
                setState(() => selectedVehicles = vehicles);
              },
            );
          },
        ),
      ),
    );

    await tester.tap(
      find.ancestor(of: find.text('Bus'), matching: find.byType(ChoiceChip)),
    );
    await tester.pump();
    await tester.tap(
      find.ancestor(of: find.text('UV'), matching: find.byType(ChoiceChip)),
    );
    await tester.pump();

    expect(selectedVehicles, {TripVehicle.bus, TripVehicle.uvExpress});
  });

  testWidgets('no matching route copy names selected vehicle', (tester) async {
    await tester.pumpWidget(
      _wrapControls(
        NoMatchingRouteFilter(
          vehicleFilters: const {TripVehicle.uvExpress},
          onReset: () {},
        ),
      ),
    );

    expect(find.text('No UV route available for this trip.'), findsOneWidget);
  });
}

Widget _wrapControls(Widget child) {
  return MaterialApp(
    home: Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: child,
      ),
    ),
  );
}
