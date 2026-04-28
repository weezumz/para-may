import 'dart:async';
import 'package:supabase_flutter/supabase_flutter.dart';

class LocationShareService {
  static final LocationShareService _instance = LocationShareService._();
  factory LocationShareService() => _instance;
  LocationShareService._();

  String? _shareId;
  Timer? _arrivalExpiryTimer;

  bool get isSharing => _shareId != null;
  String? get shareId => _shareId;

  static const String shareBaseUrl = 'https://para-transit-app.vercel.app';
  static const Duration inactiveExpiry = Duration(hours: 3);
  static const Duration arrivalExpiry = Duration(minutes: 5);

  static SupabaseClient get _db => Supabase.instance.client;

  static String _expiryFromNow(Duration duration) =>
      DateTime.now().toUtc().add(duration).toIso8601String();

  /// Creates a new share row in Supabase.
  Future<String?> startSharing({
    String? label,
    String? username,
    String? destinationName,
    double? destinationLat,
    double? destinationLng,
  }) async {
    try {
      _arrivalExpiryTimer?.cancel();
      _arrivalExpiryTimer = null;

      // Upsert profile so the track page can look up the username by join.
      String? profileId;
      if (username != null && username.isNotEmpty) {
        final profile = await _db
            .from('profiles')
            .upsert({'username': username}, onConflict: 'username')
            .select('id')
            .single();
        profileId = profile['id'] as String?;
      }

      final payload = <String, dynamic>{
        'label': label ?? 'Para Commuter',
        'username': username,
        'profile_id': profileId,
        'lat': 0.0,
        'lng': 0.0,
        'destination_name': destinationName,
        'destination_lat': destinationLat,
        'destination_lng': destinationLng,
        'current_mode': 'inactive',
        'is_active': true,
        'expires_at': _expiryFromNow(inactiveExpiry),
      };

      final response = await _insertShare(payload);
      _shareId = response['id'] as String;
      return _shareId;
    } catch (_) {
      return null;
    }
  }

  /// Updates lat/lng and commute context in Supabase for the active share session.
  Future<void> updateLocation(
    double lat,
    double lon, {
    String? currentMode,
    String? currentRouteName,
    int? etaMinutes,
    String? destinationName,
    double? destinationLat,
    double? destinationLng,
  }) async {
    if (_shareId == null) return;
    try {
      final payload = <String, dynamic>{
        'lat': lat,
        'lng': lon,
        'expires_at': _expiryFromNow(inactiveExpiry),
      };
      if (currentMode != null) payload['current_mode'] = currentMode;
      if (currentRouteName != null) {
        payload['current_route_name'] = currentRouteName;
      }
      if (etaMinutes != null) payload['eta_minutes'] = etaMinutes;
      if (destinationName != null) {
        payload['destination_name'] = destinationName;
      }
      if (destinationLat != null) payload['destination_lat'] = destinationLat;
      if (destinationLng != null) payload['destination_lng'] = destinationLng;

      await _updateShare(_shareId!, payload);
    } catch (_) {}
  }

  /// Marks the commuter as arrived and expires the public link after [delay].
  Future<void> markArrivedAndExpireAfter(Duration delay) async {
    final id = _shareId;
    if (id == null) return;

    _arrivalExpiryTimer?.cancel();
    final payload = <String, dynamic>{
      'current_mode': 'arrived',
      'current_route_name': null,
      'eta_minutes': 0,
      'expires_at': _expiryFromNow(delay),
    };

    try {
      await _updateShare(id, payload);
    } catch (_) {}

    _arrivalExpiryTimer = Timer(delay, () {
      unawaited(_expireShare(id));
    });
  }

  Future<void> _expireShare(String id) async {
    if (_shareId != id) return;
    _shareId = null;
    _arrivalExpiryTimer?.cancel();
    _arrivalExpiryTimer = null;
    try {
      await _db
          .from('location_shares')
          .update({'is_active': false, 'current_mode': 'arrived'})
          .eq('id', id);
    } catch (_) {}
  }

  Future<Map<String, dynamic>> _insertShare(
    Map<String, dynamic> payload,
  ) async {
    try {
      return await _db
          .from('location_shares')
          .insert(payload)
          .select('id')
          .single();
    } catch (_) {
      final fallback = Map<String, dynamic>.from(payload)..remove('expires_at');
      return await _db
          .from('location_shares')
          .insert(fallback)
          .select('id')
          .single();
    }
  }

  Future<void> _updateShare(String id, Map<String, dynamic> payload) async {
    try {
      await _db.from('location_shares').update(payload).eq('id', id);
    } catch (_) {
      if (!payload.containsKey('expires_at')) rethrow;
      final fallback = Map<String, dynamic>.from(payload)..remove('expires_at');
      await _db.from('location_shares').update(fallback).eq('id', id);
    }
  }

  /// Marks the share as inactive and clears the local session.
  Future<void> stopSharing() async {
    final id = _shareId;
    _shareId = null;
    _arrivalExpiryTimer?.cancel();
    _arrivalExpiryTimer = null;
    if (id == null) return;
    try {
      await _db
          .from('location_shares')
          .update({'is_active': false})
          .eq('id', id);
    } catch (_) {}
  }
}
