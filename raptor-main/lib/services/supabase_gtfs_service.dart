import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/models.dart';

typedef GtfsData = ({
  Map<String, Stop> stops,
  Map<String, PuvRoute> routes,
  List<Trip> trips,
  List<StopTime> stopTimes,
  Map<String, List<List<double>>> shapes,
});

class SupabaseGtfsService {
  SupabaseGtfsService._();
  static final SupabaseGtfsService _instance = SupabaseGtfsService._();
  factory SupabaseGtfsService() => _instance;

  static const int _pageSize = 1000;

  // In-memory cache — cleared when the app restarts.
  GtfsData? _cache;
  Future<GtfsData>? _loadInFlight;

  GtfsData? get cachedData => _cache;

  void clearMemoryCache() {
    _cache = null;
    _loadInFlight = null;
  }

  // ---------------------------------------------------------------------------
  // Stale-while-revalidate helpers
  // ---------------------------------------------------------------------------

  /// Incremented every time a background refresh completes successfully.
  /// UI widgets can listen to this to know when fresh data is available.
  final ValueNotifier<int> refreshCount = ValueNotifier<int>(0);

  /// `true` when the core disk cache files exist. Shapes are optional because
  /// they can load after route search is ready.
  bool _hasDiskCache = false;
  bool get hasDiskCache => _hasDiskCache;

  /// Pre-check whether the disk cache exists. Call early (e.g. in main)
  /// so [hasDiskCache] is accurate before the first [loadAll].
  Future<void> checkDiskCache() async {
    final dir = await getApplicationDocumentsDirectory();
    final path = dir.path;
    _hasDiskCache =
        File('$path/gtfs_stops.json').existsSync() &&
        File('$path/gtfs_routes.json').existsSync() &&
        File('$path/gtfs_trips.json').existsSync() &&
        File('$path/gtfs_stop_times.json').existsSync();
  }

  /// Whether a background refresh is currently in progress.
  bool _isBackgroundRefreshing = false;
  bool get isBackgroundRefreshing => _isBackgroundRefreshing;
  bool _isDiskShapeLoading = false;

  // ---------------------------------------------------------------------------
  // Public API
  // ---------------------------------------------------------------------------

  /// Fetches all GTFS data with a **stale-while-revalidate** strategy:
  ///
  /// 1. Return in-memory cache if available (instant).
  /// 2. If disk cache exists, load it immediately and return, then kick off
  ///    a silent background refresh from Supabase.
  /// 3. If no disk cache (first launch), fetch from Supabase with progress.
  /// 4. If Supabase fails on first launch, surface the error.
  ///
  /// [forceRefresh] bypasses caches and fetches from Supabase directly
  /// (used by the refresh button and realtime updates).
  Future<GtfsData> loadAll({
    void Function(String)? onProgress,
    bool forceRefresh = false,
  }) {
    if (_cache != null && !forceRefresh) return Future.value(_cache!);

    if (!forceRefresh) {
      final inFlight = _loadInFlight;
      if (inFlight != null) return inFlight;
    }

    final future = _loadAllUncached(
      onProgress: onProgress,
      forceRefresh: forceRefresh,
    );
    if (!forceRefresh) {
      _loadInFlight = future;
      future.whenComplete(() {
        if (identical(_loadInFlight, future)) {
          _loadInFlight = null;
        }
      });
    }
    return future;
  }

  Future<GtfsData> _loadAllUncached({
    void Function(String)? onProgress,
    bool forceRefresh = false,
  }) async {
    // 1. Memory cache — fastest path
    if (_cache != null && !forceRefresh) return _cache!;

    // Force-refresh path: always fetch from Supabase with progress
    if (forceRefresh) {
      return _fetchFromSupabase(onProgress: onProgress);
    }

    // 2. Try disk cache for instant startup (stale-while-revalidate)
    await checkDiskCache();
    if (_hasDiskCache) {
      try {
        onProgress?.call('Loading saved data…');
        _cache = await _readCoreFromDisk();

        _loadShapesFromDiskInBackground();
        _backgroundRefresh();

        return _cache!;
      } catch (_) {
        // Disk read failed — fall through to network fetch
      }
    }

    try {
      onProgress?.call('Loading starter routes...');
      _cache = await _readSeedFromAssets();
      _saveToDisk(_cache!);
      _hasDiskCache = true;
      _backgroundRefresh();
      return _cache!;
    } catch (_) {
      // Seed asset is optional. Fall through to network fetch if it is missing.
    }

    return _fetchFromSupabase(onProgress: onProgress);
  }

  // ---------------------------------------------------------------------------
  // Core fetch & background refresh
  // ---------------------------------------------------------------------------

