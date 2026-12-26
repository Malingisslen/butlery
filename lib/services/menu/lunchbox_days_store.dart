import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// Which weekdays need a lunchbox when the week is suggested (BUT-2486
/// part 6), which get a middag (meny-inkop 3d), and whether an evening may be
/// leftovers (BUT-2540): the usual week, kept on
/// this device only so last week's choice is there next week without a
/// cloud field or a policy line. Keyed by the account, so another account
/// on the same phone reads nothing; cleared by `LocalUserDataRegistry` on
/// sign-out. Never throws.
class LunchboxDaysStore {
  const LunchboxDaysStore();

  static const String keyPrefix = 'menu_lunchbox_days_v1_';
  static const String dinnerKeyPrefix = 'menu_dinner_days_v1_';
  static const String leftoverKeyPrefix = 'menu_leftover_dinners_v1_';

  static String _key(String userId) => '$keyPrefix$userId';

  /// The middag days; every day when nothing was saved. An empty saved
  /// choice stays empty: no middag on any day.
  Future<Set<DayOfWeek>> readDinnerDays(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final names = prefs.getStringList('$dinnerKeyPrefix$userId');
      if (names == null) return DayOfWeek.values.toSet();
      return {
        for (final day in DayOfWeek.values)
          if (names.contains(day.name)) day,
      };
    } catch (e) {
      AppLogger.warning('LunchboxDaysStore: dinner read failed ($e)');
      return DayOfWeek.values.toSet();
    }
  }

  Future<void> writeDinnerDays(String userId, Set<DayOfWeek> days) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('$dinnerKeyPrefix$userId', [
        for (final day in DayOfWeek.values)
          if (days.contains(day)) day.name,
      ]);
    } catch (e) {
      AppLogger.warning('LunchboxDaysStore: dinner write failed ($e)');
    }
  }

  /// Whether the app may make an evening of leftovers; yes when nothing was
  /// saved.
  Future<bool> readLeftoverDinners(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool('$leftoverKeyPrefix$userId') ?? true;
    } catch (e) {
      AppLogger.warning('LunchboxDaysStore: leftover read failed ($e)');
      return true;
    }
  }

  Future<void> writeLeftoverDinners(String userId, bool wanted) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('$leftoverKeyPrefix$userId', wanted);
    } catch (e) {
      AppLogger.warning('LunchboxDaysStore: leftover write failed ($e)');
    }
  }

  Future<Set<DayOfWeek>> read(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final names = prefs.getStringList(_key(userId)) ?? const <String>[];
      return {
        for (final day in DayOfWeek.values)
          if (names.contains(day.name)) day,
      };
    } catch (e) {
      AppLogger.warning('LunchboxDaysStore: read failed ($e)');
      return <DayOfWeek>{};
    }
  }

  Future<void> write(String userId, Set<DayOfWeek> days) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_key(userId), [
        for (final day in DayOfWeek.values)
          if (days.contains(day)) day.name,
      ]);
    } catch (e) {
      AppLogger.warning('LunchboxDaysStore: write failed ($e)');
    }
  }

  /// Every account's choices on this device.
  static Future<void> clearAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final keys = prefs.getKeys().where(
        (k) =>
            k.startsWith(keyPrefix) ||
            k.startsWith(dinnerKeyPrefix) ||
            k.startsWith(leftoverKeyPrefix),
      );
      for (final key in keys.toList()) {
        await prefs.remove(key);
      }
    } catch (e) {
      AppLogger.warning('LunchboxDaysStore: clear failed ($e)');
    }
  }
}
