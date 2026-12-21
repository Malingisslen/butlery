import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/notifications/reminder_settings.dart';
import 'package:butlery/services/notifications/local_notification_tap_handler.dart';
import 'package:butlery/services/notifications/reminder_schedule.dart';
import 'package:butlery/services/notifications/reminder_settings_store.dart';
import 'package:butlery/services/notifications/thaw_reminder_schedule.dart';

/// Whether the week at the given Monday already has a menu: true or false when
/// the read answered, null when it could not be answered.
typedef WeekHasMenu = Future<bool?> Function(DateTime weekMonday);

/// Local reminders on this device: "dags att planera nästa vecka". Scheduling
/// involves no server.
///
/// One notification per upcoming week rather than a repeating one, so a week
/// that is already planned can be left out, and so a user who stops opening
/// the app is not reminded for ever: [PlanningReminderSchedule.weeksAhead]
/// weeks after the last app start the reminders run out.
class LocalReminderService extends BaseService {
  LocalReminderService({
    FlutterLocalNotificationsPlugin? plugin,
    bool Function()? isMobileOverride,
    Future<String> Function()? timezoneResolver,
    Future<bool> Function()? permissionRequester,
    ReminderSettingsStore store = const ReminderSettingsStore(),
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
       _isMobileOverride = isMobileOverride,
       _timezoneResolver = timezoneResolver ?? _deviceTimezone,
       _permissionRequester = permissionRequester,
       _store = store;

  @override
  String get serviceName => 'LocalReminderService';

  static const String channelId = 'planning_reminders';
  static const String thawChannelId = 'thaw_reminders';

  final FlutterLocalNotificationsPlugin _plugin;
  final ReminderSettingsStore _store;
  final bool Function()? _isMobileOverride;
  final Future<String> Function() _timezoneResolver;
  final Future<bool> Function()? _permissionRequester;

  Future<void>? _ready;
  StreamSubscription<DateTime>? _plannedSub;

  static Future<String> _deviceTimezone() async =>
      (await FlutterTimezone.getLocalTimezone()).identifier;

  /// False on web and desktop, where no reminder is ever scheduled.
  bool get isSupported {
    if (kIsWeb) return false;
    final override = _isMobileOverride;
    if (override != null) return override();
    try {
      return Platform.isAndroid || Platform.isIOS;
    } catch (_) {
      return false;
    }
  }

  /// Sets the timezone database and the phone's own zone once, then prepares
  /// the plugin and the Android channel. Idempotent; never throws.
  Future<void> ensureReady() => _ready ??= _prepare();

  Future<void> _prepare() async {
    if (!isSupported) return;
    await _setLocalTimezone();
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          // Asked in context by [requestPermission], never at initialise.
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
        onDidReceiveNotificationResponse: handleLocalNotificationTap,
      );
    } catch (e) {
      AppLogger.warning('LocalReminderService: plugin init failed: $e');
    }
    await _createAndroidChannel();
  }

  /// A phone's zone can only be read natively. Without it every reminder
  /// would fire on UTC wall-clock time, an hour or two off in Sweden.
  Future<void> _setLocalTimezone() async {
    tz_data.initializeTimeZones();
    try {
      tz.setLocalLocation(tz.getLocation(await _timezoneResolver()));
    } catch (e) {
      AppLogger.warning('LocalReminderService: timezone unknown, UTC: $e');
      tz.setLocalLocation(tz.UTC);
    }
  }

