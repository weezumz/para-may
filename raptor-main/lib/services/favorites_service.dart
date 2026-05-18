import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class FavoriteAddress {
  final String name;
  final double lat;
  final double lon;

  FavoriteAddress({required this.name, required this.lat, required this.lon});

  factory FavoriteAddress.fromJson(Map<String, dynamic> j) =>
      FavoriteAddress(name: j['name'], lat: j['lat'], lon: j['lon']);

  Map<String, dynamic> toJson() => {'name': name, 'lat': lat, 'lon': lon};
}

class FavoritesService {
  static const String _key = 'favorite_addresses';
  static const int _max = 10;
  static SupabaseClient get _sb => Supabase.instance.client;

  static Future<List<FavoriteAddress>> load() async {
    final user = _sb.auth.currentUser;
    if (user != null) {
      final remote = await _loadRemote(user.id);
      if (remote.isNotEmpty) return remote;
    }

    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return [];
    try {
      final list = jsonDecode(raw) as List;
      final favorites = list
          .map((e) => FavoriteAddress.fromJson(e as Map<String, dynamic>))
          .toList();
      if (user != null && favorites.isNotEmpty) {
        await _syncRemote(user.id, favorites);
      }
      return favorites;
    } catch (_) {
      return [];
    }
  }

  static Future<void> add(FavoriteAddress addr) async {
    final user = _sb.auth.currentUser;
    if (user != null) {
      await _upsertRemote(user.id, addr);
    }

    final list = await load();
    list.removeWhere((f) => f.name == addr.name); // deduplicate
    list.insert(0, addr);
    if (list.length > _max) list.removeLast();
    await saveAll(list);
  }

  static Future<void> update(String originalName, FavoriteAddress addr) async {
    final user = _sb.auth.currentUser;
    if (user != null) {
      await _removeRemote(user.id, originalName);
      await _upsertRemote(user.id, addr);
    }

    final list = await load();
    list.removeWhere((f) => f.name == addr.name && f.name != originalName);
    final index = list.indexWhere((f) => f.name == originalName);
    if (index == -1) {
      list.insert(0, addr);
    } else {
      list[index] = addr;
    }
    if (list.length > _max) list.removeLast();
    await saveAll(list);
  }

  static Future<void> saveAll(List<FavoriteAddress> addresses) async {
    final prefs = await SharedPreferences.getInstance();
    final capped = addresses.take(_max).toList();
    await prefs.setString(
      _key,
      jsonEncode(capped.map((e) => e.toJson()).toList()),
    );
  }

  static Future<void> remove(String name) async {
    final user = _sb.auth.currentUser;
    if (user != null) {
      await _removeRemote(user.id, name);
    }

    final list = await load();
    list.removeWhere((f) => f.name == name);
    await saveAll(list);
  }

  static Future<List<FavoriteAddress>> _loadRemote(String userId) async {
    try {
      final rows = await _sb
          .from('saved_locations')
          .select('name, lat, lon')
          .eq('user_id', userId)
          .eq('kind', 'favorite')
          .order('saved_at', ascending: false)
          .limit(_max);
      return (rows as List)
          .map(
            (row) => FavoriteAddress.fromJson(
              Map<String, dynamic>.from(row as Map),
            ),
          )
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> _upsertRemote(
    String userId,
    FavoriteAddress addr,
  ) async {
    try {
      await _sb.from('saved_locations').upsert({
        'user_id': userId,
        'kind': 'favorite',
        'slot': addr.name,
        'label': addr.name,
        'name': addr.name,
        'lat': addr.lat,
        'lon': addr.lon,
        'saved_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'user_id,kind,slot');
    } catch (_) {}
  }

  static Future<void> _removeRemote(String userId, String name) async {
    try {
      await _sb
          .from('saved_locations')
          .delete()
          .eq('user_id', userId)
          .eq('kind', 'favorite')
          .eq('slot', name);
    } catch (_) {}
  }

  static Future<void> _syncRemote(
    String userId,
    List<FavoriteAddress> favorites,
  ) async {
    try {
      final now = DateTime.now().toUtc().toIso8601String();
      final rows = favorites
          .take(_max)
          .map(
            (addr) => {
              'user_id': userId,
              'kind': 'favorite',
              'slot': addr.name,
              'label': addr.name,
              'name': addr.name,
              'lat': addr.lat,
              'lon': addr.lon,
              'saved_at': now,
            },
          )
          .toList();
      await _sb
          .from('saved_locations')
          .upsert(rows, onConflict: 'user_id,kind,slot');
    } catch (_) {}
  }
}
