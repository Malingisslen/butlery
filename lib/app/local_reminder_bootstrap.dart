import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/connectivity_monitoring_service.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/notifications/local_notification_payload_parser.dart';
import 'package:butlery/services/notifications/local_reminder_service.dart';
import 'package:butlery/services/notifications/notification_service.dart';
import 'package:butlery/services/notifications/push_token_ownership.dart';
import 'package:butlery/services/notifications/reminder_settings_store.dart';
import 'package:butlery/services/notifications/thaw_reminder_sync.dart';

/// Keeps the planning reminders in step with who is signed in, and hands the
/// tap that started the app, on a reminder or a push, to the notification
/// router.
///
/// Signing out or switching account cancels the old account's reminders
/// first; signing in queues the new account's. Both go through the auth
/// state, so a forced sign-out is covered as well as the user's own.
class LocalReminderBootstrap {
  LocalReminderBootstrap({
    required this.authChanges,
    required String? Function() currentUserId,
    required this.reminders,
    bool Function()? flagOn,
    WeekHasMenu? weekHasMenu,
    void Function(String payload)? openPayload,
    void Function(VoidCallback callback)? afterFrame,
    Future<void> Function(String userId)? thawSync,
    this.connectionChanges,
    Future<void> Function()? settlePushToken,
  }) : _currentUserId = currentUserId,
       _flagOn = flagOn ?? _flagFromLocator,
       _weekHasMenu = weekHasMenu ?? _weekHasMenuFromLocator,
       _openPayload = openPayload ?? _openThroughRouter,
       _afterFrame = afterFrame ?? _afterNextFrame,
       _thawSync = thawSync ?? _thawSyncFromLocator,
       _settlePushToken = settlePushToken ?? _settlePushTokenFromLocator;

  final Listenable authChanges;
  final String? Function() _currentUserId;
  final LocalReminderService reminders;
  final bool Function() _flagOn;
  final WeekHasMenu _weekHasMenu;
  final void Function(String payload) _openPayload;
  final void Function(VoidCallback callback) _afterFrame;
  final Future<void> Function(String userId) _thawSync;
  final Listenable? connectionChanges;
  final Future<void> Function() _settlePushToken;

  String? _lastUserId;
  String? _coldStartPayload;
  bool _started = false;

  static bool _flagFromLocator() =>
      ServiceLocator.tryGet<FeatureFlagService>()?.isEnabled(
        FeatureFlags.enablePlanningReminder,
      ) ??
      false;

  static Future<void> _thawSyncFromLocator(String userId) async {
    await ServiceLocator.tryGet<ThawReminderSync>()?.sync(userId);
  }

  /// Asks Firebase itself who is signed in: [AuthService.currentUser] is null
  /// until the auth stream has answered, which would cost a signed-in person
  /// their token.
  static Future<void> _settlePushTokenFromLocator() async {
    final auth = ServiceLocator.tryGet<AuthRepository>();
    if (auth == null) return;
    await ServiceLocator.tryGet<PushTokenOwnership>()?.settleFor(
      auth.currentUserId,
    );
  }

  /// Null (not false) when the read failed, so a failed read is neither
  /// remembered nor taken as "no menu".
  static Future<bool?> _weekHasMenuFromLocator(DateTime week) async {
    final menus = ServiceLocator.tryGet<WeeklyMenuPlanService>();
    if (menus == null) return null;
    final read = await menus.readWeek(week);
    return read.readFailed ? null : read.plan.entries.isNotEmpty;
  }

  static void _afterNextFrame(VoidCallback callback) {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => callback())
      // A post-frame callback does not ask for a frame, and an idle app draws
      // none until it is touched.
      ..ensureVisualUpdate();
  }

  static void _openThroughRouter(String payload) =>
      NotificationService.onNotificationTapped?.call(
        payload,
        <String, String?>{},
      );

  /// Starts one over the app's own services; null when they are not there
  /// (a test shell). Call once the notification router is wired.
  static LocalReminderBootstrap? startFromLocator() {
    final auth = ServiceLocator.tryGet<AuthService>();
    final reminders = ServiceLocator.tryGet<LocalReminderService>();
    if (auth == null || reminders == null) return null;
    return LocalReminderBootstrap(
      authChanges: auth,
      currentUserId: () => auth.currentUser?.uid,
      reminders: reminders,
      connectionChanges: ServiceLocator.tryGet<ConnectivityMonitoringService>(),
    )..start();
  }

  /// Call once the notification router is wired.
  void start() {
    if (_started) return;
    _started = true;
    authChanges.addListener(_onAuthChanged);
    connectionChanges?.addListener(settlePushToken);
    settlePushToken();
    _onAuthChanged();
    unawaited(_readColdStart());
  }

  void dispose() {
    authChanges.removeListener(_onAuthChanged);
    connectionChanges?.removeListener(settlePushToken);
  }

  /// A sign-out without a connection leaves the old account's push token
  /// alive, so it is tried again at each chance: start, resume, connection
  /// back, account change.
  void settlePushToken() => unawaited(
    _settlePushToken().catchError((Object e) {
      AppLogger.warning('LocalReminderBootstrap: push token: $e');
    }),
  );

  Future<void> _readColdStart() async {
    try {
      final payload = await reminders.launchPayload();
      if (!LocalNotificationPayloadParser.isLocal(payload)) return;
      _coldStartPayload = payload;
      _deliverColdStart();
    } catch (e) {
      AppLogger.warning('LocalReminderBootstrap: cold start failed: $e');
    }
  }

  /// Held until someone is signed in: the week menu has nothing to show
  /// before that, and a tap made signed out is dropped.
  void _deliverColdStart() {
    final payload = _coldStartPayload;
    if (payload == null || _lastUserId == null) return;
    _coldStartPayload = null;
    _afterFrame(() => _openPayload(payload));
  }

  /// The account is read again in the frame: it can change before that.
  void _deliverHeldPushTap() {
    if (!NotificationService.hasHeldTap) return;
    _afterFrame(() {
      final userId = _currentUserId();
      if (userId != null) NotificationService.deliverHeldTap(userId);
    });
  }

  void _onAuthChanged() {
    final userId = _currentUserId();
    if (userId == _lastUserId) return;
    final before = _lastUserId;
    _lastUserId = userId;
    settlePushToken();
    if (userId == null) {
      _coldStartPayload = null;
      NotificationService.dropHeldTap();
    }
    if (before != null) {
      // The queue is emptied, so the day's stamp must not hold the same
      // account's next sign-in back from filling it again.
      _enqueue(() async {
        await reminders.cancelAll();
        await const ReminderSettingsStore().clearThawSynced(before);
      });
    }
    if (userId == null) return;
    _deliverColdStart();
    _deliverHeldPushTap();
    _enqueue(
      () => reminders.syncOnStart(
        userId,
        enabled: _flagOn(),
        weekHasMenu: _weekHasMenu,
      ),
    );
    _enqueue(() => _thawSync(userId));
  }

  /// One at a time, in the order the auth changes came: a sign-out's cancel
  /// must be finished before the next account's schedule starts, or its
  /// cancel could remove the reminders just queued.
  Future<void> _queue = Future<void>.value();

  void _enqueue(Future<void> Function() action) {
    _queue = _queue.then((_) async {
      try {
        await action();
      } catch (e) {
        AppLogger.warning('LocalReminderBootstrap: $e');
      }
    });
  }
}
