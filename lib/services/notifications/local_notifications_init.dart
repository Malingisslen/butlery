// lib/services/notifications/local_notifications_init.dart
//
// The one initialisation of the app's local-notification plugin, shared by
// the reminder, step-timer and FCM services. The plugin keeps one set of
// settings and one tap callback per process.
library;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'package:butlery/services/notifications/local_notification_tap_handler.dart';

final Expando<Future<void>> _initialised = Expando<Future<void>>();

/// Initialises [plugin] the first time it is asked; later calls return the
/// same answer. No permission is asked here: each feature asks in context.
/// A failed attempt is forgotten, so the next caller tries again.
Future<void> initializeLocalNotifications(
  FlutterLocalNotificationsPlugin plugin,
) => _initialised[plugin] ??= _initialize(plugin);

Future<void> _initialize(FlutterLocalNotificationsPlugin plugin) async {
  try {
    await plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: handleLocalNotificationTap,
    );
  } catch (_) {
    _initialised[plugin] = null;
    rethrow;
  }
}
