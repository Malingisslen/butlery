import 'dart:async';

import 'package:clock/clock.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/persistence/account_pref_keys.dart';

/// Two weeks filled together: the Monday of the first, and the household
/// whose weeks they are (null for a person's own).
typedef FilledWeekPair = ({DateTime first, String? householdId});

/// The two weeks one wish filled, until they are sent to the shopping list
/// (BUT-2548). Kept on this device for the signed-in account, so "Till
/// inköpslistan" is for both weeks the first time.
///
/// One pair at a time: a week belongs to the pair it was last filled with.
/// Never throws.
class TwoWeekPairStore {
  TwoWeekPairStore(this._preferences, this._currentUserId);

  /// Null where no device storage is wired: nothing is remembered.
  final SharedPreferences? _preferences;
  final String? Function() _currentUserId;

  String? get _key => AccountPrefKeys.forAccount(
    AccountPrefKeys.menuTwoWeekPair,
    _currentUserId(),
  );

  /// The pair, or null when there is none or its second week has ended.
  FilledWeekPair? read() {
    final key = _key;
    final stored = key == null ? null : _preferences?.getString(key);
    if (stored == null) return null;
    final split = stored.indexOf('|');
    final first = split < 0
        ? null
        : IsoWeekUtils.weekStartOfKey(stored.substring(0, split));
    if (first == null || _hasEnded(_after(first))) {
      unawaited(_remove());
      return null;
    }
    final household = stored.substring(split + 1);
    return (first: first, householdId: household.isEmpty ? null : household);
  }

  Future<void> write(FilledWeekPair pair) {
    _writes++;
    return _guarded((preferences, key) async {
      final week = IsoWeekUtils.weekKeyOf(pair.first);
      await preferences.setString(key, '$week|${pair.householdId.orEmpty()}');
    });
  }

  /// Rises with each [write], so a late answer about one pair is not taken
  /// for a newer pair of the same weeks.
  int get writes => _writes;
  int _writes = 0;

  /// The week to send together with [week]; null when [week] is in no pair,
  /// or when either week has ended: an ended week is not bought for.
  DateTime? weekBeside(DateTime week, {required String? householdId}) {
    final pair = read();
    if (pair == null || !_holds(pair, week, householdId)) return null;
    if (_hasEnded(pair.first)) return null;
    final second = _after(pair.first);
    return _isSameWeek(week, second) ? pair.first : second;
  }

  /// Forgets the pair [week] is in, at once. Returns it, for an Ångra to
  /// [write] again; null when [week] was in none.
  FilledWeekPair? forget(DateTime week, {required String? householdId}) {
    final pair = read();
    if (pair == null || !_holds(pair, week, householdId)) return null;
    unawaited(_remove());
    return pair;
  }

  Future<void> _remove() =>
      _guarded((preferences, key) => preferences.remove(key));

  Future<void> _guarded(
    Future<void> Function(SharedPreferences preferences, String key) change,
  ) async {
    final key = _key;
    final preferences = _preferences;
    if (key == null || preferences == null) return;
    try {
      await change(preferences, key);
    } catch (e) {
      AppLogger.warning('The filled week pair was not kept: $e', _name);
    }
  }

  static const _name = 'TwoWeekPairStore';

  static bool _holds(FilledWeekPair pair, DateTime week, String? householdId) =>
      pair.householdId == householdId &&
      (_isSameWeek(week, pair.first) || _isSameWeek(week, _after(pair.first)));

  static bool _isSameWeek(DateTime a, DateTime b) =>
      IsoWeekUtils.weekKeyOf(a) == IsoWeekUtils.weekKeyOf(b);

  static bool _hasEnded(DateTime monday) =>
      !clock.now().isBefore(_after(monday));

  static DateTime _after(DateTime monday) =>
      DateTime(monday.year, monday.month, monday.day + DateTime.daysPerWeek);
}
