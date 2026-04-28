import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import '../main.dart' show googleMapsApiKey;
import '../pages/address_search_page.dart' show AddressResult;

class PlacesPrediction {
  final String description;
  final String placeId;
  const PlacesPrediction({required this.description, required this.placeId});
}

class PlacesService {
  PlacesService._();

  /// Returns Metro Manila autocomplete suggestions for [query].
  static Future<List<PlacesPrediction>> autocomplete(String query) async {
    final url =
        'https://maps.googleapis.com/maps/api/place/autocomplete/json'
        '?input=${Uri.encodeComponent(query)}'
        '&components=country:ph'
        '&key=$googleMapsApiKey';
    try {
      final res = await http.get(Uri.parse(url));
      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        final preds = data['predictions'] as List;
        return preds
            .where((p) => (p['description'] as String).contains('Metro Manila'))
            .map((p) => PlacesPrediction(
                  description: p['description'] as String,
                  placeId: p['place_id'] as String,
                ))
            .toList();
      }
    } catch (e) {
      debugPrint('PlacesService.autocomplete error: $e');
    }
    return [];
  }

  /// Geocodes a [placeId] into an [AddressResult].
  static Future<AddressResult?> geocode(PlacesPrediction prediction) async {
    final url =
        'https://maps.googleapis.com/maps/api/geocode/json'
        '?place_id=${prediction.placeId}'
        '&key=$googleMapsApiKey';
    try {
      final res = await http.get(Uri.parse(url));
      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        final results = data['results'] as List;
        if (results.isNotEmpty) {
          final loc = results[0]['geometry']['location'];
          return AddressResult(
            name: prediction.description,
            lat: (loc['lat'] as num).toDouble(),
            lon: (loc['lng'] as num).toDouble(),
          );
        }
      }
    } catch (e) {
      debugPrint('PlacesService.geocode error: $e');
    }
    return null;
  }

  /// Returns the device's current position as an [AddressResult].
  static Future<AddressResult?> currentLocation() async {
    try {
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) return null;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
      );
      return AddressResult(
        name: 'Your Location',
        lat: pos.latitude,
        lon: pos.longitude,
      );
    } catch (e) {
      debugPrint('PlacesService.currentLocation error: $e');
      return null;
    }
  }
}