  Future<void> _createAndroidChannel() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.createNotificationChannel(
            AndroidNotificationChannel(
              channelId,
              AppLocale.current.planningReminderChannelTitle,
              description: AppLocale.current.planningReminderChannelDescription,
            ),
          );
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.createNotificationChannel(
            AndroidNotificationChannel(
              thawChannelId,
              AppLocale.current.thawReminderChannelTitle,
              description: AppLocale.current.thawReminderChannelDescription,
            ),
          );
    } catch (e) {
      AppLogger.warning('LocalReminderService: channel create failed: $e');
    }
  }

  /// Asks the phone for permission to show notifications: the Android 13+
  /// question, or the iOS one. False when refused or when it cannot be asked.
  Future<bool> requestPermission() async {
    if (!isSupported) return false;
    final override = _permissionRequester;
    if (override != null) return override();
    await ensureReady();
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android != null) {
        return await android.requestNotificationsPermission() ?? false;
      }
      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      return await ios?.requestPermissions(
            alert: true,
            badge: false,
            sound: true,
          ) ??
          false;
    } catch (e) {
      AppLogger.warning('LocalReminderService: permission request failed: $e');
      return false;
    }
  }

  /// The payload of the local notification whose tap started the app, or null
  /// when the app was not started by one. Meant to be read once at start.
  Future<String?> launchPayload() async {
    if (!isSupported) return null;
    await ensureReady();
    try {
      final details = await _plugin.getNotificationAppLaunchDetails();
      if (details == null || !details.didNotificationLaunchApp) return null;
      return details.notificationResponse?.payload;
    } catch (e) {
      AppLogger.warning('LocalReminderService: launch details failed: $e');
      return null;
    }
  }

  Future<ReminderSettings> settingsFor(String userId) => _store.read(userId);

  /// Saves [settings] and brings the scheduled reminders in line with them.
  Future<void> saveSettings(String userId, ReminderSettings settings) async {
    await _store.write(userId, settings);
    await reschedule(userId, settings);
  }

  /// Cancels the planning reminders and, when [settings] has them on, queues
  /// the next four except for weeks this device already saw a menu for.
  Future<void> reschedule(String userId, ReminderSettings settings) async {
    if (!isSupported) return;
    await ensureReady();
    await _cancelPlanningNotifications();
    if (!settings.planningEnabled) return;
    final planned = await _plannedWeeksFrom(userId);
    await _schedule(_slotsFor(settings, planned));
  }

  List<PlanningReminderSlot> _slotsFor(
    ReminderSettings settings,
    Set<String> plannedWeeks,
  ) => [
    for (final slot in PlanningReminderSchedule.times(
      now: clock.now(),
      weekday: settings.weekday,
      hour: settings.hour,
      minute: settings.minute,
    ))
      if (!plannedWeeks.contains(
        PlanningReminderSchedule.dateKey(slot.plannedWeek),
      ))
        slot,
  ];

  /// Marks a week as planned and drops its reminder.
  Future<void> cancelWeek(String userId, DateTime weekMonday) async {
    if (!isSupported) return;
    final key = PlanningReminderSchedule.dateKey(weekMonday);
    final planned = await _plannedWeeksFrom(userId);
    if (planned.add(key)) await _store.writePlannedWeeks(userId, planned);
    await ensureReady();
    try {
      await _plugin.cancel(id: PlanningReminderSchedule.idFor(weekMonday));
    } catch (e) {
      AppLogger.warning('LocalReminderService: cancel failed for $key: $e');
    }
  }

  /// Cancels every planning reminder (sign-out, account switch, flag off).
  Future<void> cancelAll() async {
    if (!isSupported) return;
    await ensureReady();
    await _cancelPlanningNotifications();
    await cancelThaw();
  }

  /// Replaces every queued thaw reminder with [slots].
  Future<void> scheduleThaw(List<ThawReminderSlot> slots) async {
    if (!isSupported) return;
    await ensureReady();
    await cancelThaw();
    if (slots.isEmpty) return;
    final l10n = AppLocale.current;
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        thawChannelId,
        l10n.thawReminderChannelTitle,
        channelDescription: l10n.thawReminderChannelDescription,
      ),
      iOS: const DarwinNotificationDetails(presentAlert: true),
    );
    for (final slot in slots) {
      final item = slot.freezerItem;
      try {
        await _plugin.zonedSchedule(
          id: slot.id,
          title: l10n.thawReminderTitle,
          body: item == null
              ? l10n.thawReminderBoxBody(slot.dishTitle)
              : l10n.thawReminderBody(item, slot.dishTitle),
          scheduledDate: slot.fireAt,
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: slot.payload,
        );
      } catch (e) {
        AppLogger.warning('LocalReminderService: thaw schedule failed: $e');
      }
    }
  }

  Future<void> cancelThaw() async {
    if (!isSupported) return;
    await ensureReady();
    try {
      final pending = await _plugin.pendingNotificationRequests();
      for (final request in pending) {
        final payload = request.payload.orEmpty();
        if (payload.startsWith(ThawReminderSchedule.payloadPrefix)) {
          await _plugin.cancel(id: request.id);
        }
      }
    } catch (e) {
      AppLogger.warning('LocalReminderService: thaw cancel failed: $e');
    }
  }

  /// Run at app start and after sign-in: re-queues the rolling four weeks
  /// and, when the next reminder is under 48 hours away, asks [weekHasMenu]
  /// once for that week (a menu made on another device cancels it). The week
  /// asked about is remembered so later starts do not read it again.
  Future<void> syncOnStart(
    String userId, {
    required bool enabled,
    required WeekHasMenu weekHasMenu,
  }) async {
    if (!isSupported) return;
    await ensureReady();
    if (!enabled) return _cancelPlanningNotifications();
    final settings = await _store.read(userId);
    if (!settings.planningEnabled) return _cancelPlanningNotifications();
    final planned = await _plannedWeeksFrom(userId);
    var slots = _slotsFor(settings, planned);
    if (slots.isNotEmpty &&
        slots.first.fireAt.difference(clock.now()) <=
            const Duration(hours: 48)) {
      final week = slots.first.plannedWeek;
      final key = PlanningReminderSchedule.dateKey(week);
      if (await _store.readCheckedWeek(userId) != key) {
        final has = await weekHasMenu(week);
        if (has != null) await _store.writeCheckedWeek(userId, key);
        if (has ?? false) {
          planned.add(key);
          await _store.writePlannedWeeks(userId, planned);
          slots = _slotsFor(settings, planned);
        }
      }
    }
    await _cancelPlanningNotifications();
    await _schedule(slots);
  }

  /// Drops the reminder of every week the menu service reports as saved with
  /// dishes in it.
  void followPlannedWeeks(
    Stream<DateTime> plannedWeeks, {
    required String? Function() userId,
  }) {
    unawaited(_plannedSub?.cancel());
    _plannedSub = plannedWeeks.listen((week) {
      final uid = userId();
      if (uid != null) unawaited(cancelWeek(uid, week));
    });
  }

  /// Planned weeks from this device that have not passed yet; older ones are
  /// dropped so the record does not grow.
  Future<Set<String>> _plannedWeeksFrom(String userId) async {
    final today = PlanningReminderSchedule.dateKey(clock.now());
    final all = await _store.readPlannedWeeks(userId);
    return {
      for (final week in all)
        if (week.compareTo(today) >= 0) week,
    };
  }

  Future<void> _schedule(List<PlanningReminderSlot> slots) async {
    if (slots.isEmpty) return;
    final l10n = AppLocale.current;
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        channelId,
        l10n.planningReminderChannelTitle,
        channelDescription: l10n.planningReminderChannelDescription,
      ),
      iOS: const DarwinNotificationDetails(presentAlert: true),
    );
    for (final slot in slots) {
      try {
        await _plugin.zonedSchedule(
          id: slot.id,
          title: l10n.planningReminderTitle,
          body: l10n.planningReminderBody,
          scheduledDate: slot.fireAt,
          notificationDetails: details,
          // Minutes of drift are fine for a prompt to plan, and an exact
          // alarm would need a permission the user is never asked for.
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: slot.payload,
        );
      } catch (e) {
        AppLogger.warning('LocalReminderService: schedule failed: $e');
      }
    }
  }

  Future<void> _cancelPlanningNotifications() async {
    try {
      final pending = await _plugin.pendingNotificationRequests();
      for (final request in pending) {
        final payload = request.payload.orEmpty();
        if (payload.startsWith(PlanningReminderSchedule.payloadPrefix)) {
          await _plugin.cancel(id: request.id);
        }
      }
    } catch (e) {
      AppLogger.warning('LocalReminderService: cancel all failed: $e');
    }
  }

  @override
  Future<void> onDispose() async {
    await _plannedSub?.cancel();
    _plannedSub = null;
  }
}
