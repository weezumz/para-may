import 'package:shared_preferences/shared_preferences.dart';

enum TripVehicle { jeepney, uvExpress, bus, train, tricycle }

extension TripVehiclePrefs on TripVehicle {
  String get label {
    switch (this) {
      case TripVehicle.jeepney:
        return 'Jeepney';
      case TripVehicle.uvExpress:
        return 'UV';
      case TripVehicle.bus:
        return 'Bus';
      case TripVehicle.train:
        return 'Train';
      case TripVehicle.tricycle:
        return 'Tricycle';
    }
  }
}

/// Commuter types: 'regular', 'student', 'senior', 'pwd'
class CommuterPrefsService {
  static const String _commuterTypeKey = 'commuter_type';
  static const String _onboardingDoneKey = 'onboarding_done';
  static const String _guidedTourDoneKey = 'guided_tour_done';

  static Future<String> getCommuterType() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_commuterTypeKey) ?? 'regular';
  }

  static Future<void> setCommuterType(String type) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_commuterTypeKey, type);
  }

  static Future<bool> isOnboardingDone() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_onboardingDoneKey) ?? false;
  }

  static Future<void> setOnboardingDone() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_onboardingDoneKey, true);
  }

  static Future<bool> isGuidedTourDone() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_guidedTourDoneKey) ?? false;
  }

  static Future<void> setGuidedTourDone() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_guidedTourDoneKey, true);
  }
}
