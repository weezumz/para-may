import '../models/models.dart';
import 'transit_data.dart';

class _RaptorConfig {
  final double transferPenalty;
  final double todaTransferPenalty;
  final double transitCostWeight;
  final double trainCostDivisor;
  final double busCostDivisor;
  final double tricycleCostDivisor;
  final double maxOriginWalkMeters;
  final double maxFinalWalkMeters;
  final double maxDirectWalkMeters;
  final double maxTotalWalkMeters;
  final int maxResults;

  const _RaptorConfig({
    required this.transferPenalty,
    required this.todaTransferPenalty,
    required this.transitCostWeight,
    required this.trainCostDivisor,
    required this.busCostDivisor,
    required this.tricycleCostDivisor,
    required this.maxOriginWalkMeters,
    required this.maxFinalWalkMeters,
    required this.maxDirectWalkMeters,
    required this.maxTotalWalkMeters,
    required this.maxResults,
  });

  // Balanced default — used for the "Can't find this vehicle?" alternative search
  static const balanced = _RaptorConfig(
    transferPenalty: 500.0,
    todaTransferPenalty: 150.0,
    transitCostWeight: 0.05,
    trainCostDivisor: 1.7,
    busCostDivisor: 1.0,
    tricycleCostDivisor: 1.3,
    maxOriginWalkMeters: 1000.0,
    maxFinalWalkMeters: 1200.0,
    maxDirectWalkMeters: 900.0,
    maxTotalWalkMeters: 2200.0,
    maxResults: 3,
  );

  // Cost weights approximate real travel time so the algorithm naturally picks
  // the route that gets you there soonest, even if it requires more transfers.
  // Walking = 1 m-unit/m. Jeepney ≈ 0.48 (80/167 m/min ratio), train ≈ 0.12,
  // bus ≈ 0.40. Transfer penalty ≈ 3-min wait (3 × 80 = 240).
  static const fastest = _RaptorConfig(
    transferPenalty: 240.0,
    todaTransferPenalty: 50.0, // lower penalty = tricycles board more readily
    transitCostWeight: 0.48,
    trainCostDivisor: 4.0,
    busCostDivisor: 1.2,
    tricycleCostDivisor: 1.6,
    maxOriginWalkMeters: 1000.0,
    maxFinalWalkMeters: 1200.0,
    maxDirectWalkMeters: 800.0,
    maxTotalWalkMeters: 2200.0,
    maxResults: 2,
  );

  // High transfer penalty (each boarding = separate fare), and trains are NOT
  // discounted because their fare per km is higher than jeepneys/buses.
  static const cheapest = _RaptorConfig(
    transferPenalty: 1200.0,
    todaTransferPenalty: 300.0,
    transitCostWeight: 0.08,
    trainCostDivisor: 0.7,
    busCostDivisor: 0.9,
    tricycleCostDivisor: 0.55,
    maxOriginWalkMeters: 1200.0,
    maxFinalWalkMeters: 1500.0,
    maxDirectWalkMeters: 700.0,
    maxTotalWalkMeters: 2400.0,
    maxResults: 2,
  );

  // Extremely high transfer penalty so the algorithm strongly prefers a single
  // long jeepney or bus leg over any combination that requires changing vehicles.
  static const conventional = _RaptorConfig(
    transferPenalty: 2000.0,
    todaTransferPenalty: 400.0,
    transitCostWeight: 0.03,
    trainCostDivisor: 1.7,
    busCostDivisor: 1.0,
    tricycleCostDivisor: 1.1,
    maxOriginWalkMeters: 900.0,
    maxFinalWalkMeters: 900.0,
    maxDirectWalkMeters: 700.0,
    maxTotalWalkMeters: 1800.0,
    maxResults: 2,
  );
}

class Raptor {
  final TransitData data;
  static const int infinity = 1000000;

  // ── Non-cost algorithm constants ────────────────────────────────────────
  static const double _walkCircuityFactor = 1.4;
  static const double _originSearchRadius = 800.0;
  static const double _originRadiusStep = 250.0;
  static const double _maxSingleWalkLegMeters = 1500.0;
  static const int _maxRounds = 6;
  static const int _maxCandidatesPerRoute = 5;
  // ────────────────────────────────────────────────────────────────────────

