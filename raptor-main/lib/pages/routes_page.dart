import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:geolocator/geolocator.dart';
import '../services/supabase_gtfs_service.dart';
import '../models/models.dart';
import '../ui/guided_tour.dart';
import '../ui/para_colors.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'route_map_screen.dart';

class RoutesPage extends StatefulWidget {
  const RoutesPage({super.key});

  @override
  State<RoutesPage> createState() => _RoutesPageState();
}

class _RoutesPageState extends State<RoutesPage> {
  final SearchController _searchController = SearchController();

  List<PuvRoute> _allRoutes = [];
  List<PuvRoute> _favorites = [];
  Set<String> _favoriteIds = {};
  Map<String, List<Trip>> _tripsByRoute = {};
  Map<String, Stop> _stops = {};
  Map<String, List<StopTime>> _sortedStopTimesByTrip = {};
  Map<String, List<Stop>> _routeStopsCache = {};
  Map<String, List<List<double>>?> _shapePointsCache = {};
  bool _loading = true;

  // Filter
  String _activeFilter = 'All';
  static const _filters = [
    'All',
    'Jeepney',
    'UV Express',
    'Bus',
    'Train',
    'Tricycle',
  ];

  static const int _maxFavorites = 25;

  // Nearby routes
  Position? _userPosition;
  List<(PuvRoute, double)> _nearbyRoutes = [];
  bool _locationDenied = false;

  // Realtime subscription for live GTFS updates
  RealtimeChannel? _realtimeChannel;
  Timer? _gtfsRefreshDebounce;

  @override
  void initState() {
    super.initState();
    _loadData();
    _getUserLocation();
    _subscribeToRealtimeUpdates();
  }

  @override
  void dispose() {
    _realtimeChannel?.unsubscribe();
    _gtfsRefreshDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  /// Listens for changes to routes table from the admin tool and auto-refreshes.
  void _subscribeToRealtimeUpdates() {
    try {
      _realtimeChannel = Supabase.instance.client
          .channel('routes-page-changes')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'routes',
            callback: (payload) {
              _scheduleGtfsRefresh();
            },
          )
          .subscribe();
    } catch (_) {
      // Realtime not available — fail silently
    }
  }

