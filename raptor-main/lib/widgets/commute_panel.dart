import 'package:flutter/material.dart';
import '../engine/transit_data.dart';
import '../models/models.dart';
import '../pages/address_search_page.dart';
import '../services/journey_utils.dart';
import 'transit_icon.dart';

/// Step-by-step commute panel displayed at the bottom of the map when the
/// user taps "Start Commute". Shows one leg at a time with Previous/Next
/// navigation.
class CommutePanel extends StatelessWidget {
  final List<Leg> legs;
  final int currentIndex;
  final TransitData data;
  final AddressResult? origin;
  final AddressResult? destination;
  final double scale;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onExit;

  const CommutePanel({
    super.key,
    required this.legs,
    required this.currentIndex,
    required this.data,
    required this.origin,
    required this.destination,
    required this.scale,
    required this.onPrevious,
    required this.onNext,
    required this.onExit,
  });

  @override
  Widget build(BuildContext context) {
    if (legs.isEmpty) return const SizedBox.shrink();

    final leg = legs[currentIndex];
    final isFirst = currentIndex == 0;
    final isLast = currentIndex == legs.length - 1;
    final iconSz = 24.0 * scale;

    Widget legIcon;
    String legTitle;
    final fromName = JourneyUtils.resolveStopName(
      leg.fromStopId,
      data,
      origin: origin,
      destination: destination,
    );
    final toName = JourneyUtils.resolveStopName(
      leg.toStopId,
      data,
      origin: origin,
      destination: destination,
    );

    if (leg.isWalking) {
      legIcon = Icon(Icons.directions_walk, size: iconSz, color: Colors.grey);
      final distM = (leg.distance ?? 0).toStringAsFixed(0);
      legTitle = 'Walk ${distM}m';
    } else {
      final route = data.routes[leg.routeId];
      legIcon = transitIcon(route?.transitType, iconSz);
      legTitle = route?.displayName ?? 'Unknown route';
    }

    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 12)],
        ),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header
            Row(
              children: [
                Text(
                  'Leg ${currentIndex + 1} of ${legs.length}',
                  style: TextStyle(
                    fontSize: 12 * scale,
                    color: Colors.grey,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: onExit,
                  tooltip: 'Exit commute',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
            const SizedBox(height: 10),
            // Leg detail
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(width: iconSz, height: iconSz, child: legIcon),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        legTitle,
                        style: TextStyle(
                          fontSize: 16 * scale,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),
                      _fromTo(label: 'From', name: fromName),
                      const SizedBox(height: 2),
                      _fromTo(label: 'To', name: toName),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            // Navigation
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: isFirst ? null : onPrevious,
                    icon: const Icon(Icons.chevron_left),
                    label: const Text('Previous'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: isLast ? null : onNext,
                    icon: const Icon(Icons.chevron_right),
                    label: const Text('Next'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor:
                          Theme.of(context).colorScheme.primary,
                      foregroundColor:
                          Theme.of(context).colorScheme.onPrimary,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _fromTo({required String label, required String name}) {
    return Row(
      children: [
        Text(
          '$label: ',
          style: TextStyle(
            fontSize: 12 * scale,
            color: Colors.grey,
            fontWeight: FontWeight.w600,
          ),
        ),
        Expanded(
          child: Text(
            name,
            style: TextStyle(fontSize: 12 * scale, color: Colors.grey),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
