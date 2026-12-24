import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/core/utils/logger.dart';

/// The wishes each week was built from and the foods taken away from it, on
/// this device only: both can tell of an allergy, so they are keyed by the
/// account, never logged, and cleared by `LocalUserDataRegistry` on sign-out.
/// Never throws.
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

  static String _foodsKey(String userId, DateTime week) =>
      '${_key(userId, week)}_foods';

  Future<List<String>> read(String userId, DateTime week) =>
      _read(_key(userId, week));

  /// The foods taken away from [week] in "Vad vill du ändra?".
  Future<List<String>> readFoods(String userId, DateTime week) =>
      _read(_foodsKey(userId, week));

  static Future<List<String>> _read(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getStringList(key) ?? const [];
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
  }) => _write(userId, week, _key(userId, week), wishes, now);

  /// Stores [foods] for [week] as [write] does its wishes. A list of their
  /// own, so that no food takes the place of a wish.
  Future<void> writeFoods(
    String userId,
    DateTime week,
    List<String> foods, {
    required DateTime now,
  }) => _write(userId, week, _foodsKey(userId, week), foods, now);

  static Future<void> _write(
    String userId,
    DateTime week,
    String key,
    List<String> values,
    DateTime now,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await _dropEarlierWeeks(prefs, userId, week, now);
      if (values.isEmpty) {
        await prefs.remove(key);
      } else {
        await prefs.setStringList(key, values);
      }
    } catch (e) {
      AppLogger.warning('WeekWishStore: write failed (${e.runtimeType})');
    }
  }

  // A week's foods sort after its wishes and before the next week, so one
  // comparison covers both. The week [written] stays though it has passed: its
  // wishes and foods are two writes, and the second must not drop the first.
  static Future<void> _dropEarlierWeeks(
    SharedPreferences prefs,
    String userId,
    DateTime written,
    DateTime now,
  ) async {
    final oldest = _key(userId, now);
    final kept = _key(userId, written);
    for (final k in prefs.getKeys().toList()) {
      if (k.startsWith('$keyPrefix${userId}_') &&
          !k.startsWith(kept) &&
          k.compareTo(oldest) < 0) {
        await prefs.remove(k);
      }
    }
  }

  /// Every account's wishes and foods on this device.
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
