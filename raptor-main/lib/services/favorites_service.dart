import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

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

  static Future<List<FavoriteAddress>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => FavoriteAddress.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> add(FavoriteAddress addr) async {
    final list = await load();
    list.removeWhere((f) => f.name == addr.name); // deduplicate
    list.insert(0, addr);
    if (list.length > _max) list.removeLast();
    await saveAll(list);
  }

  static Future<void> update(String originalName, FavoriteAddress addr) async {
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
    final list = await load();
    list.removeWhere((f) => f.name == name);
    await saveAll(list);
  }
}
