import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/logger.dart';

/// Which corrections this account has already sent from this device
/// (BUT-2483), so the same one tapped twice counts once.
///
/// Holds hashes, not names: a list of what someone corrects about allergens
/// says something about them. Keyed by the account; cleared by
/// `LocalUserDataRegistry` on an explicit sign-out. Pure local storage with no
/// Firebase handle, so not a `BaseService` (listed in
/// `lib/services/CLAUDE.md`). Never throws: a failed read answers "not sent".
class SentFoodCorrectionsStore {
  const SentFoodCorrectionsStore();

  static const String keyPrefix = 'sent_food_corrections_v1_';

  /// The oldest go first above this.
  static const int maxKept = 500;

  static String _key(String userId) => '$keyPrefix$userId';

  static String _hash(Map<String, String> correction) => sha256
      .convert(
        utf8.encode(
          jsonEncode([
            for (final key in correction.keys.toList()..sort())
              [key, correction[key]],
          ]),
        ),
      )
      .toString();

  Future<bool> contains(String userId, Map<String, String> correction) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getStringList(_key(userId)) ?? const <String>[]).contains(
        _hash(correction),
      );
    } catch (e) {
      AppLogger.warning('SentFoodCorrectionsStore: read failed ($e)');
      return false;
    }
  }

  Future<void> add(String userId, Map<String, String> correction) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final newestFirst = [
        _hash(correction),
        ...?prefs.getStringList(_key(userId)),
      ];
      await prefs.setStringList(
        _key(userId),
        newestFirst.take(maxKept).toList(),
      );
    } catch (e) {
      AppLogger.warning('SentFoodCorrectionsStore: add failed ($e)');
    }
  }

  /// Every account's list on this device.
  static Future<void> clearAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys().where((k) => k.startsWith(keyPrefix))) {
        await prefs.remove(key);
      }
    } catch (e) {
      AppLogger.warning('SentFoodCorrectionsStore: clear failed ($e)');
    }
  }
}
