import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';
import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:geolocator/geolocator.dart'
    as geo_loc
    show Geolocator, LocationAccuracy, Position;
import 'package:geolocator/geolocator.dart' as geo show LocationSettings;
import 'package:geolocator_android/geolocator_android.dart' as geo_android;
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show PostgresChangeEvent, RealtimeChannel, Supabase;
import '../services/supabase_gtfs_service.dart';
import '../models/models.dart';
import '../engine/transit_data.dart';
import '../engine/raptor.dart';
import '../engine/journey_labeler.dart';
import '../ui/map_controller_helper.dart';
import '../ui/shared_map_widget.dart';
import '../services/saved_routes_service.dart';
import '../services/location_share_service.dart';
import 'address_search_page.dart';
import 'package:permission_handler/permission_handler.dart';
import '../services/recents_service.dart';
import '../main.dart'
    show commuteActiveNotifier, mapboxAccessToken, searchRequestNotifier;
import '../services/fare_config_service.dart';
import '../services/commuter_prefs_service.dart';
import '../services/journey_display_service.dart';
import '../services/trip_result_filter_service.dart';
import '../services/transit_engine_service.dart';
import '../ui/guided_tour.dart';
import '../ui/para_colors.dart';
import '../services/notification_service.dart' as notif_svc;
import '../services/commute_history_service.dart';
import 'navigation_mode_page.dart';
import '../services/routing_service.dart';
import '../widgets/journey_summary.dart';
import '../widgets/trip_result_controls.dart';

class CommutePage extends StatefulWidget {
  const CommutePage({super.key});

  @override
  State<CommutePage> createState() => _CommutePageState();
}

class _CommutePageState extends State<CommutePage> with WidgetsBindingObserver {
  TransitData? data;
  Raptor? raptor;
  bool loading = true;
  bool _loadError = false;
  String _loadErrorMessage = '';
  String _loadingStatus = '';
  bool _isSearching = false;
  int _searchToken = 0;
  List<Journey> _allResults = [];
  List<Journey> results = [];
  Set<TripVehicle> _vehicleFilters = {};
  Map<int, Set<JourneyLabel>> _journeyLabels = {};
  TransitData? _routeData;
  bool _routesUpdatedBannerVisible = false;
  final _journeyLegEnricher = JourneyLegEnricher();
  int _selectedJourneyIndex = 0;
  String _commuterType = 'regular';

  /// Mapbox-fetched ETA in minutes per journey index.
  /// Populated asynchronously when the user taps a journey card.
  /// `null` means still fetching or not yet tapped.
  final Map<int, int> _mapboxEtaMinutes = {};

  // Commute mode
  bool _commuteActive = false;
  int _currentLegIndex = 0;
  // Tracks how many _commuteLegs precede the journey currently drawn on the
  // map. Reset to 0 on fresh commute start; set to _currentLegIndex whenever
  // the user picks an alternative route (which redraws from leg 0).
  int _legIndexOffset = 0;
  List<Leg> _commuteLegs = [];
  StreamSubscription<geo_loc.Position>? _commutePositionStream;
  geo_loc.Position? _lastKnownGps; // updated on every valid GPS tick

  /// GPS distance to current leg target — ValueNotifier so only the distance
  /// chip rebuilds instead of the entire 3000-line widget tree.
  final ValueNotifier<double?> _distanceToTarget = ValueNotifier(null);
  bool _approachWarningShown = false; // per-leg warning flag
  bool _nearingStop = false; // true once within 100 m of alight stop
  double? _previousDistToTarget; // used to detect passing the stop
  bool _boardingAlertShown = false; // per walking-leg boarding alert
  final Set<String> _trafficDelayAlertKeys = {};
  DateTime? _commuteStartedAt;
  int? _commuteEstimatedMinutes;
  static const double _walkingBoardingAlertMeters = 35;
  static const double _transitAlightAlertMeters = 35;
  static const double _walkingArrivalMeters = 30;
  static const double _maxStopAlertAccuracyMeters = 35;
  final MapControllerHelper mapHelper = MapControllerHelper();
  final DraggableScrollableController _sheetController =
      DraggableScrollableController();

  final _fareConfig = FareConfigService();

  // Realtime subscription for live GTFS updates from admin tool
  RealtimeChannel? _realtimeChannel;
  Timer? _gtfsRefreshDebounce;

  AddressResult? origin;
  AddressResult? destination;

  // Commute persistence
  static const _kActiveCommuteKey = 'para_active_commute';
  Map<String, dynamic>? _pendingCommuteRestore;

  // Share location
  bool _isSharingLocation = false;
  StreamSubscription<geo_loc.Position>? _sharePositionStream;
  Timer? _shareArrivalExpiryUiTimer;
  bool _shareUpdateInFlight = false;
  final _locationShareService = LocationShareService();

  // Traffic layer — starts false; toggled via _toggleTraffic
  bool _showTraffic = false;
  MapboxMap? _mapboxMap;

  TransitData get _visibleRouteData => _routeData ?? data!;

  bool get _hasVisibleRouteContext => results.isNotEmpty || _commuteActive;

  bool get _showRoutesUpdatedBanner =>
      _routesUpdatedBannerVisible && _hasVisibleRouteContext;

  bool _isJourneyWalkOnly(Journey journey) =>
      journey.legs.every((leg) => leg.isWalking);

