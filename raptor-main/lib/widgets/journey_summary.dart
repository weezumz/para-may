import 'package:flutter/material.dart';

import '../engine/transit_data.dart';
import '../models/models.dart';
import '../services/journey_display_service.dart';
import '../ui/para_colors.dart';

class JourneyLegFlowRow extends StatelessWidget {
  final List<Leg> legs;
  final TransitData routeData;

  const JourneyLegFlowRow({
    super.key,
    required this.legs,
    required this.routeData,
  });

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    for (int i = 0; i < legs.length; i++) {
      final leg = legs[i];
      Color bg;
      Color fg;
      String label;
      if (leg.isWalking) {
        bg = ParaColors.walkBg;
        fg = ParaColors.walkText;
        label = 'Walk';
      } else {
        final route = routeData.routes[leg.routeId];
        final type = route?.transitType;
        final routeTag = JourneyDisplay.routeTag(route);
        switch (type) {
          case TransitType.train:
            bg = ParaColors.trainBg;
            fg = ParaColors.trainText;
            label = routeTag.isNotEmpty ? routeTag : 'Train';
            break;
          case TransitType.uvExpress:
            bg = ParaColors.uvBg;
            fg = ParaColors.uvText;
            label = routeTag.isNotEmpty ? 'UV: $routeTag' : 'UV';
            break;
          case TransitType.bus:
            bg = ParaColors.busBg;
            fg = ParaColors.busText;
            label = 'Bus: $routeTag';
            break;
          case TransitType.jeepney:
            bg = ParaColors.jeepneyBg;
            fg = ParaColors.jeepneyText;
            label = 'Jeep: $routeTag';
            break;
          case TransitType.tricycle:
            bg = ParaColors.tricycleBg;
            fg = ParaColors.tricycleText;
            label = 'Tricycle';
            break;
          default:
            bg = ParaColors.walkBg;
            fg = ParaColors.walkText;
            label = 'Transit';
        }
      }
      children.add(
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: fg,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      );
      if (i < legs.length - 1) {
        children.add(
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 2),
            child: Text(
              '\u2192',
              style: TextStyle(fontSize: 11, color: ParaColors.border),
            ),
          ),
        );
      }
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: children),
    );
  }
}

class JourneyStats extends StatelessWidget {
  final Journey journey;
  final TransitData routeData;
  final JourneyLegEnricher legEnricher;
  final String commuterType;
  final int? mapboxEtaMinutes;
  final bool isFetchingEta;

  const JourneyStats({
    super.key,
    required this.journey,
    required this.routeData,
    required this.legEnricher,
    required this.commuterType,
    required this.mapboxEtaMinutes,
    required this.isFetchingEta,
  });

