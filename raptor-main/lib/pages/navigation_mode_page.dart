// ignore_for_file: library_prefixes

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart' as geoLoc;
import 'package:geolocator/geolocator.dart' as geo show LocationSettings;
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';
import '../engine/transit_data.dart';
import '../models/nav_step.dart';
import '../services/routing_service.dart';

import '../ui/para_colors.dart';
import '../pages/address_search_page.dart';
import '../models/models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/saved_routes_service.dart';
import '../services/commute_history_service.dart';

// ─────────────────────────────────────────────────────────────────────────────
// NavigationModePage
// Full-screen, Google-Maps-style turn-by-turn navigation for walking-only routes.
// ─────────────────────────────────────────────────────────────────────────────

class NavigationModePage extends StatefulWidget {
  final Journey journey;
  final TransitData data;
  final AddressResult origin;
  final AddressResult destination;
  final RoutingService routingService;
  final String mapboxToken;

  const NavigationModePage({
    super.key,
    required this.journey,
    required this.data,
    required this.origin,
    required this.destination,
    required this.routingService,
    required this.mapboxToken,
  });

  @override
  State<NavigationModePage> createState() => _NavigationModePageState();
}

class _NavigationModePageState extends State<NavigationModePage> {
  // ── Map ────────────────────────────────────────────────────────────────────
  MapboxMap? _map;
  CircleAnnotationManager? _circleManager;
  final List<Position> _routeCoords = [];
  int _lastProgressRouteIndex = -1;
  bool _routeLayersReady = false;

  // ── Journey state ──────────────────────────────────────────────────────────
  late List<Leg> _legs;
  int _legIndex = 0;

  // Walking steps per leg index (null = transit leg or not yet fetched)
  final Map<int, List<NavStep>> _legSteps = {};
  int _stepIndex = 0; // index within the current walking leg's steps

  // ── GPS ────────────────────────────────────────────────────────────────────
  StreamSubscription<geoLoc.Position>? _gpsSub;
  geoLoc.Position? _lastPos;
  double _bearing = 0; // device heading for camera
  double _distanceToCurrentStep = 0;
  DateTime? _lastGoodGps;
  bool _gpsUnavailable = false;
  StreamSubscription<dynamic>? _gpsWatchdog;

  // ── Alert flags (reset per leg) ───────────────────────────────────────────
  bool _boardingAlertShown = false;

  // ── Totals ─────────────────────────────────────────────────────────────────
  double _remainingMeters = 0;
  double? _routeDurationSeconds;
  late final DateTime _startedAt;

  @override
  void initState() {
    super.initState();
    _startedAt = DateTime.now();
    _legs = _enrichLegs(widget.journey);
    _remainingMeters = _totalDistance();
    _startGPS();
    // Prefetch walking steps for leg 0 if it's a walking leg
    _prefetchSteps(0);
  }

  @override
  void dispose() {
    _gpsWatchdog?.cancel();
    _gpsSub?.cancel();
    super.dispose();
  }

  // ── Helpers ────────────────────────────────────────────────────────────────

  List<Leg> _enrichLegs(Journey j) => j.legs;

  double _totalDistance() {
    double d = 0;
    for (final l in _legs) {
      d += _legDist(l);
    }
    return d;
  }

  double _legDist(Leg l) {
    if (l.distance != null) {
      return l.distance!;
    }
    final from = _latLon(l.fromStopId);
    final to = _latLon(l.toStopId);
    if (from == null || to == null) {
      return 0;
    }
    return geoLoc.Geolocator.distanceBetween(from.$1, from.$2, to.$1, to.$2);
  }

  (double, double)? _latLon(String stopId) {
    if (stopId == '__ORIGIN__') {
      return (widget.origin.lat, widget.origin.lon);
    }
    if (stopId == '__DESTINATION__') {
      return (widget.destination.lat, widget.destination.lon);
    }
    final s = widget.data.stops[stopId];
    return s != null ? (s.lat, s.lon) : null;
  }

