import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../pages/address_search_page.dart';

enum SavedPlaceType { home, work, school }

extension SavedPlaceTypeExt on SavedPlaceType {
  String get key {
    switch (this) {
      case SavedPlaceType.home:
        return 'home';
      case SavedPlaceType.work:
        return 'work';
      case SavedPlaceType.school:
        return 'school';
    }
  }

  String get label {
    switch (this) {
      case SavedPlaceType.home:
        return 'Home';
      case SavedPlaceType.work:
        return 'Work';
      case SavedPlaceType.school:
        return 'School';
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
  static SupabaseClient get _sb => Supabase.instance.client;

  static Future<File> _getFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_file');
  }

  static Future<Map<String, SavedPlace>> load() async {
    final user = _sb.auth.currentUser;
    if (user != null) {
      final remote = await _loadRemote(user.id);
      if (remote.isNotEmpty) return remote;
    }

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
      if (user != null && result.isNotEmpty) {
        await _syncRemote(user.id, result.values);
      }
      return result;
    } catch (e) {
      debugPrint('SavedPlacesService.load error: $e');
      return {};
    }
  }

  static Future<void> save(SavedPlaceType type, SavedPlace place) async {
    final user = _sb.auth.currentUser;
    if (user != null) {
      try {
        await _sb.from('saved_locations').upsert({
          'user_id': user.id,
          'kind': 'place',
          'slot': type.key,
          'label': place.label,
          'name': place.address.name,
          'lat': place.address.lat,
          'lon': place.address.lon,
          'saved_at': DateTime.now().toUtc().toIso8601String(),
        }, onConflict: 'user_id,kind,slot');
      } catch (e) {
        debugPrint('SavedPlacesService.remote save error: $e');
      }
    }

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
    final user = _sb.auth.currentUser;
    if (user != null) {
      try {
        await _sb
            .from('saved_locations')
            .delete()
            .eq('user_id', user.id)
            .eq('kind', 'place')
            .eq('slot', type.key);
      } catch (e) {
        debugPrint('SavedPlacesService.remote remove error: $e');
      }
    }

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

  static Future<Map<String, SavedPlace>> _loadRemote(String userId) async {
    try {
      final rows = await _sb
          .from('saved_locations')
          .select('slot, label, name, lat, lon')
          .eq('user_id', userId)
          .eq('kind', 'place');
      final result = <String, SavedPlace>{};
      for (final row in rows as List) {
        final map = row as Map<String, dynamic>;
        final slot = map['slot'] as String?;
        SavedPlaceType? type;
        for (final value in SavedPlaceType.values) {
          if (value.key == slot) {
            type = value;
            break;
          }
        }
        if (type == null) continue;
        result[type.key] = SavedPlace(
          type: type,
          label: map['label'] as String? ?? type.label,
          address: AddressResult(
            name: map['name'] as String,
            lat: (map['lat'] as num).toDouble(),
            lon: (map['lon'] as num).toDouble(),
          ),
        );
      }
      return result;
    } catch (e) {
      debugPrint('SavedPlacesService.remote load error: $e');
      return {};
    }
  }

  static Future<void> _syncRemote(
    String userId,
    Iterable<SavedPlace> places,
  ) async {
    try {
      final rows = places
          .map(
            (place) => {
              'user_id': userId,
              'kind': 'place',
              'slot': place.type.key,
              'label': place.label,
              'name': place.address.name,
              'lat': place.address.lat,
              'lon': place.address.lon,
              'saved_at': DateTime.now().toUtc().toIso8601String(),
            },
          )
          .toList();
      await _sb
          .from('saved_locations')
          .upsert(rows, onConflict: 'user_id,kind,slot');
    } catch (e) {
      debugPrint('SavedPlacesService.remote sync error: $e');
    }
  }
}