  // ── Train schedule awareness ────────────────────────────────────────────
  // Based on actual Manila train operating hours (2025):
  //   LRT-1: Weekday 4:30 AM – 10:30 PM | Weekend 5:00 AM – 9:30 PM
  //   LRT-2: Weekday 4:50 AM – 10:00 PM | Weekend 4:50 AM – 9:30 PM
  //   MRT-3: Weekday 5:00 AM – 11:00 PM | Weekend 5:00 AM – 9:30 PM
  // Simplified: exclude train routes before opening or after closing.
  static bool _trainsRunning() {
    final now = DateTime.now();
    final hour = now.hour;
    final minute = now.minute;
    final timeMinutes = hour * 60 + minute; // e.g. 4:30 AM = 270
    final isWeekday =
        now.weekday >= DateTime.monday && now.weekday <= DateTime.friday;

    if (isWeekday) {
      // Weekday: 4:30 AM (270) to 10:00 PM (1320)
      return timeMinutes >= 270 && timeMinutes <= 1320;
    } else {
      // Weekend: 5:00 AM (300) to 9:00 PM (1260)
      return timeMinutes >= 300 && timeMinutes <= 1260;
    }
  }
  // ────────────────────────────────────────────────────────────────────────

  Raptor(this.data);

  /// Balanced search — used for the "Can't find this vehicle?" fallback.
  List<Journey> search(
    double oLat,
    double oLon,
    double dLat,
    double dLon, {
    String? excludeRouteId,
  }) => _searchWithConfig(
    _RaptorConfig.balanced,
    oLat,
    oLon,
    dLat,
    dLon,
    excludeRouteId: excludeRouteId,
  );

  /// Time-optimised search — minimises actual travel time.
  List<Journey> searchFastest(
    double oLat,
    double oLon,
    double dLat,
    double dLon,
  ) => _searchWithConfig(_RaptorConfig.fastest, oLat, oLon, dLat, dLon);

  /// Fare-optimised search — minimises total cost of boarding.
  List<Journey> searchCheapest(
    double oLat,
    double oLon,
    double dLat,
    double dLon,
  ) => _searchWithConfig(_RaptorConfig.cheapest, oLat, oLon, dLat, dLon);

  /// Transfer-minimising search — prefers a single long jeepney/bus leg.
  List<Journey> searchConventional(
    double oLat,
    double oLon,
    double dLat,
    double dLon,
  ) => _searchWithConfig(_RaptorConfig.conventional, oLat, oLon, dLat, dLon);

