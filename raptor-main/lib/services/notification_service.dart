import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Lightweight wrapper around flutter_local_notifications.
/// Initialise once in main() via [NotificationService.init].
/// Private alias `_NotificationService` used inside commute_page.dart
/// by adding: `import '../services/notification_service.dart' as _NotificationService;`
class NotificationService {
  NotificationService._();

  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _initialised = false;

  static Future<void> init() async {
    if (_initialised) return;
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: false,
      requestSoundPermission: true,
    );
    await _plugin.initialize(
      const InitializationSettings(android: android, iOS: ios),
    );
    _initialised = true;
  }

  /// Shows a heads-up notification telling the user to prepare to alight.
  static Future<void> showApproachNotification() async {
    if (!_initialised) return;
    const androidDetails = AndroidNotificationDetails(
      'para_commute_channel',
      'Commute Alerts',
      channelDescription: 'Alerts during active commute',
      importance: Importance.high,
      priority: Priority.high,
      ticker: 'Para',
    );
    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentSound: true,
    );
    const details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );
    await _plugin.show(
      1001,
      '🚏 Prepare to alight',
      'Your stop is coming up soon. Get ready to step off!',
      details,
    );
  }

  /// Shows an arrival notification.
  static Future<void> showArrivalNotification(String destination) async {
    if (!_initialised) return;
    const androidDetails = AndroidNotificationDetails(
      'para_commute_channel',
      'Commute Alerts',
      channelDescription: 'Alerts during active commute',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
    );
    const iosDetails = DarwinNotificationDetails(presentSound: true);
    const details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );
    await _plugin.show(
      1002,
      '🎉 You\'ve arrived!',
      'Welcome to $destination',
      details,
    );
  }

  /// Shows a warning when live Mapbox ETA is much slower than the route estimate.
  static Future<void> showTrafficDelayNotification({
    required int delayMinutes,
    required String routeName,
  }) async {
    if (!_initialised) return;
    const androidDetails = AndroidNotificationDetails(
      'para_commute_channel',
      'Commute Alerts',
      channelDescription: 'Alerts during active commute',
      importance: Importance.high,
      priority: Priority.high,
      ticker: 'Para',
    );
    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentSound: true,
    );
    const details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );
    await _plugin.show(
      1003,
      'Heavy traffic ahead',
      '$routeName may take about $delayMinutes minutes longer than expected.',
      details,
    );
  }
}
