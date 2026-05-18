import 'package:flutter/material.dart';

import '../services/commuter_prefs_service.dart';
import '../ui/para_colors.dart';

class TripResultControls extends StatelessWidget {
  final Set<TripVehicle> vehicleFilters;
  final ValueChanged<Set<TripVehicle>> onVehicleFiltersChanged;

  const TripResultControls({
    super.key,
    required this.vehicleFilters,
    required this.onVehicleFiltersChanged,
  });

  @override
  Widget build(BuildContext context) {
    final chips = <Widget>[
      _vehicleFilterChip(
        label: 'All',
        icon: Icons.apps,
        selected: vehicleFilters.isEmpty,
        onTap: () => onVehicleFiltersChanged(const <TripVehicle>{}),
      ),
      for (final vehicle in TripVehicle.values)
        _vehicleFilterChip(
          label: vehicle.label,
          icon: _vehicleIcon(vehicle),
          selected: vehicleFilters.contains(vehicle),
          vehicle: vehicle,
          onTap: () {
            final next = Set<TripVehicle>.of(vehicleFilters);
            next.contains(vehicle) ? next.remove(vehicle) : next.add(vehicle);
            onVehicleFiltersChanged(next);
          },
        ),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: chips
            .map(
              (chip) => Padding(
                padding: const EdgeInsets.only(right: 8),
                child: chip,
              ),
            )
            .toList(),
      ),
    );
  }

  Widget _vehicleFilterChip({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
    TripVehicle? vehicle,
  }) {
    final selectedColor = vehicle == null
        ? ParaColors.primary
        : _vehicleChipBg(vehicle);
    final selectedTextColor = vehicle == null
        ? Colors.white
        : _vehicleChipFg(vehicle);
    return ChoiceChip(
      avatar: Icon(
        icon,
        size: 16,
        color: selected ? selectedTextColor : ParaColors.textSecondary,
      ),
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: selectedColor,
      backgroundColor: Colors.white,
      labelStyle: TextStyle(
        color: selected ? selectedTextColor : ParaColors.textSecondary,
        fontWeight: FontWeight.w600,
        fontSize: 12,
      ),
      side: BorderSide(color: selected ? selectedColor : ParaColors.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    );
  }
}

class NoMatchingRouteFilter extends StatelessWidget {
  final Set<TripVehicle> vehicleFilters;
  final VoidCallback onReset;

  const NoMatchingRouteFilter({
    super.key,
    required this.vehicleFilters,
    required this.onReset,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 22),
      child: Column(
        children: [
          const Icon(
            Icons.filter_alt_off,
            color: ParaColors.textTertiary,
            size: 24,
          ),
          const SizedBox(height: 8),
          Text(
            vehicleFilters.isEmpty
                ? 'No routes match this vehicle filter.'
                : 'No ${_vehicleListText(vehicleFilters)} route available for this trip.',
            style: const TextStyle(
              color: ParaColors.textSecondary,
              fontSize: 13,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 10),
          TextButton.icon(
            onPressed: onReset,
            icon: const Icon(Icons.restart_alt, size: 18),
            label: const Text('Reset filter'),
          ),
        ],
      ),
    );
  }
}

String _vehicleListText(Set<TripVehicle> vehicles) {
  final labels = TripVehicle.values
      .where(vehicles.contains)
      .map((vehicle) => vehicle.label)
      .toList();
  if (labels.isEmpty) return 'selected vehicle';
  if (labels.length == 1) return labels.single;
  if (labels.length == 2) return '${labels.first} or ${labels.last}';
  return '${labels.take(labels.length - 1).join(', ')}, or ${labels.last}';
}

IconData _vehicleIcon(TripVehicle vehicle) {
  switch (vehicle) {
    case TripVehicle.jeepney:
      return Icons.airport_shuttle;
    case TripVehicle.uvExpress:
      return Icons.directions_car_filled;
    case TripVehicle.bus:
      return Icons.directions_bus;
    case TripVehicle.train:
      return Icons.train;
    case TripVehicle.tricycle:
      return Icons.two_wheeler;
  }
}

Color _vehicleChipBg(TripVehicle vehicle) {
  switch (vehicle) {
    case TripVehicle.jeepney:
      return ParaColors.jeepneyBg;
    case TripVehicle.uvExpress:
      return ParaColors.uvBg;
    case TripVehicle.bus:
      return ParaColors.busBg;
    case TripVehicle.train:
      return ParaColors.trainBg;
    case TripVehicle.tricycle:
      return ParaColors.tricycleBg;
  }
}

Color _vehicleChipFg(TripVehicle vehicle) {
  switch (vehicle) {
    case TripVehicle.jeepney:
      return ParaColors.jeepneyText;
    case TripVehicle.uvExpress:
      return ParaColors.uvText;
    case TripVehicle.bus:
      return ParaColors.busText;
    case TripVehicle.train:
      return ParaColors.trainText;
    case TripVehicle.tricycle:
      return ParaColors.tricycleText;
  }
}
