import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

class RecentAddress {
  final String name;
  final double lat;
  final double lon;

  RecentAddress({required this.name, required this.lat, required this.lon});

  factory RecentAddress.fromJson(Map<String, dynamic> j) =>
      RecentAddress(name: j['name'], lat: j['lat'], lon: j['lon']);

  Map<String, dynamic> toJson() => {'name': name, 'lat': lat, 'lon': lon};
}

class RecentsService {
  static const int _max = 10;
  static const String _file = 'address_recents.json';

  static Future<File> _getFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_file');
  }

  static Future<List<RecentAddress>> load() async {
    try {
      final file = await _getFile();
      if (!await file.exists()) return [];
      final raw = jsonDecode(await file.readAsString()) as List;
      return raw.map((e) => RecentAddress.fromJson(e as Map<String, dynamic>)).toList();
    } catch (e) {
      debugPrint('RecentsService.load error: $e');
      return [];
    }
  }

  /// Adds [name]/[lat]/[lon] to the top of the recents list (LIFO).
  /// Deduplicates by name. Skips unnamed/coordinate entries and "Your Location".
  static Future<void> add({
    required String name,
    required double lat,
    required double lon,
  }) async {
    if (name == 'Your Location' || name.isEmpty) return;

    try {
      final recents = await load();
      recents.removeWhere((r) => r.name == name);
      recents.insert(0, RecentAddress(name: name, lat: lat, lon: lon));

      final file = await _getFile();
      await file.writeAsString(
        jsonEncode(recents.take(_max).map((r) => r.toJson()).toList()),
      );
    } catch (e) {
      debugPrint('RecentsService.add error: $e');
    }
  }
}
