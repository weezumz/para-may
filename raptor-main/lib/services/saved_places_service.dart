import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../pages/address_search_page.dart';

enum SavedPlaceType { home, work, school }

extension SavedPlaceTypeExt on SavedPlaceType {
  String get key {
    switch (this) {
      case SavedPlaceType.home:   return 'home';
      case SavedPlaceType.work:   return 'work';
      case SavedPlaceType.school: return 'school';
    }
  }

  String get label {
    switch (this) {
      case SavedPlaceType.home:   return 'Home';
      case SavedPlaceType.work:   return 'Work';
      case SavedPlaceType.school: return 'School';
    }
  }
}

class SavedPlace {
  final SavedPlaceType type;
  final String label;
  final AddressResult address;

  SavedPlace({
    required this.type,
    required this.label,
    required this.address,
  });

  factory SavedPlace.fromJson(SavedPlaceType type, Map<String, dynamic> j) {
    return SavedPlace(
      type: type,
      label: j['label'] as String? ?? type.label,
      address: AddressResult(
        name: j['name'] as String,
        lat: (j['lat'] as num).toDouble(),
        lon: (j['lon'] as num).toDouble(),
      ),
    );
  }

  Map<String, dynamic> toJson() => {
    'label': label,
    'name': address.name,
    'lat': address.lat,
    'lon': address.lon,
  };
}

class SavedPlacesService {
  static const String _file = 'saved_places.json';

  static Future<File> _getFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_file');
  }

  static Future<Map<String, SavedPlace>> load() async {
    try {
      final file = await _getFile();
      if (!await file.exists()) return {};
      final raw = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final result = <String, SavedPlace>{};
      for (final type in SavedPlaceType.values) {
        if (raw.containsKey(type.key)) {
          result[type.key] = SavedPlace.fromJson(
            type,
            raw[type.key] as Map<String, dynamic>,
          );
        }
      }
      return result;
    } catch (e) {
      debugPrint('SavedPlacesService.load error: $e');
      return {};
    }
  }

  static Future<void> save(SavedPlaceType type, SavedPlace place) async {
    try {
      final places = await load();
      final map = places.map((k, v) => MapEntry(k, v.toJson()));
      map[type.key] = place.toJson();
      final file = await _getFile();
      await file.writeAsString(jsonEncode(map));
    } catch (e) {
      debugPrint('SavedPlacesService.save error: $e');
    }
  }

  static Future<void> remove(SavedPlaceType type) async {
    try {
      final places = await load();
      final map = places.map((k, v) => MapEntry(k, v.toJson()));
      map.remove(type.key);
      final file = await _getFile();
      await file.writeAsString(jsonEncode(map));
    } catch (e) {
      debugPrint('SavedPlacesService.remove error: $e');
    }
  }
}
