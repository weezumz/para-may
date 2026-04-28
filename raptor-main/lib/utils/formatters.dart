/// Shared formatting utilities used across the app.
class AppFormatters {
  AppFormatters._();

  /// Formats a distance in metres. Values ≥ 1 km are shown as "X.X km".
  static String distance(double meters) => meters >= 1000
      ? '${(meters / 1000).toStringAsFixed(1)} km'
      : '${meters.toStringAsFixed(0)} m';

  /// Formats a Philippine peso amount as "₱X.XX".
  static String fare(double amount) => '₱${amount.toStringAsFixed(2)}';
}
