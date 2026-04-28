import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// A single commute history entry stored locally on the device.
/// Only populated for signed-in users.
class CommuteHistoryEntry {
  final String originName;
  final String destinationName;
  final double originLat, originLon;
  final double destLat, destLon;
  final DateTime commutedAt;
  final int durationMinutes;
  final String commuterType;

  CommuteHistoryEntry({
    required this.originName,
    required this.destinationName,
    required this.originLat,
    required this.originLon,
    required this.destLat,
    required this.destLon,
    required this.commutedAt,
    required this.durationMinutes,
    required this.commuterType,
  });

  factory CommuteHistoryEntry.fromJson(Map<String, dynamic> j) =>
      CommuteHistoryEntry(
        originName: j['originName'] as String,
        destinationName: j['destinationName'] as String,
        originLat: (j['originLat'] as num).toDouble(),
        originLon: (j['originLon'] as num).toDouble(),
        destLat: (j['destLat'] as num).toDouble(),
        destLon: (j['destLon'] as num).toDouble(),
        commutedAt: DateTime.parse(j['commutedAt'] as String),
        durationMinutes: j['durationMinutes'] as int? ?? 0,
        commuterType: j['commuterType'] as String? ?? 'regular',
      );

  Map<String, dynamic> toJson() => {
        'originName': originName,
        'destinationName': destinationName,
        'originLat': originLat,
        'originLon': originLon,
        'destLat': destLat,
        'destLon': destLon,
        'commutedAt': commutedAt.toIso8601String(),
        'durationMinutes': durationMinutes,
        'commuterType': commuterType,
      };
}

/// Stores and retrieves commute history locally via SharedPreferences.
/// Call [log] when the user completes a commute (account users only).
class CommuteHistoryService {
  static const _key = 'para_commute_history';
  static const _max = 100;

  static Future<List<CommuteHistoryEntry>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null) return [];
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => CommuteHistoryEntry.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> log(CommuteHistoryEntry entry) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = await load();
      list.insert(0, entry);
      if (list.length > _max) list.removeLast();
      await prefs.setString(
        _key,
        jsonEncode(list.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}