  List<Journey> _searchWithConfig(
    _RaptorConfig config,
    double oLat,
    double oLon,
    double dLat,
    double dLon, {
    String? excludeRouteId,
  }) {
    final inf = infinity.toDouble();
    final bestCostOverall = <String, double>{};
    final roundCosts = List.generate(
      _maxRounds + 1,
      (_) => <String, double>{},
    );

    final parents = <String, _Parent>{};

    // --- Initial Walking Phase (Origin -> Stops) ---
    List<Transfer> originNearby = [];
    final maxOriginSearchRadius =
        config.maxOriginWalkMeters / _walkCircuityFactor;
    double currentOriginRadius = _originSearchRadius < maxOriginSearchRadius
        ? _originSearchRadius
        : maxOriginSearchRadius;

    while (originNearby.isEmpty &&
        currentOriginRadius <= maxOriginSearchRadius) {
      originNearby = data.findNearbyStops(oLat, oLon, currentOriginRadius);
      originNearby = originNearby
          .where(
            (transfer) =>
                transfer.distance * _walkCircuityFactor <=
                config.maxOriginWalkMeters,
          )
          .toList();
      if (originNearby.isEmpty) {
        currentOriginRadius += _originRadiusStep;
      }
    }

    var markedStops = <String>{};
    for (var transfer in originNearby) {
      final realWalkingDist = transfer.distance * _walkCircuityFactor;
      bestCostOverall[transfer.toStopId] = realWalkingDist;
      roundCosts[0][transfer.toStopId] = realWalkingDist;
      parents[transfer.toStopId] = _Parent(
        fromStopId: "__ORIGIN__",
        routeId: null,
        distance: realWalkingDist,
      );
      markedStops.add(transfer.toStopId);
    }

    var currentRound = 0;

    final candidates = <String, _ResultMeta>{};
    final destinationNearby = data.findNearbyStops(
      dLat,
      dLon,
      config.maxFinalWalkMeters / _walkCircuityFactor,
    );
    final fallbackDestinationNearby = data.findNearbyStops(
      dLat,
      dLon,
      config.maxFinalWalkMeters / _walkCircuityFactor,
    );

    // --- Direct Walk Option ---
    final directWalkDist =
        data.distance(oLat, oLon, dLat, dLon) * _walkCircuityFactor;
    if (directWalkDist <= config.maxDirectWalkMeters) {
      candidates["__DIRECT__"] = _ResultMeta(
        stopId: "__DIRECT__",
        totalCost: directWalkDist,
        finalDist: directWalkDist,
        parents: {},
      );
    }

    // Pre-compute train availability once per search (not per iteration)
    final trainsAvailable = _trainsRunning();

    while (markedStops.isNotEmpty && currentRound < _maxRounds) {
      currentRound++;

      final routesToProcess = <String, String>{};
      for (var stopId in markedStops) {
        final routes = data.routesByStop[stopId] ?? [];
        for (var rid in routes) {
          if (rid == excludeRouteId) continue;
          // Skip train routes outside operating hours
          if (!trainsAvailable && _routeTransitType(rid) == TransitType.train) {
            continue;
          }
          final stopIndices = data.stopIndexByRoute[rid]!;
          final stopIdx = stopIndices[stopId];
          if (stopIdx == null) continue;
          if (routesToProcess.containsKey(rid)) {
            final eStopId = routesToProcess[rid]!;
            final existingStopIdx = stopIndices[eStopId] ?? 1073741824;
            if (stopIdx < existingStopIdx) {
              routesToProcess[rid] = stopId;
            }
          } else {
            routesToProcess[rid] = stopId;
          }
        }
      }

      markedStops.clear();

      for (var entry in routesToProcess.entries) {
        final routeId = entry.key;
        final startStopId = entry.value;
        final stops = data.stopsByRoute[routeId]!;
        final dists = data.routeDistances[routeId]!;
        final startIdx = data.stopIndexByRoute[routeId]?[startStopId];
        if (startIdx == null) continue;

        bool boarding = false;
        String? boardingStopId;
        double costAtBoarding = inf;
        double distAtBoarding = 0.0;

        for (int i = startIdx; i < stops.length; i++) {
          final stopId = stops[i];
          final currentDistOnRoute = dists[i];

          // 1. Can we board here?
          final prevRoundCost = roundCosts[currentRound - 1][stopId] ?? inf;
          if (prevRoundCost < infinity) {
            final isTricycle =
                _routeTransitType(routeId) == TransitType.tricycle;
            final penalty = currentRound > 1
                ? (isTricycle
                      ? config.todaTransferPenalty
                      : config.transferPenalty)
                : 0.0;
            final potentialBoardingCost = prevRoundCost + penalty;
            if (!boarding || potentialBoardingCost < costAtBoarding) {
              boarding = true;
              boardingStopId = stopId;
              costAtBoarding = potentialBoardingCost;
              distAtBoarding = currentDistOnRoute;
            }
          }

          // 2. Traversal
          if (boarding && stopId != boardingStopId) {
            final transitDist = currentDistOnRoute - distAtBoarding;

            final transitType = _routeTransitType(routeId);
            final isTrain = transitType == TransitType.train;
            final isBus = transitType == TransitType.bus;
            final isTricycle = transitType == TransitType.tricycle;
            final effectiveWeight = isTrain
                ? (config.transitCostWeight / config.trainCostDivisor)
                : isBus
                ? (config.transitCostWeight / config.busCostDivisor)
                : isTricycle
                ? (config.transitCostWeight / config.tricycleCostDivisor)
                : config.transitCostWeight;

            final arrivalCost =
                costAtBoarding + (transitDist * effectiveWeight);

            if (arrivalCost < (bestCostOverall[stopId] ?? inf)) {
              bestCostOverall[stopId] = arrivalCost;
              roundCosts[currentRound][stopId] = arrivalCost;
              parents[stopId] = _Parent(
                fromStopId: boardingStopId!,
                routeId: routeId,
              );
              markedStops.add(stopId);
            }
          }
        }
      }

      // --- Walking Transfers Phase (Stop -> Stop) ---
      final newlyMarkedByWalk = <String>{};
      for (var stopId in markedStops) {
        final stopTransfers = data.transfers[stopId] ?? [];
        for (var transfer in stopTransfers) {
          final realTransferDist = transfer.distance * _walkCircuityFactor;
          final newTotalCost =
              (bestCostOverall[stopId] ?? inf) + realTransferDist;
          if (newTotalCost < (bestCostOverall[transfer.toStopId] ?? inf)) {
            bestCostOverall[transfer.toStopId] = newTotalCost;
            roundCosts[currentRound][transfer.toStopId] = newTotalCost;
            parents[transfer.toStopId] = _Parent(
              fromStopId: stopId,
              routeId: null,
              distance: realTransferDist,
            );
            newlyMarkedByWalk.add(transfer.toStopId);
          }
        }
      }
      markedStops.addAll(newlyMarkedByWalk);

      // --- Final Walking Check (Stop -> Destination) ---
      final roundReachable = <_ResultMeta>[];

      for (final transfer in destinationNearby) {
        final stopId = transfer.toStopId;
        final costToStop = roundCosts[currentRound][stopId] ?? inf;
        if (costToStop >= infinity) continue;

        final finalWalk = transfer.distance * _walkCircuityFactor;
        if (finalWalk > config.maxFinalWalkMeters ||
            finalWalk > _maxSingleWalkLegMeters) {
          continue;
        }
        roundReachable.add(
          _ResultMeta(
            stopId: stopId,
            totalCost: costToStop + finalWalk,
            finalDist: finalWalk,
            parents: Map.from(parents),
          ),
        );
      }

      roundReachable.sort((a, b) => a.totalCost.compareTo(b.totalCost));

      final seenRoutesThisRound = <String>{};
      for (final meta in roundReachable) {
        final arrivalRoute = parents[meta.stopId]?.routeId ?? 'walk';
        final boardingStop = parents[meta.stopId]?.fromStopId ?? 'none';
        final key = '${arrivalRoute}__$boardingStop';
        if (seenRoutesThisRound.add(key)) {
          candidates['${arrivalRoute}_r$currentRound'] = meta;
        }
        if (seenRoutesThisRound.length >= _maxCandidatesPerRoute) break;
      }
    }

    // --- Exhaustive Fallback ---
    if (candidates.length <= 1) {
      String? fallbackStop;
      double fallbackCost = inf;
      double? fallbackDist;

      for (final transfer in fallbackDestinationNearby) {
        final stopId = transfer.toStopId;
        final costToStop = bestCostOverall[stopId] ?? inf;
        if (costToStop >= infinity) continue;

        final realWalkDist = transfer.distance * _walkCircuityFactor;
        if (realWalkDist > config.maxFinalWalkMeters ||
            realWalkDist > _maxSingleWalkLegMeters) {
          continue;
        }
        final totalCost = costToStop + realWalkDist;
        if (totalCost < fallbackCost) {
          fallbackCost = totalCost;
          fallbackStop = stopId;
          fallbackDist = realWalkDist;
        }
      }
      if (fallbackStop != null) {
        candidates["fallback"] = _ResultMeta(
          stopId: fallbackStop,
          totalCost: fallbackCost,
          finalDist: fallbackDist!,
          parents: Map.from(parents),
        );
      }
    }

    // --- Reconstruct Results ---
    final allJourneys = <Journey>[];
    final seenFingerprints = <String>{};

    final sortedMetas = candidates.values.toList()
      ..sort((a, b) => a.totalCost.compareTo(b.totalCost));

    for (var meta in sortedMetas) {
      Journey journey;
      if (meta.stopId == "__DIRECT__") {
        journey = Journey([
          Leg(
            fromStopId: "__ORIGIN__",
            toStopId: "__DESTINATION__",
            startTime: 0,
            endTime: 0,
            isWalking: true,
            distance: meta.finalDist,
          ),
        ]);
      } else {
        journey = _reconstructSingleJourney(
          meta.stopId,
          meta.finalDist,
          meta.parents,
        );
      }

      journey = _mergeRepeatedTricycleBoardings(journey);

      if (!_isJourneyValid(journey, config)) continue;

      final fingerprint = journey.legs
          .where((l) => !l.isWalking && l.routeId != null)
          .map((l) => l.routeId!)
          .join('|');
      final fpKey = fingerprint.isEmpty
          ? 'direct_walk_${allJourneys.length}'
          : fingerprint;
      if (!seenFingerprints.add(fpKey)) continue;

      allJourneys.add(journey);
      if (allJourneys.length >= config.maxResults) break;
    }

    return allJourneys;
  }

