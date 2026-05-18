import 'dart:async';
import 'package:supabase_flutter/supabase_flutter.dart';

class LocationShareService {
  static final LocationShareService _instance = LocationShareService._();
  factory LocationShareService() => _instance;
  LocationShareService._();

  String? _shareId;
  String? _publicToken;
  String? _writeToken;
  Timer? _arrivalExpiryTimer;

  bool get isSharing => _shareId != null;
  String? get shareId => _shareId;
  String? get shareToken => _publicToken;

  static const String shareBaseUrl = 'https://para-transit-app.vercel.app';
  static const Duration inactiveExpiry = Duration(hours: 2);
  static const Duration arrivalExpiry = Duration(hours: 1);

  static SupabaseClient get _db => Supabase.instance.client;

  static String _timestampNow() => DateTime.now().toUtc().toIso8601String();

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
      _publicToken = null;
      _writeToken = null;

      final user = _db.auth.currentUser;
      final displayName = _displayName(label: label, username: username);

      final payload = <String, dynamic>{
        if (user != null) 'user_id': user.id,
        'label': label ?? 'Para Commuter',
        'username': username,
        'display_name': displayName,
        'lat': 0.0,
        'lng': 0.0,
        'destination_name': destinationName,
        'destination_lat': destinationLat,
        'destination_lng': destinationLng,
        'current_mode': 'inactive',
        'is_active': true,
        'expires_at': _expiryFromNow(inactiveExpiry),
      };

      final response = user == null
          ? await _createGuestShare(payload)
          : await _insertShare(payload);
      _shareId = response['id'] as String;
      _publicToken = response['public_token'] as String?;
      _writeToken = response['write_token'] as String?;
      return _shareId;
    } catch (_) {
      _shareId = null;
      _publicToken = null;
      _writeToken = null;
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
      'arrived_at': _timestampNow(),
      'stopped_at': null,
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
    _publicToken = null;
    final writeToken = _writeToken;
    _writeToken = null;
    _arrivalExpiryTimer?.cancel();
    _arrivalExpiryTimer = null;
    try {
      await _updateShare(
        id,
        {'is_active': false, 'current_mode': 'arrived'},
        writeToken: writeToken,
      );
    } catch (_) {}
  }

  Future<Map<String, dynamic>> _insertShare(
    Map<String, dynamic> payload,
  ) async {
    try {
      return await _db
          .from('location_shares')
          .insert(payload)
          .select('id, public_token')
          .single();
    } catch (_) {
      final fallback = Map<String, dynamic>.from(payload)..remove('expires_at');
      return await _db
          .from('location_shares')
          .insert(fallback)
          .select('id, public_token')
          .single();
    }
  }

  Future<Map<String, dynamic>> _createGuestShare(
    Map<String, dynamic> payload,
  ) async {
    final response = await _db.rpc(
      'create_guest_location_share',
      params: {'payload': payload},
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<void> _updateShare(
    String id,
    Map<String, dynamic> payload, {
    String? writeToken,
  }) async {
    final token = writeToken ?? _writeToken;
    if (token != null) {
      await _db.rpc(
        'update_guest_location_share',
        params: {
          'share_id': id,
          'share_write_token': token,
          'patch': payload,
        },
      );
      return;
    }

    try {
      await _db.from('location_shares').update(payload).eq('id', id);
    } catch (_) {
      final fallback = Map<String, dynamic>.from(payload)
        ..remove('expires_at')
        ..remove('arrived_at')
        ..remove('stopped_at');
      if (fallback.length == payload.length) rethrow;
      await _db.from('location_shares').update(fallback).eq('id', id);
    }
  }

  /// Marks the share as inactive and clears the local session.
  Future<void> stopSharing() async {
    final id = _shareId;
    final writeToken = _writeToken;
    _shareId = null;
    _publicToken = null;
    _writeToken = null;
    _arrivalExpiryTimer?.cancel();
    _arrivalExpiryTimer = null;
    if (id == null) return;
    try {
      await _updateShare(
        id,
        {
          'is_active': false,
          'stopped_at': _timestampNow(),
        },
        writeToken: writeToken,
      );
    } catch (_) {}
  }

  static String _displayName({String? label, String? username}) {
    final cleanUsername = username?.trim();
    if (cleanUsername != null && cleanUsername.isNotEmpty) {
      return cleanUsername.startsWith('@') ? cleanUsername : '@$cleanUsername';
    }
    final cleanLabel = label?.trim();
    if (cleanLabel != null && cleanLabel.isNotEmpty) return cleanLabel;
    return 'Para commuter';
  }
}
