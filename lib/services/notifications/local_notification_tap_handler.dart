import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'package:butlery/services/notifications/notification_service.dart';

/// The one tap callback every `FlutterLocalNotificationsPlugin.initialize`
/// call passes. The plugin keeps a single callback per process, so a service
/// that initialises it without this one would silently drop taps meant for
/// the others.
void handleLocalNotificationTap(NotificationResponse response) {
  final payload = response.payload;
  if (payload == null || payload.isEmpty) return;
  NotificationService.onNotificationTapped?.call(
    payload,
    <String, String?>{},
  );
}
