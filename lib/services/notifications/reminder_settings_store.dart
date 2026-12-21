import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/notifications/reminder_settings.dart';

/// The local reminder choices, kept on this device only and keyed by the
/// account, so another account on the same phone reads nothing. Cleared by
/// `LocalUserDataRegistry` on an explicit sign-out. Never throws.
class ReminderSettingsStore {
  const ReminderSettingsStore();

  static const String settingsKeyPrefix = 'reminder_settings_v1_';
  static const String plannedWeeksKeyPrefix = 'reminder_planned_weeks_v1_';
  static const String checkedWeekKeyPrefix = 'reminder_checked_week_v1_';
  static const String thawSyncedKeyPrefix = 'reminder_thaw_synced_v1_';

  Future<ReminderSettings> read(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$settingsKeyPrefix$userId');
      if (raw == null) return const ReminderSettings();
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return const ReminderSettings();
      return ReminderSettings.fromJson(decoded);
    } catch (e) {
      AppLogger.warning('ReminderSettingsStore: read failed ($e)');
      return const ReminderSettings();
    }
  }

  Future<void> write(String userId, ReminderSettings settings) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        '$settingsKeyPrefix$userId',
        jsonEncode(settings.toJson()),
      );
    } catch (e) {
      AppLogger.warning('ReminderSettingsStore: write failed ($e)');
    }
  }

  /// Mondays (`yyyy-MM-dd`) of weeks this device saw a menu for, so a later
  /// reschedule does not bring back the reminder for a week already planned.
  Future<Set<String>> readPlannedWeeks(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getStringList('$plannedWeeksKeyPrefix$userId') ??
              const <String>[])
          .toSet();
    } catch (e) {
      AppLogger.warning('ReminderSettingsStore: planned read failed ($e)');
      return <String>{};
    }
  }

  Future<void> writePlannedWeeks(String userId, Set<String> weeks) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        '$plannedWeeksKeyPrefix$userId',
        weeks.toList()..sort(),
      );
    } catch (e) {
      AppLogger.warning('ReminderSettingsStore: planned write failed ($e)');
    }
  }

  /// The one week whose menu document was read to decide on its reminder, so
  /// repeated app starts never read it again.
  Future<String?> readCheckedWeek(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString('$checkedWeekKeyPrefix$userId');
    } catch (e) {
      AppLogger.warning('ReminderSettingsStore: checked read failed ($e)');
      return null;
    }
  }

  Future<void> writeCheckedWeek(String userId, String week) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('$checkedWeekKeyPrefix$userId', week);
    } catch (e) {
      AppLogger.warning('ReminderSettingsStore: checked write failed ($e)');
    }
  }

  /// When the thaw reminders were last worked out, so a day's app starts read
  /// the pantry and the weeks once.
  Future<DateTime?> readThawSynced(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$thawSyncedKeyPrefix$userId');
      return raw == null ? null : DateTime.tryParse(raw);
    } catch (e) {
      AppLogger.warning('ReminderSettingsStore: thaw read failed ($e)');
      return null;
    }
  }

  Future<void> writeThawSynced(String userId, DateTime at) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        '$thawSyncedKeyPrefix$userId',
        at.toIso8601String(),
      );
    } catch (e) {
      AppLogger.warning('ReminderSettingsStore: thaw write failed ($e)');
    }
  }

  Future<void> clearThawSynced(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('$thawSyncedKeyPrefix$userId');
    } catch (e) {
      AppLogger.warning('ReminderSettingsStore: thaw clear failed ($e)');
    }
  }

  /// Every account's reminder choices on this device.
  static Future<void> clearAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final keys = prefs.getKeys().where(
        (k) =>
            k.startsWith(settingsKeyPrefix) ||
            k.startsWith(plannedWeeksKeyPrefix) ||
            k.startsWith(checkedWeekKeyPrefix) ||
            k.startsWith(thawSyncedKeyPrefix),
      );
      for (final key in keys.toList()) {
        await prefs.remove(key);
      }
    } catch (e) {
      AppLogger.warning('ReminderSettingsStore: clear failed ($e)');
    }
  }
}
