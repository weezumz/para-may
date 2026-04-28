import 'package:flutter/material.dart';
import '../engine/transit_data.dart';
import '../models/models.dart';
import '../services/journey_utils.dart';
import '../utils/formatters.dart';
import 'transit_icon.dart';

/// Displays a single journey option with stats, leg rows, overview strip,
/// and a Start Commute button when selected.
class JourneyCard extends StatelessWidget {
  final Journey journey;
  final int index;
  final bool isSelected;
  final TransitData data;
  final double scale;
  final VoidCallback onTap;
  final VoidCallback onStartCommute;

  const JourneyCard({
    super.key,
    required this.journey,
    required this.index,
    required this.isSelected,
    required this.data,
    required this.scale,
    required this.onTap,
    required this.onStartCommute,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: isSelected
            ? BorderSide(
                color: Theme.of(context).colorScheme.primary,
                width: 2,
              )
            : BorderSide.none,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Journey ${index + 1}',
                style: TextStyle(
                  fontSize: 14 * scale,
                  fontWeight: FontWeight.bold,
                  color: isSelected
                      ? Theme.of(context).colorScheme.primary
                      : null,
                ),
              ),
              const SizedBox(height: 6),
              _buildStats(context),
              const SizedBox(height: 8),
              ..._buildLegRows(),
              if (isSelected) ...[
                const SizedBox(height: 12),
                const Divider(height: 1),
                const SizedBox(height: 12),
                _buildOverview(),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: onStartCommute,
                    icon: const Icon(Icons.navigation),
                    label: const Text('Start Commute'),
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
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStats(BuildContext context) {
    final legs = JourneyUtils.enrichLegs(journey, data);
    double totalDist = 0;
    double walkDist = 0;
    for (final leg in legs) {
      final d = JourneyUtils.legDistanceMeters(leg, data);
      totalDist += d;
      if (leg.isWalking) walkDist += d;
    }
    final fare = JourneyUtils.journeyFare(journey, data);
    final labelStyle = TextStyle(fontSize: 10 * scale, color: Colors.grey);
    final valueStyle = TextStyle(
      fontSize: 11 * scale,
      fontWeight: FontWeight.w600,
    );
    return Row(
      children: [
        Icon(Icons.route, size: 13 * scale, color: Colors.grey),
        const SizedBox(width: 3),
        Text('Total ', style: labelStyle),
        Text(AppFormatters.distance(totalDist), style: valueStyle),
        const SizedBox(width: 12),
        Icon(Icons.directions_walk, size: 13 * scale, color: Colors.grey),
        const SizedBox(width: 3),
        Text('Walk ', style: labelStyle),
        Text(AppFormatters.distance(walkDist), style: valueStyle),
        if (fare > 0) ...[
          const SizedBox(width: 12),
          Icon(Icons.payments_outlined, size: 13 * scale, color: Colors.grey),
          const SizedBox(width: 3),
          Text('Fare ', style: labelStyle),
          Text(AppFormatters.fare(fare), style: valueStyle),
        ],
      ],
    );
  }

  List<Widget> _buildLegRows() {
    final iconSz = 18.0 * scale;
    return JourneyUtils.enrichLegs(journey, data).map((leg) {
      if (leg.isWalking) {
        String dest;
        if (leg.toStopId == '__DESTINATION__') {
          dest = 'Destination';
        } else {
          dest = data.stops[leg.toStopId]?.name ??
              data.stops[leg.fromStopId]?.name ??
              'Stop';
        }
        final distM = (leg.distance ?? 0).toStringAsFixed(0);
        return _buildLegRow(
          Icon(Icons.directions_walk, size: iconSz, color: Colors.grey),
          'Walk ${distM}m to $dest',
          bold: false,
        );
      }
      final route = data.routes[leg.routeId];
      final dist = JourneyUtils.legDistanceMeters(leg, data);
      final distText = ' · ${AppFormatters.distance(dist)}';
      return _buildLegRow(
        transitIcon(route?.transitType, iconSz),
        'Take ${route?.displayName ?? 'Unknown'} to ${data.stops[leg.toStopId]?.name}$distText',
        bold: true,
      );
    }).toList();
  }

  Widget _buildOverview() {
    final iconSz = 20.0 * scale;
    final legs = JourneyUtils.enrichLegs(journey, data);
    final items = <Widget>[];
    for (int i = 0; i < legs.length; i++) {
      final leg = legs[i];
      final dist = JourneyUtils.legDistanceMeters(leg, data);
      final Widget icon = leg.isWalking
          ? Icon(Icons.directions_walk, size: iconSz, color: Colors.grey)
          : transitIcon(data.routes[leg.routeId]?.transitType, iconSz);

      items.add(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            icon,
            const SizedBox(height: 3),
            Text(
              AppFormatters.distance(dist),
              style: TextStyle(fontSize: 10 * scale, color: Colors.grey),
            ),
          ],
        ),
      );
      if (i < legs.length - 1) {
        items.add(Padding(
          padding: EdgeInsets.only(bottom: 14 * scale),
          child: Icon(
            Icons.chevron_right,
            size: 14 * scale,
            color: Colors.grey,
          ),
        ));
      }
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: items),
    );
  }

  Widget _buildLegRow(Widget leading, String text, {bool bold = false}) {
    final iconSz = 20.0 * scale;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: Row(
        children: [
          SizedBox(width: iconSz, height: iconSz, child: leading),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13 * scale,
                fontWeight: bold ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