  bool get _selectedJourneyIsWalkOnly =>
      !_commuteActive &&
      results.isNotEmpty &&
      _selectedJourneyIndex < results.length &&
      _isJourneyWalkOnly(results[_selectedJourneyIndex]);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    CommuterPrefsService.getCommuterType().then((type) {
      if (mounted) setState(() => _commuterType = type);
    });
    _fareConfig.load();
    _tryRestoreCommute().then((_) => _loadData());
    searchRequestNotifier.addListener(_onSearchRequest);
    commuteActiveNotifier.addListener(_onCommuteActiveNotifierChanged);
    _subscribeToRealtimeUpdates();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _realtimeChannel?.unsubscribe();
    _gtfsRefreshDebounce?.cancel();
    _commutePositionStream?.cancel();
    _sharePositionStream?.cancel();
    _shareArrivalExpiryUiTimer?.cancel();
    _locationShareService.stopSharing();
    searchRequestNotifier.removeListener(_onSearchRequest);
    commuteActiveNotifier.removeListener(_onCommuteActiveNotifierChanged);
    SupabaseGtfsService().refreshCount.removeListener(_onBackgroundRefresh);
    _sheetController.dispose();
    _distanceToTarget.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _locationShareService.isSharing &&
        _shareArrivalExpiryUiTimer == null) {
      unawaited(_pushSharedLocationOnce());
    }
  }

  /// Subscribes to Supabase Realtime on the routes table.
  /// When the admin tool adds/updates/deletes a route, the app
  /// automatically re-fetches all GTFS data and rebuilds the engine.
  void _subscribeToRealtimeUpdates() {
    try {
      _realtimeChannel = Supabase.instance.client
          .channel('gtfs-changes')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'routes',
            callback: (payload) {
              // A route was added/updated/deleted — silently refresh in background
              if (mounted) {
                _scheduleGtfsRefresh();
              }
            },
          )
          .subscribe();
    } catch (_) {
      // Realtime not available — fail silently
    }

    // Listen for background refresh completions from the service
    SupabaseGtfsService().refreshCount.addListener(_onBackgroundRefresh);
  }

  void _scheduleGtfsRefresh() {
    if (!mounted) return;
    _gtfsRefreshDebounce?.cancel();
    _gtfsRefreshDebounce = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      _refreshDataForNextSearch();
    });
  }

  void _onBackgroundRefresh() {
    // Background refresh completed: rebuild the engine for the next search.
    if (!mounted) return;
    () async {
      final snapshot = await TransitEngineService().rebuildFromCachedGtfs();
      if (!mounted || snapshot == null) return;
      setState(() {
        _journeyLegEnricher.clear();
        data = snapshot.data;
        raptor = snapshot.raptor;
        if (_hasVisibleRouteContext) {
          _routesUpdatedBannerVisible = true;
        }
      });
    }();
  }

  Future<void> _refreshDataForNextSearch() async {
    try {
      final snapshot = await TransitEngineService().load(forceRefresh: true);
      if (!mounted) return;
      setState(() {
        _journeyLegEnricher.clear();
        data = snapshot.data;
        raptor = snapshot.raptor;
        if (_hasVisibleRouteContext) {
          _routesUpdatedBannerVisible = true;
        }
      });
    } catch (e) {
      debugPrint('GTFS refresh failed: $e');
    }
  }

  void _onSearchRequest() {
    final route = searchRequestNotifier.value;
    if (route != null && mounted) {
      setState(() {
        origin = AddressResult(
          name: route.originName,
          lat: route.originLat,
          lon: route.originLon,
        );
        destination = AddressResult(
          name: route.destinationName,
          lat: route.destLat,
          lon: route.destLon,
        );
      });
      try {
        mapHelper.clear();
        mapHelper.drawSelectionMarkers(
          origin!.lat,
          origin!.lon,
          destination!.lat,
          destination!.lon,
        );
      } catch (e) {
        // Map might not be ready yet
      }
      _search();
      searchRequestNotifier.value = null;
    }
  }

  Future<void> _loadData() async {
    // Never block the UI — always show the map immediately.
    // Data loading happens in the background.
    if (!loading) {
      setState(() {
        _loadError = false;
        _loadingStatus = '';
      });
    }

    try {
      final snapshot = await TransitEngineService().load(
        onProgress: (msg) {
          final visibleMessage = msg.startsWith('Fetching schedules')
              ? 'Preparing transit schedules...'
              : msg;
          if (mounted && _loadingStatus != visibleMessage) {
            setState(() => _loadingStatus = visibleMessage);
          }
        },
      );

      if (!mounted) return;
      setState(() {
        _journeyLegEnricher.clear();
        data = snapshot.data;
        raptor = snapshot.raptor;
        loading = false;
      });

      if (_pendingCommuteRestore != null) {
        _restoreCommuteFromSaved(_pendingCommuteRestore!);
        _pendingCommuteRestore = null;
      }
    } catch (e) {
      // Even on error, stop the loading spinner — show the map with an
      // error banner instead of a full-screen blocker.
      if (mounted) {
        setState(() {
          loading = false;
          _loadError = true;
          _loadErrorMessage = 'Could not load transit data. Tap to retry.';
        });
      }
    }
  }

  Future<void> _openAddressSearch() async {
    final result = await Navigator.push<AddressSearchResult>(
      context,
      MaterialPageRoute(
        builder: (_) => AddressSearchPage(
          initialOrigin: origin,
          initialDestination: destination,
        ),
      ),
    );

    if (result != null) {
      setState(() {
        origin = result.origin;
        destination = result.destination;
      });

      mapHelper.clear();
      mapHelper.drawSelectionMarkers(
        origin?.lat,
        origin?.lon,
        destination?.lat,
        destination?.lon,
      );

      if (origin != null && destination != null) {
        await RecentsService.add(
          name: origin!.name,
          lat: origin!.lat,
          lon: origin!.lon,
        );
        await RecentsService.add(
          name: destination!.name,
          lat: destination!.lat,
          lon: destination!.lon,
        );
        _search();
      }
    }
  }

  Future<void> _search() async {
    final searchData = data;
    final searchRaptor = raptor;
    if (searchData == null ||
        searchRaptor == null ||
        origin == null ||
        destination == null) {
      return;
    }

    final token = ++_searchToken;
    setState(() {
      _isSearching = true;
      _routesUpdatedBannerVisible = false;
    });
    await Future<void>.delayed(Duration.zero);

    // Request location permission only when needed. Re-prompting on every
    // search adds avoidable latency.
    final locationStatus = await Permission.locationWhenInUse.status;
    if (!locationStatus.isGranted) {
      await Permission.locationWhenInUse.request();
    }
    if (!mounted || token != _searchToken) return;

    // Reload commuter type in case it changed in Profile
    final type = await CommuterPrefsService.getCommuterType();
    if (mounted) setState(() => _commuterType = type);
    if (!mounted || token != _searchToken) return;

    final oLat = origin!.lat;
    final oLon = origin!.lon;
    final dLat = destination!.lat;
    final dLon = destination!.lon;

    List<Journey> found = [];

    // --- Short Trip Walking Priority ---
    final quickDist = searchData.distance(oLat, oLon, dLat, dLon);
    if (quickDist < 1500.0) {
      final startPos = Position(oLon, oLat);
      final endPos = Position(dLon, dLat);
      try {
        final walkPath = await mapHelper.routingService!.fetchRoute(
          startPos,
          endPos,
          "walking",
        );
        if (!mounted || token != _searchToken) return;
        double walkDistReal = 0;
        for (int i = 0; i < walkPath.length - 1; i++) {
          walkDistReal += searchData.distance(
            walkPath[i].lat.toDouble(),
            walkPath[i].lng.toDouble(),
            walkPath[i + 1].lat.toDouble(),
            walkPath[i + 1].lng.toDouble(),
          );
        }

        if (walkDistReal < 750.0) {
          found.insert(
            0,
            Journey([
              Leg(
                fromStopId: "__ORIGIN__",
                toStopId: "__DESTINATION__",
                isWalking: true,
                distance: walkDistReal,
                startTime: 0,
                endTime: 0,
              ),
            ]),
          );
        }
      } catch (e) {
        debugPrint("Mapbox route check failed: $e");
      }
    }

    // --- Transit Search (three objective-specific passes) ---
    // Each search is tuned to genuinely optimise its stated goal.
    // Candidate journeys are deduplicated by route fingerprint, then ordered by
    // displayed ETA so the first card matches the shortest shown estimate.
    String fingerprint(Journey j) => j.legs
        .where((l) => !l.isWalking && l.routeId != null)
        .map((l) => l.routeId!)
        .join('|');

    final fastResults = searchRaptor.searchFastest(oLat, oLon, dLat, dLon);
    await Future<void>.delayed(Duration.zero);
    if (!mounted || token != _searchToken) return;

    final cheapResults = searchRaptor.searchCheapest(oLat, oLon, dLat, dLon);
    await Future<void>.delayed(Duration.zero);
    if (!mounted || token != _searchToken) return;

    final convResults = searchRaptor.searchConventional(oLat, oLon, dLat, dLon);
    if (!mounted || token != _searchToken) return;

    final seenFps = <String>{};
    // Pre-register any direct-walk journey already in found
    for (final j in found) {
      final fp = fingerprint(j);
      seenFps.add(fp.isEmpty ? 'direct_walk' : fp);
    }

    void addObjectiveResult(List<Journey> results) {
      for (final j in results) {
        final fp = fingerprint(j);
        final key = fp.isEmpty ? 'direct_walk_${found.length}' : fp;
        final existingIdx = found.indexWhere((e) {
          final efp = fingerprint(e);
          return (efp.isEmpty ? 'direct_walk' : efp) ==
              (fp.isEmpty ? 'direct_walk' : fp);
        });
        if (existingIdx >= 0) {
          continue;
        }
        if (seenFps.add(key)) {
          found.add(j);
          return;
        }
      }
    }

    addObjectiveResult(fastResults);
    addObjectiveResult(cheapResults);
    addObjectiveResult(convResults);

    found.sort((a, b) {
      final aEta = _estimateJourneyMinutes(
        _journeyLegEnricher.enrich(a, searchData),
        searchData,
      );
      final bEta = _estimateJourneyMinutes(
        _journeyLegEnricher.enrich(b, searchData),
        searchData,
      );
      return aEta.compareTo(bEta);
    });

    if (found.length > 3) {
      found = found.sublist(0, 3);
    }

    final visibleFound = TripResultFilterService.visibleJourneys(
      source: found,
      routeData: searchData,
      vehicleFilters: _vehicleFilters,
    );
    final labels = labelJourneys(
      visibleFound,
      searchData,
      commuterType: _commuterType,
      displayedEtaMinutes: const {},
    );

    if (!mounted || token != _searchToken) return;
    final firstIsWalkOnly =
        visibleFound.isNotEmpty && _isJourneyWalkOnly(visibleFound.first);
    setState(() {
      _allResults = found;
      results = visibleFound;
      _journeyLabels = labels;
      _routeData = searchData;
      _selectedJourneyIndex = 0;
      _commuteLegs = [];
      _mapboxEtaMinutes.clear();
      _trafficDelayAlertKeys.clear();
      if (firstIsWalkOnly) _showTraffic = false;
      _isSearching = false;
    });
    if (firstIsWalkOnly && _mapboxMap != null) {
      await SharedMapWidget.setTrafficVisible(_mapboxMap!, false);
    }

    if (visibleFound.isNotEmpty && token == _searchToken) {
      unawaited(
        _drawJourneyAndHandleEta(
          journey: visibleFound.first,
          routeData: searchData,
          index: 0,
          token: token,
        ),
      );
    }
  }

  Future<void> _drawJourneyAndHandleEta({
    required Journey journey,
    required TransitData routeData,
    required int index,
    int? token,
  }) async {
    if (origin == null || destination == null) return;
    final enriched = _journeyLegEnricher.enrich(journey, routeData);
    final durationSec = await mapHelper.drawJourney(
      Journey(enriched),
      routeData,
      origin!.lat,
      origin!.lon,
      destination!.lat,
      destination!.lon,
    );
    if (!mounted || (token != null && token != _searchToken)) return;
    if (durationSec == null) return;

    final etaMinutes = (durationSec / 60).ceil();
    setState(() {
      _mapboxEtaMinutes[index] = etaMinutes;
      _journeyLabels = labelJourneys(
        results,
        routeData,
        commuterType: _commuterType,
        displayedEtaMinutes: _mapboxEtaMinutes,
      );
    });
    _maybeShowTrafficDelayAlert(
      legs: enriched,
      routeData: routeData,
      liveEtaMinutes: etaMinutes,
    );
  }

  void _updateVehicleFilters(Set<TripVehicle> vehicles) {
    final next = Set<TripVehicle>.of(vehicles);
    if (_vehicleFilters.length == next.length &&
        _vehicleFilters.containsAll(next)) {
      return;
    }

    final routeData = _routeData ?? data;
    final visible = routeData == null
        ? <Journey>[]
        : TripResultFilterService.visibleJourneys(
            source: _allResults,
            routeData: routeData,
            vehicleFilters: next,
          );
    final labels = routeData == null
        ? <int, Set<JourneyLabel>>{}
        : labelJourneys(
            visible,
            routeData,
            commuterType: _commuterType,
            displayedEtaMinutes: const {},
          );
    final firstIsWalkOnly =
        visible.isNotEmpty && _isJourneyWalkOnly(visible.first);

    setState(() {
      _vehicleFilters = next;
      results = visible;
      _journeyLabels = labels;
      _selectedJourneyIndex = 0;
      _mapboxEtaMinutes.clear();
      _commuteLegs = [];
      if (firstIsWalkOnly) _showTraffic = false;
    });

    if (visible.isEmpty) {
      unawaited(mapHelper.clear());
      return;
    }

    if (firstIsWalkOnly && _mapboxMap != null) {
      unawaited(SharedMapWidget.setTrafficVisible(_mapboxMap!, false));
    }
    if (routeData != null) {
      unawaited(
        _drawJourneyAndHandleEta(
          journey: visible.first,
          routeData: routeData,
          index: 0,
        ),
      );
    }
  }

  double _estimateJourneyMinutes(List<Leg> legs, TransitData routeData) {
    double total = 0;
    for (final leg in legs) {
      final dist = JourneyDisplay.legDistanceMeters(leg, routeData);
      if (leg.isWalking) {
        total += dist / 80.0;
      } else {
        final transitType = routeData.routes[leg.routeId]?.transitType;
        final speed = switch (transitType) {
          TransitType.train => 667.0,
          TransitType.uvExpress => 233.0,
          TransitType.bus => 200.0,
          TransitType.tricycle => 200.0,
          TransitType.jeepney || null => 167.0,
        };
        total += dist / speed;
      }
    }
    return total;
  }

  void _maybeShowTrafficDelayAlert({
    required List<Leg> legs,
    required TransitData routeData,
    required int liveEtaMinutes,
  }) {
    if (!mounted || legs.every((leg) => leg.isWalking)) return;

    final staticEtaMinutes = _estimateJourneyMinutes(legs, routeData).ceil();
    if (staticEtaMinutes <= 0) return;

    final delayMinutes = liveEtaMinutes - staticEtaMinutes;
    final isHeavyDelay =
        delayMinutes >= 10 &&
        liveEtaMinutes >= (staticEtaMinutes * 1.35).ceil();
    if (!isHeavyDelay) return;

    final routeIds = legs
        .where((leg) => !leg.isWalking && leg.routeId != null)
        .map((leg) => leg.routeId!)
        .toList();
    final alertKey =
        '${origin?.name}|${destination?.name}|${routeIds.join('>')}';
    if (!_trafficDelayAlertKeys.add(alertKey)) return;

    final firstRouteId = routeIds.isNotEmpty ? routeIds.first : null;
    final routeName = firstRouteId != null
        ? routeData.routes[firstRouteId]?.displayName ?? 'This route'
        : 'This route';

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.traffic, color: Colors.white, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Heavy traffic: $routeName may take about $delayMinutes min longer.',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        backgroundColor: const Color(0xFFB45309),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 7),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
    notif_svc.NotificationService.showTrafficDelayNotification(
      delayMinutes: delayMinutes,
      routeName: routeName,
    );
  }

  Future<void> _logCommuteAnalytics({
    required int durationMinutes,
    required DateTime completedAt,
  }) async {
    if (origin == null || destination == null) return;
    try {
      final user = Supabase.instance.client.auth.currentUser;
      await Supabase.instance.client.from('commute_analytics').insert({
        'user_id': user?.id,
        'origin_name': origin!.name,
        'destination_name': destination!.name,
        'route_ids': _commuteLegs
            .where((leg) => !leg.isWalking && leg.routeId != null)
            .map((leg) => leg.routeId!)
            .toSet()
            .toList(),
        'estimated_duration_minutes': _commuteEstimatedMinutes,
        'duration_minutes': durationMinutes,
        'started_at': _commuteStartedAt?.toIso8601String(),
        'completed_at': completedAt.toIso8601String(),
        'created_at': completedAt.toIso8601String(),
      });
    } catch (_) {
      // Analytics must never block arrival flow.
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_commuteActive,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _commuteActive) _showExitCommuteDialog();
      },
      child: Scaffold(
        body: Stack(
          children: [
            RepaintBoundary(
              child: SharedMapWidget(
                showTraffic: _showTraffic,
                onMapCreated: (map) {
                  _mapboxMap = map;
                  mapHelper.init(map, mapboxAccessToken);
                },
              ),
            ),
            // Subtle loading banner — shown while first-time data loads
            if (loading)
              Positioned(
                top: MediaQuery.of(context).padding.top + 8,
                left: 16,
                right: 16,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: const [
                      BoxShadow(color: Colors.black12, blurRadius: 6),
                    ],
                  ),
                  child: Row(
                    children: [
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: ParaColors.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _loadingStatus.isNotEmpty
                              ? _loadingStatus
                              : 'Setting up transit data…',
                          style: const TextStyle(
                            fontSize: 13,
                            color: ParaColors.textSecondary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            // Error banner — tap to retry
            if (_loadError)
              Positioned(
                top: MediaQuery.of(context).padding.top + 8,
                left: 16,
                right: 16,
                child: GestureDetector(
                  onTap: _loadData,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: const [
                        BoxShadow(color: Colors.black12, blurRadius: 6),
                      ],
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.wifi_off,
                          size: 18,
                          color: ParaColors.textTertiary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _loadErrorMessage,
                            style: const TextStyle(
                              fontSize: 13,
                              color: ParaColors.textSecondary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          'Retry',
                          style: TextStyle(
                            color: ParaColors.primary,
                            fontWeight: FontWeight.w500,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (_showRoutesUpdatedBanner)
              Positioned(
                top: MediaQuery.of(context).padding.top + 8,
                left: 16,
                right: _commuteActive ? 16 : 72,
                child: _buildRoutesUpdatedBanner(),
              ),
            // Map action buttons (top-right, stacked)
            if (!_commuteActive && !loading)
              Positioned(
                right: 12,
                top: MediaQuery.of(context).padding.top + 8,
                child: KeyedSubtree(
                  key: GuidedTourTargets.mapTools,
                  child: Column(
                    children: [
                      _mapCircleButton(
                        icon: _isSharingLocation
                            ? Icons.location_on
                            : (_selectedJourneyIsWalkOnly
                                  ? Icons.location_on
                                  : Icons.share_location),
                        tooltip: _selectedJourneyIsWalkOnly
                            ? 'Share walking location'
                            : 'Share live location',
                        onTap: _isSharingLocation
                            ? _showShareSheet
                            : _startSharing,
                        active: _isSharingLocation,
                      ),
                      if (!_selectedJourneyIsWalkOnly) ...[
                        const SizedBox(height: 8),
                        _mapCircleButton(
                          icon: Icons.traffic,
                          tooltip: 'Toggle traffic',
                          onTap: _toggleTraffic,
                          active: _showTraffic,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            if (_commuteActive)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _buildCommutePanel(),
              )
            else
              DraggableScrollableSheet(
                controller: _sheetController,
                initialChildSize: 0.3,
                minChildSize: 0.18,
                maxChildSize: 0.9,
                builder: (context, scrollController) {
                  return Container(
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(16),
                      ),
                    ),
                    child: ListView(
                      controller: scrollController,
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      children: [
                        GestureDetector(
                          onTap: () {
                            final currentSize = _sheetController.size;
                            if (currentSize > 0.5) {
                              _sheetController.animateTo(
                                0.18,
                                duration: const Duration(milliseconds: 300),
                                curve: Curves.easeInOut,
                              );
                            } else {
                              _sheetController.animateTo(
                                0.9,
                                duration: const Duration(milliseconds: 300),
                                curve: Curves.easeInOut,
                              );
                            }
                          },
                          child: Center(
                            child: Container(
                              width: 40,
                              height: 4,
                              decoration: BoxDecoration(
                                color: ParaColors.border,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        _buildAddressInputs(),
                        const SizedBox(height: 8),
                        if (_isSearching)
                          const LinearProgressIndicator(
                            color: ParaColors.primary,
                            backgroundColor: ParaColors.surface,
                          ),
                        const SizedBox(height: 8),
                        const Divider(height: 1),
                        const SizedBox(height: 8),
                        if (_allResults.isNotEmpty) ...[
                          TripResultControls(
                            vehicleFilters: _vehicleFilters,
                            onVehicleFiltersChanged: _updateVehicleFilters,
                          ),
                          const SizedBox(height: 8),
                        ],
                        if (_allResults.isEmpty)
                          const Padding(
                            padding: EdgeInsets.only(top: 24),
                            child: Center(
                              child: Text(
                                'Search for a route to get started.',
                                style: TextStyle(
                                  color: ParaColors.textTertiary,
                                ),
                              ),
                            ),
                          )
                        else if (results.isEmpty)
                          NoMatchingRouteFilter(
                            vehicleFilters: _vehicleFilters,
                            onReset: () =>
                                _updateVehicleFilters(const <TripVehicle>{}),
                          )
                        else
                          ...results.asMap().entries.map((entry) {
                            final index = entry.key;
                            final journey = entry.value;
                            final isSelected = index == _selectedJourneyIndex;
                            final routeData = _visibleRouteData;
                            final isWalkOnly = journey.legs.every(
                              (l) => l.isWalking,
                            );
                            return Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isSelected
                                      ? ParaColors.primary
                                      : ParaColors.border,
                                  width: isSelected ? 2 : 1,
                                ),
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () async {
                                  final disableTrafficForWalk =
                                      isWalkOnly && _showTraffic;
                                  setState(() {
                                    _selectedJourneyIndex = index;
                                    if (disableTrafficForWalk) {
                                      _showTraffic = false;
                                    }
                                    _mapboxEtaMinutes.remove(index);
                                    _journeyLabels = labelJourneys(
                                      results,
                                      routeData,
                                      commuterType: _commuterType,
                                      displayedEtaMinutes: _mapboxEtaMinutes,
                                    );
                                  });
                                  if (disableTrafficForWalk &&
                                      _mapboxMap != null) {
                                    await SharedMapWidget.setTrafficVisible(
                                      _mapboxMap!,
                                      false,
                                    );
                                  }
                                  await _drawJourneyAndHandleEta(
                                    journey: journey,
                                    routeData: routeData,
                                    index: index,
                                  );
                                },
                                child: Row(
                                  children: [
                                    // Left accent bar
                                    if (isSelected)
                                      Container(
                                        width: 4,
                                        height: 80,
                                        decoration: const BoxDecoration(
                                          color: ParaColors.primary,
                                          borderRadius: BorderRadius.only(
                                            topLeft: Radius.circular(12),
                                            bottomLeft: Radius.circular(12),
                                          ),
                                        ),
                                      ),
                                    Expanded(
                                      child: Padding(
                                        padding: EdgeInsets.fromLTRB(
                                          isSelected ? 8 : 12,
                                          12,
                                          12,
                                          12,
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Expanded(
                                                  child: Wrap(
                                                    spacing: 6,
                                                    runSpacing: 4,
                                                    crossAxisAlignment:
                                                        WrapCrossAlignment
                                                            .center,
                                                    children: [
                                                      Text(
                                                        isWalkOnly
                                                            ? 'Fully walking path'
                                                            : '${origin?.name.split(',').first ?? ''} → ${destination?.name.split(',').first ?? ''}',
                                                        style: TextStyle(
                                                          fontSize: 14,
                                                          fontWeight:
                                                              FontWeight.w500,
                                                          color: isSelected
                                                              ? ParaColors
                                                                    .primary
                                                              : ParaColors
                                                                    .textPrimary,
                                                        ),
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                      ),
                                                      if (!isWalkOnly &&
                                                          _journeyLabels[index] !=
                                                              null)
                                                        ..._journeyLabels[index]!.map((
                                                          label,
                                                        ) {
                                                          Color bgColor;
                                                          Color textColor;
                                                          String text;
                                                          switch (label) {
                                                            case JourneyLabel
                                                                .fastest:
                                                              bgColor =
                                                                  ParaColors
                                                                      .fastestBg;
                                                              textColor =
                                                                  ParaColors
                                                                      .fastestText;
                                                              text = 'Fastest';
                                                              break;
                                                            case JourneyLabel
                                                                .cheapest:
                                                              bgColor = ParaColors
                                                                  .cheapestBg;
                                                              textColor = ParaColors
                                                                  .cheapestText;
                                                              text = 'Cheapest';
                                                              break;
                                                            case JourneyLabel
                                                                .conventional:
                                                              bgColor = ParaColors
                                                                  .conventionalBg;
                                                              textColor = ParaColors
                                                                  .conventionalText;
                                                              text =
                                                                  'Fewer transfers';
                                                              break;
                                                          }
                                                          return Container(
                                                            padding:
                                                                const EdgeInsets.symmetric(
                                                                  horizontal: 8,
                                                                  vertical: 2,
                                                                ),
                                                            decoration:
                                                                BoxDecoration(
                                                                  color:
                                                                      bgColor,
                                                                  borderRadius:
                                                                      BorderRadius.circular(
                                                                        10,
                                                                      ),
                                                                ),
                                                            child: Text(
                                                              text,
                                                              style: TextStyle(
                                                                fontSize: 11,
                                                                color:
                                                                    textColor,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w500,
                                                              ),
                                                            ),
                                                          );
                                                        }),
                                                    ],
                                                  ),
                                                ),
                                                // Save button removed — users can only save
                                                // a route after they have completed it.
                                              ],
                                            ),
                                            const SizedBox(height: 6),
                                            JourneyLegFlowRow(
                                              legs: _journeyLegEnricher.enrich(
                                                journey,
                                                routeData,
                                              ),
                                              routeData: routeData,
                                            ),
                                            const SizedBox(height: 6),
                                            JourneyStats(
                                              journey: journey,
                                              routeData: routeData,
                                              legEnricher: _journeyLegEnricher,
                                              commuterType: _commuterType,
                                              mapboxEtaMinutes:
                                                  _mapboxEtaMinutes[index],
                                              isFetchingEta:
                                                  isSelected &&
                                                  _mapboxEtaMinutes[index] ==
                                                      null &&
                                                  mapHelper
                                                      .legDurationsSeconds
                                                      .isEmpty,
                                            ),
                                            if (isSelected) ...[
                                              const SizedBox(height: 12),
                                              const Divider(height: 1),
                                              const SizedBox(height: 12),
                                              JourneyStepList(
                                                legs: _journeyLegEnricher
                                                    .enrich(journey, routeData),
                                                routeData: routeData,
                                                commuterType: _commuterType,
                                              ),
                                              const SizedBox(height: 12),
                                              SizedBox(
                                                width: double.infinity,
                                                child: ElevatedButton.icon(
                                                  onPressed: () =>
                                                      _showCommuteModeSelector(
                                                        journey,
                                                      ),
                                                  icon: const Icon(
                                                    Icons.navigation,
                                                  ),
                                                  label: const Text(
                                                    'Start Commute',
                                                  ),
                                                  style: ElevatedButton.styleFrom(
                                                    backgroundColor: Theme.of(
                                                      context,
                                                    ).colorScheme.primary,
                                                    foregroundColor: Theme.of(
                                                      context,
                                                    ).colorScheme.onPrimary,
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          vertical: 12,
                                                        ),
                                                    shape: RoundedRectangleBorder(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            8,
                                                          ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }),
                      ],
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildAddressInputs() {
    return GestureDetector(
      key: GuidedTourTargets.tripPlanner,
      onTap: _openAddressSearch,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Left column: origin/destination icons with dotted line
          Column(
            children: [
              // Origin: hollow circle
              Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: ParaColors.textPrimary, width: 2),
                ),
              ),
              const SizedBox(height: 2),
              // Dotted line
              ...List.generate(
                3,
                (_) => Container(
                  width: 2,
                  height: 5,
                  margin: const EdgeInsets.symmetric(vertical: 1),
                  color: ParaColors.textTertiary,
                ),
              ),
              const SizedBox(height: 2),
              // Destination pin
              const Icon(Icons.location_on, size: 16, color: ParaColors.red),
            ],
          ),
          const SizedBox(width: 12),
          // Center column: address display
          Expanded(
            child: Column(
              children: [
                _buildAddressField(
                  text: origin?.name,
                  hint: 'Choose starting point',
                ),
                const SizedBox(height: 12),
                _buildAddressField(
                  text: destination?.name,
                  hint: 'Choose destination',
                ),
              ],
            ),
          ),
          const SizedBox(width: 25),
        ],
      ),
    );
  }

  Widget _buildAddressField({String? text, required String hint}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      decoration: BoxDecoration(
        color: ParaColors.surface,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text ?? hint,
        style: TextStyle(
          color: text != null
              ? ParaColors.textPrimary
              : ParaColors.textTertiary,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  Widget _mapCircleButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    bool active = false,
  }) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: active ? ParaColors.green : Colors.white,
              shape: BoxShape.circle,
              boxShadow: const [
                BoxShadow(color: Colors.black12, blurRadius: 4),
              ],
            ),
            child: Icon(
              icon,
              size: 20,
              color: active ? Colors.white : ParaColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRoutesUpdatedBanner() {
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 6)],
          border: Border.all(color: ParaColors.border),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.update_rounded,
              size: 18,
              color: ParaColors.primary,
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Routes updated. New searches will use fresh data.',
                style: TextStyle(
                  fontSize: 13,
                  color: ParaColors.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 4),
            InkWell(
              customBorder: const CircleBorder(),
              onTap: () => setState(() => _routesUpdatedBannerVisible = false),
              child: const Padding(
                padding: EdgeInsets.all(4),
                child: Icon(
                  Icons.close,
                  size: 16,
                  color: ParaColors.textTertiary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  (double, double)? _stopLatLon(String stopId) {
    if (stopId == '__ORIGIN__') {
      return origin != null ? (origin!.lat, origin!.lon) : null;
    }
    if (stopId == '__DESTINATION__') {
      return destination != null ? (destination!.lat, destination!.lon) : null;
    }
    final stop = _visibleRouteData.stops[stopId];
    return stop != null ? (stop.lat, stop.lon) : null;
  }

  // ── Commute persistence ───────────────────────────────────────────────────

  Future<void> _tryRestoreCommute() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kActiveCommuteKey);
      if (raw == null) return;
      final saved = jsonDecode(raw) as Map<String, dynamic>;
      if (saved['active'] == true) _pendingCommuteRestore = saved;
    } catch (_) {}
  }

  Future<void> _persistCommute() async {
    if (!_commuteActive || origin == null || destination == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _kActiveCommuteKey,
        jsonEncode({
          'active': true,
          'currentLegIndex': _currentLegIndex,
          'originName': origin!.name,
          'originLat': origin!.lat,
          'originLon': origin!.lon,
          'destName': destination!.name,
          'destLat': destination!.lat,
          'destLon': destination!.lon,
          'commuteStartedAt': _commuteStartedAt?.toIso8601String(),
          'commuteEstimatedMinutes': _commuteEstimatedMinutes,
          'legs': _commuteLegs.map((l) => l.toJson()).toList(),
        }),
      );
    } catch (_) {}
  }

  Future<void> _clearPersistedCommute() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kActiveCommuteKey);
    } catch (_) {}
  }

  void _restoreCommuteFromSaved(Map<String, dynamic> saved) {
    try {
      final legs = (saved['legs'] as List)
          .map((e) => Leg.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      if (legs.isEmpty) return;
      setState(() {
        origin = AddressResult(
          name: saved['originName'] as String,
          lat: (saved['originLat'] as num).toDouble(),
          lon: (saved['originLon'] as num).toDouble(),
        );
        destination = AddressResult(
          name: saved['destName'] as String,
          lat: (saved['destLat'] as num).toDouble(),
          lon: (saved['destLon'] as num).toDouble(),
        );
        _commuteLegs = legs;
        _routeData = data;
        _currentLegIndex = ((saved['currentLegIndex'] as int? ?? 0)).clamp(
          0,
          legs.length - 1,
        );
        final startedAtRaw = saved['commuteStartedAt'] as String?;
        _commuteStartedAt = startedAtRaw != null
            ? DateTime.tryParse(startedAtRaw)
            : DateTime.now();
        _commuteEstimatedMinutes = (saved['commuteEstimatedMinutes'] as num?)
            ?.toInt();
        _commuteActive = true;
      });
      commuteActiveNotifier.value = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _focusCurrentLeg());
      _startCommuteGPS();
    } catch (_) {}
  }

  // ── Commute lock ──────────────────────────────────────────────────────────

  void _onCommuteActiveNotifierChanged() {
    if (!commuteActiveNotifier.value && _commuteActive && mounted) {
      _exitCommute();
    }
  }

  void _showExitCommuteDialog() {
    showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Stop your commute?'),
        content: const Text('Your progress will be lost.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Stop Commute'),
          ),
        ],
      ),
    ).then((confirm) {
      if (confirm == true) _exitCommute();
    });
  }

  /// Routes with PUVs → Guided Mode. Fully walking → Navigation Mode.
  void _showCommuteModeSelector(Journey journey) {
    final hasTransit = journey.legs.any((l) => !l.isWalking);
    if (hasTransit) {
      _startCommute(journey);
    } else {
      _startCommuteNavigation(journey);
    }
  }

  /// Placeholder for Navigation Mode — implemented in Phase 3.
  void _startCommuteNavigation(Journey journey) {
    if (origin == null || destination == null || data == null) {
      _startCommute(journey); // fallback
      return;
    }
    final routeData = _visibleRouteData;
    Navigator.push<bool>(
      context,
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => NavigationModePage(
          journey: journey,
          data: routeData,
          origin: origin!,
          destination: destination!,
          routingService: RoutingService(mapboxAccessToken),
          mapboxToken: mapboxAccessToken,
        ),
      ),
    ).then((shouldExit) {
      if (shouldExit == true && mounted) {
        _exitCommute();
      }
    });
  }

  void _startCommute(Journey journey) {
    final routeData = _visibleRouteData;
    final enriched = _journeyLegEnricher.enrich(journey, routeData);
    final startedAt = DateTime.now();
    final estimatedMinutes =
        _mapboxEtaMinutes[_selectedJourneyIndex] ??
        _estimateJourneyMinutes(enriched, routeData).ceil();
    setState(() {
      _routeData = routeData;
      _commuteLegs = enriched;
      _currentLegIndex = 0;
      _legIndexOffset = 0;
      _commuteActive = true;
      _commuteStartedAt = startedAt;
      _commuteEstimatedMinutes = estimatedMinutes;
    });
    commuteActiveNotifier.value = true;
    _persistCommute();
    _focusCurrentLeg();
    _startCommuteGPS();
  }

  void _startCommuteGPS() {
    _commutePositionStream?.cancel();
    _commutePositionStream =
        geo_loc.Geolocator.getPositionStream(
          locationSettings: const geo.LocationSettings(
            accuracy: geo_loc.LocationAccuracy.medium,
          ),
        ).listen((pos) {
          if (!mounted) return;
          if (pos.accuracy > 50) {
            return; // Ignore inaccurate points (urban canyon)
          }
          _lastKnownGps = pos;
          _checkArrival(pos);
        });
  }

  void _checkArrival(geo_loc.Position pos) {
    if (_commuteLegs.isEmpty) return;
    final leg = _commuteLegs[_currentLegIndex];
    final target = _stopLatLon(leg.toStopId);
    if (target == null) return;
    final dist = geo_loc.Geolocator.distanceBetween(
      pos.latitude,
      pos.longitude,
      target.$1,
      target.$2,
    );
    // Only notify listeners when distance moves by more than 5 m to avoid
    // re-rendering the distance chip on every GPS jitter tick.
    if (_distanceToTarget.value == null ||
        (dist - _distanceToTarget.value!).abs() > 5) {
      _distanceToTarget.value = dist;
    }

    // Auto-arrive only for final walking legs.
    final isLastLeg = _currentLegIndex >= _commuteLegs.length - 1;
    final isWalkOnlyJourney = _commuteLegs.every((leg) => leg.isWalking);
    final canTrustStopAlert = pos.accuracy <= _maxStopAlertAccuracyMeters;

    if (leg.isWalking &&
        isLastLeg &&
        dist < _walkingArrivalMeters &&
        !_nearingStop) {
      _nearingStop = true;
      _advanceLeg();
      return;
    }

    if (isWalkOnlyJourney) {
      _previousDistToTarget = dist;
      return;
    }

    if (leg.isWalking) {
      // Walking-to-PUV: notify only when the boarding stop is very close.
      final nextLeg = !isLastLeg ? _commuteLegs[_currentLegIndex + 1] : null;
      if (nextLeg != null &&
          !nextLeg.isWalking &&
          canTrustStopAlert &&
          dist < _walkingBoardingAlertMeters &&
          !_boardingAlertShown) {
        _boardingAlertShown = true;
        final routeName =
            _visibleRouteData.routes[nextLeg.routeId]?.displayName ??
            'your vehicle';
        _showBoardingAlert(routeName);
      }
      if (canTrustStopAlert && dist < _walkingArrivalMeters && !isLastLeg) {
        _advanceLeg();
        return;
      }
    } else {
      // Transit: trigger Para na only at close range with usable GPS accuracy.
      if (dist < 200 && !_approachWarningShown) {
        _approachWarningShown = true;
      }
      if (canTrustStopAlert &&
          dist < _transitAlightAlertMeters &&
          !_nearingStop) {
        _nearingStop = true;
        _showApproachWarning();
      }
      // Detect passing after the close-range alert has already fired.
      if (_nearingStop &&
          _previousDistToTarget != null &&
          dist > _previousDistToTarget! + 5) {
        _advanceLeg();
        return;
      }
    }
    _previousDistToTarget = dist;
  }

  void _showApproachWarning() {
    if (!mounted) return;
    final leg = _commuteLegs.isNotEmpty ? _commuteLegs[_currentLegIndex] : null;
    if (leg == null || leg.isWalking) return;
    final stopName = _stopName(leg.toStopId) ?? 'the next stop';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(
              Icons.notifications_active,
              color: Colors.white,
              size: 18,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Para na! Alight at $stopName',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        backgroundColor: const Color(0xFFD97706), // amber — alert colour
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
    notif_svc.NotificationService.showApproachNotification();
  }

  void _showBoardingAlert(String routeName) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.directions_bus, color: Colors.white, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Sakay na! Board $routeName here.',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        backgroundColor: ParaColors.primary,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  /// Returns the human-readable stop name for display in alerts.
  String? _stopName(String stopId) {
    if (stopId == '__ORIGIN__') return origin?.name.split(',').first;
    if (stopId == '__DESTINATION__') return destination?.name.split(',').first;
    return _visibleRouteData.stops[stopId]?.name;
  }

  /// Shows a read-only bottom sheet with info about the previously completed leg.
  void _showPreviousLegInfo() {
    if (_currentLegIndex <= 0 || _commuteLegs.isEmpty) return;
    final prevLeg = _commuteLegs[_currentLegIndex - 1];
    final fromName = _stopName(prevLeg.fromStopId) ?? prevLeg.fromStopId;
    final toName = _stopName(prevLeg.toStopId) ?? prevLeg.toStopId;
    final routeName = prevLeg.isWalking
        ? 'Walking'
        : _visibleRouteData.routes[prevLeg.routeId]?.displayName ?? 'Transit';
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: ParaColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Previous Leg',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(
                  Icons.directions_bus_outlined,
                  size: 16,
                  color: ParaColors.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    routeName,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(
                  Icons.trip_origin,
                  size: 13,
                  color: ParaColors.green,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    fromName,
                    style: const TextStyle(
                      fontSize: 13,
                      color: ParaColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                const Icon(Icons.location_on, size: 13, color: ParaColors.red),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(toName, style: const TextStyle(fontSize: 13)),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// "Can't find this vehicle?" — finds alternative PUVs for the current transit leg.
  Future<void> _showAlternativesSheet(Leg currentLeg) async {
    if (destination == null || data == null) return;
    final searchData = data!;
    final currentRouteData = _visibleRouteData;

    // Show loading state
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => const Padding(
        padding: EdgeInsets.all(32),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 12),
              Text(
                'Finding alternatives...',
                style: TextStyle(color: ParaColors.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );

    // Determine the search origin — must be the user's CURRENT position,
    // never the original trip origin (that would suggest routes from the start).
    // Priority: real boarding stop -> last known GPS -> fresh GPS.
    // If none are available, bail out rather than silently rerouting from start.
    final boardingLatLon = currentLeg.fromStopId == '__ORIGIN__'
        ? null
        : _stopLatLon(currentLeg.fromStopId);
    geo_loc.Position? gpsPos;
    try {
      gpsPos = await geo_loc.Geolocator.getCurrentPosition(
        locationSettings: const geo.LocationSettings(
          accuracy: geo_loc.LocationAccuracy.medium,
        ),
      );
    } catch (_) {}

    final searchLat =
        boardingLatLon?.$1 ?? _lastKnownGps?.latitude ?? gpsPos?.latitude;
    final searchLon =
        boardingLatLon?.$2 ?? _lastKnownGps?.longitude ?? gpsPos?.longitude;

    if (searchLat == null || searchLon == null) {
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Unable to determine your current location. Enable GPS and try again.',
          ),
          duration: Duration(seconds: 3),
        ),
      );
      return;
    }

    final substituteJourneys = _findSubstituteJourneysForCurrentLeg(
      currentLeg: currentLeg,
      searchData: searchData,
      searchLat: searchLat,
      searchLon: searchLon,
    );

    final altJourneys = substituteJourneys.isNotEmpty
        ? substituteJourneys
        : _findRerouteJourneysExcludingCurrentRoute(
            currentLeg: currentLeg,
            searchData: searchData,
            searchLat: searchLat,
            searchLon: searchLon,
          );
    final showingSubstitutes = substituteJourneys.isNotEmpty;

    if (!mounted) return;
    Navigator.pop(context); // close loading sheet

    if (altJourneys.isEmpty) {
      final route = currentRouteData.routes[currentLeg.routeId];
      final tag = JourneyDisplay.routeTag(route);
      final typeLabel = () {
        switch (route?.transitType) {
          case TransitType.train:
            return 'Train';
          case TransitType.uvExpress:
            return 'UV Express';
          case TransitType.bus:
            return 'Bus';
          case TransitType.tricycle:
            return 'Tricycle';
          default:
            return 'Jeepney';
        }
      }();
      final routeDesc = tag.isNotEmpty ? '$typeLabel: $tag' : typeLabel;
      showModalBottomSheet(
        context: context,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        builder: (ctx) => Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: ParaColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 20),
              const Icon(
                Icons.search_off_rounded,
                size: 40,
                color: Color(0xFFD97706),
              ),
              const SizedBox(height: 12),
              Text(
                'No substitute $routeDesc found',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: ParaColors.textPrimary,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                'There are no nearby routes that can replace this vehicle from your current boarding area.\n\nYou may try walking to a different stop, or continue waiting for this vehicle.',
                style: TextStyle(
                  fontSize: 13,
                  color: ParaColors.textSecondary,
                  height: 1.5,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: ParaColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  child: const Text(
                    'OK',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      return;
    }

    // Calculate original remaining fare for comparison.
    final origFare = JourneyDisplay.calcJourneyFare(
      journey: Journey(_commuteLegs.sublist(_currentLegIndex)),
      routeData: currentRouteData,
      commuterType: _commuterType,
    );

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.5,
        maxChildSize: 0.85,
        builder: (ctx, sc) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: ParaColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                showingSubstitutes ? 'Substitute Routes' : 'Alternative Routes',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                showingSubstitutes
                    ? 'These routes serve a similar corridor from nearby stops.'
                    : 'Select a route to replace the current leg.',
                style: const TextStyle(
                  fontSize: 12,
                  color: ParaColors.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView.separated(
                  controller: sc,
                  itemCount: altJourneys.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (ctx, i) {
                    final j = altJourneys[i];
                    final newFare = JourneyDisplay.calcJourneyFare(
                      journey: j,
                      routeData: searchData,
                      commuterType: _commuterType,
                    );
                    final delta = newFare - origFare;
                    final deltaStr = delta > 0
                        ? '+₱${delta.ceil()} more'
                        : delta < 0
                        ? '-₱${(-delta).ceil()} less'
                        : 'Same fare';
                    final deltaColor = delta > 0
                        ? ParaColors.red
                        : delta < 0
                        ? ParaColors.green
                        : ParaColors.textSecondary;
                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        Navigator.pop(ctx);
                        // Replace remaining legs with the chosen alternative
                        final enriched = _journeyLegEnricher.enrich(
                          j,
                          searchData,
                        );
                        setState(() {
                          _routeData = searchData;
                          _routesUpdatedBannerVisible = false;
                          _commuteLegs = [
                            ..._commuteLegs.sublist(0, _currentLegIndex),
                            ...enriched,
                          ];
                          // Alternative is drawn from leg 0; offset keeps
                          // highlightCurrentLeg aligned with the new drawing.
                          _legIndexOffset = _currentLegIndex;
                          _approachWarningShown = false;
                          _nearingStop = false;
                          _boardingAlertShown = false;
                          _previousDistToTarget = null;
                          _distanceToTarget.value = null;
                        });
                        _persistCommute();
                        _focusCurrentLeg();
                        mapHelper.drawJourney(
                          Journey(enriched),
                          searchData,
                          searchLat,
                          searchLon,
                          destination!.lat,
                          destination!.lon,
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          border: Border.all(color: ParaColors.border),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Full names of transit legs in this alternative
                            ...j.legs
                                .where((l) => !l.isWalking && l.routeId != null)
                                .map((l) {
                                  final r = searchData.routes[l.routeId];
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 4),
                                    child: Text(
                                      r?.displayName ?? l.routeId ?? 'Transit',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: ParaColors.textPrimary,
                                      ),
                                    ),
                                  );
                                }),
                            const SizedBox(height: 4),
                            JourneyLegFlowRow(
                              legs: _journeyLegEnricher.enrich(j, searchData),
                              routeData: searchData,
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Text(
                                  '₱${newFare.ceil()}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: deltaColor.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    deltaStr,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: deltaColor,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Journey> _findSubstituteJourneysForCurrentLeg({
    required Leg currentLeg,
    required TransitData searchData,
    required double searchLat,
    required double searchLon,
  }) {
    final currentRouteId = currentLeg.routeId;
    if (currentRouteId == null) return [];

    final currentRoute = searchData.routes[currentRouteId];
    final currentType = currentRoute?.transitType;
    if (currentType == null) return [];
    final currentBaseRouteId = searchData.baseRouteId(currentRouteId);

    final target = _latLonForStopInData(searchData, currentLeg.toStopId);
    final destLat = destination!.lat;
    final destLon = destination!.lon;
    final remainingOriginalLegs = _commuteLegs
        .sublist(_currentLegIndex + 1)
        .toList(growable: false);

    const maxBoardWalkM = 850.0;
    final maxTargetWalkM =
        currentType == TransitType.jeepney ||
            currentType == TransitType.uvExpress ||
            currentType == TransitType.bus
        ? 1100.0
        : 900.0;
    const maxDestinationWalkM = 1300.0;
    final bestByRoute = <String, _SubstituteCandidate>{};
    final allowedTypes = _allowedSubstituteTypes(currentType);

    for (final route in searchData.routes.values) {
      final candidateBaseRouteId = searchData.baseRouteId(route.id);
      if (candidateBaseRouteId == currentBaseRouteId) continue;
      if (!allowedTypes.contains(route.transitType)) continue;
      final vehicleTypePenalty = route.transitType == currentType ? 0.0 : 260.0;

      final stopIds = searchData.stopsByRoute[route.id];
      final distances = searchData.routeDistances[route.id];
      if (stopIds == null || distances == null || stopIds.length < 2) {
        continue;
      }

      for (var boardIdx = 0; boardIdx < stopIds.length - 1; boardIdx++) {
        final boardStop = searchData.stops[stopIds[boardIdx]];
        if (boardStop == null) continue;

        final boardWalkM =
            searchData.distance(
              searchLat,
              searchLon,
              boardStop.lat,
              boardStop.lon,
            ) *
            1.4;
        if (boardWalkM > maxBoardWalkM) continue;

        for (
          var alightIdx = boardIdx + 1;
          alightIdx < stopIds.length;
          alightIdx++
        ) {
          final alightStop = searchData.stops[stopIds[alightIdx]];
          if (alightStop == null) continue;

          final targetWalkM = target == null
              ? double.infinity
              : searchData.distance(
                      alightStop.lat,
                      alightStop.lon,
                      target.$1,
                      target.$2,
                    ) *
                    1.4;
          final destinationWalkM =
              searchData.distance(
                alightStop.lat,
                alightStop.lon,
                destLat,
                destLon,
              ) *
              1.4;

          final canRejoinOriginalPlan =
              target != null && targetWalkM <= maxTargetWalkM;
          final canFinishAtDestination =
              destinationWalkM <= maxDestinationWalkM;
          if (!canRejoinOriginalPlan && !canFinishAtDestination) continue;

          final transitDistanceM = (distances[alightIdx] - distances[boardIdx])
              .abs();
          if (transitDistanceM < 250) continue;

          final legs = <Leg>[];
          if (boardWalkM > 35) {
            legs.add(
              Leg(
                fromStopId: currentLeg.fromStopId,
                toStopId: boardStop.id,
                startTime: 0,
                endTime: 0,
                isWalking: true,
                distance: boardWalkM,
              ),
            );
          }
          legs.add(
            Leg(
              fromStopId: boardStop.id,
              toStopId: alightStop.id,
              startTime: 0,
              endTime: 0,
              routeId: route.id,
            ),
          );

          if (canRejoinOriginalPlan && remainingOriginalLegs.isNotEmpty) {
            if (alightStop.id != currentLeg.toStopId && targetWalkM > 35) {
              legs.add(
                Leg(
                  fromStopId: alightStop.id,
                  toStopId: currentLeg.toStopId,
                  startTime: 0,
                  endTime: 0,
                  isWalking: true,
                  distance: targetWalkM,
                ),
              );
            }
            legs.addAll(remainingOriginalLegs);
          } else if (destinationWalkM > 35) {
            legs.add(
              Leg(
                fromStopId: alightStop.id,
                toStopId: '__DESTINATION__',
                startTime: 0,
                endTime: 0,
                isWalking: true,
                distance: destinationWalkM,
              ),
            );
          }

          final score =
              boardWalkM * 1.4 +
              (canRejoinOriginalPlan ? targetWalkM : destinationWalkM * 1.25) +
              transitDistanceM * 0.05 +
              (canRejoinOriginalPlan ? 0 : 220) +
              vehicleTypePenalty;
          final candidate = _SubstituteCandidate(
            journey: Journey(legs),
            score: score,
          );
          final previous = bestByRoute[candidateBaseRouteId];
          if (previous == null || candidate.score < previous.score) {
            bestByRoute[candidateBaseRouteId] = candidate;
          }
        }
      }
    }

    final candidates = bestByRoute.values.toList()
      ..sort((a, b) => a.score.compareTo(b.score));
    return candidates.take(5).map((candidate) => candidate.journey).toList();
  }

  List<Journey> _findRerouteJourneysExcludingCurrentRoute({
    required Leg currentLeg,
    required TransitData searchData,
    required double searchLat,
    required double searchLon,
  }) {
    final raptor = Raptor(searchData);
    final distOriginToDest = searchData.distance(
      searchLat,
      searchLon,
      destination!.lat,
      destination!.lon,
    );

    return raptor
        .search(
          searchLat,
          searchLon,
          destination!.lat,
          destination!.lon,
          excludeRouteId: currentLeg.routeId,
        )
        .where((j) {
          final transitLegs = j.legs
              .where((l) => !l.isWalking && l.routeId != null)
              .toList();
          if (transitLegs.isEmpty) return false;

          final firstTransit = transitLegs.first;
          final boardStop = searchData.stops[firstTransit.fromStopId];
          if (boardStop == null) return false;

          final walkToBoardM = searchData.distance(
            searchLat,
            searchLon,
            boardStop.lat,
            boardStop.lon,
          );
          if (walkToBoardM > 600) return false;

          for (final leg in j.legs) {
            if (leg.isWalking || leg.routeId == null) continue;
            final alightStop = searchData.stops[leg.toStopId];
            if (alightStop == null) continue;
            if (searchData.distance(
                  alightStop.lat,
                  alightStop.lon,
                  destination!.lat,
                  destination!.lon,
                ) >
                distOriginToDest + 150) {
              return false;
            }
          }
          return true;
        })
        .toList();
  }

  Set<TransitType> _allowedSubstituteTypes(TransitType currentType) {
    return switch (currentType) {
      TransitType.jeepney => {TransitType.jeepney, TransitType.bus},
      TransitType.uvExpress => {TransitType.uvExpress},
      TransitType.bus => {TransitType.bus, TransitType.jeepney},
      TransitType.train => {TransitType.train},
      TransitType.tricycle => {TransitType.tricycle},
    };
  }

  (double, double)? _latLonForStopInData(TransitData routeData, String stopId) {
    if (stopId == '__ORIGIN__') {
      return origin != null ? (origin!.lat, origin!.lon) : null;
    }
    if (stopId == '__DESTINATION__') {
      return destination != null ? (destination!.lat, destination!.lon) : null;
    }
    final stop = routeData.stops[stopId];
    return stop == null ? null : (stop.lat, stop.lon);
  }

  void _advanceLeg() {
    if (_currentLegIndex >= _commuteLegs.length - 1) {
      _showArrivalDialog();
      return;
    }
    final completedLeg = _commuteLegs[_currentLegIndex];
    setState(() {
      _currentLegIndex++;
      _distanceToTarget.value = null;
      _previousDistToTarget = null;
      _approachWarningShown = false;
      _nearingStop = false;
      _boardingAlertShown = false;
    });
    _persistCommute();
    _focusCurrentLeg();
    if (!completedLeg.isWalking) {
      _showTransferFeedback(completedLeg);
    }
  }

  void _showTransferFeedback(Leg completedLeg) {
    if (!mounted) return;
    final routeName = completedLeg.routeId != null
        ? _visibleRouteData.routes[completedLeg.routeId]?.displayName ??
              'this leg'
        : 'this leg';

    String? selectedRating;
    final commentCtrl = TextEditingController();

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final bottomInsets = MediaQuery.of(ctx).viewInsets.bottom;
          return Padding(
            padding: EdgeInsets.fromLTRB(24, 16, 24, bottomInsets + 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 5,
                    decoration: BoxDecoration(
                      color: Colors.grey[300],
                      borderRadius: BorderRadius.circular(2.5),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'How was $routeName?',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: ParaColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Your feedback helps improve Para for everyone.',
                  style: TextStyle(
                    fontSize: 13,
                    color: ParaColors.textSecondary,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (final value in ['good', 'bad']) ...[
                      GestureDetector(
                        onTap: () =>
                            setSheetState(() => selectedRating = value),
                        child: Container(
                          width: 130,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          decoration: BoxDecoration(
                            color: selectedRating == value
                                ? (value == 'good'
                                      ? ParaColors.greenLight
                                      : ParaColors.red.withValues(alpha: 0.1))
                                : ParaColors.surface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: selectedRating == value
                                  ? (value == 'good'
                                        ? ParaColors.green
                                        : ParaColors.red)
                                  : ParaColors.border,
                              width: selectedRating == value ? 2 : 1,
                            ),
                          ),
                          child: Column(
                            children: [
                              Text(
                                value == 'good' ? '👍' : '👎',
                                style: const TextStyle(fontSize: 32),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                value == 'good' ? 'Good' : 'Bad',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: value == 'good'
                                      ? ParaColors.green
                                      : ParaColors.red,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (selectedRating != null) ...[
                  const SizedBox(height: 16),
                  TextField(
                    controller: commentCtrl,
                    maxLines: 2,
                    maxLength: 200,
                    decoration: InputDecoration(
                      hintText: selectedRating == 'good'
                          ? 'What did you like? (optional)'
                          : 'What went wrong? (optional)',
                      hintStyle: const TextStyle(
                        color: ParaColors.textTertiary,
                        fontSize: 13,
                      ),
                      filled: true,
                      fillColor: ParaColors.surface,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                      counterStyle: const TextStyle(
                        fontSize: 11,
                        color: ParaColors.textTertiary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        if (completedLeg.routeId != null) {
                          try {
                            await Supabase.instance.client
                                .from('leg_feedback')
                                .insert({
                                  'user_id': Supabase
                                      .instance
                                      .client
                                      .auth
                                      .currentUser
                                      ?.id,
                                  'route_id': completedLeg.routeId,
                                  'feedback': selectedRating,
                                  if (commentCtrl.text.trim().isNotEmpty)
                                    'comment': commentCtrl.text.trim(),
                                  'created_at': DateTime.now()
                                      .toIso8601String(),
                                });
                          } catch (_) {}
                        }
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Thanks for your feedback ${selectedRating == 'good' ? '👍' : '👎'}',
                              ),
                              behavior: SnackBarBehavior.floating,
                              duration: const Duration(seconds: 2),
                            ),
                          );
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: ParaColors.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'Submit Feedback',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text(
                    'Skip',
                    style: TextStyle(color: ParaColors.textTertiary),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    ).whenComplete(() => commentCtrl.dispose());
  }

  void _showArrivalDialog() {
    _commutePositionStream?.cancel();
    _scheduleShareExpiryAfterArrival();
    final completedAt = DateTime.now();
    final startedAt = _commuteStartedAt ?? completedAt;
    final elapsedMinutes = completedAt.difference(startedAt).inMinutes;
    final durationMinutes = elapsedMinutes < 1 ? 1 : elapsedMinutes;
    // Commute history is local, so guests can use it too.
    if (origin != null && destination != null) {
      final entry = CommuteHistoryEntry(
        originName: origin!.name,
        destinationName: destination!.name,
        originLat: origin!.lat,
        originLon: origin!.lon,
        destLat: destination!.lat,
        destLon: destination!.lon,
        commutedAt: completedAt,
        durationMinutes: durationMinutes,
        commuterType: _commuterType,
      );
      CommuteHistoryService.log(entry);
    }
    unawaited(
      _logCommuteAnalytics(
        durationMinutes: durationMinutes,
        completedAt: completedAt,
      ),
    );
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('You\'ve arrived! 🎉'),
        content: const Text('You have reached your destination.'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              // Chain feedback prompt before exiting commute
              _showCommuteFeedbackPrompt();
            },
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  /// Post-arrival feedback prompt — asks for a thumbs up/down and text comment.
  /// Chains into the save route prompt when dismissed or submitted.
  void _showCommuteFeedbackPrompt() {
    if (!mounted || origin == null || destination == null) {
      _showSaveRoutePrompt();
      return;
    }

    bool? isPositive;
    final commentCtrl = TextEditingController();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      isDismissible: false, // Force them to explicitly skip or submit
      enableDrag: false,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final bottomInsets = MediaQuery.of(ctx).viewInsets.bottom;
            return Padding(
              padding: EdgeInsets.fromLTRB(24, 16, 24, bottomInsets + 24),

              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'How was your commute?',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: ParaColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Help us improve the routes and the Para experience.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      color: ParaColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // Thumbs Up
                      InkWell(
                        onTap: () => setSheetState(() => isPositive = true),
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 16,
                          ),
                          decoration: BoxDecoration(
                            color: isPositive == true
                                ? ParaColors.greenLight
                                : ParaColors.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isPositive == true
                                  ? ParaColors.green
                                  : ParaColors.border,
                              width: isPositive == true ? 2 : 1,
                            ),
                          ),
                          child: const Column(
                            children: [
                              Icon(
                                Icons.thumb_up_alt_outlined,
                                size: 32,
                                color: ParaColors.green,
                              ),
                              SizedBox(height: 8),
                              Text(
                                'Good',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: ParaColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      // Thumbs Down
                      InkWell(
                        onTap: () => setSheetState(() => isPositive = false),
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 16,
                          ),
                          decoration: BoxDecoration(
                            color: isPositive == false
                                ? ParaColors.red.withValues(alpha: 0.1)
                                : ParaColors.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isPositive == false
                                  ? ParaColors.red
                                  : ParaColors.border,
                              width: isPositive == false ? 2 : 1,
                            ),
                          ),
                          child: const Column(
                            children: [
                              Icon(
                                Icons.thumb_down_alt_outlined,
                                size: 32,
                                color: ParaColors.red,
                              ),
                              SizedBox(height: 8),
                              Text(
                                'Needs Work',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: ParaColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (isPositive != null) ...[
                    const SizedBox(height: 24),
                    TextField(
                      controller: commentCtrl,
                      maxLines: 3,
                      maxLength: 300,
                      decoration: InputDecoration(
                        hintText: isPositive!
                            ? 'What did you like about this route?'
                            : 'What went wrong? (e.g. Traffic, bad directions)',
                        hintStyle: const TextStyle(
                          color: ParaColors.textTertiary,
                          fontSize: 13,
                        ),
                        filled: true,
                        fillColor: ParaColors.surface,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        onPressed: () async {
                          final nav = Navigator.of(ctx);
                          final comment = commentCtrl.text.trim();
                          final user =
                              Supabase.instance.client.auth.currentUser;

                          try {
                            await Supabase.instance.client
                                .from('commute_feedback')
                                .insert({
                                  'user_id': user?.id,
                                  'origin_name': origin!.name,
                                  'destination_name': destination!.name,
                                  'is_positive': isPositive,
                                  'comments': comment.isNotEmpty
                                      ? comment
                                      : null,
                                  'created_at': DateTime.now()
                                      .toIso8601String(),
                                });
                          } catch (_) {} // Fail silently if offline

                          nav.pop();
                          if (mounted) _showSaveRoutePrompt();
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: ParaColors.primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text(
                          'Submit Feedback',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: OutlinedButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _showSaveRoutePrompt();
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: ParaColors.textSecondary,
                        side: const BorderSide(color: ParaColors.border),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'Skip for now',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  /// Post-arrival save prompt — appears after the user completes a commute.
  /// Only then can they choose to bookmark the route.
  void _showSaveRoutePrompt() {
    if (!mounted || origin == null || destination == null) {
      _exitCommute();
      return;
    }
    final originShort = origin!.name.split(',').first;
    final destShort = destination!.name.split(',').first;
    final user = Supabase.instance.client.auth.currentUser;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      isDismissible: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 5,
                decoration: BoxDecoration(
                  color: Colors.grey[300],
                  borderRadius: BorderRadius.circular(2.5),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: ParaColors.primaryLight,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Column(
                    children: [
                      const Icon(
                        Icons.trip_origin,
                        size: 14,
                        color: ParaColors.green,
                      ),
                      Container(width: 2, height: 18, color: ParaColors.border),
                      const Icon(
                        Icons.location_on,
                        size: 14,
                        color: ParaColors.red,
                      ),
                    ],
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          originShort,
                          style: const TextStyle(
                            fontSize: 13,
                            color: ParaColors.textSecondary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          destShort,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: ParaColors.textPrimary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Save this route?',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: ParaColors.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Now that you\'ve tried it, you can bookmark\nthis route for quick access next time.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: ParaColors.textSecondary,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 24),
            if (user == null) ...[
              // Guest: save locally, no account upsell
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () async {
                    Navigator.pop(ctx);
                    await _saveCommuteRoute();
                  },
                  icon: const Icon(Icons.bookmark_border, size: 18),
                  label: const Text('Save Route'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: ParaColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 0,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: ParaColors.textSecondary,
                    side: const BorderSide(color: ParaColors.border),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('No thanks'),
                ),
              ),
            ] else ...[
              // Signed-in: offer save
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () async {
                    Navigator.pop(ctx);
                    await _saveCommuteRoute();
                  },
                  icon: const Icon(Icons.bookmark_add_outlined),
                  label: const Text('Save Route'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: ParaColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: TextButton.styleFrom(
                    foregroundColor: ParaColors.textTertiary,
                  ),
                  child: const Text('No thanks'),
                ),
              ),
            ],
          ],
        ),
      ),
    ).whenComplete(_exitCommute);
  }

  /// Builds a [SavedRoute] from the legs the user actually rode and saves it.
  Future<void> _saveCommuteRoute() async {
    if (origin == null || destination == null || data == null) return;
    final routeData = _visibleRouteData;
    final legs = _commuteLegs.map((leg) {
      String? fromName;
      if (leg.fromStopId == '__ORIGIN__') {
        fromName = origin!.name;
      } else if (leg.fromStopId == '__DESTINATION__') {
        fromName = destination!.name;
      } else {
        fromName = routeData.stops[leg.fromStopId]?.name;
      }
      String? toName;
      if (leg.toStopId == '__ORIGIN__') {
        toName = origin!.name;
      } else if (leg.toStopId == '__DESTINATION__') {
        toName = destination!.name;
      } else {
        toName = routeData.stops[leg.toStopId]?.name;
      }
      return SavedLeg(
        fromStopId: leg.fromStopId,
        toStopId: leg.toStopId,
        routeId: leg.routeId,
        isWalking: leg.isWalking,
        distance: leg.distance,
        fromStopName: fromName,
        toStopName: toName,
        routeDisplayName: leg.routeId != null
            ? routeData.routes[leg.routeId]?.displayName
            : null,
      );
    }).toList();

    final savedRoute = SavedRoute(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      originName: origin!.name,
      destinationName: destination!.name,
      originLat: origin!.lat,
      originLon: origin!.lon,
      destLat: destination!.lat,
      destLon: destination!.lon,
      legs: legs,
      savedAt: DateTime.now(),
    );
    await SavedRoutesService.save(savedRoute);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('🔖 Route saved! Find it in Profile → Saved Routes.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _exitCommute() {
    _commutePositionStream?.cancel();
    setState(() {
      _commuteActive = false;
      origin = null;
      destination = null;
      _allResults = [];
      results = [];
      _routeData = null;
      _routesUpdatedBannerVisible = false;
      _selectedJourneyIndex = 0;
      _journeyLabels = {};
      _trafficDelayAlertKeys.clear();
      _mapboxEtaMinutes.clear();
      _commuteStartedAt = null;
      _commuteEstimatedMinutes = null;
    });
    commuteActiveNotifier.value = false;
    _clearPersistedCommute();
    mapHelper.clear();
  }

  void _focusCurrentLeg() {
    if (_commuteLegs.isEmpty) return;
    final leg = _commuteLegs[_currentLegIndex];
    final from = _stopLatLon(leg.fromStopId);
    final to = _stopLatLon(leg.toStopId);
    if (from == null || to == null) return;
    mapHelper.focusLeg(Position(from.$2, from.$1), Position(to.$2, to.$1));
    // Re-colour legs: grey out done, dim upcoming, brighten current.
    // Subtract the offset so the index is relative to the drawn journey,
    // which starts at 0 whether it's the original or an alternative.
    mapHelper.highlightCurrentLeg(_currentLegIndex - _legIndexOffset);
  }

  // ── Share location ──────────────────────────────────────────────────────

  /// Determines the current commute context for the share update.
  ({String mode, String? routeName, int? etaMinutes}) _getShareContext() {
    if (!_commuteActive || _commuteLegs.isEmpty) {
      return (mode: 'inactive', routeName: null, etaMinutes: null);
    }

    final routeData = _visibleRouteData;
    final leg = _commuteLegs[_currentLegIndex];
    String mode;
    String? routeName;

    if (leg.isWalking) {
      mode = 'walking';
    } else {
      final route = routeData.routes[leg.routeId];
      final transitType = route?.transitType;
      mode = switch (transitType) {
        TransitType.jeepney => 'jeepney',
        TransitType.uvExpress => 'uv',
        TransitType.bus => 'bus',
        TransitType.train => 'train',
        TransitType.tricycle => 'tricycle',
        null => 'transit',
      };
      routeName = route?.displayName;
    }

    // Calculate remaining ETA from current leg onwards.
    // Prefer Mapbox leg durations captured during drawJourney (real road times);
    // fall back to speed-based estimate if not yet fetched.
    double remainingMinutes = 0;
    final mapboxDurations = mapHelper.legDurationsSeconds;

    for (int i = _currentLegIndex; i < _commuteLegs.length; i++) {
      if (i < mapboxDurations.length && mapboxDurations[i] > 0) {
        // Use real Mapbox duration for this leg
        remainingMinutes += mapboxDurations[i] / 60.0;
      } else {
        // Fall back to speed estimate
        final l = _commuteLegs[i];
        if (l.isWalking) {
          remainingMinutes += (l.distance ?? 0) / 80.0;
        } else {
          final dist = JourneyDisplay.legDistanceMeters(l, routeData);
          final transitType = routeData.routes[l.routeId]?.transitType;
          final speed = switch (transitType) {
            TransitType.train => 667.0,
            TransitType.uvExpress => 233.0,
            TransitType.bus => 200.0,
            TransitType.tricycle => 200.0,
            TransitType.jeepney || null => 167.0,
          };
          remainingMinutes += dist / speed;
        }
      }
    }

    return (
      mode: mode,
      routeName: routeName,
      etaMinutes: remainingMinutes.ceil(),
    );
  }

  geo.LocationSettings _shareLocationSettings() {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return geo_android.AndroidSettings(
        accuracy: geo_loc.LocationAccuracy.high,
        distanceFilter: 5,
        intervalDuration: const Duration(seconds: 5),
        foregroundNotificationConfig:
            const geo_android.ForegroundNotificationConfig(
              notificationTitle: 'Para live location active',
              notificationText:
                  'Your commute location is being shared in the background.',
              notificationChannelName: 'Live location sharing',
              enableWakeLock: true,
              setOngoing: true,
            ),
      );
    }

    return const geo.LocationSettings(accuracy: geo_loc.LocationAccuracy.high);
  }

  Future<void> _requestShareNotificationPermissionIfNeeded() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final status = await Permission.notification.status;
    if (status.isDenied || status.isRestricted) {
      await Permission.notification.request();
    }
  }

  Future<void> _pushSharedLocationOnce({geo_loc.Position? position}) async {
    if (!_locationShareService.isSharing ||
        _shareUpdateInFlight ||
        _shareArrivalExpiryUiTimer != null) {
      return;
    }
    _shareUpdateInFlight = true;
    try {
      final p =
          position ??
          await geo_loc.Geolocator.getCurrentPosition(
            locationSettings: const geo.LocationSettings(
              accuracy: geo_loc.LocationAccuracy.high,
            ),
          );
      _lastKnownGps = p;
      final ctx = _getShareContext();
      await _locationShareService.updateLocation(
        p.latitude,
        p.longitude,
        currentMode: ctx.mode,
        currentRouteName: ctx.routeName,
        etaMinutes: ctx.etaMinutes,
        destinationName: destination?.name,
        destinationLat: destination?.lat,
        destinationLng: destination?.lon,
      );
    } catch (_) {
    } finally {
      _shareUpdateInFlight = false;
    }
  }

  void _startSharePositionStream() {
    unawaited(_sharePositionStream?.cancel());
    _sharePositionStream =
        geo_loc.Geolocator.getPositionStream(
          locationSettings: _shareLocationSettings(),
        ).listen((pos) {
          if (pos.accuracy > 80) return;
          unawaited(_pushSharedLocationOnce(position: pos));
          if (mounted &&
              _commuteActive &&
              _shareArrivalExpiryUiTimer == null &&
              pos.accuracy <= 50) {
            _checkArrival(pos);
          }
        }, onError: (_) {});
  }

  void _scheduleShareExpiryAfterArrival() {
    if (!_locationShareService.isSharing) return;
    unawaited(_sharePositionStream?.cancel());
    _sharePositionStream = null;
    _shareArrivalExpiryUiTimer?.cancel();
    unawaited(
      _locationShareService.markArrivedAndExpireAfter(
        LocationShareService.arrivalExpiry,
      ),
    );
    _shareArrivalExpiryUiTimer = Timer(LocationShareService.arrivalExpiry, () {
      _shareArrivalExpiryUiTimer = null;
      if (mounted) setState(() => _isSharingLocation = false);
    });
  }

  Future<void> _startSharing() async {
    try {
      _shareArrivalExpiryUiTimer?.cancel();
      _shareArrivalExpiryUiTimer = null;
      final user = Supabase.instance.client.auth.currentUser;

      await _requestShareNotificationPermissionIfNeeded();
      final pos = await geo_loc.Geolocator.getCurrentPosition(
        locationSettings: const geo.LocationSettings(
          accuracy: geo_loc.LocationAccuracy.high,
        ),
      );

      String shareLabel = 'Para Commuter';
      String? shareUsername;
      final meta = user?.userMetadata;
      if (user != null) {
        shareUsername = meta?['username'] as String?;
        shareLabel = shareUsername != null && shareUsername.isNotEmpty
            ? '@$shareUsername'
            : (meta?['full_name'] ??
                      meta?['name'] ??
                      user.email?.split('@').first ??
                      'Para Commuter')
                  as String;
      }

      final id = await _locationShareService.startSharing(
        label: shareLabel,
        username: shareUsername,
        destinationName: destination?.name,
        destinationLat: destination?.lat,
        destinationLng: destination?.lon,
      );

      if (id == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Failed to start sharing.')),
          );
        }
        return;
      }

      await _pushSharedLocationOnce(position: pos);
      _startSharePositionStream();

      setState(() => _isSharingLocation = true);
      if (mounted) _showShareSheet();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not get location: $e')));
      }
    }
  }

  Future<void> _stopSharing() async {
    await _sharePositionStream?.cancel();
    _sharePositionStream = null;
    _shareArrivalExpiryUiTimer?.cancel();
    _shareArrivalExpiryUiTimer = null;
    await _locationShareService.stopSharing();
    setState(() => _isSharingLocation = false);
    if (mounted) {
      Navigator.pop(context); // close the share sheet
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Location sharing stopped'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _showShareSheet() {
    final token = _locationShareService.shareToken;
    final link = token == null
        ? LocationShareService.shareBaseUrl
        : '${LocationShareService.shareBaseUrl}/track?token=$token';
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 5,
                  decoration: BoxDecoration(
                    color: Colors.grey[300],
                    borderRadius: BorderRadius.circular(2.5),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  const Icon(Icons.location_on, color: Colors.green),
                  const SizedBox(width: 8),
                  const Text(
                    'Sharing your location',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: Colors.green,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Live · updates every 5 seconds',
                    style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                  ),
                ],
              ),
              if (destination != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Heading to: ${destination!.name}',
                  style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                ),
              ],
              if (_commuteActive && _commuteLegs.isNotEmpty) ...[
                const SizedBox(height: 4),
                Builder(
                  builder: (_) {
                    final ctx = _getShareContext();
                    final modeText = ctx.mode == 'inactive'
                        ? 'Not in active commute'
                        : 'Currently: ${ctx.routeName ?? ctx.mode}';
                    final etaText = ctx.etaMinutes != null
                        ? ' · ETA: ~${ctx.etaMinutes} min'
                        : '';
                    return Text(
                      '$modeText$etaText',
                      style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                    );
                  },
                ),
              ],
              const SizedBox(height: 16),
              const Text(
                'Share this link:',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.grey[100],
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.grey[300]!),
                ),
                child: Text(
                  link,
                  style: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Anyone with this link can see your live location.',
                style: TextStyle(fontSize: 11, color: Colors.grey[500]),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: link));
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Link copied to clipboard!'),
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.copy),
                  label: const Text('Copy Link'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    foregroundColor: Theme.of(context).colorScheme.onPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _stopSharing,
                  icon: const Icon(Icons.stop),
                  label: const Text('Stop Sharing'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.red,
                    side: const BorderSide(color: Colors.red),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ─────────────────────────────────────────────────────────────────────────

  Widget _buildCommutePanel() {
    if (_commuteLegs.isEmpty) return const SizedBox.shrink();
    final routeData = _visibleRouteData;
    final leg = _commuteLegs[_currentLegIndex];
    final isLast = _currentLegIndex == _commuteLegs.length - 1;
    final total = _commuteLegs.length;
    final progress = (_currentLegIndex + 1) / total;

    String resolveStopName(String stopId) {
      if (stopId == '__ORIGIN__') return origin?.name ?? 'Origin';
      if (stopId == '__DESTINATION__') {
        return destination?.name ?? 'Destination';
      }
      return routeData.stops[stopId]?.name ?? 'Stop';
    }

    final fromName = resolveStopName(leg.fromStopId);
    final toName = resolveStopName(leg.toStopId);

    Widget legIcon;
    String legTitle;
    String vehicleLabel;
    Color vehicleBg;
    Color vehicleFg;
    final legFare = leg.isWalking
        ? 0.0
        : JourneyDisplay.calcLegFare(
            leg: leg,
            routeData: routeData,
            commuterType: _commuterType,
          );

    if (leg.isWalking) {
      legIcon = const Icon(
        Icons.directions_walk,
        size: 22,
        color: ParaColors.walkText,
      );
      final distM = (leg.distance ?? 0).toStringAsFixed(0);
      legTitle = 'Walk ${distM}m';
      vehicleLabel = 'Walking';
      vehicleBg = ParaColors.walkBg;
      vehicleFg = ParaColors.walkText;
    } else {
      final route = routeData.routes[leg.routeId];
      final type = route?.transitType;
      legTitle = route?.displayName ?? 'Transit';
      legIcon = type == TransitType.uvExpress
          ? Icon(type!.icon, size: 22, color: ParaColors.uvText)
          : type != null
          ? Image.asset(
              type.assetPath,
              width: 22,
              height: 22,
              fit: BoxFit.contain,
            )
          : const Icon(
              Icons.directions_transit,
              size: 22,
              color: ParaColors.primary,
            );
      switch (type) {
        case TransitType.train:
          vehicleLabel = 'Train';
          vehicleBg = ParaColors.trainBg;
          vehicleFg = ParaColors.trainText;
        case TransitType.uvExpress:
          vehicleLabel = 'UV';
          vehicleBg = ParaColors.uvBg;
          vehicleFg = ParaColors.uvText;
        case TransitType.bus:
          vehicleLabel = 'Bus';
          vehicleBg = ParaColors.busBg;
          vehicleFg = ParaColors.busText;
        case TransitType.tricycle:
          vehicleLabel = 'Tricycle';
          vehicleBg = ParaColors.tricycleBg;
          vehicleFg = ParaColors.tricycleText;
        default:
          vehicleLabel = 'Jeepney';
          vehicleBg = ParaColors.jeepneyBg;
          vehicleFg = ParaColors.jeepneyText;
      }
    }

    return SafeArea(
      top: false,
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 12)],
        ),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Progress bar
            Row(
              children: [
                Text(
                  'Step ${_currentLegIndex + 1} of $total',
                  style: const TextStyle(
                    fontSize: 11,
                    color: ParaColors.textTertiary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: _isSharingLocation ? _showShareSheet : _startSharing,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_isSharingLocation) ...[
                          Container(
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(
                              color: Colors.green,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 4),
                        ],
                        Icon(
                          Icons.share_location,
                          size: 20,
                          color: _isSharingLocation
                              ? Colors.green
                              : ParaColors.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: _showExitCommuteDialog,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  color: ParaColors.textSecondary,
                ),
              ],
            ),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 5,
                backgroundColor: ParaColors.surface,
                color: ParaColors.primary,
              ),
            ),
            const SizedBox(height: 14),
            // Back arrow + Vehicle chip + leg title row
            Row(
              children: [
                // Back arrow — review previous leg (read-only)
                if (_currentLegIndex > 0)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: GestureDetector(
                      onTap: _showPreviousLegInfo,
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: ParaColors.surface,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: ParaColors.border),
                        ),
                        child: const Icon(
                          Icons.arrow_back_ios_new,
                          size: 14,
                          color: ParaColors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: vehicleBg,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    children: [
                      SizedBox(width: 18, height: 18, child: legIcon),
                      const SizedBox(width: 6),
                      Text(
                        vehicleLabel,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: vehicleFg,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    legTitle,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: ParaColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            // 'Can't find this vehicle' — shown only on transit legs
            if (!leg.isWalking) ...[
              const SizedBox(height: 8),
              Builder(
                builder: (_) {
                  final route = routeData.routes[leg.routeId];
                  final tag = JourneyDisplay.routeTag(route);
                  final typeLabel = () {
                    switch (route?.transitType) {
                      case TransitType.train:
                        return 'Train';
                      case TransitType.uvExpress:
                        return 'UV Express';
                      case TransitType.bus:
                        return 'Bus';
                      case TransitType.tricycle:
                        return 'Tricycle';
                      default:
                        return 'Jeepney';
                    }
                  }();
                  final label = tag.isNotEmpty
                      ? "Can't find $typeLabel: $tag?"
                      : "Can't find this $typeLabel?";
                  return GestureDetector(
                    onTap: () => _showAlternativesSheet(leg),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF7ED),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFFDBA74)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.search_off_rounded,
                            size: 15,
                            color: Color(0xFFD97706),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            label,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFFD97706),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
            if (legFare > 0) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(
                    Icons.receipt_outlined,
                    size: 14,
                    color: ParaColors.green,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Estimated fare: \u20B1${legFare.ceil()}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: ParaColors.green,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            // From → To
            Row(
              children: [
                const Icon(
                  Icons.trip_origin,
                  size: 13,
                  color: ParaColors.green,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    fromName,
                    style: const TextStyle(
                      fontSize: 12,
                      color: ParaColors.textSecondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                const Icon(Icons.location_on, size: 13, color: ParaColors.red),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    toName,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: ParaColors.textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            // GPS distance chip — uses ValueListenableBuilder so only this
            // chip rebuilds when GPS distance changes (not the whole page).
            ValueListenableBuilder<double?>(
              valueListenable: _distanceToTarget,
              builder: (context, dist, _) {
                if (dist == null) return const SizedBox.shrink();
                final distText = dist < 1000
                    ? '${dist.toStringAsFixed(0)}m to stop'
                    : '${(dist / 1000).toStringAsFixed(1)}km to stop';
                return Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.gps_fixed,
                        size: 13,
                        color: ParaColors.primary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        distText,
                        style: const TextStyle(
                          fontSize: 12,
                          color: ParaColors.primary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 14),
            // Action buttons
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: () =>
                        isLast ? _showArrivalDialog() : _advanceLeg(),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: ParaColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: Text(
                      isLast ? "I've arrived" : 'Next step',
                      style: const TextStyle(fontWeight: FontWeight.w600),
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

  // ─── Traffic toggle ──────────────────────────────────────────────────────────

  Future<void> _toggleTraffic() async {
    setState(() => _showTraffic = !_showTraffic);
    if (_mapboxMap == null) return;
    await SharedMapWidget.setTrafficVisible(_mapboxMap!, _showTraffic);
  }
}

class _SubstituteCandidate {
  final Journey journey;
  final double score;

  const _SubstituteCandidate({required this.journey, required this.score});
}