  bool _isJourneyValid(Journey journey, _RaptorConfig config) {
    if (journey.legs.isEmpty) return false;
    var totalWalkMeters = 0.0;
    for (final leg in journey.legs) {
      if (leg.isWalking || leg.routeId == null) {
        final walkMeters = leg.distance ?? 0;
        totalWalkMeters += walkMeters;
        if (walkMeters > _maxSingleWalkLegMeters) return false;
        if (totalWalkMeters > config.maxTotalWalkMeters) return false;
        continue;
      }
      if (leg.fromStopId == '__ORIGIN__' || leg.toStopId == '__DESTINATION__') {
        continue;
      }
      if (!data.routes.containsKey(leg.routeId)) return false;
      if (!data.stops.containsKey(leg.fromStopId)) return false;
      if (!data.stops.containsKey(leg.toStopId)) return false;
    }
    return true;
  }

  Journey _mergeRepeatedTricycleBoardings(Journey journey) {
    if (journey.legs.length < 3) return journey;

    final result = <Leg>[];
    var i = 0;
    while (i < journey.legs.length) {
      final leg = journey.legs[i];
      if (leg.isWalking ||
          leg.routeId == null ||
          _routeTransitType(leg.routeId!) != TransitType.tricycle) {
        result.add(leg);
        i++;
        continue;
      }

      var merged = leg;
      var scan = i + 1;
      while (scan < journey.legs.length) {
        var nextTransitIndex = -1;
        for (var j = scan; j < journey.legs.length; j++) {
          final candidate = journey.legs[j];
          if (!candidate.isWalking && candidate.routeId != null) {
            nextTransitIndex = j;
            break;
          }
        }
        if (nextTransitIndex == -1) break;

        final nextTransit = journey.legs[nextTransitIndex];
        if (nextTransit.routeId != merged.routeId ||
            _routeTransitType(nextTransit.routeId!) != TransitType.tricycle) {
          break;
        }

        merged = Leg(
          fromStopId: merged.fromStopId,
          toStopId: nextTransit.toStopId,
          startTime: merged.startTime,
          endTime: nextTransit.endTime,
          tripId: merged.tripId ?? nextTransit.tripId,
          routeId: merged.routeId,
        );
        scan = nextTransitIndex + 1;
      }

      result.add(merged);
      i = scan;
    }

    return Journey(result);
  }

