/// A single turn-by-turn maneuver step from the Mapbox Directions API.
class NavStep {
  /// Human-readable instruction, e.g. "Turn left on Baesa Rd"
  final String instruction;

  /// Raw Mapbox maneuver type/modifier, e.g. "turn right", "arrive".
  final String maneuverType;

  /// Distance from the start of this step to its endpoint, in metres.
  final double distanceMeters;

  /// Estimated travel time for this step, in seconds.
  final double durationSeconds;

  /// Compass bearing at the start of this step (0 = north, 90 = east).
  final double bearingDegrees;

  /// Latitude of this step's endpoint (the next waypoint to reach).
  final double lat;

  /// Longitude of this step's endpoint.
  final double lon;

  const NavStep({
    required this.instruction,
    required this.maneuverType,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.bearingDegrees,
    required this.lat,
    required this.lon,
  });

  /// Icon to show for the maneuver type (derived from instruction text).
  static String iconFor(String instruction) {
    final lower = instruction.toLowerCase();
    if (lower.contains('left')) return 'turn_left';
    if (lower.contains('right')) return 'turn_right';
    if (lower.contains('uturn') || lower.contains('u-turn')) return 'u_turn';
    if (lower.contains('arrive') || lower.contains('destination')) {
      return 'destination';
    }
    return 'straight';
  }
}