  /// Full Supabase fetch with optional progress reporting.
  Future<GtfsData> _fetchFromSupabase({
    void Function(String)? onProgress,
  }) async {
    try {
      onProgress?.call('Loading transit data…');

      // Fire all five fetches concurrently; stop_times is the heaviest so
      // it benefits the most from not waiting for the others to finish first.
      final stopsFut = _fetchStops();
      final routesFut = _fetchRoutes();
      final tripsFut = _fetchTrips();
      final stopTimesFut = _fetchStopTimes(onProgress);

      final stops = await stopsFut;
      final routes = await routesFut;
      final trips = await tripsFut;
      final stopTimes = await stopTimesFut;

      _cache = (
        stops: {for (final s in stops) s.id: s},
        routes: {for (final r in routes) r.id: r},
        trips: trips,
        stopTimes: stopTimes,
        shapes: <String, List<List<double>>>{},
      );

      _saveToDisk(_cache!);
      _hasDiskCache = true;
      _loadShapesInBackground();

      return _cache!;
    } catch (networkError) {
      // Network failed — try disk cache as last resort
      onProgress?.call('Offline — loading saved data…');
      try {
        _cache = await _readCoreFromDisk();
        _hasDiskCache = true;
        _loadShapesFromDiskInBackground();
        return _cache!;
      } catch (_) {
        // No disk cache either — surface the original network error
        throw networkError;
      }
    }
  }

  /// Silently refreshes data from Supabase in the background.
  /// Updates in-memory cache + disk cache, then notifies listeners via
  /// [refreshCount].
  void _backgroundRefresh() {
    if (_isBackgroundRefreshing) return; // avoid duplicate refreshes
    _isBackgroundRefreshing = true;

    () async {
      try {
        final stopsFut = _fetchStops();
        final routesFut = _fetchRoutes();
        final tripsFut = _fetchTrips();
        final stopTimesFut = _fetchStopTimes(null);
        final shapesFut = _fetchShapes();

        final stops = await stopsFut;
        final routes = await routesFut;
        final trips = await tripsFut;
        final stopTimes = await stopTimesFut;
        final shapes = await shapesFut;

        _cache = (
          stops: {for (final s in stops) s.id: s},
          routes: {for (final r in routes) r.id: r},
          trips: trips,
          stopTimes: stopTimes,
          shapes: shapes,
        );

        _saveToDisk(_cache!);
        _hasDiskCache = true;

        // Notify UI that fresh data is ready
        refreshCount.value++;
      } catch (e) {
        // Background refresh failed — not critical, stale cache is still valid
        debugPrint('Background GTFS refresh failed: $e');
      } finally {
        _isBackgroundRefreshing = false;
      }
    }();
  }

  void _loadShapesInBackground() {
    () async {
      try {
        final shapes = await _fetchShapes();
        final current = _cache;
        if (current == null) return;
        _cache = (
          stops: current.stops,
          routes: current.routes,
          trips: current.trips,
          stopTimes: current.stopTimes,
          shapes: shapes,
        );
        _saveToDisk(_cache!);
        refreshCount.value++;
      } catch (e) {
        debugPrint('Background shape load failed: $e');
      }
    }();
  }

  void _loadShapesFromDiskInBackground() {
    if (_isDiskShapeLoading || (_cache?.shapes.isNotEmpty ?? false)) return;
    _isDiskShapeLoading = true;

    () async {
      try {
        final shapes = await _readShapesFromDisk();
        if (shapes.isEmpty) return;

        final current = _cache;
        if (current == null || current.shapes.isNotEmpty) return;
        _cache = (
          stops: current.stops,
          routes: current.routes,
          trips: current.trips,
          stopTimes: current.stopTimes,
          shapes: shapes,
        );
        refreshCount.value++;
      } catch (_) {
        // Shape cache is optional. Background Supabase refresh can refill it.
      } finally {
        _isDiskShapeLoading = false;
      }
    }();
  }

  // ---------------------------------------------------------------------------
  // Supabase fetch helpers — paginated to bypass PostgREST row limit
  // ---------------------------------------------------------------------------

  Future<List<Map<String, dynamic>>> _fetchAll(
    String table,
    String columns, {
    Map<String, String> order = const {},
  }) async {
    final all = <Map<String, dynamic>>[];
    int offset = 0;
    while (true) {
      var q = Supabase.instance.client
          .from(table)
          .select(columns)
          .range(offset, offset + _pageSize - 1);
      for (final entry in order.entries) {
        q = q.order(entry.key, ascending: entry.value == 'asc');
      }
      final rows = List<Map<String, dynamic>>.from(await q);
      all.addAll(rows);
      if (rows.length < _pageSize) break;
      offset += _pageSize;
    }
    return all;
  }