  String? _stopName(String stopId) {
    if (stopId == '__ORIGIN__') {
      return widget.origin.name.split(',').first;
    }
    if (stopId == '__DESTINATION__') {
      return widget.destination.name.split(',').first;
    }
    return widget.data.stops[stopId]?.name;
  }

  Leg? get _currentLeg => _legIndex < _legs.length ? _legs[_legIndex] : null;
  bool get _isLastLeg => _legIndex >= _legs.length - 1;

  List<NavStep>? get _currentSteps => _legSteps[_legIndex];
  NavStep? get _currentStep {
    final steps = _currentSteps;
    if (steps == null || _stepIndex >= steps.length) return null;
    return steps[_stepIndex];
  }

  // ── Step/leg fetch ─────────────────────────────────────────────────────────

  Future<void> _prefetchSteps(int legIdx) async {
    if (legIdx >= _legs.length) return;
    final leg = _legs[legIdx];
    if (!leg.isWalking) return; // transit legs use GTFS, not Mapbox steps
    final from = _latLon(leg.fromStopId);
    final to = _latLon(leg.toStopId);
    if (from == null || to == null) return;
    final result = await widget.routingService.fetchRouteResult(
      Position(from.$2, from.$1),
      Position(to.$2, to.$1),
      'walking',
      withSteps: true,
    );
    if (mounted && result.steps.isNotEmpty) {
      setState(() => _legSteps[legIdx] = result.steps);
      if (legIdx == _legIndex) {
        _updateStepDistance(_lastPos);
      }
    }
  }

  // ── GPS ────────────────────────────────────────────────────────────────────

  void _startGPS() {
    _lastGoodGps = DateTime.now();
    _gpsWatchdog = Stream.periodic(const Duration(seconds: 5)).listen((_) {
      if (!mounted) return;
      final stale =
          DateTime.now().difference(_lastGoodGps!) >
          const Duration(seconds: 10);
      if (stale != _gpsUnavailable) setState(() => _gpsUnavailable = stale);
    });
    _gpsSub = geoLoc.Geolocator.getPositionStream(
      locationSettings: const geo.LocationSettings(
        accuracy: geoLoc.LocationAccuracy.high,
      ),
    ).listen(_onPosition);
  }

  void _onPosition(geoLoc.Position pos) {
    if (!mounted) return;
    if (pos.accuracy > 50) return; // Ignore inaccurate points (urban canyon)
    _lastGoodGps = DateTime.now();
    final heading = _cameraBearingFor(pos);
    setState(() {
      _bearing = heading;
      _lastPos = pos;
      _gpsUnavailable = false;
    });
    _updateCamera(pos);
    _checkProgress(pos);
  }

  double _cameraBearingFor(geoLoc.Position pos) {
    if (!pos.heading.isNaN && pos.heading >= 0) return pos.heading;
    final step = _currentStep;
    if (step != null) return step.bearingDegrees;
    if (_lastPos == null) return _bearing;
    return geoLoc.Geolocator.bearingBetween(
      _lastPos!.latitude,
      _lastPos!.longitude,
      pos.latitude,
      pos.longitude,
    );
  }

  Future<void> _updateCamera(geoLoc.Position pos) async {
    if (_map == null) {
      return;
    }
    try {
      await _map!.flyTo(
        CameraOptions(
          center: Point(coordinates: Position(pos.longitude, pos.latitude)),
          zoom: 17.5,
          bearing: _bearing,
          pitch: 60,
        ),
        MapAnimationOptions(duration: 800, startDelay: 0),
      );
    } catch (_) {}
    // Update user dot
    try {
      await _circleManager?.deleteAll();
      await _circleManager?.create(
        CircleAnnotationOptions(
          geometry: Point(coordinates: Position(pos.longitude, pos.latitude)),
          circleColor: Colors.blue.toARGB32(),
          circleRadius: 8,
          circleStrokeColor: Colors.white.toARGB32(),
          circleStrokeWidth: 2,
        ),
      );
    } catch (_) {}
  }