  TransitType _routeTransitType(String routeId) {
    final routeType = data.routes[routeId]?.transitType;
    if (routeType != null) return routeType;

    final upper = routeId.toUpperCase();
    if (upper.startsWith('ROUTE')) return TransitType.train;
    if (upper.contains('PUB')) return TransitType.bus;
    if (upper.startsWith('TODA_') || upper.contains('TRIC')) {
      return TransitType.tricycle;
    }
    return TransitType.jeepney;
  }

  Journey _reconstructSingleJourney(
    String lastStopId,
    double lastDist,
    Map<String, _Parent> parents,
  ) {
    final legs = <Leg>[];

    legs.add(
      Leg(
        fromStopId: lastStopId,
        toStopId: "__DESTINATION__",
        startTime: 0,
        endTime: 0,
        isWalking: true,
        distance: lastDist,
      ),
    );

    String? currentStopId = lastStopId;
    while (currentStopId != "__ORIGIN__") {
      final parent = parents[currentStopId];
      if (parent == null) break;

      final isWalking = parent.routeId == null;
      legs.insert(
        0,
        Leg(
          fromStopId: parent.fromStopId,
          toStopId: currentStopId!,
          startTime: 0,
          endTime: 0,
          routeId: parent.routeId,
          isWalking: isWalking,
          distance: parent.distance,
        ),
      );
      currentStopId = parent.fromStopId;
    }

    return Journey(legs);
  }
}

class _ResultMeta {
  final String stopId;
  final double totalCost;
  final double finalDist;
  final Map<String, _Parent> parents;

  _ResultMeta({
    required this.stopId,
    required this.totalCost,
    required this.finalDist,
    required this.parents,
  });
}

class _Parent {
  final String fromStopId;
  final String? routeId;
  final double? distance;

  _Parent({required this.fromStopId, this.routeId, this.distance});
}