  Future<List<Stop>> _fetchStops() async {
    final rows = await _fetchAll(
      'stops',
      'stop_id, stop_name, stop_lat, stop_lon',
    );
    return rows
        .map<Stop>(
          (r) => Stop(
            id: r['stop_id'].toString(),
            name: r['stop_name'] as String,
            lat: (r['stop_lat'] as num).toDouble(),
            lon: (r['stop_lon'] as num).toDouble(),
          ),
        )
        .toList();
  }

  Future<List<PuvRoute>> _fetchRoutes() async {
    final rows = await _fetchAll(
      'routes',
      'route_id, route_short_name, route_long_name, route_type, base_fare, fare_per_km, min_km',
    );
    return rows
        .map<PuvRoute>(
          (r) => PuvRoute(
            id: r['route_id'].toString(),
            shortName: r['route_short_name'] as String?,
            longName: r['route_long_name'] as String?,
            routeType: (r['route_type'] as num?)?.toInt(),
            baseFare: (r['base_fare'] as num?)?.toDouble(),
            farePerKm: (r['fare_per_km'] as num?)?.toDouble(),
            minKm: (r['min_km'] as num?)?.toDouble(),
          ),
        )
        .toList();
  }

  Future<List<Trip>> _fetchTrips() async {
    final rows = await _fetchAll(
      'trips',
      'trip_id, route_id, service_id, shape_id',
    );
    return rows
        .map<Trip>(
          (r) => Trip(
            id: r['trip_id'].toString(),
            routeId: r['route_id'].toString(),
            serviceId: r['service_id']?.toString() ?? 'default',
            shapeId: r['shape_id']?.toString(),
          ),
        )
        .toList();
  }

  Future<List<StopTime>> _fetchStopTimes(
    void Function(String)? onProgress,
  ) async {
    final all = <Map<String, dynamic>>[];
    int offset = 0;

    while (true) {
      onProgress?.call('Preparing transit schedules...');
      final rows = List<Map<String, dynamic>>.from(
        await Supabase.instance.client
            .from('stop_times')
            .select(
              'trip_id, stop_id, arrival_time, departure_time, stop_sequence',
            )
            .range(offset, offset + _pageSize - 1),
      );
      all.addAll(rows);
      if (rows.length < _pageSize) break;
      offset += _pageSize;
    }

    return all.map<StopTime>((r) {
      final arrRaw = r['arrival_time'].toString();
      final depRaw = r['departure_time'].toString();
      return StopTime(
        tripId: r['trip_id'].toString(),
        stopId: r['stop_id'].toString(),
        arrivalTime: TimeUtils.hhmmssToSeconds(
          arrRaw.length >= 8 ? arrRaw.substring(0, 8) : arrRaw,
        ),
        departureTime: TimeUtils.hhmmssToSeconds(
          depRaw.length >= 8 ? depRaw.substring(0, 8) : depRaw,
        ),
        stopSequence: (r['stop_sequence'] as num).toInt(),
      );
    }).toList();
  }

  Future<Map<String, List<List<double>>>> _fetchShapes() async {
    final rows = await _fetchAll(
      'shapes',
      'shape_id, shape_pt_lat, shape_pt_lon, shape_pt_sequence',
      order: {'shape_id': 'asc', 'shape_pt_sequence': 'asc'},
    );

    final result = <String, List<List<double>>>{};
    for (final r in rows) {
      final id = r['shape_id'].toString();
      result.putIfAbsent(id, () => []).add([
        (r['shape_pt_lat'] as num).toDouble(),
        (r['shape_pt_lon'] as num).toDouble(),
      ]);
    }
    return result;
  }

  // ---------------------------------------------------------------------------
  // Disk cache — simple JSON fallback for offline launches
  // ---------------------------------------------------------------------------

  Future<void> _saveToDisk(GtfsData data) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final path = dir.path;

