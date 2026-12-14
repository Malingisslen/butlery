import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/notifications/local_notification_payload_parser.dart';
import 'package:butlery/services/notifications/local_reminder_service.dart';
import 'package:butlery/services/notifications/notification_service.dart';

/// Keeps the planning reminders in step with who is signed in, and hands a
/// cold-start tap on one to the notification router.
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
  }) : _currentUserId = currentUserId,
       _flagOn = flagOn ?? _flagFromLocator,
       _weekHasMenu = weekHasMenu ?? _weekHasMenuFromLocator,
       _openPayload = openPayload ?? _openThroughRouter,
       _afterFrame = afterFrame ?? _afterNextFrame;

  final Listenable authChanges;
  final String? Function() _currentUserId;
  final LocalReminderService reminders;
  final bool Function() _flagOn;
  final WeekHasMenu _weekHasMenu;
  final void Function(String payload) _openPayload;
  final void Function(VoidCallback callback) _afterFrame;

  String? _lastUserId;
  String? _coldStartPayload;
  bool _started = false;

  static bool _flagFromLocator() =>
      ServiceLocator.tryGet<FeatureFlagService>()?.isEnabled(
        FeatureFlags.enablePlanningReminder,
      ) ??
      false;

  /// Null (not false) when the read failed, so a failed read is neither
  /// remembered nor taken as "no menu".
  static Future<bool?> _weekHasMenuFromLocator(DateTime week) async {
    final menus = ServiceLocator.tryGet<WeeklyMenuPlanService>();
    if (menus == null) return null;
    final read = await menus.readWeek(week);
    return read.readFailed ? null : read.plan.entries.isNotEmpty;
  }

  static void _afterNextFrame(VoidCallback callback) =>
      WidgetsBinding.instance.addPostFrameCallback((_) => callback());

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
    )..start();
  }

  /// Call once the notification router is wired.
  void start() {
    if (_started) return;
    _started = true;
    authChanges.addListener(_onAuthChanged);
    _onAuthChanged();
    if (_flagOn()) unawaited(_readColdStart());
  }

  void dispose() => authChanges.removeListener(_onAuthChanged);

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

  void _onAuthChanged() {
    final userId = _currentUserId();
    if (userId == _lastUserId) return;
    final before = _lastUserId;
    _lastUserId = userId;
    if (userId == null) {
      _coldStartPayload = null;
      if (before != null) _enqueue(reminders.cancelAll);
      return;
    }
    _deliverColdStart();
    _enqueue(
      () => reminders.syncOnStart(
        userId,
        enabled: _flagOn(),
        weekHasMenu: _weekHasMenu,
      ),
    );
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
