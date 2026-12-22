import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/core/utils/logger.dart';

/// The wishes each week was built from, on this device only: a wish can name
/// an allergy, so it is keyed by the account, never logged, and cleared by
/// `LocalUserDataRegistry` on sign-out. Never throws.
class WeekWishStore {
  const WeekWishStore();

  static const String keyPrefix = 'menu_week_wish_v1_';

  static String _key(String userId, DateTime week) =>
      '$keyPrefix${userId}_${_day(week)}';

  static String _day(DateTime week) {
    final d = IsoWeekUtils.weekStartOf(week);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)}';
  }

  Future<List<String>> read(String userId, DateTime week) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getStringList(_key(userId, week)) ?? const [];
    } catch (e) {
      AppLogger.warning('WeekWishStore: read failed (${e.runtimeType})');
      return const [];
    }
  }

  /// Stores [wishes] for [week] and drops the account's weeks before [now]'s.
  Future<void> write(
    String userId,
    DateTime week,
    List<String> wishes, {
    required DateTime now,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = _key(userId, week);
      final oldest = _key(userId, now);
      for (final k in prefs.getKeys().toList()) {
        if (k.startsWith('$keyPrefix${userId}_') && k.compareTo(oldest) < 0) {
          await prefs.remove(k);
        }
      }
      if (wishes.isEmpty) {
        await prefs.remove(key);
      } else {
        await prefs.setStringList(key, wishes);
      }
    } catch (e) {
      AppLogger.warning('WeekWishStore: write failed (${e.runtimeType})');
    }
  }

  /// Every account's wishes on this device.
  static Future<void> clearAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys().toList()) {
        if (key.startsWith(keyPrefix)) await prefs.remove(key);
      }
    } catch (e) {
      AppLogger.warning('WeekWishStore: clear failed (${e.runtimeType})');
    }
  }
}