      await Future.wait([
        File('$path/gtfs_stops.json').writeAsString(
          jsonEncode(
            data.stops.values.map((s) => [s.id, s.name, s.lat, s.lon]).toList(),
          ),
        ),
        File('$path/gtfs_routes.json').writeAsString(
          jsonEncode(
            data.routes.values
                .map((r) => [r.id, r.shortName, r.longName, r.routeType])
                .toList(),
          ),
        ),
        File('$path/gtfs_trips.json').writeAsString(
          jsonEncode(
            data.trips
                .map((t) => [t.id, t.routeId, t.serviceId, t.shapeId])
                .toList(),
          ),
        ),
        File('$path/gtfs_stop_times.json').writeAsString(
          jsonEncode(
            data.stopTimes
                .map(
                  (st) => [
                    st.tripId,
                    st.stopId,
                    st.arrivalTime,
                    st.departureTime,
                    st.stopSequence,
                  ],
                )
                .toList(),
          ),
        ),
        File('$path/gtfs_shapes.json').writeAsString(jsonEncode(data.shapes)),
      ]);
    } catch (_) {
      // Disk write failed — not critical, app still works
    }
  }

  Future<GtfsData> _readCoreFromDisk() async {
    final dir = await getApplicationDocumentsDirectory();
    final path = dir.path;

    final payload = await Future.wait([
      File('$path/gtfs_stops.json').readAsString(),
      File('$path/gtfs_routes.json').readAsString(),
      File('$path/gtfs_trips.json').readAsString(),
      File('$path/gtfs_stop_times.json').readAsString(),
    ]);

    return compute(_parseGtfsCoreDiskPayload, payload);
  }

  Future<Map<String, List<List<double>>>> _readShapesFromDisk() async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/gtfs_shapes.json');
    if (!file.existsSync()) return {};

    final payload = await file.readAsString();
    final trimmed = payload.trim();
    if (trimmed.isEmpty || trimmed == '{}') return {};

    return compute(_parseGtfsShapesDiskPayload, payload);
  }

  Future<GtfsData> _readSeedFromAssets() async {
    final payload = await rootBundle.loadString('assets/data/gtfs_seed.json');
    return compute(_parseGtfsSeedPayload, payload);
  }
}

GtfsData _parseGtfsSeedPayload(String payload) {
  final raw = jsonDecode(payload) as Map<String, dynamic>;
  final corePayload = [
    jsonEncode(raw['stops'] as List? ?? const []),
    jsonEncode(raw['routes'] as List? ?? const []),
    jsonEncode(raw['trips'] as List? ?? const []),
    jsonEncode(raw['stop_times'] as List? ?? const []),
  ];
  final core = _parseGtfsCoreDiskPayload(corePayload);
  final shapesRaw = raw['shapes'];
  final shapes = shapesRaw is Map<String, dynamic>
      ? shapesRaw.map(
          (k, v) => MapEntry(
            k,
            (v as List)
                .map<List<double>>(
                  (pt) => [
                    (pt[0] as num).toDouble(),
                    (pt[1] as num).toDouble(),
                  ],
                )
                .toList(),
          ),
        )
      : <String, List<List<double>>>{};

  return (
    stops: core.stops,
    routes: core.routes,
    trips: core.trips,
    stopTimes: core.stopTimes,
    shapes: shapes,
  );
}

GtfsData _parseGtfsCoreDiskPayload(List<String> payload) {
  final stopsRaw = jsonDecode(payload[0]) as List;
  final stops = <String, Stop>{};
  for (final row in stopsRaw) {
    final s = Stop(
      id: row[0] as String,
      name: row[1] as String,
      lat: (row[2] as num).toDouble(),
      lon: (row[3] as num).toDouble(),
    );
    stops[s.id] = s;
  }

  final routesRaw = jsonDecode(payload[1]) as List;
  final routes = <String, PuvRoute>{};
  for (final row in routesRaw) {
    final r = PuvRoute(
      id: row[0] as String,
      shortName: row[1] as String?,
      longName: row[2] as String?,
      routeType: row.length > 3 ? row[3] as int? : null,
    );
    routes[r.id] = r;
  }

  final tripsRaw = jsonDecode(payload[2]) as List;
  final trips = tripsRaw
      .map<Trip>(
        (row) => Trip(
          id: row[0] as String,
          routeId: row[1] as String,
          serviceId: row[2] as String,
          shapeId: row[3] as String?,
        ),
      )
      .toList();

  final stRaw = jsonDecode(payload[3]) as List;
  final stopTimes = stRaw
      .map<StopTime>(
        (row) => StopTime(
          tripId: row[0] as String,
          stopId: row[1] as String,
          arrivalTime: (row[2] as num).toInt(),
          departureTime: (row[3] as num).toInt(),
          stopSequence: (row[4] as num).toInt(),
        ),
      )
      .toList();

  return (
    stops: stops,
    routes: routes,
    trips: trips,
    stopTimes: stopTimes,
    shapes: <String, List<List<double>>>{},
  );
}

Map<String, List<List<double>>> _parseGtfsShapesDiskPayload(String payload) {
  final shapesRaw = jsonDecode(payload) as Map<String, dynamic>;
  final shapes = shapesRaw.map(
    (k, v) => MapEntry(
      k,
      (v as List)
          .map<List<double>>(
            (pt) => [
              (pt[0] as num).toDouble(),
              (pt[1] as num).toDouble(),
            ],
          )
          .toList(),
    ),
  );

  return shapes;
}
