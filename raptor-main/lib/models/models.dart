import 'package:flutter/material.dart';

class Stop {
  final String id;
  final String name;
  final double lat;
  final double lon;

  Stop({
    required this.id,
    required this.name,
    required this.lat,
    required this.lon,
  });

  @override
  String toString() => 'Stop($id, $name)';
}

enum TransitType { train, jeepney, uvExpress, bus, tricycle }

class PuvRoute {
  final String id;
  final String? shortName;
  final String? longName;
  final int?
  routeType; // 1=Jeepney, 2=E-Jeepney, 3=Bus, 4=UV Express, 5=Train, 6=Tricycle
  final double? baseFare;
  final double? farePerKm;
  final double? minKm;

  PuvRoute({
    required this.id,
    this.shortName,
    this.longName,
    this.routeType,
    this.baseFare,
    this.farePerKm,
    this.minKm,
  });

  TransitType get transitType {
    if (routeType != null) {
      switch (routeType) {
        case 1:
          return TransitType.jeepney;
        case 2:
          return TransitType.jeepney;
        case 3:
          return TransitType.bus;
        case 4:
          return TransitType.uvExpress;
        case 5:
          return TransitType.train;
        case 6:
          return TransitType.tricycle;
      }
    }
    final upper = id.toUpperCase();
    if (upper.startsWith('ROUTE')) return TransitType.train;
    if (upper.contains('UVE') ||
        RegExp(r'(^|[^A-Z])UV([^A-Z]|$)').hasMatch(upper)) {
      return TransitType.uvExpress;
    }
    if (upper.contains('PUJ')) return TransitType.jeepney;
    if (upper.contains('PUB')) return TransitType.bus;
    if (upper.startsWith('TODA_')) return TransitType.tricycle;
    if (upper.contains('TRIC')) return TransitType.tricycle;
    return TransitType.jeepney;
  }

  String get vehicleLabel {
    if (routeType != null) {
      switch (routeType) {
        case 1:
          return 'Jeepney';
        case 2:
          return 'E-Jeepney';
        case 3:
          return 'Bus';
        case 4:
          return 'UV Express';
        case 5:
          return 'Train';
        case 6:
          return 'Tricycle';
      }
    }
    return transitType.label;
  }

  String get displayName {
    if (longName != null &&
        shortName != null &&
        longName!.isNotEmpty &&
        shortName!.isNotEmpty) {
      return "$longName ($shortName)";
    }
    return longName ?? shortName ?? id;
  }

  String get name => shortName ?? longName ?? id;

  @override
  String toString() => 'PuvRoute($id, $name)';
}

class Trip {
  final String id;
  final String routeId;
  final String serviceId;
  final String? shapeId;

  Trip({
    required this.id,
    required this.routeId,
    required this.serviceId,
    this.shapeId,
  });
}

class StopTime {
  final String tripId;
  final String stopId;
  final int arrivalTime; // Seconds from midnight
  final int departureTime; // Seconds from midnight
  final int stopSequence;

  StopTime({
    required this.tripId,
    required this.stopId,
    required this.arrivalTime,
    required this.departureTime,
    required this.stopSequence,
  });
}

class Transfer {
  final String toStopId;
  final double distance; // in meters

  Transfer({required this.toStopId, required this.distance});
}

class Leg {
  final String fromStopId;
  final String toStopId;
  final int startTime;
  final int endTime;
  final String? tripId;
  final String? routeId;
  final bool isWalking;
  final double? distance; // distance if walking

  Leg({
    required this.fromStopId,
    required this.toStopId,
    required this.startTime,
    required this.endTime,
    this.tripId,
    this.routeId,
    this.isWalking = false,
    this.distance,
  });

  int get duration => endTime - startTime;

  Map<String, dynamic> toJson() => {
    'fromStopId': fromStopId,
    'toStopId': toStopId,
    'startTime': startTime,
    'endTime': endTime,
    'tripId': tripId,
    'routeId': routeId,
    'isWalking': isWalking,
    'distance': distance,
  };

  factory Leg.fromJson(Map<String, dynamic> json) => Leg(
    fromStopId: json['fromStopId'] as String,
    toStopId: json['toStopId'] as String,
    startTime: json['startTime'] as int,
    endTime: json['endTime'] as int,
    tripId: json['tripId'] as String?,
    routeId: json['routeId'] as String?,
    isWalking: json['isWalking'] as bool? ?? false,
    distance: (json['distance'] as num?)?.toDouble(),
  );
}

class Journey {
  final List<Leg> legs;

  Journey(this.legs);

  int get totalDuration =>
      legs.isEmpty ? 0 : legs.last.endTime - legs.first.startTime;
  int get numTransfers => legs.where((l) => !l.isWalking).length - 1;
}

/// Helper for time conversion
class TimeUtils {
  static int hhmmssToSeconds(String hhmmss) {
    try {
      final parts = hhmmss.trim().split(':');
      if (parts.length < 3) return 0;
      final h = int.parse(parts[0]);
      final m = int.parse(parts[1]);
      final s = int.parse(parts[2]);
      return h * 3600 + m * 60 + s;
    } catch (_) {
      return 0;
    }
  }

  static String secondsToHhmmss(int seconds) {
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final s = seconds % 60;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
}

extension TransitTypeX on TransitType {
  String get label {
    switch (this) {
      case TransitType.train:
        return 'Train';
      case TransitType.jeepney:
        return 'Jeepney';
      case TransitType.uvExpress:
        return 'UV Express';
      case TransitType.bus:
        return 'Bus';
      case TransitType.tricycle:
        return 'Tricycle';
    }
  }

  IconData get icon {
    switch (this) {
      case TransitType.train:
        return Icons.train;
      case TransitType.jeepney:
        return Icons.airport_shuttle;
      case TransitType.uvExpress:
        return Icons.directions_car_filled;
      case TransitType.bus:
        return Icons.directions_bus;
      case TransitType.tricycle:
        return Icons.two_wheeler;
    }
  }

  String get assetPath {
    switch (this) {
      case TransitType.train:
        return 'assets/images/train.png';
      case TransitType.jeepney:
        return 'assets/images/jeepney.png';
      case TransitType.uvExpress:
        return 'assets/images/bus.png';
      case TransitType.bus:
        return 'assets/images/bus.png';
      case TransitType.tricycle:
        return 'assets/images/tricycle.png';
    }
  }
}
