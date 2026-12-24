import 'package:clock/clock.dart';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/notifications/local_reminder_service.dart';
import 'package:butlery/services/notifications/reminder_settings_store.dart';
import 'package:butlery/services/notifications/thaw_reminder_planner.dart';
import 'package:butlery/services/notifications/thaw_reminder_schedule.dart';

/// Works out which dinners need something taken out of the freezer and queues
/// the evening-before notifications. At most one run per day unless the user
/// has just changed something, so a day's app starts cost one pantry read and
/// two week reads, and only for someone who switched the reminder on.
class ThawReminderSync {
  ThawReminderSync({
    required LocalReminderService reminders,
    required ThawReminderPlanner planner,
    required bool Function() flagOn,
    ReminderSettingsStore store = const ReminderSettingsStore(),
  }) : _reminders = reminders,
       _planner = planner,
       _flagOn = flagOn,
       _store = store;

  final LocalReminderService _reminders;
  final ThawReminderPlanner _planner;
  final bool Function() _flagOn;
  final ReminderSettingsStore _store;

  static const Duration minGap = Duration(hours: 20);
  static const Duration retryGap = Duration(hours: 6);

  /// [force] skips the once-a-day limit: the user switched the reminder on.
  Future<void> sync(String userId, {bool force = false}) async {
    if (!_reminders.isSupported) return;
    final settings = await _store.read(userId);
    if (!_flagOn() || !settings.thawEnabled) {
      await _reminders.cancelThaw();
      return;
    }
    // The slots are worked out in the phone's zone, which ensureReady sets.
    await _reminders.ensureReady();
    final now = clock.now();
    final last = await _store.readThawSynced(userId);
    if (!force && last != null && now.difference(last) < minGap) return;
    try {
      final plan = await _planner.candidates(now: now);
      // Unreadable data keeps the notifications already queued.
      if (plan == null) return;
      await _reminders.scheduleThaw(
        userId,
        ThawReminderSchedule.slots(now: now, candidates: plan.candidates),
      );
      // A plan missing recipes that were not loaded is stamped as older, so it
      // is tried again after [retryGap] and not at every start.
      await _store.writeThawSynced(
        userId,
        plan.complete ? now : now.subtract(minGap - retryGap),
      );
    } catch (e) {
      AppLogger.warning('ThawReminderSync: sync failed: $e');
    }
  }
}