  void _scheduleGtfsRefresh() {
    if (!mounted) return;
    _gtfsRefreshDebounce?.cancel();
    _gtfsRefreshDebounce = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      _loadData(forceRefresh: true);
    });
  }

  Future<void> _loadData({bool forceRefresh = false}) async {
    final gtfs = await SupabaseGtfsService().loadAll(
      forceRefresh: forceRefresh,
    );

    final tripsByRoute = <String, List<Trip>>{};
    for (final trip in gtfs.trips) {
      tripsByRoute.putIfAbsent(trip.routeId, () => []).add(trip);
    }

    final sortedStopTimesByTrip = <String, List<StopTime>>{};
    for (final st in gtfs.stopTimes) {
      sortedStopTimesByTrip.putIfAbsent(st.tripId, () => []).add(st);
    }
    for (final entry in sortedStopTimesByTrip.entries) {
      entry.value.sort((a, b) => a.stopSequence.compareTo(b.stopSequence));
    }

    final allRoutes = gtfs.routes.values.toList();

    // Build caches once so _getRouteStops / _getShapePoints are O(1) lookups.
    final routeStopsCache = <String, List<Stop>>{};
    final shapePointsCache = <String, List<List<double>>?>{};
    for (final route in allRoutes) {
      final trips = tripsByRoute[route.id] ?? [];
      if (trips.isEmpty) continue;
      final stopTimes = sortedStopTimesByTrip[trips.first.id] ?? [];
      routeStopsCache[route.id] = stopTimes
          .map((st) => gtfs.stops[st.stopId])
          .whereType<Stop>()
          .toList();
      if (route.id.toUpperCase().startsWith('ROUTE')) {
        final shapeId = trips.first.shapeId;
        shapePointsCache[route.id] = shapeId != null
            ? gtfs.shapes[shapeId]
            : null;
      }
    }

    setState(() {
      _allRoutes = allRoutes;
      _tripsByRoute = tripsByRoute;
      _stops = gtfs.stops;
      _sortedStopTimesByTrip = sortedStopTimesByTrip;
      _routeStopsCache = routeStopsCache;
      _shapePointsCache = shapePointsCache;
      _loading = false;
    });

    await _restoreFavorites(allRoutes);
    _computeNearbyRoutes(); // compute after GTFS loads (GPS may already be ready)
  }

  Future<void> _getUserLocation() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever ||
          permission == LocationPermission.denied) {
        if (mounted) setState(() => _locationDenied = true);
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
        ),
      );
      if (mounted) {
        setState(() => _userPosition = pos);
        _computeNearbyRoutes();
      }
    } catch (_) {
      // GPS unavailable — nearby section just won't show
    }
  }

  void _computeNearbyRoutes() {
    if (_userPosition == null || _allRoutes.isEmpty) return;
    final userLat = _userPosition!.latitude;
    final userLon = _userPosition!.longitude;

    final nearbyStopIds = <String>{};
    for (final stop in _stops.values) {
      final dist = Geolocator.distanceBetween(
        userLat,
        userLon,
        stop.lat,
        stop.lon,
      );
      if (dist <= 1000) nearbyStopIds.add(stop.id);
    }

    final routeWithDistance = <(PuvRoute, double)>[];
    for (final route in _allRoutes) {
      final stops = _routeStopsCache[route.id] ?? [];
      double minDist = double.infinity;
      bool found = false;
      for (final stop in stops) {
        if (nearbyStopIds.contains(stop.id)) {
          final d = Geolocator.distanceBetween(
            userLat,
            userLon,
            stop.lat,
            stop.lon,
          );
          if (d < minDist) minDist = d;
          found = true;
        }
      }
      if (found) routeWithDistance.add((route, minDist));
    }

    routeWithDistance.sort((a, b) => a.$2.compareTo(b.$2));
    if (mounted) {
      setState(() => _nearbyRoutes = routeWithDistance.take(10).toList());
    }
  }

  // ---------------------------------------------------------------------------
  // Favorites persistence
  // ---------------------------------------------------------------------------

  Future<File> _favoritesFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/favorite_routes.json');
  }

  Future<void> _saveFavorites() async {
    final file = await _favoritesFile();
    await file.writeAsString(jsonEncode(_favorites.map((r) => r.id).toList()));
  }

  Future<void> _restoreFavorites(List<PuvRoute> allRoutes) async {
    try {
      final file = await _favoritesFile();
      if (!await file.exists()) return;
      final ids = (jsonDecode(await file.readAsString()) as List)
          .cast<String>();
      final restored = ids
          .where((id) => allRoutes.any((r) => r.id == id))
          .map((id) => allRoutes.firstWhere((r) => r.id == id))
          .toList();
      setState(() {
        _favorites = restored;
        _favoriteIds = restored.map((r) => r.id).toSet();
      });
    } catch (_) {}
  }

  bool _isFavorited(PuvRoute route) => _favoriteIds.contains(route.id);

  void _toggleFavorite(PuvRoute route) {
    setState(() {
      if (_isFavorited(route)) {
        _favorites.removeWhere((r) => r.id == route.id);
        _favoriteIds.remove(route.id);
      } else {
        if (_favorites.length >= _maxFavorites) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Favorites limit reached (max 25)'),
              duration: Duration(seconds: 2),
            ),
          );
          return;
        }
        _favorites.add(route);
        _favoriteIds.add(route.id);
      }
    });
    _saveFavorites();
  }

  // ---------------------------------------------------------------------------
  // Route data helpers (O(1) cache lookups)
  // ---------------------------------------------------------------------------

  List<Stop> _getRouteStops(PuvRoute route) => _routeStopsCache[route.id] ?? [];

  List<List<double>>? _getShapePoints(PuvRoute route) =>
      _shapePointsCache[route.id];

  void _openRoute(PuvRoute route) {
    if (_searchController.isOpen) {
      _searchController.closeView('');
    }
    FocusScope.of(context).unfocus();

    final stops = _getRouteStops(route);
    if (stops.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No stop data available for this route.')),
      );
      return;
    }

    final trips = _tripsByRoute[route.id] ?? [];
    final shapePoints = _getShapePoints(route);

    final sortedStopTimesByTrip = <String, List<StopTime>>{};
    for (final trip in trips) {
      final times = (_sortedStopTimesByTrip[trip.id] ?? []).toList();
      if (times.isNotEmpty) sortedStopTimesByTrip[trip.id] = times;
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RouteMapScreen(
          route: route,
          stops: stops,
          shapePoints: shapePoints,
          trips: trips,
          sortedStopTimesByTrip: sortedStopTimesByTrip,
          stopsMap: _stops,
        ),
      ),
    );
  }

  Color _vehicleBg(TransitType type) {
    switch (type) {
      case TransitType.train:
        return ParaColors.primaryLight;
      case TransitType.jeepney:
        return ParaColors.goldLight;
      case TransitType.uvExpress:
        return ParaColors.uvBg;
      case TransitType.bus:
        return ParaColors.redLight;
      case TransitType.tricycle:
        return ParaColors.greenLight;
    }
  }

  Color _vehicleIconColor(TransitType type) {
    switch (type) {
      case TransitType.train:
        return ParaColors.primary;
      case TransitType.jeepney:
        return ParaColors.gold;
      case TransitType.uvExpress:
        return ParaColors.uvText;
      case TransitType.bus:
        return ParaColors.red;
      case TransitType.tricycle:
        return ParaColors.green;
    }
  }

  Widget _vehicleIcon(TransitType type, double size) {
    if (type == TransitType.tricycle) {
      final imgSize = size * 0.78;
      return SizedBox(
        width: size,
        height: size,
        child: Center(
          child: Image.asset(
            type.assetPath,
            width: imgSize,
            height: imgSize,
            fit: BoxFit.contain,
          ),
        ),
      );
    }
    return Icon(type.icon, size: size, color: _vehicleIconColor(type));
  }

  bool _isUvExpress(PuvRoute route) {
    final label = [
      route.vehicleLabel,
      route.shortName,
      route.longName,
      route.id,
    ].whereType<String>().join(' ').toUpperCase();

    return route.routeType == 4 ||
        label.contains('UV EXPRESS') ||
        RegExp(r'(^|\s|-)UV(\s|-|$)').hasMatch(label);
  }

  bool _matchesFilter(PuvRoute route, String filter) {
    if (filter == 'All') return true;
    if (filter == 'UV Express') return _isUvExpress(route);
    if (filter == 'Bus') {
      return route.transitType == TransitType.bus && !_isUvExpress(route);
    }
    return route.transitType.label == filter;
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final filteredFavs = _filteredFavorites();
    final filteredAll = _filteredAllRoutes();

    return Scaffold(
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSearchBar(),
                    const SizedBox(height: 12),
                    _buildFilterChips(),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        const Text(
                          'Favorites',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: ParaColors.textPrimary,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '${filteredFavs.length} routes',
                          style: const TextStyle(
                            fontSize: 12,
                            color: ParaColors.textTertiary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: CustomScrollView(
                        slivers: [
                          SliverToBoxAdapter(
                            child: _buildFavorites(filteredFavs),
                          ),
                          if (_activeFilter == 'All')
                            SliverToBoxAdapter(
                              child: _nearbyRoutes.isNotEmpty
                                  ? Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: _buildNearbySection(),
                                    )
                                  : _locationDenied
                                  ? _buildLocationDeniedPlaceholder()
                                  : const SizedBox.shrink(),
                            ),
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.only(
                                top: 16,
                                bottom: 8,
                              ),
                              child: Row(
                                children: [
                                  Text(
                                    _activeFilter == 'All'
                                        ? 'All routes'
                                        : '$_activeFilter routes',
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w500,
                                      color: ParaColors.textPrimary,
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    '${filteredAll.length} routes',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: ParaColors.textTertiary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          SliverList.separated(
                            itemCount: filteredAll.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              return _buildRouteCard(filteredAll[index]);
                            },
                          ),
                          const SliverToBoxAdapter(child: SizedBox(height: 24)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildFilterChips() {
    return KeyedSubtree(
      key: GuidedTourTargets.routesFilters,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: _filters.map((f) {
            final isActive = _activeFilter == f;
            Color bg;
            Color fg;
            Color? borderColor;
            if (isActive && f == 'All') {
              bg = ParaColors.primary;
              fg = Colors.white;
            } else if (f == 'Jeepney') {
              bg = isActive ? ParaColors.goldLight : Colors.white;
              fg = ParaColors.goldDark;
              borderColor = ParaColors.gold;
            } else if (f == 'UV Express') {
              bg = isActive ? ParaColors.uvBg : Colors.white;
              fg = ParaColors.uvText;
              borderColor = ParaColors.uvText;
            } else if (f == 'Bus') {
              bg = isActive ? ParaColors.redLight : Colors.white;
              fg = const Color(0xFF791F1F);
              borderColor = ParaColors.red;
            } else if (f == 'Train') {
              bg = isActive ? ParaColors.primaryLight : Colors.white;
              fg = ParaColors.primaryDark;
              borderColor = ParaColors.primary;
            } else if (f == 'Tricycle') {
              bg = isActive ? ParaColors.greenLight : Colors.white;
              fg = ParaColors.greenDark;
              borderColor = ParaColors.green;
            } else {
              bg = isActive ? ParaColors.primary : Colors.white;
              fg = isActive ? Colors.white : ParaColors.textSecondary;
            }
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: GestureDetector(
                onTap: () => setState(() => _activeFilter = f),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(20),
                    border: borderColor != null && !isActive
                        ? Border.all(color: borderColor.withValues(alpha: 0.4))
                        : borderColor != null
                        ? Border.all(color: borderColor)
                        : null,
                  ),
                  child: Text(
                    f,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: fg,
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildSearchBar() {
    return KeyedSubtree(
      key: GuidedTourTargets.routesSearch,
      child: SearchAnchor.bar(
        searchController: _searchController,
        barHintText: 'Search for PUV routes',
        barLeading: const Icon(Icons.search, color: ParaColors.textTertiary),
        barBackgroundColor: WidgetStateProperty.all(ParaColors.surface),
        barElevation: WidgetStateProperty.all(0),
        barShape: WidgetStateProperty.all(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        ),
        suggestionsBuilder: (context, controller) {
          final tokens = controller.text
              .trim()
              .toLowerCase()
              .split(RegExp(r'\s+'))
              .where((t) => t.isNotEmpty)
              .toList();
          if (tokens.isEmpty) return [];
          final matches = _allRoutes
              .where((r) {
                final name = r.longName?.toLowerCase() ?? '';
                final id = r.id.toLowerCase();
                return tokens.every((t) => name.contains(t) || id.contains(t));
              })
              .take(10)
              .toList();

          return matches.map((route) {
            return StatefulBuilder(
              builder: (context, setTileState) {
                final favorited = _isFavorited(route);
                return ListTile(
                  leading: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: _vehicleBg(route.transitType),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: _vehicleIcon(route.transitType, 18),
                  ),
                  title: Text(
                    route.longName ?? route.shortName ?? route.id,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  subtitle: Text(
                    route.vehicleLabel,
                    style: const TextStyle(
                      fontSize: 12,
                      color: ParaColors.textTertiary,
                    ),
                  ),
                  trailing: IconButton(
                    icon: Icon(
                      favorited ? Icons.favorite : Icons.favorite_border,
                      color: favorited
                          ? ParaColors.red
                          : const Color(0xFFD1D5DB),
                    ),
                    onPressed: () {
                      _toggleFavorite(route);
                      setTileState(() {});
                    },
                  ),
                  onTap: () => _openRoute(route),
                );
              },
            );
          }).toList();
        },
      ),
    );
  }

  List<PuvRoute> _filteredFavorites() {
    if (_activeFilter == 'All') return _favorites;
    return _favorites.where((r) => _matchesFilter(r, _activeFilter)).toList();
  }

  List<PuvRoute> _filteredAllRoutes() {
    if (_activeFilter == 'All') return _allRoutes;
    return _allRoutes.where((r) => _matchesFilter(r, _activeFilter)).toList();
  }

  Widget _buildFavorites(List<PuvRoute> filtered) {
    if (_favorites.isEmpty) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(height: 24),
            Icon(Icons.favorite_border, size: 40, color: ParaColors.border),
            SizedBox(height: 12),
            Text(
              'No favorite routes yet',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: ParaColors.textSecondary,
              ),
            ),
            SizedBox(height: 4),
            Text(
              'Search for a route and tap ♥ to save it here.',
              style: TextStyle(fontSize: 13, color: ParaColors.textTertiary),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }
    if (filtered.isEmpty) {
      return Text(
        'No $_activeFilter favorites found.',
        style: const TextStyle(color: ParaColors.textTertiary),
      );
    }
    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: filtered.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) => _buildRouteCard(filtered[index]),
    );
  }

  Widget _buildRouteCard(PuvRoute route) {
    final stops = _getRouteStops(route);
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: ParaColors.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _openRoute(route),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: _vehicleBg(route.transitType),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: _vehicleIcon(route.transitType, 18),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      route.longName ?? route.shortName ?? route.id,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${route.vehicleLabel} · ${stops.length} stops',
                      style: const TextStyle(
                        fontSize: 12,
                        color: ParaColors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: Icon(
                  _isFavorited(route) ? Icons.favorite : Icons.favorite_border,
                  color: _isFavorited(route)
                      ? ParaColors.red
                      : const Color(0xFFD1D5DB),
                ),
                onPressed: () => _toggleFavorite(route),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLocationDeniedPlaceholder() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Row(
        children: const [
          Icon(Icons.location_off, size: 18, color: ParaColors.textTertiary),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Enable location to see nearby routes',
              style: TextStyle(fontSize: 14, color: ParaColors.textTertiary),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildNearbySection() {
    return [
      const SizedBox(height: 24),
      Row(
        children: [
          const Text(
            'Nearby routes',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w500,
              color: ParaColors.textPrimary,
            ),
          ),
          const Spacer(),
          const Row(
            children: [
              Icon(Icons.location_on, size: 12, color: ParaColors.textTertiary),
              SizedBox(width: 2),
              Text(
                'Within 1km',
                style: TextStyle(fontSize: 12, color: ParaColors.textTertiary),
              ),
            ],
          ),
        ],
      ),
      const SizedBox(height: 8),
      for (final (route, distance) in _nearbyRoutes)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Container(
            decoration: BoxDecoration(
              border: Border.all(color: ParaColors.border),
              borderRadius: BorderRadius.circular(12),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _openRoute(route),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: _vehicleBg(route.transitType),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: _vehicleIcon(route.transitType, 18),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            route.longName ?? route.shortName ?? route.id,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${route.vehicleLabel} · ${distance < 1000 ? '${distance.toStringAsFixed(0)}m' : '${(distance / 1000).toStringAsFixed(1)}km'} away',
                            style: const TextStyle(
                              fontSize: 12,
                              color: ParaColors.textTertiary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: Icon(
                        _isFavorited(route)
                            ? Icons.favorite
                            : Icons.favorite_border,
                        color: _isFavorited(route)
                            ? ParaColors.red
                            : const Color(0xFFD1D5DB),
                      ),
                      onPressed: () => _toggleFavorite(route),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      const SizedBox(height: 16),
    ];
  }
}