  @override
  Widget build(BuildContext context) {
    final legs = legEnricher.enrich(journey, routeData);
    double totalDist = 0;
    double walkDist = 0;
    double totalTime = 0;

    for (final leg in legs) {
      final d = JourneyDisplay.legDistanceMeters(leg, routeData);
      totalDist += d;
      if (leg.isWalking) {
        walkDist += d;
        totalTime += d / 80.0;
      } else {
        final transitType = routeData.routes[leg.routeId]?.transitType;
        final speed = switch (transitType) {
          TransitType.train => 667.0,
          TransitType.uvExpress => 233.0,
          TransitType.bus => 200.0,
          TransitType.tricycle => 200.0,
          TransitType.jeepney || null => 167.0,
        };
        totalTime += d / speed;
      }
    }

    final fare = JourneyDisplay.calcJourneyFare(
      journey: journey,
      routeData: routeData,
      commuterType: commuterType,
    );
    final staticEtaMin = totalTime.ceil();

    final mapboxEta = mapboxEtaMinutes;
    String etaLabel;
    Color etaColor;
    if (mapboxEta != null) {
      etaLabel = '$mapboxEta min \u{1F534}';
      etaColor = const Color(0xFF0A84FF);
    } else {
      etaLabel = '~$staticEtaMin min';
      etaColor = ParaColors.primary;
    }

    final discountLabel = switch (commuterType) {
      'student' => 'Student discount applied',
      'senior' => 'Senior discount applied',
      'pwd' => 'PWD discount applied',
      _ => null,
    };

    Widget statChip(
      IconData icon,
      String value,
      Color iconColor, {
      bool loading = false,
    }) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: iconColor),
          const SizedBox(width: 3),
          if (loading)
            SizedBox(
              width: 10,
              height: 10,
              child: CircularProgressIndicator(
                strokeWidth: 1.5,
                color: iconColor,
              ),
            )
          else
            Text(
              value,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: (mapboxEta != null && icon == Icons.access_time_rounded)
                    ? etaColor
                    : ParaColors.textSecondary,
              ),
            ),
        ],
      );
    }

    const sep = Text(
      ' \u00B7 ',
      style: TextStyle(fontSize: 12, color: ParaColors.border),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            statChip(
              Icons.access_time_rounded,
              etaLabel,
              etaColor,
              loading: isFetchingEta,
            ),
            sep,
            statChip(
              Icons.swap_calls,
              JourneyDisplay.formatDistance(totalDist),
              ParaColors.textTertiary,
            ),
            sep,
            statChip(
              Icons.directions_walk,
              JourneyDisplay.formatDistance(walkDist),
              ParaColors.textTertiary,
            ),
            if (fare > 0) ...[
              sep,
              statChip(
                Icons.receipt_outlined,
                '\u20B1${fare.ceil()}',
                ParaColors.green,
              ),
            ],
          ],
        ),
        if (mapboxEta != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Row(
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: const BoxDecoration(
                    color: Color(0xFFFF3B30),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 4),
                const Text(
                  'Live ETA from Mapbox',
                  style: TextStyle(
                    fontSize: 10,
                    color: ParaColors.textTertiary,
                  ),
                ),
              ],
            ),
          ),
        if (discountLabel != null && fare > 0)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Row(
              children: [
                const Icon(
                  Icons.sell_outlined,
                  size: 11,
                  color: ParaColors.green,
                ),
                const SizedBox(width: 3),
                Text(
                  discountLabel,
                  style: const TextStyle(fontSize: 11, color: ParaColors.green),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class JourneyOverview extends StatelessWidget {
  final List<Leg> legs;
  final TransitData routeData;
  final String commuterType;

  const JourneyOverview({
    super.key,
    required this.legs,
    required this.routeData,
    required this.commuterType,
  });

  @override
  Widget build(BuildContext context) {
    const iconSz = 20.0;
    final items = <Widget>[];

    for (int i = 0; i < legs.length; i++) {
      final leg = legs[i];
      final dist = JourneyDisplay.legDistanceMeters(leg, routeData);

      Widget icon;
      if (leg.isWalking) {
        icon = const Icon(
          Icons.directions_walk,
          size: iconSz,
          color: Colors.grey,
        );
      } else {
        final transitType = routeData.routes[leg.routeId]?.transitType;
        icon = transitType != null
            ? _transitIcon(transitType, iconSz)
            : const Icon(
                Icons.directions_transit,
                size: iconSz,
                color: ParaColors.primary,
              );
      }

      final routeDisplayName = leg.isWalking
          ? null
          : routeData.routes[leg.routeId]?.displayName;
      final legFare = leg.isWalking
          ? 0.0
          : JourneyDisplay.calcLegFare(
              leg: leg,
              routeData: routeData,
              commuterType: commuterType,
            );
      items.add(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            icon,
            const SizedBox(height: 3),
            Text(
              JourneyDisplay.formatDistance(dist),
              style: const TextStyle(fontSize: 10, color: Colors.grey),
            ),
            if (routeDisplayName != null) ...[
              const SizedBox(height: 2),
              SizedBox(
                width: 88,
                child: Text(
                  routeDisplayName,
                  style: const TextStyle(
                    fontSize: 10,
                    color: ParaColors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
            if (legFare > 0) ...[
              const SizedBox(height: 2),
              Text(
                '\u20B1${legFare.ceil()}',
                style: const TextStyle(
                  fontSize: 10,
                  color: ParaColors.green,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ],
        ),
      );

      if (i < legs.length - 1) {
        items.add(
          const Padding(
            padding: EdgeInsets.only(bottom: 14),
            child: Icon(Icons.chevron_right, size: 14, color: Colors.grey),
          ),
        );
      }
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: items,
      ),
    );
  }
}

class JourneyStepList extends StatelessWidget {
  final List<Leg> legs;
  final TransitData routeData;
  final String commuterType;

  const JourneyStepList({
    super.key,
    required this.legs,
    required this.routeData,
    required this.commuterType,
  });

  @override
  Widget build(BuildContext context) {
    const iconSz = 18.0;
    final rows = <Widget>[];

    for (int i = 0; i < legs.length; i++) {
      final leg = legs[i];
      final dist = JourneyDisplay.legDistanceMeters(leg, routeData);
      final distLabel = JourneyDisplay.formatDistance(dist);

      final toStopName = leg.toStopId == '__DESTINATION__'
          ? 'Destination'
          : (routeData.stops[leg.toStopId]?.name ?? 'Destination');

      Widget icon;
      String description;

      if (leg.isWalking) {
        icon = const Icon(
          Icons.directions_walk,
          size: iconSz,
          color: Colors.grey,
        );
        description = 'Walk $distLabel to $toStopName';
      } else {
        final route = routeData.routes[leg.routeId];
        final transitType = route?.transitType;
        icon = transitType != null
            ? _transitIcon(transitType, iconSz)
            : const Icon(
                Icons.directions_transit,
                size: iconSz,
                color: ParaColors.primary,
              );

        final routeName =
            route?.longName ?? route?.shortName ?? leg.routeId ?? '';
        description = 'Take $routeName to $toStopName · $distLabel';
      }

      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: icon,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                description,
                style: TextStyle(
                  fontSize: 12,
                  color: leg.isWalking ? Colors.grey : ParaColors.textPrimary,
                  fontWeight: leg.isWalking
                      ? FontWeight.normal
                      : FontWeight.w500,
                ),
                softWrap: true,
              ),
            ),
          ],
        ),
      );

      if (i < legs.length - 1) {
        rows.add(const SizedBox(height: 8));
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: rows,
    );
  }
}

Widget _transitIcon(TransitType type, double size) {
  if (type == TransitType.uvExpress) {
    return Icon(type.icon, size: size, color: ParaColors.uvText);
  }
  return Image.asset(
    type.assetPath,
    width: size,
    height: size,
    fit: BoxFit.contain,
  );
}