  void _checkProgress(geoLoc.Position pos) {
    final leg = _currentLeg;
    if (leg == null) {
      return;
    }

    final target = _latLon(leg.toStopId);
    if (target == null) {
      return;
    }

    final dist = geoLoc.Geolocator.distanceBetween(
      pos.latitude,
      pos.longitude,
      target.$1,
      target.$2,
    );

    final remaining = _calcRemainingMeters(pos, dist);
    final progressIndex = _nearestRouteIndex(pos);
    final routeProgressChanged = progressIndex != _lastProgressRouteIndex;
    setState(() {
      _remainingMeters = remaining;
      _lastProgressRouteIndex = progressIndex;
    });
    _updateStepDistance(pos);
    if (routeProgressChanged) {
      _updateProgressRoute(progressIndex);
    }

    _checkWalkingProgress(pos, dist);
  }

  double _calcRemainingMeters(geoLoc.Position pos, double distToLegEnd) {
    // Sum of distances for remaining legs
    double total = distToLegEnd;
    for (int i = _legIndex + 1; i < _legs.length; i++) {
      total += _legDist(_legs[i]);
    }
    return total;
  }

  void _updateStepDistance(geoLoc.Position? pos) {
    final step = _currentStep;
    if (step == null || pos == null) {
      return;
    }
    final distance = geoLoc.Geolocator.distanceBetween(
      pos.latitude,
      pos.longitude,
      step.lat,
      step.lon,
    );
    if (mounted) {
      setState(() => _distanceToCurrentStep = distance);
    }
  }

  int _nearestRouteIndex(geoLoc.Position pos) {
    if (_routeCoords.isEmpty) {
      return -1;
    }
    var bestIndex = 0;
    var bestMeters = double.infinity;
    for (var i = 0; i < _routeCoords.length; i++) {
      final coord = _routeCoords[i];
      final meters = geoLoc.Geolocator.distanceBetween(
        pos.latitude,
        pos.longitude,
        coord.lat.toDouble(),
        coord.lng.toDouble(),
      );
      if (meters < bestMeters) {
        bestMeters = meters;
        bestIndex = i;
      }
    }
    return bestIndex;
  }

  // Walking: check step advancement (30m) or leg advancement (arrived)
  void _checkWalkingProgress(geoLoc.Position pos, double distToLegEnd) {
    final steps = _currentSteps;
    if (steps != null && _stepIndex < steps.length) {
      final step = steps[_stepIndex];
      final stepDist = geoLoc.Geolocator.distanceBetween(
        pos.latitude,
        pos.longitude,
        step.lat,
        step.lon,
      );
      if (stepDist < 30 && _stepIndex < steps.length - 1) {
        setState(() {
          _stepIndex++;
          _distanceToCurrentStep = steps[_stepIndex].distanceMeters;
        });
        return;
      }
    }

    final nextLeg = _legIndex + 1 < _legs.length ? _legs[_legIndex + 1] : null;
    if (nextLeg != null &&
        !nextLeg.isWalking &&
        distToLegEnd < 35 &&
        !_boardingAlertShown) {
      _boardingAlertShown = true;
      final routeName =
          widget.data.routes[nextLeg.routeId]?.displayName ?? 'your vehicle';
      _showSnack('Sakay na! Board $routeName here.', ParaColors.primary);
    }

    // Auto-advance leg when arrived (within 30m)
    if (distToLegEnd < 30) _advanceLeg();
  }

  void _advanceLeg() {
    if (_isLastLeg) {
      _showArrivalDialog();
      return;
    }
    setState(() {
      _legIndex++;
      _stepIndex = 0;
      _boardingAlertShown = false;
      _distanceToCurrentStep = 0;
    });
    // Prefetch steps for the new leg and the one after
    _prefetchSteps(_legIndex);
    _prefetchSteps(_legIndex + 1);
  }

