import 'dart:io';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Top-level handler required by FCM for background messages.
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // App is in background or terminated — show a local notification.
  await PushNotificationService._showLocalNotification(message);
}

class PushNotificationService {
  PushNotificationService._();

  static final _fcm = FirebaseMessaging.instance;
  static final _localNotif = FlutterLocalNotificationsPlugin();

  static const _androidChannel = AndroidNotificationChannel(
    'para_default',
    'Para Notifications',
    description: 'General Para app notifications',
    importance: Importance.max,
  );

  static Future<void> init() async {
    // Register background handler before any await.
    FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

    // Request permission (iOS / Android 13+).
    final settings = await _fcm.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    if (settings.authorizationStatus == AuthorizationStatus.denied) return;

    // Set up local notifications channel (Android).
    await _localNotif.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/launcher_icon'),
        iOS: DarwinInitializationSettings(),
      ),
    );
    await _localNotif
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(_androidChannel);

    // Listen for foreground messages.
    FirebaseMessaging.onMessage.listen((message) {
      _showLocalNotification(message);
    });

    // Register device token with Supabase.
    await _registerToken();

    // Re-register when the token refreshes.
    _fcm.onTokenRefresh.listen((_) => _registerToken());
  }

  static Future<void> _registerToken() async {
    try {
      final user = Supabase.instance.client.auth.currentUser;
      if (user == null) return;

      final token = Platform.isIOS
          ? await _fcm.getAPNSToken()
          : await _fcm.getToken();
      if (token == null) return;

      await Supabase.instance.client.from('user_push_tokens').upsert(
        {
          'user_id': user.id,
          'fcm_token': token,
          'platform': Platform.isIOS ? 'ios' : 'android',
          'updated_at': DateTime.now().toIso8601String(),
        },
        onConflict: 'user_id,fcm_token',
      );
    } catch (e) {
      // Non-critical — app still works without push notifications.
    }
  }

  static Future<void> _showLocalNotification(RemoteMessage message) async {
    final notification = message.notification;
    if (notification == null) return;
    await _localNotif.show(
      notification.hashCode,
      notification.title,
      notification.body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          _androidChannel.id,
          _androidChannel.name,
          channelDescription: _androidChannel.description,
          importance: Importance.max,
          priority: Priority.high,
        ),
        iOS: const DarwinNotificationDetails(),
      ),
    );
  }

  /// Call this after the user signs out to remove their token from Supabase.
  static Future<void> clearToken() async {
    try {
      final user = Supabase.instance.client.auth.currentUser;
      if (user == null) return;
      final token = await _fcm.getToken();
      if (token == null) return;
      await Supabase.instance.client
          .from('user_push_tokens')
          .delete()
          .eq('user_id', user.id)
          .eq('fcm_token', token);
    } catch (_) {}
  }
}
