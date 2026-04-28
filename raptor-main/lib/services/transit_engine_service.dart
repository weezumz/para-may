import 'package:flutter/foundation.dart';

import '../engine/raptor.dart';
import '../engine/transit_data.dart';
import 'supabase_gtfs_service.dart';

class TransitEngineSnapshot {
  final GtfsData gtfs;
  final TransitData data;
  final Raptor raptor;

  const TransitEngineSnapshot({
    required this.gtfs,
    required this.data,
    required this.raptor,
  });
}

class TransitEngineService {
  TransitEngineService._();
  static final TransitEngineService _instance = TransitEngineService._();
  factory TransitEngineService() => _instance;

  TransitEngineSnapshot? _cache;
  Future<TransitEngineSnapshot>? _inFlight;

  TransitEngineSnapshot? get cachedSnapshot => _cache;

  void clear() {
    _cache = null;
    _inFlight = null;
  }

  Future<TransitEngineSnapshot> load({
    void Function(String)? onProgress,
    bool forceRefresh = false,
  }) {
    if (_cache != null && !forceRefresh) {
      return Future.value(_cache!);
    }

    if (!forceRefresh) {
      final inFlight = _inFlight;
      if (inFlight != null) return inFlight;
    }

    final future = _load(
      onProgress: onProgress,
      forceRefresh: forceRefresh,
    );
    if (!forceRefresh) {
      _inFlight = future;
      future.whenComplete(() {
        if (identical(_inFlight, future)) {
          _inFlight = null;
        }
      });
    }
    return future;
  }

  Future<TransitEngineSnapshot?> rebuildFromCachedGtfs() async {
    final gtfs = SupabaseGtfsService().cachedData;
    if (gtfs == null) return null;
    return _buildSnapshot(gtfs);
  }

  Future<TransitEngineSnapshot> _load({
    void Function(String)? onProgress,
    required bool forceRefresh,
  }) async {
    final gtfs = await SupabaseGtfsService().loadAll(
      onProgress: onProgress,
      forceRefresh: forceRefresh,
    );
    return _buildSnapshot(gtfs);
  }

  Future<TransitEngineSnapshot> _buildSnapshot(GtfsData gtfs) async {
    final data = await compute(buildTransitDataFromGtfs, gtfs);
    final snapshot = TransitEngineSnapshot(
      gtfs: gtfs,
      data: data,
      raptor: Raptor(data),
    );
    _cache = snapshot;
    return snapshot;
  }
}

TransitData buildTransitDataFromGtfs(GtfsData gtfs) {
  return TransitData(
    stops: gtfs.stops,
    routes: gtfs.routes,
    trips: gtfs.trips,
    stopTimes: gtfs.stopTimes,
    shapes: gtfs.shapes,
  );
}