  void _showSnack(String msg, Color bg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(fontWeight: FontWeight.w600)),
        backgroundColor: bg,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  void _showArrivalDialog() {
    _gpsSub?.cancel();
    final completedAt = DateTime.now();
    final elapsedMinutes = completedAt.difference(_startedAt).inMinutes;
    final durationMinutes = elapsedMinutes < 1 ? 1 : elapsedMinutes;

    // Commute history is local, so guests can use it too.
    final entry = CommuteHistoryEntry(
      originName: widget.origin.name,
      destinationName: widget.destination.name,
      originLat: widget.origin.lat,
      originLon: widget.origin.lon,
      destLat: widget.destination.lat,
      destLon: widget.destination.lon,
      commutedAt: completedAt,
      durationMinutes: durationMinutes,
      commuterType: 'Student', // Or fetch from prefs
    );
    CommuteHistoryService.log(entry);
    unawaited(
      _logCommuteAnalytics(
        durationMinutes: durationMinutes,
        completedAt: completedAt,
      ),
    );

    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('You have arrived! 🎉'),
        content: const Text("You've reached your destination."),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context); // close dialog
              _showCommuteFeedbackPrompt();
            },
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Future<void> _logCommuteAnalytics({
    required int durationMinutes,
    required DateTime completedAt,
  }) async {
    try {
      final user = Supabase.instance.client.auth.currentUser;
      await Supabase.instance.client.from('commute_analytics').insert({
        'user_id': user?.id,
        'origin_name': widget.origin.name,
        'destination_name': widget.destination.name,
        'route_ids': _legs
            .where((leg) => !leg.isWalking && leg.routeId != null)
            .map((leg) => leg.routeId!)
            .toSet()
            .toList(),
        'estimated_duration_minutes': _routeDurationSeconds != null
            ? (_routeDurationSeconds! / 60).ceil()
            : null,
        'duration_minutes': durationMinutes,
        'started_at': _startedAt.toIso8601String(),
        'completed_at': completedAt.toIso8601String(),
        'created_at': completedAt.toIso8601String(),
      });
    } catch (_) {
      // Analytics must never block arrival flow.
    }
  }

  void _showCommuteFeedbackPrompt() {
    bool? isPositive;
    final commentCtrl = TextEditingController();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      isDismissible: false,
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
                                  'origin_name': widget.origin.name,
                                  'destination_name': widget.destination.name,
                                  'is_positive': isPositive,
                                  'comments': comment.isNotEmpty
                                      ? comment
                                      : null,
                                  'created_at': DateTime.now()
                                      .toIso8601String(),
                                });
                          } catch (_) {}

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

  void _showSaveRoutePrompt() {
    final originShort = widget.origin.name.split(',').first;
    final destShort = widget.destination.name.split(',').first;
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
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                style: TextButton.styleFrom(
                  foregroundColor: ParaColors.textSecondary,
                ),
                child: const Text('Maybe later'),
              ),
            ],
          ],
        ),
      ),
    ).whenComplete(() {
      if (mounted) {
        Navigator.pop(context); // Exit the nav page when the sheet closes
      }
    });
  }

  Future<void> _saveCommuteRoute() async {
    try {
      final savedLegs = _legs
          .map(
            (l) => SavedLeg(
              fromStopId: l.fromStopId,
              toStopId: l.toStopId,
              routeId: l.routeId,
              isWalking: l.isWalking,
              distance: l.distance,
              fromStopName: _stopName(l.fromStopId),
              toStopName: _stopName(l.toStopId),
              routeDisplayName: l.isWalking
                  ? 'Walking'
                  : widget.data.routes[l.routeId]?.displayName,
            ),
          )
          .toList();

      final route = SavedRoute(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        originName: widget.origin.name,
        destinationName: widget.destination.name,
        originLat: widget.origin.lat,
        originLon: widget.origin.lon,
        destLat: widget.destination.lat,
        destLon: widget.destination.lon,
        legs: savedLegs,
        savedAt: DateTime.now(),
      );

      await SavedRoutesService.save(route);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Route saved successfully!'),
            backgroundColor: ParaColors.green,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save route: $e'),
            backgroundColor: ParaColors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  // ── Map ────────────────────────────────────────────────────────────────────

  Future<void> _onMapCreated(MapboxMap map) async {
    _map = map;
    final topInset = MediaQuery.of(context).padding.top;
    map.logo.updateSettings(
      LogoSettings(
        position: OrnamentPosition.TOP_LEFT,
        marginTop: topInset + 10,
        marginLeft: 12,
      ),
    );
    map.attribution.updateSettings(
      AttributionSettings(
        position: OrnamentPosition.TOP_LEFT,
        marginTop: topInset + 36,
        marginLeft: 12,
      ),
    );
    map.scaleBar.updateSettings(ScaleBarSettings(enabled: false));
    _circleManager = await map.annotations.createCircleAnnotationManager();
    await _drawRoute();
    if (_lastPos != null) _updateCamera(_lastPos!);
  }

  Future<void> _drawRoute() async {
    if (_map == null) return;
    final allCoords = <Position>[];
    var durationSeconds = 0.0;

    for (final leg in _legs) {
      final from = _latLon(leg.fromStopId);
      final to = _latLon(leg.toStopId);
      if (from == null || to == null) continue;

      final profile = leg.isWalking ? 'walking' : 'driving-traffic';
      final result = await widget.routingService.fetchRouteResult(
        Position(from.$2, from.$1),
        Position(to.$2, to.$1),
        profile,
      );
      allCoords.addAll(result.coordinates);
      durationSeconds += result.durationSeconds ?? 0;
    }
    if (allCoords.isEmpty) return;

    _routeCoords
      ..clear()
      ..addAll(allCoords);
    _routeDurationSeconds = durationSeconds > 0 ? durationSeconds : null;
    _lastProgressRouteIndex = -1;
    await _installRouteLayers();
    await _updateProgressRoute(-1);
    await _fitRoute();
  }

  Future<void> _fitRoute() async {
    if (_map == null || _routeCoords.isEmpty) return;
    final lngs = _routeCoords.map((p) => p.lng).toList()..sort();
    final lats = _routeCoords.map((p) => p.lat).toList()..sort();
    final camera = await _map!.cameraForCoordinateBounds(
      CoordinateBounds(
        southwest: Point(coordinates: Position(lngs.first, lats.first)),
        northeast: Point(coordinates: Position(lngs.last, lats.last)),
        infiniteBounds: false,
      ),
      MbxEdgeInsets(top: 80, left: 40, bottom: 300, right: 40),
      null,
      null,
      null,
      null,
    );
    await _map!.flyTo(camera, MapAnimationOptions(duration: 700));
  }

  Future<void> _installRouteLayers() async {
    if (_map == null || _routeLayersReady) return;
    try {
      await _map!.style.addSource(
        GeoJsonSource(
          id: 'nav-route-completed-source',
          data: _lineFeatureCollection(const <Position>[]),
        ),
      );
      await _map!.style.addSource(
        GeoJsonSource(
          id: 'nav-route-source',
          data: _lineFeatureCollection(_routeCoords),
        ),
      );
      await _map!.style.addLayer(
        LineLayer(
          id: 'nav-route-completed-layer',
          sourceId: 'nav-route-completed-source',
          lineColor: ParaColors.primary.toARGB32(),
          lineWidth: 6,
          lineOpacity: 0.0, // invisible — path appears to shrink as user walks
          lineCap: LineCap.ROUND,
          lineJoin: LineJoin.ROUND,
        ),
      );
      await _map!.style.addLayer(
        LineLayer(
          id: 'nav-route-layer',
          sourceId: 'nav-route-source',
          lineColor: ParaColors.primary.toARGB32(),
          lineWidth: 6,
          lineOpacity: 0.95,
          lineCap: LineCap.ROUND,
          lineJoin: LineJoin.ROUND,
        ),
      );
      _routeLayersReady = true;
    } catch (e) {
      debugPrint('Nav route layer setup error: $e');
    }
  }

  Future<void> _updateProgressRoute(int progressIndex) async {
    if (_map == null || _routeCoords.length < 2) return;
    if (!_routeLayersReady) {
      await _installRouteLayers();
    }

    final completed = progressIndex > 0
        ? _routeCoords.take(progressIndex + 1).toList()
        : <Position>[];
    final remaining =
        progressIndex >= 0 && progressIndex < _routeCoords.length - 1
        ? _routeCoords.skip(progressIndex).toList()
        : _routeCoords;

    try {
      await _map!.style.setStyleSourceProperty(
        'nav-route-completed-source',
        'data',
        _lineFeatureCollection(completed),
      );
      await _map!.style.setStyleSourceProperty(
        'nav-route-source',
        'data',
        _lineFeatureCollection(remaining),
      );
    } catch (e) {
      debugPrint('Nav route draw error: $e');
    }
  }

  String _lineFeatureCollection(List<Position> coords) {
    return jsonEncode({
      'type': 'FeatureCollection',
      'features': coords.length >= 2
          ? [
              {
                'type': 'Feature',
                'geometry': {
                  'type': 'LineString',
                  'coordinates': coords
                      .map((p) => [p.lng.toDouble(), p.lat.toDouble()])
                      .toList(),
                },
                'properties': {},
              },
            ]
          : [],
    });
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final leg = _currentLeg;
    final safeTop = MediaQuery.of(context).padding.top;
    final safeBottom = MediaQuery.of(context).padding.bottom;

    return Scaffold(
      body: Stack(
        children: [
          // ── Full-screen Map (light navigation style) ─────────────────────
          MapWidget(
            styleUri: 'mapbox://styles/mapbox/streets-v12',
            cameraOptions: CameraOptions(
              center: Point(
                coordinates: Position(widget.origin.lon, widget.origin.lat),
              ),
              zoom: 16,
            ),
            onMapCreated: _onMapCreated,
          ),

          // ── Top instruction banner ─────────────────────────────────────────
          // ── Bottom bar ────────────────────────────────────────────────────
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: _buildBottomBar(leg, safeBottom),
          ),

          // ── GPS unavailable warning ────────────────────────────────────────
          _buildGpsBanner(safeTop),

          // ── Exit Button (top-right, above the banner) ──────────────────────
          Positioned(
            top: safeTop + 12,
            right: 12,
            child: Material(
              elevation: 4,
              color: Colors.white,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => Navigator.pop(context, true),
                child: const Padding(
                  padding: EdgeInsets.all(10),
                  child: Icon(Icons.close, color: Color(0xFF64748B), size: 22),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Top Banner ──────────────────────────────────────────────────────────────

  Widget _buildGpsBanner(double safeTop) {
    if (!_gpsUnavailable) return const SizedBox.shrink();
    return Positioned(
      top: safeTop + 12,
      left: 12,
      right: 56,
      child: Material(
        elevation: 4,
        borderRadius: BorderRadius.circular(12),
        color: const Color(0xFFFFF3CD),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              const Icon(Icons.gps_off, color: Color(0xFF856404), size: 16),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'GPS unavailable — location may be inaccurate',
                  style: TextStyle(fontSize: 12, color: Color(0xFF856404)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Bottom Bar ──────────────────────────────────────────────────────────────

  Widget _buildBottomBar(Leg? leg, double safeBottom) {
    final etaMin = _etaMinutes();
    final isLast = _isLastLeg;
    final steps = _currentSteps ?? const <NavStep>[];

    final step = _currentStep;
    final instruction = step?.instruction ?? 'Walk toward your destination';
    final stepDistance = step != null
        ? _fmtDist(
            _distanceToCurrentStep > 0
                ? _distanceToCurrentStep
                : step.distanceMeters,
          )
        : null;

    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.52,
      child: DraggableScrollableSheet(
        initialChildSize: 0.42,
        minChildSize: 0.34,
        maxChildSize: 0.82,
        expand: false,
        builder: (context, scrollController) {
          return Container(
            padding: EdgeInsets.fromLTRB(20, 12, 20, safeBottom + 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(20),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.14),
                  blurRadius: 18,
                  offset: const Offset(0, -4),
                ),
              ],
            ),
            child: ListView(
              controller: scrollController,
              padding: EdgeInsets.zero,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE0E0E0),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: ParaColors.walkBg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.directions_walk,
                        color: ParaColors.walkText,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            instruction,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: ParaColors.textPrimary,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (stepDistance != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              '$stepDistance to next step',
                              style: const TextStyle(
                                fontSize: 12,
                                color: ParaColors.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    _metricTile(etaMin != null ? '$etaMin min' : '--', 'ETA'),
                    const SizedBox(width: 18),
                    _metricTile(_fmtDist(_remainingMeters), 'remaining'),
                    const Spacer(),
                    ElevatedButton.icon(
                      onPressed: isLast ? _showArrivalDialog : _advanceLeg,
                      icon: Icon(
                        isLast ? Icons.flag : Icons.arrow_forward,
                        size: 18,
                      ),
                      label: Text(isLast ? "I've arrived" : 'Next leg'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isLast
                            ? const Color(0xFF4CAF50)
                            : const Color(0xFF1A73E8),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        elevation: 0,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    if (leg?.isWalking == true && _currentSteps == null) ...[
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFF1B4332),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'Loading walking directions',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF1A1A1A),
                        ),
                      ),
                    ] else ...[
                      const Icon(
                        Icons.directions_walk,
                        size: 18,
                        color: Color(0xFF1B4332),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${steps.length} walking steps',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF1A1A1A),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                if (steps.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'Follow the blue route while directions are being prepared.',
                      style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
                    ),
                  )
                else
                  ...steps.asMap().entries.map((entry) {
                    final index = entry.key;
                    final step = entry.value;
                    final done = index < _stepIndex;
                    final active = index == _stepIndex;
                    return _stepRow(step, done: done, active: active);
                  }),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _metricTile(String value, String label) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: const TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w800,
            color: Color(0xFF1A1A1A),
          ),
        ),
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
        ),
      ],
    );
  }

  Widget _stepRow(NavStep step, {required bool done, required bool active}) {
    final color = done
        ? const Color(0xFF94A3B8)
        : active
        ? const Color(0xFF1A73E8)
        : const Color(0xFF334155);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: active ? const Color(0xFFE8F0FE) : const Color(0xFFF1F5F9),
              shape: BoxShape.circle,
            ),
            child: Icon(_maneuverIcon(step), size: 20, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  step.instruction,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    color: color,
                    decoration: done ? TextDecoration.lineThrough : null,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _fmtDist(step.distanceMeters),
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF94A3B8),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Utility ────────────────────────────────────────────────────────────────

  int? _etaMinutes() {
    if (_remainingMeters <= 0) return 0;
    if (_routeDurationSeconds != null && _totalDistance() > 0) {
      final ratio = (_remainingMeters / _totalDistance()).clamp(0.0, 1.0);
      return ((_routeDurationSeconds! * ratio) / 60).ceil();
    }
    // Walking speed: ~80 m/min (average pedestrian)
    const double speed = 80;
    return (_remainingMeters / speed).ceil();
  }

  String _fmtDist(double m) {
    if (m >= 1000) return '${(m / 1000).toStringAsFixed(1)} km';
    return '${m.round()} m';
  }

  IconData _maneuverIcon(NavStep? step) {
    final lower = '${step?.maneuverType ?? ''} ${step?.instruction ?? ''}'
        .toLowerCase();
    if (lower.contains('left')) {
      return Icons.turn_left;
    }
    if (lower.contains('right')) {
      return Icons.turn_right;
    }
    if (lower.contains('arrive') || lower.contains('destination')) {
      return Icons.flag;
    }
    if (lower.contains('uturn') || lower.contains('u-turn')) {
      return Icons.u_turn_left;
    }
    return Icons.straight;
  }
}
