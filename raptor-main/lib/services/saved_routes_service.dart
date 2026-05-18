import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// ─── Models ───────────────────────────────────────────────────────────────────

class SavedLeg {
  final String fromStopId;
  final String toStopId;
  final String? routeId;
  final bool isWalking;
  final double? distance;
  final String? fromStopName;
  final String? toStopName;
  final String? routeDisplayName;

  SavedLeg({
    required this.fromStopId,
    required this.toStopId,
    this.routeId,
    required this.isWalking,
    this.distance,
    this.fromStopName,
    this.toStopName,
    this.routeDisplayName,
  });

  factory SavedLeg.fromJson(Map<String, dynamic> j) => SavedLeg(
        fromStopId: j['fromStopId'],
        toStopId: j['toStopId'],
        routeId: j['routeId'],
        isWalking: j['isWalking'],
        distance: j['distance']?.toDouble(),
        fromStopName: j['fromStopName'],
        toStopName: j['toStopName'],
        routeDisplayName: j['routeDisplayName'],
      );

  Map<String, dynamic> toJson() => {
        'fromStopId': fromStopId,
        'toStopId': toStopId,
        'routeId': routeId,
        'isWalking': isWalking,
        'distance': distance,
        'fromStopName': fromStopName,
        'toStopName': toStopName,
        'routeDisplayName': routeDisplayName,
      };
}

class SavedRoute {
  final String id;
  final String originName;
  final String destinationName;
  final double originLat, originLon;
  final double destLat, destLon;
  final List<SavedLeg> legs;
  final DateTime savedAt;

  SavedRoute({
    required this.id,
    required this.originName,
    required this.destinationName,
    required this.originLat,
    required this.originLon,
    required this.destLat,
    required this.destLon,
    required this.legs,
    required this.savedAt,
  });

  factory SavedRoute.fromJson(Map<String, dynamic> j) => SavedRoute(
        id: j['id'],
        originName: j['originName'] ?? j['origin_name'] ?? '',
        destinationName: j['destinationName'] ?? j['destination_name'] ?? '',
        originLat: (j['originLat'] ?? j['origin_lat']).toDouble(),
        originLon: (j['originLon'] ?? j['origin_lon']).toDouble(),
        destLat: (j['destLat'] ?? j['dest_lat']).toDouble(),
        destLon: (j['destLon'] ?? j['dest_lon']).toDouble(),
        legs: (j['legs'] is String
                ? jsonDecode(j['legs']) as List
                : j['legs'] as List)
            .map((l) => SavedLeg.fromJson(l as Map<String, dynamic>))
            .toList(),
        savedAt: j['savedAt'] != null
            ? DateTime.parse(j['savedAt'])
            : DateTime.parse(j['saved_at']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'originName': originName,
        'destinationName': destinationName,
        'originLat': originLat,
        'originLon': originLon,
        'destLat': destLat,
        'destLon': destLon,
        'legs': legs.map((l) => l.toJson()).toList(),
        'savedAt': savedAt.toIso8601String(),
      };

  /// Shape expected by the Supabase `saved_routes` table.
  Map<String, dynamic> toSupabaseRow(String userId) => {
        'id': id,
        'user_id': userId,
        'origin_name': originName,
        'destination_name': destinationName,
        'origin_lat': originLat,
        'origin_lon': originLon,
        'dest_lat': destLat,
        'dest_lon': destLon,
        'legs': jsonEncode(legs.map((l) => l.toJson()).toList()),
        'saved_at': savedAt.toIso8601String(),
      };
}

// ─── Service ──────────────────────────────────────────────────────────────────

/// Dual-mode service:
///  • Signed-in user → reads/writes from Supabase `saved_routes` table.
///  • Guest          → reads/writes from local JSON file (unchanged behaviour).
class SavedRoutesService {
  static const int _max = 50;
  static const String _file = 'saved_routes.json';

  // ── local helpers ──────────────────────────────────────────────────────────

  static Future<File> _getFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_file');
  }

  static Future<List<SavedRoute>> _loadLocal() async {
    try {
      final file = await _getFile();
      if (!await file.exists()) return [];
      final content = await file.readAsString();
      final list = jsonDecode(content) as List;
      return list.map((e) => SavedRoute.fromJson(e)).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> _saveLocal(List<SavedRoute> routes) async {
    final file = await _getFile();
    await file.writeAsString(jsonEncode(routes.map((e) => e.toJson()).toList()));
  }

  // ── Supabase helpers ───────────────────────────────────────────────────────

  static SupabaseClient get _sb => Supabase.instance.client;

  static Future<List<SavedRoute>> _loadRemote(String userId) async {
    try {
      final rows = await _sb
          .from('saved_routes')
          .select()
          .eq('user_id', userId)
          .order('saved_at', ascending: false)
          .limit(_max);
      return (rows as List)
          .map((r) => SavedRoute.fromJson(r as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  // ── Public API ─────────────────────────────────────────────────────────────

  /// Loads saved routes.  
  /// Signed-in → Supabase. Guest → local file.
  static Future<List<SavedRoute>> load() async {
    final user = _sb.auth.currentUser;
    if (user != null) return _loadRemote(user.id);
    return _loadLocal();
  }

  /// Saves a route.  
  /// Signed-in → upsert to Supabase. Guest → local file.
  static Future<void> save(SavedRoute route) async {
    final user = _sb.auth.currentUser;
    if (user != null) {
      try {
        await _sb
            .from('saved_routes')
            .upsert(route.toSupabaseRow(user.id));
      } catch (_) {
        // Fall back to local on failure
        final list = await _loadLocal();
        list.removeWhere(
            (r) => r.originName == route.originName && r.destinationName == route.destinationName);
        list.insert(0, route);
        if (list.length > _max) list.removeLast();
        await _saveLocal(list);
      }
    } else {
      final list = await _loadLocal();
      list.removeWhere(
          (r) => r.originName == route.originName && r.destinationName == route.destinationName);
      list.insert(0, route);
      if (list.length > _max) list.removeLast();
      await _saveLocal(list);
    }
  }

  /// Deletes a route by ID.  
  /// Signed-in → Supabase. Guest → local file.
  static Future<void> delete(String id) async {
    final user = _sb.auth.currentUser;
    if (user != null) {
      try {
        await _sb
            .from('saved_routes')
            .delete()
            .eq('id', id)
            .eq('user_id', user.id);
        return;
      } catch (_) {}
    }
    final list = await _loadLocal();
    list.removeWhere((r) => r.id == id);
    await _saveLocal(list);
  }
}
